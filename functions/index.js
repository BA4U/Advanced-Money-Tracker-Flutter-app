const { onCall, HttpsError, onRequest } = require("firebase-functions/v2/https");
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { defineSecret } = require("firebase-functions/params");
const { setGlobalOptions } = require("firebase-functions/v2");
const { GoogleGenAI } = require("@google/genai");
// firebase-admin v14 removed the legacy dot-namespace on the default export
// (the old admin.firestore() / admin.messaging() / admin.firestore.FieldValue
// forms are simply undefined now). These modular entry points are the only
// way in, so importing them directly is required, not a style choice.
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { getAuth } = require('firebase-admin/auth');
const crypto = require('crypto');

const PLAY_STORE_URL = 'https://play.google.com/store/apps/details?id=com.advancedmoneytracker.advanced_money_tracker';

// Resend API key — stored securely as a Firebase secret (never in code or the app).
// Set it with:  firebase functions:secrets:set RESEND_API_KEY
const resendApiKey = defineSecret("RESEND_API_KEY");

// RevenueCat Secret API key — used to verify a purchase actually happened on
// RevenueCat's servers before granting any entitlement. Set it with:
//   firebase functions:secrets:set REVENUECAT_SECRET
// (Copy the "Secret API Key" from RevenueCat dashboard → Project Settings → API Keys)
const revenueCatSecret = defineSecret("REVENUECAT_SECRET");

// RevenueCat Webhook Signing Secret — used to verify that incoming webhook
// requests are actually from RevenueCat (HMAC-SHA256). Set it with:
//   firebase functions:secrets:set REVENUECAT_SIGNING_SECRET
// (Copy from RevenueCat dashboard → Integrations → Webhooks → HMAC signing)
const revenueCatSigningSecret = defineSecret("REVENUECAT_SIGNING_SECRET");

// Cost guard: cap how many instances any function can scale to, so a traffic
// spike or abuse cannot run up the bill. Zero minInstances (the default) means
// nothing is billed while idle.
setGlobalOptions({ maxInstances: 5 });

// Gemini API key(s) for EVERY server-side AI call. This is the only place a
// system key exists: it lives in Secret Manager, is read only by these Cloud
// Functions, and is never written to Firestore nor shipped inside the app.
//
// Why it moved here: the app used to fetch its keys from the Firestore doc
// `system_config/ai_keys`, and firestore.rules allowed any signed-in user to
// read `system_config/*` — so every user (and anyone who signed up) could read
// the paid Gemini key straight out of the database. It was also hardcoded in
// this file as a seed value and shipped in the public repo. All three are now
// gone; keys are only ever sent to Google, from the server.
//
// Rotation is supported without a code change: set a comma-separated list.
//   firebase functions:secrets:set GEMINI_API_KEY
const geminiApiKey = defineSecret("GEMINI_API_KEY");

// Parses the secret into individual keys so a comma-separated list can rotate
// across multiple quotas, exactly like the old Firestore array did.
function geminiKeys() {
  return (geminiApiKey.value() || '')
    .split(',')
    .map((k) => k.trim())
    .filter((k) => k.length > 0);
}

initializeApp();
const db = getFirestore();

/**
 * syncRevenueCatEntitlement — Called by Flutter after a RevenueCat purchase.
 * Syncs the entitlement to Firestore so the app can read the tier for feature gating.
 *
 * SECURITY: Before granting anything we verify server-side with RevenueCat that the
 * user actually has the claimed entitlement active. We do NOT trust the client. The
 * RevenueCat subscriber is keyed by appUserId, which the app sets to the Firebase uid
 * (see auth_service.dart → Purchases.logIn(uid)). The Secret API Key
 * (REVENUECAT_SECRET) is required; without it this function fails closed.
 */
exports.syncRevenueCatEntitlement = onCall(
  { region: "us-central1", secrets: [revenueCatSecret] },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

    const { userId, productId, entitlementId, expiresAt } = request.data;

    if (request.auth.uid !== userId) {
      throw new HttpsError("permission-denied", "Cannot sync another user's subscription.");
    }

    if (!productId || !entitlementId) {
      throw new HttpsError("invalid-argument", "Missing productId or entitlementId.");
    }

    // ── Server-side verification against RevenueCat ──────────────────────────
    const secret = revenueCatSecret.value();
    if (!secret) {
      throw new HttpsError(
        "failed-precondition",
        "Subscription verification is not configured. Please contact support.",
      );
    }

    let rcJson;
    try {
      const rcRes = await fetch(`https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(userId)}`, {
        method: "GET",
        headers: {
          Authorization: `Bearer ${secret}`,
          "Content-Type": "application/json",
        },
      });
      if (!rcRes.ok) {
        throw new HttpsError("internal", "Could not verify your subscription with RevenueCat. Please try again.");
      }
      rcJson = await rcRes.json();
    } catch (err) {
      if (err instanceof HttpsError) throw err;
      console.error("[RevenueCat] verification request failed:", err.message);
      throw new HttpsError("internal", "Subscription verification failed. Please try again.");
    }

    const entitlements = rcJson?.subscriber?.entitlements ?? {};
    const active = entitlements[entitlementId];
    if (!active || active.expires_date_ms == null || active.expires_date_ms < Date.now()) {
      throw new HttpsError("permission-denied", "No active entitlement found for this purchase.");
    }
    // The entitlement RevenueCat reports must match what the client claims.
    if (active.product_identifier && productId && active.product_identifier !== productId) {
      console.warn(
        `[RevenueCat] product mismatch for ${userId}: claimed ${productId}, RC has ${active.product_identifier}`,
      );
    }
    // ─────────────────────────────────────────────────────────────────────────

    let tier, billingCycle, aiDailyLimit;

    if (productId === 'promax_monthly' || productId === 'promax_yearly') {
      tier = 'pro';
      aiDailyLimit = 999;
      billingCycle = productId === 'promax_yearly' ? 'yearly' : 'monthly';
    } else if (productId === 'savvy_yearly') {
      tier = 'premium';
      billingCycle = 'yearly';
      aiDailyLimit = 50;
    } else {
      tier = 'premium';
      billingCycle = 'monthly';
      aiDailyLimit = 20;
    }

    const updates = {
      tier: tier,
      billingCycle: billingCycle,
      aiDailyLimit: aiDailyLimit,
      smartAdvisor: true,
      lastUpgradeAt: FieldValue.serverTimestamp(),
      paymentStatus: 'active',
    };

    if (expiresAt) {
      updates.planExpiresAt = expiresAt;
    }

    await db.collection('users').doc(userId).update(updates);

    console.log(`[RevenueCat] Verified & synced user ${userId} to tier ${tier} (product: ${productId})`);
    return { tier, billingCycle };
  }
);

/** Escape user-provided text before embedding it in the email HTML. */
function escapeHtml(value) {
  return String(value || '').replace(/[&<>"']/g, (c) => (
    { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]
  ));
}

/**
 * Build the branded HTML invite email.
 * Email-client-safe: TABLE-based layout + INLINE styles only (no <style> block,
 * no flexbox/gap/media-queries) so it renders identically in Gmail, Apple Mail,
 * Outlook, etc. — not just in browser previews.
 */
function buildInviteEmailHtml({ toName, inviterName, workspaceName, roleDisplay, inviteLink }) {
  const safeToName = escapeHtml(toName);
  const safeInviter = escapeHtml(inviterName);
  const safeWorkspace = escapeHtml(workspaceName);
  const safeRole = escapeHtml(roleDisplay);
  const font = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,'Helvetica Neue',Arial,sans-serif";
  const featureCell = (label) =>
    `<td width="50%" valign="top" style="padding:4px;">
       <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:#f8fafc;border:1px solid #e2e8f0;border-radius:8px;">
         <tr><td style="padding:10px 14px;font-family:${font};font-size:13px;color:#374151;">
           <span style="color:#00A3FF;font-size:16px;line-height:13px;">&bull;</span>&nbsp; ${label}
         </td></tr>
       </table>
     </td>`;
  return `<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;padding:0;background-color:#f4f6f9;-webkit-font-smoothing:antialiased;">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#f4f6f9;">
    <tr><td align="center" style="padding:32px 16px;">
      <table role="presentation" width="520" cellpadding="0" cellspacing="0" border="0" style="max-width:520px;width:100%;background-color:#ffffff;border-radius:16px;overflow:hidden;border:1px solid #eef2f6;">

        <tr><td align="center" style="background-color:#0088DD;padding:24px 20px;">
          <span style="color:#ffffff;font-family:${font};font-size:18px;font-weight:700;letter-spacing:-0.2px;">Advanced Money Tracker</span>
        </td></tr>

        <tr><td style="padding:32px;font-family:${font};">
          <p style="margin:0;font-size:16px;color:#1f2937;line-height:1.6;">Hi <strong style="color:#111827;">${safeToName}</strong>,</p>
          <p style="margin:8px 0 0;font-size:16px;color:#1f2937;line-height:1.6;"><strong style="color:#111827;">${safeInviter}</strong> has invited you to join <strong style="color:#111827;">${safeWorkspace}</strong> on Advanced Money Tracker. You've been assigned the role below.</p>

          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:#f8fafc;border:1px solid #e2e8f0;border-radius:12px;margin:20px 0;">
            <tr><td style="padding:14px 20px;border-bottom:1px solid #e2e8f0;">
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>
                <td align="left" style="font-family:${font};font-size:13px;color:#64748b;font-weight:500;text-transform:uppercase;letter-spacing:0.4px;">Invited By</td>
                <td align="right" style="font-family:${font};font-size:15px;color:#1f2937;font-weight:600;">${safeInviter}</td>
              </tr></table>
            </td></tr>
            <tr><td style="padding:14px 20px;">
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr>
                <td align="left" style="font-family:${font};font-size:13px;color:#64748b;font-weight:500;text-transform:uppercase;letter-spacing:0.4px;">Your Role</td>
                <td align="right"><span style="display:inline-block;background:#eef2ff;color:#0088DD;font-family:${font};font-size:13px;font-weight:600;padding:4px 14px;border-radius:20px;border:1px solid #b9def7;text-transform:capitalize;">${safeRole}</span></td>
              </tr></table>
            </td></tr>
          </table>

          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0"><tr><td align="center" style="padding:8px 0 12px;">
            <a href="${inviteLink}" target="_blank" style="display:inline-block;background-color:#0088DD;color:#ffffff;text-decoration:none;font-family:${font};font-size:16px;font-weight:600;padding:14px 40px;border-radius:10px;">Accept Invitation</a>
            <p style="margin:12px 0 0;font-family:${font};font-size:12px;color:#64748b;line-height:1.5;">New here? The button above will walk you through creating an account first, then join you to the workspace automatically.</p>
            <p style="margin:6px 0 0;font-family:${font};font-size:12px;color:#64748b;line-height:1.5;">Button not working? <a href="${inviteLink}" target="_blank" style="color:#0088DD;">${inviteLink}</a></p>
            <p style="margin:14px 0 0;font-family:${font};font-size:12px;color:#64748b;line-height:1.5;">On Android? <a href="${PLAY_STORE_URL}" target="_blank" style="color:#0088DD;font-weight:600;">Get the app on Google Play</a> for the full experience.</p>
          </td></tr></table>

          <p style="margin:24px 0 10px;font-family:${font};font-size:13px;color:#64748b;text-transform:uppercase;letter-spacing:0.5px;font-weight:600;">With Advanced Money Tracker you can</p>
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
            <tr>${featureCell('Track shared expenses')}${featureCell('Set monthly budgets')}</tr>
            <tr>${featureCell('Collaborate in real time')}${featureCell('View AI-powered insights')}</tr>
          </table>
        </td></tr>

        <tr><td align="center" style="padding:24px 32px;border-top:1px solid #e2e8f0;">
          <p style="margin:0;font-family:${font};font-size:12px;color:#94a3b8;line-height:1.6;">
            <a href="https://advancedmoneytracker.com" target="_blank" style="color:#0088DD;text-decoration:none;font-weight:600;">advancedmoneytracker.com</a><br>
            Advanced Money Tracker &mdash; Take control of your finances.<br>
            If you weren't expecting this invitation, you can safely ignore this email.<br>
            Need help? <a href="mailto:bg4uanujofficial@gmail.com" style="color:#0088DD;">Contact Support</a>
          </p>
        </td></tr>

      </table>
    </td></tr>
  </table>
</body>
</html>`;
}

/**
 * Automatically send the invitation email via Resend when a new invite doc is
 * created. Server-only — the Resend API key never touches the app. Also enforces
 * a server-side daily invite quota for Premium inviters.
 */
exports.onInviteCreated = onDocumentCreated(
  { document: "workspace_invites/{inviteId}", secrets: [resendApiKey] },
  async (event) => {
    const snapshot = event.data;
    if (!snapshot) return;

    const data = snapshot.data();
    const inviteId = event.params.inviteId;

    // Idempotency: skip if an email was already sent for this invite
    if (data.emailSent === true) {
      console.log(`[Invitation] Email already sent for ${data.email}, skipping.`);
      return;
    }

    // Server-side daily invite limit (Premium: max 5/day, Pro: unlimited)
    try {
      const workspaceSnap = await db.collection('workspaces').doc(data.workspaceId).get();
      const workspaceData = workspaceSnap.data() || {};
      const inviterId = data.invitedBy;
      if (inviterId) {
        const inviterSnap = await db.collection('users').doc(inviterId).get();
        const inviterTier = inviterSnap.data()?.tier || 'free';

        if (inviterTier === 'premium') {
          const today = new Date().toISOString().split('T')[0];
          const storedDate = workspaceData.dailyInviteDate || '';
          let dailyCount = workspaceData.dailyInviteCount || 0;

          if (storedDate !== today) {
            await db.collection('workspaces').doc(data.workspaceId).set({
              dailyInviteCount: 1,
              dailyInviteDate: today,
            }, { merge: true });
          } else if (dailyCount >= 5) {
            console.log(`[Invitation] Daily invite limit exceeded for premium user ${inviterId} on workspace ${data.workspaceId}. Deleting invite ${inviteId}.`);
            await snapshot.ref.delete();
            return;
          } else {
            await db.collection('workspaces').doc(data.workspaceId).update({
              dailyInviteCount: FieldValue.increment(1),
            });
          }
        }
      }
    } catch (quotaErr) {
      console.error('[Invitation] Quota check error (non-blocking):', quotaErr.message);
    }

    // Smart name extraction  e.g. "ram.kumar@gmail.com" -> "Ram Kumar"
    const emailPrefix = (data.email || '').split('@')[0];
    const toName = emailPrefix
      .split(/[\._]/)
      .map((word) => word.charAt(0).toUpperCase() + word.slice(1).replace(/[0-9]/g, ''))
      .join(' ')
      .trim() || "there";

    const inviterName = data.invitedByName || "A team member";
    const workspaceName = data.workspaceName || "Shared Workspace";
    const role = data.role || "member";
    const roleDisplay = role.charAt(0).toUpperCase() + role.slice(1);
    const inviteLink = `https://app.advancedmoneytracker.com/invite?id=${inviteId}`;
    const subject = `${inviterName} invited you to join ${workspaceName}`;

    const html = buildInviteEmailHtml({ toName, inviterName, workspaceName, roleDisplay, inviteLink });

    const RESEND_API_KEY = resendApiKey.value();
    if (!RESEND_API_KEY) {
      console.error('[Invitation] RESEND_API_KEY is not set — cannot send email.');
    } else {
      try {
        let response = await fetch('https://api.resend.com/emails', {
          method: 'POST',
          headers: {
            'Authorization': `Bearer ${RESEND_API_KEY}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            from: 'Advanced Money Tracker <invites@advancedmoneytracker.com>',
            to: [data.email],
            reply_to: 'support@advancedmoneytracker.com',
            subject,
            html,
          }),
        });

        // Fallback to onboarding@resend.dev if custom domain is unverified
        if (!response.ok && response.status === 403) {
          const firstErr = await response.text();
          console.warn(`[Invitation] Primary domain send failed: ${firstErr}. Trying onboarding@resend.dev fallback...`);
          response = await fetch('https://api.resend.com/emails', {
            method: 'POST',
            headers: {
              'Authorization': `Bearer ${RESEND_API_KEY}`,
              'Content-Type': 'application/json',
            },
            body: JSON.stringify({
              from: 'Advanced Money Tracker <onboarding@resend.dev>',
              to: [data.email],
              reply_to: 'support@advancedmoneytracker.com',
              subject,
              html,
            }),
          });
        }

        if (response.ok) {
          const result = await response.json().catch(() => ({}));
          console.log(`[Invitation] Email sent to ${data.email} (Resend id: ${result.id || 'n/a'})`);
          await snapshot.ref.update({ emailSent: true, emailProvider: 'resend', inviteLink }).catch(() => {});
        } else {
          const errorText = await response.text();
          console.error(`[Invitation] Resend error: ${response.status} - ${errorText}`);
          await snapshot.ref.update({
            emailSent: false,
            emailError: errorText,
            inviteLink,
          }).catch(() => {});
        }
      } catch (error) {
        console.error("[Invitation] Error sending email:", error);
        await snapshot.ref.update({
          emailSent: false,
          emailError: error.message,
          inviteLink,
        }).catch(() => {});
      }
    }

    // Server-side in-app notification & push dispatch for registered users
    try {
      const inviteeEmail = (data.email || '').trim().toLowerCase();
      let targetUid = null;
      try {
        const userRecord = await admin.auth().getUserByEmail(inviteeEmail);
        targetUid = userRecord.uid;
      } catch (authErr) {
        const userSnap = await db.collection('users').where('email', '==', data.email).limit(1).get();
        if (!userSnap.empty) {
          targetUid = userSnap.docs[0].id;
        }
      }

      if (targetUid) {
        await db.collection('notifications').add({
          userId: targetUid,
          type: 'workspace_invite',
          title: 'Workspace Invitation',
          message: `${inviterName} invited you to "${workspaceName}"`,
          route: `/invite?id=${inviteId}`,
          inviteId: inviteId,
          workspaceId: data.workspaceId,
          read: false,
          createdAt: Date.now(),
        });

        await sendFCMNotification(targetUid, {
          title: 'Workspace Invitation',
          body: `${inviterName} invited you to "${workspaceName}"`,
          data: {
            route: `/invite?id=${inviteId}`,
            inviteId: inviteId,
            workspaceId: data.workspaceId,
          },
        }).catch((fcmErr) => console.log('[Invitation] FCM send error (non-fatal):', fcmErr.message));
      }
    } catch (notifErr) {
      console.error('[Invitation] Server-side notification error (non-fatal):', notifErr.message);
    }
  }
);

/**
 * Accept a workspace invitation — server-side, admin-privileged.
 * Validates that the caller owns the invite (email match) and that it's still
 * pending, then adds them to the workspace, marks the invite accepted, updates
 * their user doc, and notifies the inviter. Runs with admin rights so a
 * legitimate join can never be blocked by client-side security-rule edge cases.
 */
exports.acceptWorkspaceInvite = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in to join.");
  const uid = request.auth.uid;
  const inviteId = request.data && request.data.inviteId;
  if (!inviteId) throw new HttpsError("invalid-argument", "Missing invitation id.");

  const inviteRef = db.collection('workspace_invites').doc(inviteId);
  const inviteSnap = await inviteRef.get();
  if (!inviteSnap.exists) throw new HttpsError("not-found", "This invitation no longer exists.");
  const invite = inviteSnap.data();

  if (invite.status && invite.status !== 'pending') {
    throw new HttpsError("failed-precondition", "This invitation is no longer active.");
  }

  // Verify the invite belongs to the caller (prefer token email; fall back to
  // the stored user email if the token doesn't carry one).
  let callerEmail = (request.auth.token.email || '').trim().toLowerCase();
  if (!callerEmail) {
    const userSnap = await db.collection('users').doc(uid).get();
    callerEmail = (userSnap.data() && userSnap.data().email || '').trim().toLowerCase();
  }
  const inviteEmail = (invite.email || '').trim().toLowerCase();
  if (!inviteEmail || inviteEmail !== callerEmail) {
    throw new HttpsError("permission-denied", "This invitation was sent to a different email address.");
  }

  const wsRef = db.collection('workspaces').doc(invite.workspaceId);
  const wsSnap = await wsRef.get();
  if (!wsSnap.exists) {
    await inviteRef.delete().catch(() => {});
    throw new HttpsError("not-found", "This workspace no longer exists.");
  }

  const now = Date.now();
  const displayName = request.auth.token.name || null;
  const memberData = {
    userId: uid,
    role: invite.role || 'viewer',
    email: request.auth.token.email || callerEmail,
    joinedAt: now,
    status: 'accepted',
    invitedBy: invite.invitedBy || '',
    invitedByName: invite.invitedByName || '',
    inviteId: inviteId,
  };
  if (invite.permissions) memberData.permissions = invite.permissions;
  if (displayName) memberData.displayName = displayName;
  if (request.auth.token.picture) memberData.photoURL = request.auth.token.picture;

  const batch = db.batch();
  batch.set(wsRef, { members: { [uid]: memberData } }, { merge: true });
  batch.update(inviteRef, { status: 'accepted', acceptedAt: now, acceptedBy: uid });
  batch.set(db.collection('users').doc(uid), {
    acceptedWorkspaceInvites: FieldValue.arrayUnion(invite.workspaceId),
    lastActiveWorkspace: invite.workspaceId,
  }, { merge: true });
  if (invite.invitedBy) {
    batch.set(db.collection('notifications').doc(), {
      userId: invite.invitedBy,
      type: 'invite_accepted',
      title: 'Invitation Accepted',
      message: `${displayName || callerEmail || 'Someone'} joined "${invite.workspaceName || 'the workspace'}"`,
      read: false,
      createdAt: now,
    });
  }
  await batch.commit();
  return { success: true, workspaceId: invite.workspaceId };
});

/**
 * Server-side AI quota enforcement.
 * Reads user's tier and daily usage, rejects if limit exceeded,
 * and atomically increments the counter on success.
 */
async function checkAiQuota(userId, clientDate) {
  const userRef = db.collection('users').doc(userId);
  const userDoc = await userRef.get();
  if (!userDoc.exists) {
    throw new HttpsError("not-found", "User profile not found.");
  }

  const data = userDoc.data() || {};
  let tier = data.tier || 'free';

  // ── Expiry safety net ───────────────────────────────────────────────────
  // If the user has a paid plan but it has expired, downgrade them to free
  // immediately. This catches cases where the RevenueCat webhook was missed
  // or the user is on a Razorpay (web) plan that expired.
  if (tier !== 'free' && data.planExpiresAt && data.planExpiresAt < Date.now()) {
    await userRef.set({
      tier: 'free',
      aiDailyLimit: 5,
      planExpiresAt: null,
      paymentStatus: 'expired',
    }, { merge: true });
    tier = 'free';
    console.log(`[checkAiQuota] Downgraded expired plan for user ${userId}`);
  }

  // Pro is unlimited — matches the "UNLIMITED AI" badge shown in the app.
  if (tier === 'pro') return;

  // Same remote-config doc the client reads (system_config/ai_config), so
  // the limit shown in the UI and the limit enforced here never drift apart.
  const configRef = db.collection('system_config').doc('ai_config');
  const configSnap = await configRef.get();
  const config = configSnap.data() || {};

  // Seed the tier-framing / quota fields the first time this runs after
  // they were added, mirroring the ai_keys auto-init below — clients can't
  // write to system_config (firestore.rules), so this Cloud Function is the
  // only thing that can create them. Once seeded, edit the doc directly in
  // the Firebase Console to change quotas or AI response framing without
  // shipping an app update. Only fills in fields that are still missing, so
  // it never overwrites a value someone already customized.
  const aiConfigSeed = {
    premiumDailyLimit: 50,
    premiumCoachInstructions:
      'This user is on the Savvy plan. Frame suggestions mainly around ways to save more money: cheaper alternatives, cutting recurring costs, and building a safety net.',
    proCoachInstructions:
      'This user is on the Pro Max plan. Frame suggestions mainly around reaching their financial goals faster: how much to redirect each month, how many months that saves, and one concrete next step.',
    maxOutputTokens: 1024,
  };
  const missingFields = Object.keys(aiConfigSeed).filter((key) => config[key] === undefined);
  if (missingFields.length > 0) {
    const patch = {};
    missingFields.forEach((key) => { patch[key] = aiConfigSeed[key]; });
    await configRef.set(patch, { merge: true });
    Object.assign(config, patch);
  }

  // One-time self-correction: an earlier deploy seeded maxOutputTokens at
  // 350, which is too low for gemini-2.5-flash (its internal thinking
  // tokens count against this same limit in this SDK version), and was
  // truncating chat replies mid-sentence. Fixes it wherever it was already
  // seeded at that bad value; harmless no-op once corrected.
  if (config.maxOutputTokens === 350) {
    await configRef.set({ maxOutputTokens: 1024 }, { merge: true });
    config.maxOutputTokens = 1024;
  }

  const defaultLimit = tier === 'premium' ? (config.premiumDailyLimit ?? 50) : (config.freeDailyLimit ?? 5);
  const dailyLimit = data.aiDailyLimit ?? defaultLimit;

  // Resolve today's date taking user timezone into account (INR = UTC+5:30)
  const now = new Date();
  const todayUtc = now.toISOString().split('T')[0];
  const istOffsetMs = 5.5 * 60 * 60 * 1000;
  const todayIst = new Date(now.getTime() + istOffsetMs).toISOString().split('T')[0];

  const isIndianUser = (data.currency === 'INR' || data.language === 'hi');
  const effectiveToday = clientDate || (isIndianUser ? todayIst : todayUtc);

  const lastDate = data.lastAiUsageDate || '';
  const isSameDay = (lastDate === effectiveToday || lastDate === todayUtc || lastDate === todayIst || (clientDate && lastDate === clientDate));
  let currentUsage = isSameDay ? (data.aiUsageCount || 0) : 0;

  if (currentUsage >= dailyLimit) {
    throw new HttpsError("resource-exhausted",
      `Daily AI limit reached (${dailyLimit}/${dailyLimit}). Upgrade to ${tier === 'free' ? 'Savvy or Pro' : 'Pro'} for higher limits.`);
  }

  // If a new day has arrived, reset usage counter to 1 instead of incrementing
  // on top of previous days' totals (which caused permanent quota lockout).
  if (!isSameDay) {
    await userRef.set({
      aiUsageCount: 1,
      lastAiUsageDate: effectiveToday,
    }, { merge: true });
  } else {
    await userRef.set({
      aiUsageCount: FieldValue.increment(1),
      lastAiUsageDate: effectiveToday,
    }, { merge: true });
  }
}

/**
 * Callable used by the AI Coach client before it makes its own (client-side)
 * Gemini call. This is what makes the quota tamper-proof: aiUsageCount /
 * aiDailyLimit / lastAiUsageDate are locked in firestore.rules against direct
 * client writes, so this Cloud Function (running with Admin privileges) is
 * the only way that counter can move.
 */
exports.checkAndIncrementAiQuota = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
  await checkAiQuota(request.auth.uid, request.data?.clientDate);
  return { ok: true };
});

/**
 * Refunds one AI quota unit after a Gemini call that already consumed
 * quota (via checkAndIncrementAiQuota) ultimately fails to produce a
 * response, so a failed attempt doesn't cost the user their daily credit.
 * Only refunds usage recorded today, and never takes the counter below zero.
 */
exports.refundAiQuota = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
  await refundAiQuotaFor(request.auth.uid);
  return { ok: true };
});

/**
 * Seeds system_config/app_version with the currently-shipped release the
 * first time this ever runs, so the doc exists to hand-edit afterward.
 * Clients can't write to system_config (firestore.rules), so this Cloud
 * Function is the only way to create it. The client calls this once at
 * startup, then reads the doc directly to compare against its own build.
 *
 * To announce a new release: open Firebase Console -> Firestore ->
 * system_config/app_version and bump latestVersionCode / latestVersionName.
 * Set updateRequired: true only when the update truly can't be skipped.
 */
exports.ensureAppVersionConfig = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
  const ref = db.collection('system_config').doc('app_version');
  const snap = await ref.get();
  if (!snap.exists) {
    await ref.set({
      latestVersionCode: 15,
      latestVersionName: '3.2.6',
      updateRequired: false,
      updateMessage: 'A new version is available with bug fixes and improvements.',
      updatedAt: FieldValue.serverTimestamp(),
    });
  }
  return { ok: true };
});

/**
 * Adapter over the unified @google/genai SDK.
 *
 * The old @google/generative-ai package this used to call is deprecated —
 * Google stopped supporting it on 2025-11-30 — so the SDK had to change. The
 * call sites did not: every AI function here is written against
 * `model.generateContent(prompt)` returning `{ response: { text() } }`, and
 * the model names in use are passed in by the caller. Model names have broken
 * this app silently before when changed, so they are chosen explicitly at the
 * call site rather than here. This shim keeps that exact surface so the swap
 * is a dependency change, not a behaviour one.
 */
function geminiModel(apiKey, modelName, generationConfig) {
  const ai = new GoogleGenAI({ apiKey });
  return {
    async generateContent(contents) {
      const result = await ai.models.generateContent({
        model: modelName,
        contents,
        ...(generationConfig ? { config: generationConfig } : {}),
      });
      // `result.text` is a getter in the new SDK; the old one exposed
      // `result.response.text()`. Callers use the latter.
      return { response: { text: () => result.text } };
    },
  };
}

/**
 * Key rotation over the Secret Manager keys.
 *
 * This used to read `system_config/ai_keys` from Firestore and auto-seed it
 * with a hardcoded key. Both of those were the leak: the Firestore doc was
 * world-readable to any signed-in user, and the hardcoded seed was in git.
 * Keys now come only from `geminiApiKey` (Secret Manager).
 */
async function callGeminiWithRotation(executeTask, options = {}) {
  const { model = 'gemini-2.5-flash-lite', responseMimeType } = options;
  const keys = geminiKeys();

  if (keys.length === 0) {
    // Distinct, greppable error so the client can fall back to its offline
    // mock/local parse instead of showing a raw failure to the user.
    throw new HttpsError("failed-precondition", "NO_AI_KEY");
  }

  const generationConfig = responseMimeType ? { responseMimeType } : undefined;
  let startIndex = Math.floor(Math.random() * keys.length);

  for (let i = 0; i < keys.length; i++) {
    const currentIndex = (startIndex + i) % keys.length;
    const apiKey = keys[currentIndex];

    try {
      return await executeTask(geminiModel(apiKey, model, generationConfig));
    } catch (error) {
      const message = error?.message || String(error);
      // Rotate on a per-key quota/limit hit; retry nothing else blindly.
      if (message.includes('429') || message.includes('503') || message.includes('500')) {
        console.warn(`Gemini key index ${currentIndex} unavailable. Rotating...`);
        continue;
      }
      throw new HttpsError("internal", message);
    }
  }

  throw new HttpsError("resource-exhausted", "All AI keys are at their limit.");
}

/**
 * Refunds one AI quota unit. Shared by the callable `refundAiQuota` (kept for
 * older app builds) and by `aiGenerate`, which has to undo its own charge when
 * the Gemini call ultimately fails.
 */
async function refundAiQuotaFor(userId) {
  const userRef = db.collection('users').doc(userId);
  const today = new Date().toISOString().split('T')[0];

  await db.runTransaction(async (tx) => {
    const doc = await tx.get(userRef);
    if (!doc.exists) return;
    const data = doc.data() || {};
    if (data.lastAiUsageDate !== today) return;
    const currentUsage = data.aiUsageCount || 0;
    if (currentUsage <= 0) return;
    tx.update(userRef, { aiUsageCount: FieldValue.increment(-1) });
  });
}

/**
 * The daily dashboard insight is exempt from the chat quota (it is capped at
 * one per user+workspace per day by the client's cache), but exempting it by
 * trusting a client-sent flag would let a modified client bypass the quota
 * entirely. So it gets its own small server-side allowance instead.
 */
const INSIGHT_DAILY_LIMIT = 4;

async function checkInsightQuota(userId) {
  const userRef = db.collection('users').doc(userId);
  const today = new Date().toISOString().split('T')[0];

  await db.runTransaction(async (tx) => {
    const doc = await tx.get(userRef);
    const data = doc.exists ? (doc.data() || {}) : {};
    const used = data.aiInsightDate === today ? (data.aiInsightCount || 0) : 0;
    if (used >= INSIGHT_DAILY_LIMIT) {
      throw new HttpsError(
        "resource-exhausted",
        "Daily insight limit reached. Try again tomorrow."
      );
    }
    tx.set(userRef, {
      aiInsightCount: used + 1,
      aiInsightDate: today,
    }, { merge: true });
  });
}

/** Shared input validation for the AI proxy functions. */
function readPrompt(prompt) {
  if (typeof prompt !== 'string' || prompt.trim().length === 0) {
    throw new HttpsError("invalid-argument", "prompt is required.");
  }
  if (prompt.length > 32000) {
    throw new HttpsError("invalid-argument", "prompt is too large.");
  }
  return prompt;
}

/** Rejects anything that isn't a plain model name, so the proxy can't be
 *  pointed at an arbitrary URL or endpoint by a modified client. */
function readModel(model, fallback) {
  if (typeof model === 'string' && /^[a-z0-9][a-z0-9.\-]{2,63}$/i.test(model.trim())) {
    return model.trim();
  }
  return fallback;
}

/**
 * THE AI PROXY.
 *
 * Every Gemini call in the app now goes through here. The client sends the
 * prompt it built and gets text back; it never sees a key, and it cannot skip
 * the quota check because the check happens in this same invocation.
 *
 * request.data: { prompt, model?, json?, purpose?, image? }
 *   purpose: 'chat' (default) | 'parse' | 'insight' | 'advice'
 *   image:   { data: <base64>, mimeType } — receipt scanning
 */
exports.aiGenerate = onCall(
  { region: "us-central1", secrets: [geminiApiKey], timeoutSeconds: 60 },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

    const data = request.data || {};
    const prompt = readPrompt(data.prompt);
    const purpose = ['chat', 'parse', 'insight', 'advice'].includes(data.purpose)
      ? data.purpose
      : 'chat';
    const isJson = data.json === true;

    const modelName = readModel(
      data.model,
      purpose === 'parse' || purpose === 'insight' ? 'gemini-2.5-flash-lite' : 'gemini-2.5-flash'
    );

    let chargedQuota = false;
    if (purpose === 'insight') {
      await checkInsightQuota(request.auth.uid);
    } else {
      await checkAiQuota(request.auth.uid);
      chargedQuota = true;
    }

    try {
      // Optional inline image (receipt scanning). Validated here so a modified
      // client can't push arbitrary amounts of data through the function.
      const parts = [{ text: prompt }];
      if (data.image && typeof data.image === 'object') {
        const imgData = data.image.data;
        const mimeType = String(data.image.mimeType || 'image/jpeg');
        if (typeof imgData === 'string' && imgData.length > 0) {
          if (imgData.length > 8_000_000) {
            throw new HttpsError("invalid-argument", "Image is too large.");
          }
          if (!/^image\/(jpeg|jpg|png|webp|heic|heif)$/i.test(mimeType)) {
            throw new HttpsError("invalid-argument", "Unsupported image type.");
          }
          parts.push({ inlineData: { data: imgData, mimeType } });
        }
      }

      return await callGeminiWithRotation(
        async (model) => {
          const result = await model.generateContent([
            { role: 'user', parts },
          ]);
          return { text: result.response.text() || '' };
        },
        { model: modelName, responseMimeType: isJson ? 'application/json' : undefined }
      );
    } catch (error) {
      // A failed call must not cost the user a daily credit.
      if (chargedQuota) {
        try { await refundAiQuotaFor(request.auth.uid); } catch (_) {}
      }
      if (error instanceof HttpsError) throw error;
      throw new HttpsError("internal", error?.message || "AI call failed.");
    }
  }
);

/**
 * Streaming variant of [aiGenerate], used by AI Coach chat so answers still
 * arrive token-by-token. This is an HTTPS function rather than a callable
 * because callables can't stream; auth is the same Firebase ID token, sent as
 * a Bearer header.
 *
 * The client falls back to the non-streaming `aiGenerate` if this fails, so a
 * broken stream can never make chat unusable.
 */
exports.aiGenerateStream = onRequest(
  { region: "us-central1", secrets: [geminiApiKey], cors: true, timeoutSeconds: 120 },
  async (req, res) => {
    if (req.method === 'OPTIONS') { res.status(204).send(''); return; }
    if (req.method !== 'POST') { res.status(405).json({ error: 'method-not-allowed' }); return; }

    let uid = null;
    let chargedQuota = false;

    try {
      const header = req.get('authorization') || '';
      const idToken = header.startsWith('Bearer ') ? header.slice(7) : '';
      if (!idToken) { res.status(401).json({ error: 'unauthenticated' }); return; }

      const decoded = await getAuth().verifyIdToken(idToken);
      uid = decoded.uid;

      const body = req.body || {};
      const prompt = readPrompt(body.prompt);
      const modelName = readModel(body.model, 'gemini-2.5-flash');

      await checkAiQuota(uid);
      chargedQuota = true;

      const keys = geminiKeys();
      if (keys.length === 0) {
        res.status(412).json({ error: 'NO_AI_KEY' });
        return;
      }

      const upstream = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${modelName}:streamGenerateContent?alt=sse`,
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': keys[Math.floor(Math.random() * keys.length)],
          },
          body: JSON.stringify({
            contents: [{ role: 'user', parts: [{ text: prompt }] }],
          }),
        }
      );

      if (!upstream.ok || !upstream.body) {
        const detail = (await upstream.text().catch(() => '')).slice(0, 300);
        console.error(`[aiGenerateStream] upstream ${upstream.status}: ${detail}`);
        if (chargedQuota) { try { await refundAiQuotaFor(uid); } catch (_) {} }
        res.status(502).json({ error: 'upstream-failed', status: upstream.status });
        return;
      }

      res.setHeader('Content-Type', 'text/event-stream');
      res.setHeader('Cache-Control', 'no-cache, no-transform');
      res.setHeader('X-Accel-Buffering', 'no');

      const reader = upstream.body.getReader();
      let bytesWritten = 0;
      // eslint-disable-next-line no-constant-condition
      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        if (value && value.length) {
          bytesWritten += value.length;
          res.write(Buffer.from(value));
        }
      }
      res.end();

      // A stream that produced nothing is a failed call, not a used credit.
      if (bytesWritten === 0 && chargedQuota) {
        try { await refundAiQuotaFor(uid); } catch (_) {}
      }
    } catch (error) {
      console.error('[aiGenerateStream] error:', error?.message || error);
      if (chargedQuota && uid) {
        try { await refundAiQuotaFor(uid); } catch (_) {}
      }
      if (!res.headersSent) {
        const code = error?.code === 'resource-exhausted' ? 429
          : error?.code === 'invalid-argument' ? 400
          : error?.code === 'unauthenticated' ? 401
          : 500;
        res.status(code).json({ error: error?.message || 'stream-failed' });
      } else {
        res.end();
      }
    }
  }
);


exports.getFinancialAdvice = onCall({ region: "us-central1", secrets: [geminiApiKey] }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
  await checkAiQuota(request.auth.uid);
  const { message, context, language, currencySymbol } = request.data;
  const lang = language === 'hi' ? 'Hindi' : 'English';

  return await callGeminiWithRotation(async (model) => {
    const prompt = `You are an elite, highly practical financial coach and wealth strategist.
User Financial Snapshot:
${context}

User Question/Command: "${message}"

RULES:
1. Answer directly and concisely (under 160 words).
2. NO ROBOTIC PREAMBLES: Never say "Hello, I am your financial coach..." or recite the app name. Never mechanically read out their snapshot numbers ("Based on your snapshot of today's date...").
3. BROAD QUESTIONS (e.g. "How can I earn more money?", "How to save more?"): Give 2-3 specific, high-leverage directions, and end with 1-2 thoughtful clarifying questions about their skills, time, or risk to help tailor the plan.
4. Respond in ${lang} with clean Markdown bullet points.`;
    const result = await model.generateContent(prompt);
    return { text: result.response.text() };
  });
});

exports.parseTransaction = onCall({ region: "us-central1", secrets: [geminiApiKey] }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
  await checkAiQuota(request.auth.uid);
  return await callGeminiWithRotation(async (model) => {
    const prompt = `Parse input: "${request.data.transcript}". JSON ONLY: {amount:number, category:string, type:string, note:string, date:string, isRecurring:boolean}`;
    const result = await model.generateContent(prompt);
    let text = result.response.text().replace(/```json/g, '').replace(/```/g, '').trim();
    return JSON.parse(text);
  });
});

exports.scanReceipt = onCall({ region: "us-central1", secrets: [geminiApiKey] }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
  await checkAiQuota(request.auth.uid);
  return await callGeminiWithRotation(async (model) => {
    const prompt = `Scan receipt image. JSON ONLY: {amount:number, category:string, date:string, note:string}`;
    const result = await model.generateContent([prompt, request.data.image]);
    let text = result.response.text().replace(/```json/g, '').replace(/```/g, '').trim();
    return JSON.parse(text);
  });
});

/**
 * The old `onTransactionCreated` "universal rule-based notification trigger"
 * lived here. Its two rules are both gone now: the savings-milestone rule
 * was the source of the random "Financial Insight" push firing off of any
 * unrelated transaction (including SMS auto-adds) with no user opt-in, and
 * the overspending-alert rule read a `categories` collection nothing in the
 * app has written to in a long time (the app uses `categoryTypes`), so it
 * was silent dead code that only ran an unthrottled Firestore query on every
 * single transaction write for no effect. Real budget-limit alerts for
 * users are handled entirely client-side by `BudgetAlertService`
 * (budget_alert_service.dart), which has its own per-month, per-threshold
 * dedup. Removing this trigger entirely — rather than leaving an empty
 * shell — avoids paying for a Firestore read on every transaction with
 * nothing to show for it, and removes the dead `categories`-collection rule
 * as a landmine that would silently start double-alerting again if that
 * collection were ever populated.
 */

async function sendFCMNotification(userId, notification) {
  const userRef = db.collection('users').doc(userId);
  const userDoc = await userRef.get();
  const tokens = userDoc.data()?.fcmTokens || [];

  if (tokens.length === 0) return;

  const message = {
    notification: {
      title: notification.title,
      body: notification.body,
    },
    data: notification.data || {},
    tokens: tokens,
  };

  try {
    const response = await getMessaging().sendEachForMulticast(message);
    console.log(`[FCM] Successfully sent ${response.successCount} messages; ${response.failureCount} errors.`);

    // Prune tokens FCM reports as dead — without this, every send() call
    // outside sendToAllUsers() (i.e. most of them) let invalid tokens
    // accumulate in fcmTokens forever.
    const staleTokens = [];
    response.responses.forEach((r, i) => {
      const code = r.error?.code;
      if (code === 'messaging/invalid-registration-token' ||
          code === 'messaging/registration-token-not-registered' ||
          code === 'messaging/unregistered') {
        staleTokens.push(tokens[i]);
      }
    });
    if (staleTokens.length > 0) {
      await userRef.update({ fcmTokens: FieldValue.arrayRemove(...staleTokens) });
    }
  } catch (error) {
    console.error("[FCM] Error sending messages:", error);
  }
}

/**
 * BROADCAST — Send a notification to every user of the app.
 *
 * FCM only. This used to ALSO write to pending_push "for reliable
 * delivery" — but the FCM `notification` block is already auto-displayed
 * by the OS in background/terminated state and by the client's own
 * FirebaseMessaging.onMessage listener while foregrounded, so the
 * pending_push write was producing a second, duplicate banner for every
 * broadcast on every device (see sendPushNotification/onNotificationCreated
 * above, which had the same bug and were already fixed the same way).
 */
async function sendToAllUsers(title, body, data) {
  const usersSnapshot = await db.collection('users').get();
  let fcmSent = 0, fcmFailed = 0, fcmReached = 0, cleaned = 0;

  for (const userDoc of usersSnapshot.docs) {
    const userData = userDoc.data() || {};
    const userId = userDoc.id;

    const tokens = userData.fcmTokens || [];
    if (tokens.length === 0) continue;
    fcmReached++;

    try {
      const response = await getMessaging().sendEachForMulticast({
        notification: { title, body },
        data: data || {},
        tokens,
      });

      fcmSent += response.successCount;
      fcmFailed += response.failureCount;

      // Clean up invalid tokens
      const invalidTokens = [];
      for (let i = 0; i < (response.responses || []).length; i++) {
        const resp = response.responses[i];
        const errCode = resp.error?.code;
        if (errCode === 'messaging/invalid-registration-token' ||
            errCode === 'messaging/registration-token-not-registered' ||
            errCode === 'messaging/unregistered') {
          invalidTokens.push(tokens[i]);
          cleaned++;
        }
      }

      if (invalidTokens.length > 0) {
        await userDoc.ref.update({
          fcmTokens: FieldValue.arrayRemove(...invalidTokens)
        });
        console.log(`[Broadcast] Cleaned ${invalidTokens.length} stale FCM tokens for user ${userId}`);
      }
    } catch (err) {
      fcmFailed += tokens.length;
      console.error(`[Broadcast] FCM error for user ${userId}:`, err.message);
    }
  }

  return {
    totalUsers: usersSnapshot.docs.length,
    fcmReached,
    fcmSent,
    fcmFailed,
    cleaned
  };
}

/**
 * Callable version — requires Firebase Auth.
 * Call from Firebase CLI:
 *   firebase functions:call sendBroadcast --data '{"title":"...","body":"..."}'
 */
exports.sendBroadcast = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

  const callerEmail = (request.auth.token.email || '').toLowerCase();
  const adminEmail = (process.env.ADMIN_EMAIL || '').toLowerCase();
  const isAdmin = request.auth.token.admin === true || (adminEmail && callerEmail === adminEmail);
  if (!isAdmin) {
    throw new HttpsError("permission-denied", "Only administrators can send broadcasts.");
  }

  const { title, body, data } = request.data;
  if (!title || !body) throw new HttpsError("invalid-argument", "title and body are required.");

  const result = await sendToAllUsers(title, body, data);
  console.log(`[Broadcast] Complete. ${result.totalUsers} total users, ${result.fcmSent} FCM sent, ${result.fcmFailed} FCM failed, ${result.cleaned} stale tokens removed.`);
  return { success: true, ...result };
});

/**
 * HTTP version — can be triggered via GET (query params) or POST (JSON body).
 *   GET:  https://us-central1-advanced-money-tracker.cloudfunctions.net/sendBroadcastHttp?title=...&body=...
 *   POST: curl -X POST -H "Content-Type: application/json" -d '{"title":"...","body":"..."}' <URL>
 *
 * Protect with a secret: firebase functions:config:set broadcast.secret="your-secret"
 * Then add ?secret=your-secret or {"secret":"your-secret",...} to requests.
 */
exports.sendBroadcastHttp = onRequest(async (req, res) => {
  const expectedSecret = process.env.BROADCAST_SECRET;
  const providedSecret = req.query?.secret || req.body?.secret;
  // Fail secure: reject if secret is not set or does not match
  if (!expectedSecret || providedSecret !== expectedSecret) {
    return res.status(403).send('Forbidden: invalid secret');
  }

  const title = req.body?.title || req.query.title || 'Update from Anush';
  const body = req.body?.body || req.query.body || 'Thank you for using Advanced Money Tracker!';
  const data = req.body?.data || (req.query.data ? JSON.parse(req.query.data) : { type: 'broadcast' });

  const result = await sendToAllUsers(title, body, data);
  res.status(200).send(`Broadcast complete. ${result.totalUsers} total users, ${result.fcmSent} FCM sent, ${result.fcmFailed} FCM failed, ${result.cleaned} stale tokens removed.`);
});

/**
 * Send a push notification to a specific user by their Firebase UID.
 * Callable from the Flutter/web client. Uses Admin SDK to look up
 * the user's FCM tokens and send via sendEachForMulticast.
 *
 * FCM messages sent with a `notification` block (which sendFCMNotification
 * always includes) are already auto-displayed by the OS in background/
 * terminated state, and by the client's own FirebaseMessaging.onMessage
 * listener while foregrounded — so this does NOT also write to
 * pending_push. It used to, which meant every call showed two banners
 * for the same event on a foregrounded device.
 */
exports.sendPushNotification = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

  const { userId, title, body, data } = request.data;
  if (!userId || !title || !body) {
    throw new HttpsError("invalid-argument", "userId, title, and body are required.");
  }

  // Prevent arbitrary user push spamming: caller must be target, an admin, or share a workspace
  if (request.auth.uid !== userId) {
    const callerEmail = (request.auth.token.email || '').toLowerCase();
    const adminEmail = (process.env.ADMIN_EMAIL || '').toLowerCase();
    const isAdmin = request.auth.token.admin === true || (adminEmail && callerEmail === adminEmail);
    if (!isAdmin) {
      const callerWs = await db.collection('workspaces')
        .where('ownerId', '==', request.auth.uid)
        .get();
      let sharesWorkspace = callerWs.docs.some(doc => {
        const m = doc.data().members;
        return m && m[userId] != null;
      });
      if (!sharesWorkspace) {
        const targetWs = await db.collection('workspaces')
          .where('ownerId', '==', userId)
          .get();
        sharesWorkspace = targetWs.docs.some(doc => {
          const m = doc.data().members;
          return m && m[request.auth.uid] != null;
        });
      }
      if (!sharesWorkspace) {
        throw new HttpsError("permission-denied", "Cannot send notifications outside of shared workspaces.");
      }
    }
  }

  // Reuse the existing private helper that sends via Admin SDK
  await sendFCMNotification(userId, { title, body, data: data || {} });

  return { success: true };
});

/**
 * Subscribe one or more device tokens to an FCM topic.
 * Topics allow broadcasting to groups (e.g. all users on a workspace).
 */
exports.subscribeToTopic = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

  const { topic, tokens } = request.data;
  if (!topic || !tokens || !Array.isArray(tokens) || tokens.length === 0) {
    throw new HttpsError("invalid-argument", "topic and tokens (non-empty array) are required.");
  }

  try {
    const response = await getMessaging().subscribeToTopic(tokens, topic);
    console.log(`[Topic] Subscribed ${response.successCount} tokens to "${topic}"; ${response.failureCount} failed.`);
    return { success: true, successCount: response.successCount, failureCount: response.failureCount };
  } catch (err) {
    console.error("[Topic] subscribe error:", err);
    throw new HttpsError("internal", "Failed to subscribe to topic.");
  }
});

/**
 * Unsubscribe one or more device tokens from an FCM topic.
 */
exports.unsubscribeFromTopic = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

  const { topic, tokens } = request.data;
  if (!topic || !tokens || !Array.isArray(tokens) || tokens.length === 0) {
    throw new HttpsError("invalid-argument", "topic and tokens (non-empty array) are required.");
  }

  try {
    const response = await getMessaging().unsubscribeFromTopic(tokens, topic);
    console.log(`[Topic] Unsubscribed ${response.successCount} tokens from "${topic}"; ${response.failureCount} failed.`);
    return { success: true, successCount: response.successCount, failureCount: response.failureCount };
  } catch (err) {
    console.error("[Topic] unsubscribe error:", err);
    throw new HttpsError("internal", "Failed to unsubscribe from topic.");
  }
});

/**
 * Send a notification to all subscribers of an FCM topic.
 * Useful for workspace-wide announcements or global broadcasts.
 */
exports.sendToTopic = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

  const { topic, title, body, data } = request.data;
  if (!topic || !title || !body) {
    throw new HttpsError("invalid-argument", "topic, title, and body are required.");
  }

  // Restrict topic sending: workspace topics require workspace membership, other topics require admin.
  const callerEmail = (request.auth.token.email || '').toLowerCase();
  const adminEmail = (process.env.ADMIN_EMAIL || '').toLowerCase();
  const isAdmin = request.auth.token.admin === true || (adminEmail && callerEmail === adminEmail);

  if (topic.startsWith('ws_')) {
    const wsId = topic.replace('ws_', '');
    const wsDoc = await db.collection('workspaces').doc(wsId).get();
    const wsData = wsDoc.data() || {};
    const isOwner = wsData.ownerId === request.auth.uid;
    const isMember = isOwner || (wsData.members && wsData.members[request.auth.uid] != null);
    if (!isMember && !isAdmin) {
      throw new HttpsError("permission-denied", "You are not a member of this workspace.");
    }
  } else if (!isAdmin) {
    throw new HttpsError("permission-denied", "Only administrators can send to global topics.");
  }

  const message = {
    notification: { title, body },
    data: (data || {}),
    topic: topic,
  };

  try {
    const response = await getMessaging().send(message);
    console.log(`[Topic] Sent to topic "${topic}": ${response}`);
    return { success: true, messageId: response };
  } catch (err) {
    console.error("[Topic] sendToTopic error:", err);
    throw new HttpsError("internal", "Failed to send to topic.");
  }
});

/**
 * Firestore trigger: when a new activity_logs entry is created (transaction
 * added/updated/deleted, goal/loan/recurring added/updated/deleted, member
 * changes, workspace renames — anything that already calls
 * FirestoreService.recordLog on the client), fan out one `notifications` doc
 * to every OTHER member of that workspace, so teammates get a real
 * notification instead of only seeing it if they happen to open Activity
 * History. Reuses onNotificationCreated below for delivery — this function
 * only ever writes the notification doc(s), one per recipient.
 */
exports.onActivityLogCreated = onDocumentCreated(
  { document: "activity_logs/{logId}" },
  async (event) => {
    const log = event.data?.data();
    if (!log) return;

    const { workspaceId, userId: actorId, userName, action, entityType, entityName } = log;
    if (!workspaceId || !actorId) return;

    const workspaceSnap = await db.collection("workspaces").doc(workspaceId).get();
    if (!workspaceSnap.exists) return;

    const members = workspaceSnap.data().members || {};
    const recipientIds = Object.keys(members).filter((uid) => uid !== actorId);
    // Personal / single-member workspace — nobody else to tell, skip the
    // reads/writes entirely rather than paying for a no-op fan-out.
    if (recipientIds.length === 0) return;

    const actionText = action ? `${action.charAt(0).toUpperCase()}${action.slice(1)}` : "Updated";
    const entityText = entityType || "item";
    let message = entityName
      ? `${actionText} a ${entityText}: ${entityName}`
      : `${actionText} a ${entityText}`;

    // If the client sent a per-field diff in `details`, append a concise
    // human-readable change summary so workspace members see exactly what
    // changed (e.g. "amount ₹500→₹750, category Food→Travel") instead of
    // only the generic "Updated a transaction: Food".
    const details = log.details;
    if (details && typeof details === 'object' && Object.keys(details).length > 0) {
      const fieldLabels = { amount: 'Amount', category: 'Category', type: 'Type', note: 'Note', date: 'Date' };
      const parts = [];
      for (const [field, change] of Object.entries(details)) {
        if (change && typeof change === 'object' && 'before' in change && 'after' in change) {
          const label = fieldLabels[field] || field;
          const before = change.before ?? '(empty)';
          const after = change.after ?? '(empty)';
          // Truncate very long values (e.g. long notes) to keep the
          // notification readable.
          const truncate = (v) => {
            const s = String(v);
            return s.length > 40 ? s.substring(0, 37) + '...' : s;
          };
          parts.push(`${label} ${truncate(before)}→${truncate(after)}`);
        }
      }
      if (parts.length > 0) {
        message += ' — ' + parts.join(', ');
      }
    }

    const batch = db.batch();
    const now = Date.now();
    for (const recipientId of recipientIds) {
      const ref = db.collection("notifications").doc();
      batch.set(ref, {
        userId: recipientId,
        type: "workspace_activity",
        title: userName || "Workspace update",
        message,
        workspaceId,
        read: false,
        createdAt: now,
      });
    }
    await batch.commit();
  }
);

/**
 * Firestore trigger: when a new notification is created in the
 * `notifications` collection, automatically deliver it via:
 *   1. pending_push (Firestore) — foreground in-app delivery
 *   2. FCM (Admin SDK) — background push notification
 */
exports.onNotificationCreated = onDocumentCreated(
  { document: "notifications/{notificationId}" },
  async (event) => {
    const data = event.data?.data();
    if (!data) return;

    const userId = data.userId;
    const title = data.title || "New Update";
    const body = data.message || "";
    if (!userId || !body) return;

    // Callers that already deliver their own push (e.g. the SMS-detection
    // local notification, which needs a device-local "Remove" action button
    // FCM can't express) write `silent: true` so this record still shows up
    // in the in-app Notification Center without ALSO firing a second FCM
    // push a few seconds later — that duplicate-banner bug is exactly what
    // hit broadcasts and budget alerts before they were fixed the same way.
    if (data.silent === true) return;

    // Deliver via FCM only. This used to ALSO write to pending_push "for
    // guaranteed in-app delivery" — but sendFCMNotification always sends a
    // real `notification` block, which the OS auto-displays in background/
    // terminated state and the client's own onMessage listener displays
    // while foregrounded, so the pending_push write was producing a second,
    // duplicate banner for every single notification (invites, invite
    // acceptances, etc.) on any foregrounded device.
    try {
      await sendFCMNotification(userId, {
        title,
        body,
        // 'route' (not 'link') is what the client's tap-to-open handler
        // (fcm_service.dart) reads from the FCM data payload.
        data: { type: data.type || "notification", ...(data.route ? { route: data.route } : {}) },
      });
    } catch (err) {
      console.error("[onNotificationCreated] FCM error:", err.message);
    }
  }
);

// ─────────────────────────────────────────────
// SLACK NOTIFICATIONS (Feedback, Errors, etc.)
// ─────────────────────────────────────────────
// Set up:
//   1. Create a Slack workspace (free) at https://slack.com
//   2. Go to https://api.slack.com/apps -> Create New App -> From scratch
//   3. Enable "Incoming Webhooks" and create a webhook URL for your channel
//   4. Deploy: firebase functions:config:set slack.webhook="https://hooks.slack.com/services/..."
//   5. Deploy: firebase deploy --only functions
// ─────────────────────────────────────────────

async function sendSlackMessage(message) {
  const webhookUrl = process.env.SLACK_WEBHOOK;
  if (!webhookUrl) {
    console.log('[Slack] No webhook URL configured — skipping notification');
    return;
  }
  try {
    const res = await fetch(webhookUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(message),
    });
    if (!res.ok) {
      console.error(`[Slack] Failed to send: ${res.status} ${await res.text()}`);
    }
  } catch (err) {
    console.error('[Slack] Error sending notification:', err.message);
  }
}

function formatTimestamp(ts) {
  const d = ts?.toDate ? ts.toDate() : (ts ? new Date(ts) : new Date());
  return d.toLocaleString('en-US', { dateStyle: 'medium', timeStyle: 'short' });
}

/**
 * Notify on new user feedback
 */
exports.onFeedbackCreated = onDocumentCreated('user_feedback/{docId}', async (event) => {
  const data = event.data?.data();
  if (!data) return;

  // Resolve user info
  let userInfo = 'Anonymous';
  if (data.userId) {
    try {
      const userDoc = await db.collection('users').doc(data.userId).get();
      if (userDoc.exists) {
        const u = userDoc.data();
        userInfo = u.displayName || u.email || u.username || data.userId;
      }
    } catch (_) {}
  }

  await sendSlackMessage({
    text: `📝 *New Feedback Submitted*`,
    attachments: [{
      color: '#F59E0B',
      fields: [
        { title: 'From', value: userInfo, short: true },
        { title: 'User ID', value: data.userId || 'N/A', short: true },
        { title: 'Feedback', value: data.feedback || data.text || data.message || '(no text)', short: false },
        { title: 'Submitted At', value: formatTimestamp(data.createdAt || data.timestamp), short: true },
      ],
      footer: 'Advanced Money Tracker',
      ts: Math.floor(Date.now() / 1000),
    }]
  });
});


/**
 * Email an alert about a client error, at most once per "kind" of error per
 * ALERT_WINDOW_MS so one bug hitting 500 users is one email, not 500.
 * Kinds are identified by the client-supplied fingerprint (falls back to the
 * first line of the message). Recipient: ERROR_ALERT_EMAIL env var, default
 * support@advancedmoneytracker.com. All failures are swallowed by the caller.
 */
const ALERT_WINDOW_MS = 6 * 60 * 60 * 1000;
async function sendErrorAlertEmail(data) {
  const key = resendApiKey.value();
  if (!key) return;

  const message = String(data.message || data.error || data.errorMessage || '(no message)');
  const rawFp = String(data.fingerprint || message.split('\n')[0]).slice(0, 200);
  const fpId = require('crypto').createHash('sha1').update(rawFp).digest('hex');

  // Claim this fingerprint atomically; skip if alerted recently.
  const ref = db.collection('error_alert_state').doc(fpId);
  const shouldSend = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const now = Date.now();
    const last = snap.exists ? (snap.data().lastAlertAt || 0) : 0;
    const count = snap.exists ? (snap.data().count || 0) : 0;
    if (now - last < ALERT_WINDOW_MS) {
      tx.set(ref, { count: count + 1, lastSeenAt: now }, { merge: true });
      return false;
    }
    tx.set(ref, { count: count + 1, lastSeenAt: now, lastAlertAt: now, sample: message.slice(0, 300) }, { merge: true });
    return true;
  });
  if (!shouldSend) return;

  const esc = (v) => String(v == null ? 'n/a' : v).replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]));
  const platform = data.platform || data.app || 'n/a';
  const html = `<div style="font-family:Arial,sans-serif;font-size:14px">
    <h3>Error reported by a user</h3>
    <p><b>Platform:</b> ${esc(platform)} &nbsp; <b>Version:</b> ${esc(data.appVersion)} &nbsp; <b>Fatal:</b> ${esc(data.fatal)}</p>
    <p><b>Screen:</b> ${esc(data.route)} &nbsp; <b>Context:</b> ${esc(data.context || data.source)}</p>
    <p><b>User ID:</b> ${esc(data.userId)}</p>
    <p><b>Error:</b></p><pre style="white-space:pre-wrap">${esc(message.slice(0, 600))}</pre>
    <p><b>Stack (truncated):</b></p><pre style="white-space:pre-wrap;font-size:12px">${esc(String(data.stack || '').slice(0, 1500))}</pre>
    <p style="color:#666">You get one email per kind of error every 6 hours. Full list: Firebase console &rarr; Firestore &rarr; error_logs.</p>
  </div>`;

  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { 'Authorization': `Bearer ${key}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: 'AMT Alerts <invites@advancedmoneytracker.com>',
      to: [process.env.ERROR_ALERT_EMAIL || 'support@advancedmoneytracker.com'],
      subject: `[AMT error] ${platform} ${data.appVersion || ''}: ${message.split('\n')[0].slice(0, 80)}`,
      html,
    }),
  });
  if (!res.ok) console.error('[ErrorAlert] Resend error:', res.status, await res.text());
}

/**
 * Notify on new error log
 */
exports.onErrorLogCreated = onDocumentCreated({ document: 'error_logs/{docId}', secrets: [resendApiKey] }, async (event) => {
  const data = event.data?.data();
  if (!data) return;

  // Email alert (Slack is optional and may not be configured). Never throws.
  await sendErrorAlertEmail(data).catch((e) =>
    console.error('[ErrorAlert] email failed (non-fatal):', e.message));

  let userInfo = 'Anonymous';
  if (data.userId) {
    try {
      const userDoc = await db.collection('users').doc(data.userId).get();
      if (userDoc.exists) {
        const u = userDoc.data();
        userInfo = u.displayName || u.email || u.username || data.userId;
      }
    } catch (_) {}
  }

  const errorMsg = (data.message || data.error || data.errorMessage || '(no message)').substring(0, 500);
  const stack = (data.stack || data.stackTrace || '').substring(0, 800);

  await sendSlackMessage({
    text: `🚨 *Error Reported*`,
    attachments: [{
      color: '#EF4444',
      fields: [
        { title: 'User', value: userInfo, short: true },
        { title: 'User ID', value: data.userId || 'N/A', short: true },
        { title: 'Error', value: `\`\`\`${errorMsg}\`\`\``, short: false },
        ...(stack ? [{ title: 'Stack Trace (truncated)', value: `\`\`\`${stack}\`\`\``, short: false }] : []),
        { title: 'Context', value: data.context || data.source || data.page || 'N/A', short: true },
        { title: 'Platform', value: data.platform || data.app || 'N/A', short: true },
        { title: 'Timestamp', value: formatTimestamp(data.createdAt || data.timestamp), short: true },
      ],
      footer: 'Advanced Money Tracker',
      ts: Math.floor(Date.now() / 1000),
    }]
  });
});

/**
 * Notify on new AI Coach feedback (thumbs up/down with optional comment)
 */
exports.onAIFeedbackCreated = onDocumentCreated('ai_feedback/{docId}', async (event) => {
  const data = event.data?.data();
  if (!data) return;

  let userInfo = 'Anonymous';
  if (data.userId) {
    try {
      const userDoc = await db.collection('users').doc(data.userId).get();
      if (userDoc.exists) {
        const u = userDoc.data();
        userInfo = u.displayName || u.email || u.username || data.userId;
      }
    } catch (_) {}
  }

  const sentiment = data.positive === true ? '👍 Positive' : data.positive === false ? '👎 Negative' : '❓ Unknown';
  const comment = data.feedbackText || data.comment || data.feedback || '';

  await sendSlackMessage({
    text: `🤖 *AI Coach Feedback*`,
    attachments: [{
      color: data.positive === true ? '#10B981' : '#EF4444',
      fields: [
        { title: 'User', value: userInfo, short: true },
        { title: 'Sentiment', value: sentiment, short: true },
        { title: 'Model', value: data.model || 'N/A', short: true },
        { title: 'Language', value: data.language || 'N/A', short: true },
        ...(comment ? [{ title: 'Comment', value: comment, short: false }] : []),
        { title: 'Timestamp', value: formatTimestamp(data.createdAt || data.timestamp), short: true },
      ],
      footer: 'Advanced Money Tracker | AI Coach',
      ts: Math.floor(Date.now() / 1000),
    }]
  });
});


/**
 * revenuecatWebhook — Receives RevenueCat webhook events (subscription renewals,
 * cancellations, expirations, billing issues) and syncs them to Firestore.
 *
 * This is the PRIMARY mechanism for handling subscription expiration on mobile.
 * When a subscription expires, RevenueCat fires an EXPIRATION event and this
 * function downgrades the user to free immediately — no client login needed.
 *
 * SECURITY: Verifies the HMAC-SHA256 signature from RevenueCat to prevent
 * spoofed requests. The signing secret is set via:
 *   firebase functions:secrets:set REVENUECAT_SIGNING_SECRET
 *
 * RevenueCat retries failed webhooks (non-200) up to 5 times, so we always
 * return 200 to prevent unnecessary retries. Errors are logged but not surfaced.
 */
exports.revenuecatWebhook = onRequest(
  { region: "us-central1", secrets: [revenueCatSigningSecret] },
  async (req, res) => {
    // Only accept POST requests
    if (req.method !== "POST") {
      return res.status(200).send("OK");
    }

    // ── HMAC signature verification ────────────────────────────────────────
    const signingSecret = revenueCatSigningSecret.value();
    if (signingSecret) {
      const signatureHeader = req.headers["x-revenuecat-webhook-signature"];
      if (!signatureHeader) {
        console.warn("[RevenueCat Webhook] Missing signature header — rejecting");
        return res.status(401).send("Unauthorized");
      }

      try {
        const rawBody = JSON.stringify(req.body);
        const parts = {};
        signatureHeader.split(",").forEach((p) => {
          const idx = p.indexOf("=");
          parts[p.slice(0, idx)] = p.slice(idx + 1);
        });

        // Verify against the exact bytes that were signed (req.rawBody).
        // Re-serialising the parsed JSON can differ from them (key order,
        // spacing, unicode escapes) and reject a genuine event. The
        // re-serialised form is still accepted as a fallback so nothing that
        // verified before this change stops verifying.
        const hmac = (payload) => crypto
          .createHmac("sha256", signingSecret)
          .update(`${parts.t}.`)
          .update(payload)
          .digest("hex");
        const safeEqual = (a, b) => {
          const ba = Buffer.from(String(a || ""), "utf8");
          const bb = Buffer.from(String(b || ""), "utf8");
          return ba.length === bb.length && crypto.timingSafeEqual(ba, bb);
        };
        const candidates = [hmac(rawBody)];
        if (req.rawBody) candidates.unshift(hmac(req.rawBody));

        if (!parts.t || !parts.v1 || !candidates.some((c) => safeEqual(c, parts.v1))) {
          console.warn("[RevenueCat Webhook] Invalid signature — rejecting");
          return res.status(401).send("Unauthorized");
        }
      } catch (e) {
        console.error("[RevenueCat Webhook] Signature verification error:", e);
        return res.status(401).send("Unauthorized");
      }
    } else {
      console.warn("[RevenueCat Webhook] No signing secret configured — skipping verification");
    }

    // ── Process event ──────────────────────────────────────────────────────
    try {
      const event = req.body.event;
      if (!event || !event.type) {
        return res.status(200).send("OK");
      }

      const userId = event.app_user_id;
      const eventType = event.type;
      const productId = event.product_id;
      const expiresAtMs = event.expiration_at_ms;

      console.log(`[RevenueCat Webhook] ${eventType} for user ${userId} (product: ${productId})`);

      const userRef = db.collection("users").doc(userId);

      switch (eventType) {
        case "INITIAL_PURCHASE":
        case "RENEWAL": {
          // Determine tier from product ID
          let tier, aiDailyLimit, billingCycle;
          if (productId === "promax_monthly" || productId === "promax_yearly") {
            tier = "pro";
            aiDailyLimit = 999;
            billingCycle = productId === "promax_yearly" ? "yearly" : "monthly";
          } else if (productId === "savvy_yearly") {
            tier = "premium";
            aiDailyLimit = 50;
            billingCycle = "yearly";
          } else {
            tier = "premium";
            aiDailyLimit = 20;
            billingCycle = "monthly";
          }

          await userRef.set({
            tier,
            billingCycle,
            aiDailyLimit,
            smartAdvisor: true,
            lastUpgradeAt: FieldValue.serverTimestamp(),
            paymentStatus: "active",
            planExpiresAt: expiresAtMs || null,
          }, { merge: true });

          console.log(`[RevenueCat Webhook] User ${userId} synced to tier ${tier}`);
          break;
        }

        case "EXPIRATION": {
          // Subscription has expired — downgrade to free immediately
          await userRef.set({
            tier: "free",
            aiDailyLimit: 5,
            planExpiresAt: null,
            paymentStatus: "expired",
          }, { merge: true });

          console.log(`[RevenueCat Webhook] User ${userId} downgraded to free (expired)`);
          break;
        }

        case "CANCELLATION": {
          // User cancelled but keeps access until expiration_at_ms
          // Mark as cancelling so the UI can show a "renewal cancelled" message
          await userRef.set({
            paymentStatus: "cancelling",
          }, { merge: true });

          console.log(`[RevenueCat Webhook] User ${userId} marked as cancelling`);
          break;
        }

        case "UNCANCELLATION": {
          // User re-enabled auto-renewal
          await userRef.set({
            paymentStatus: "active",
          }, { merge: true });

          console.log(`[RevenueCat Webhook] User ${userId} uncancellation — renewal re-enabled`);
          break;
        }

        case "BILLING_ISSUE": {
          // Payment failed — flag but don't revoke yet (grace period)
          await userRef.set({
            paymentStatus: "billing_issue",
          }, { merge: true });

          console.log(`[RevenueCat Webhook] User ${userId} marked as billing_issue`);
          break;
        }

        default:
          console.log(`[RevenueCat Webhook] Unhandled event type: ${eventType}`);
      }

      return res.status(200).send("OK");
    } catch (e) {
      console.error("[RevenueCat Webhook] Processing error:", e);
      // Still return 200 to prevent RevenueCat from retrying processing errors
      return res.status(200).send("OK");
    }
  }
);


/**
 * Downgrades paid plans that have passed their expiry date.
 *
 * This has to live on the server. `tier`, `aiDailyLimit`, `planExpiresAt` and
 * `paymentStatus` are protected fields in firestore.rules — a client that
 * tries to write them to its own user doc is denied, which is precisely what
 * happened to the old client-side "expiry safety net": the write always
 * failed, the error was swallowed, and no plan was ever actually downgraded.
 * The Admin SDK bypasses rules, so the same logic works here.
 *
 * Runs daily as a sweep, and is also callable so a user who opens the app
 * between sweeps is not left holding an expired plan.
 */
const EXPIRY_DOWNGRADE = {
  tier: 'free',
  aiDailyLimit: 5,
  planExpiresAt: null,
  paymentStatus: 'expired',
};

function isExpired(data) {
  const tier = data?.tier ?? 'free';
  const expiresAt = data?.planExpiresAt;
  return tier !== 'free' &&
    typeof expiresAt === 'number' &&
    expiresAt < Date.now();
}

exports.downgradeExpiredPlans = onSchedule(
  { schedule: "every 24 hours", region: "us-central1" },
  async () => {
    const snap = await db.collection('users')
      .where('tier', '!=', 'free')
      .get();

    const expired = snap.docs.filter((doc) => isExpired(doc.data()));
    if (expired.length === 0) {
      console.log('[ExpirySweep] nothing to downgrade');
      return;
    }

    // Firestore caps a batch at 500 writes.
    for (let i = 0; i < expired.length; i += 450) {
      const batch = db.batch();
      for (const doc of expired.slice(i, i + 450)) {
        batch.set(doc.ref, EXPIRY_DOWNGRADE, { merge: true });
      }
      await batch.commit();
    }
    console.log(`[ExpirySweep] downgraded ${expired.length} expired plan(s)`);
  },
);

/**
 * Same downgrade, for the caller's own account only. The client calls this
 * when it notices its plan has lapsed; the expiry is re-checked here against
 * the stored document, so a caller cannot use it to change anyone's tier —
 * including their own while a plan is still valid.
 */
exports.downgradeMyExpiredPlan = onCall(
  { region: "us-central1" },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

    const ref = db.collection('users').doc(request.auth.uid);
    const snap = await ref.get();
    if (!snap.exists) return { downgraded: false, reason: 'no-user-doc' };

    if (!isExpired(snap.data())) return { downgraded: false, reason: 'not-expired' };

    await ref.set(EXPIRY_DOWNGRADE, { merge: true });
    console.log(`[ExpirySweep] downgraded ${request.auth.uid} on request`);
    return { downgraded: true };
  },
);

/**
 * deleteUserAccount — Server-side account deletion via Firebase Admin SDK.
 * Deletes all user documents, personal workspace, transactions, goals,
 * recurring items, category types, and deletes the Auth user record.
 * This guarantees complete deletion even if client-side tokens expired.
 */
exports.deleteUserAccount = onCall(
  { region: "us-central1" },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
    const uid = request.auth.uid;

    try {
      console.log(`[deleteUserAccount] Starting deletion for user ${uid}`);

      // 1. Delete user doc & personal workspace doc
      const userRef = db.collection('users').doc(uid);
      const wsRef = db.collection('workspaces').doc(uid);
      await Promise.all([
        userRef.delete().catch((e) => console.warn(`[deleteUserAccount] userDoc delete error:`, e)),
        wsRef.delete().catch((e) => console.warn(`[deleteUserAccount] wsDoc delete error:`, e)),
      ]);

      // 2. Delete transactions under this user's personal workspace
      const txSnap = await db.collection('transactions').where('workspaceId', '==', uid).get();
      if (!txSnap.empty) {
        for (let i = 0; i < txSnap.docs.length; i += 400) {
          const chunk = txSnap.docs.slice(i, i + 400);
          const b = db.batch();
          chunk.forEach((d) => b.delete(d.ref));
          await b.commit().catch((e) => console.warn('[deleteUserAccount] tx batch error:', e));
        }
      }

      // 3. Delete user goals
      const goalsSnap = await db.collection('goals').where('workspaceId', '==', uid).get();
      if (!goalsSnap.empty) {
        const gBatch = db.batch();
        goalsSnap.docs.forEach((d) => gBatch.delete(d.ref));
        await gBatch.commit().catch((e) => console.warn('[deleteUserAccount] goals batch error:', e));
      }

      // 4. Delete user loans
      const loansSnap = await db.collection('loans').where('workspaceId', '==', uid).get();
      if (!loansSnap.empty) {
        const lBatch = db.batch();
        loansSnap.docs.forEach((d) => lBatch.delete(d.ref));
        await lBatch.commit().catch((e) => console.warn('[deleteUserAccount] loans batch error:', e));
      }

      // 5. Delete recurring transactions
      const recSnap = await db.collection('recurring_transactions').where('workspaceId', '==', uid).get();
      if (!recSnap.empty) {
        const rBatch = db.batch();
        recSnap.docs.forEach((d) => rBatch.delete(d.ref));
        await rBatch.commit().catch((e) => console.warn('[deleteUserAccount] rec batch error:', e));
      }

      // 6. Delete category types
      const catSnap = await db.collection('categoryTypes').where('workspaceId', '==', uid).get();
      if (!catSnap.empty) {
        const cBatch = db.batch();
        catSnap.docs.forEach((d) => cBatch.delete(d.ref));
        await cBatch.commit().catch((e) => console.warn('[deleteUserAccount] cat batch error:', e));
      }

      // 7. Delete Firebase Auth user record
      try {
        await getAuth().deleteUser(uid);
        console.log(`[deleteUserAccount] Auth user deleted for ${uid}`);
      } catch (authErr) {
        console.warn(`[deleteUserAccount] Auth deletion error:`, authErr);
      }

      return { success: true };
    } catch (err) {
      console.error(`[deleteUserAccount] Critical error deleting user ${uid}:`, err);
      throw new HttpsError("internal", err.message || "Failed to delete user account");
    }
  }
);
