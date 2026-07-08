const { onCall, HttpsError, onRequest } = require("firebase-functions/v2/https");
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { defineSecret } = require("firebase-functions/params");
const { GoogleGenerativeAI } = require("@google/generative-ai");
const admin = require('firebase-admin');
const crypto = require('crypto');
const Razorpay = require('razorpay');

const PLAY_STORE_URL = 'https://play.google.com/store/apps/details?id=com.advancedmoneytracker.advanced_money_tracker';

// Resend API key — stored securely as a Firebase secret (never in code or the app).
// Set it with:  firebase functions:secrets:set RESEND_API_KEY
const resendApiKey = defineSecret("RESEND_API_KEY");

// Razorpay keys — stored securely as Firebase secrets.
// Set them with: firebase functions:secrets:set RAZORPAY_KEY_ID
//                firebase functions:secrets:set RAZORPAY_KEY_SECRET
const razorpayKeyId = defineSecret("RAZORPAY_KEY_ID");
const razorpayKeySecret = defineSecret("RAZORPAY_KEY_SECRET");


admin.initializeApp();
const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;

// Server-fixed prices in INR paise. Never trust a client-supplied amount for
// a real charge — always look it up here by tierId/billingCycle instead.
// Keep in sync with flutter_app/api/create-order.js and
// flutter_app/lib/features/premium/providers/premium_provider.dart's tier prices.
const RAZORPAY_PRICES_PAISE = {
  premium: { monthly: 49900, yearly: 399900 },
  pro: { monthly: 99900, yearly: 799900 },
};

/**
 * createRazorpayOrder — Called by Flutter BEFORE opening checkout.
 * Creates a signed Razorpay order server-side (required for live payments).
 * Credentials are loaded from Firebase Secrets or Firestore as fallback.
 */
exports.createRazorpayOrder = onCall({ region: "us-central1", secrets: [razorpayKeyId, razorpayKeySecret] }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

  const { tierId, billingCycle, userId } = request.data;
  const cycle = billingCycle === 'yearly' ? 'yearly' : 'monthly';
  // The order amount is looked up here, server-side, by tierId/billingCycle —
  // NEVER taken from the client's own `amount` field. Otherwise a patched
  // client could request an order for ₹1 and still be granted Pro once the
  // (real, captured) payment comes back.
  const amount = RAZORPAY_PRICES_PAISE[tierId] && RAZORPAY_PRICES_PAISE[tierId][cycle];
  if (!amount) throw new HttpsError("invalid-argument", `Unknown tier/cycle: ${tierId}/${cycle}`);

  // Resolve Keys: 1. Secrets (Secure) -> 2. Firestore Fallback
  let keyId = razorpayKeyId.value();
  let keySecret = razorpayKeySecret.value();

  if (!keyId || !keySecret) {
    console.log("[Razorpay] Secrets not found, attempting Firestore fallback...");
    const configSnap = await admin.firestore().collection('system_config').doc('payments').get();
    const config = configSnap.data() || {};
    keyId = keyId || config.razorpay_key_id || process.env.RAZORPAY_KEY_ID;
    keySecret = keySecret || config.razorpay_key_secret || process.env.RAZORPAY_KEY_SECRET;
  }

  if (!keyId || !keySecret) {
    console.error("[Razorpay] Missing Key ID or Secret.");
    throw new HttpsError("internal", "Payment gateway is not configured correctly.");
  }

  const rzp = new Razorpay({
    key_id: keyId,
    key_secret: keySecret,
  });

  try {
    const order = await rzp.orders.create({
      amount: Math.round(amount),
      currency: 'INR',
      receipt: `rcpt_${userId.substring(0, 10)}_${Date.now()}`, // Optimized for Razorpay 40-char limit
      notes: { userId: userId || 'anonymous', tierId: tierId || 'premium', billingCycle: cycle },
    });

    console.log(`[Razorpay] Order created: ${order.id} for user ${userId}`);
    return { orderId: order.id, amount: order.amount, currency: order.currency };
  } catch (err) {
    console.error('[Razorpay] Order creation failed:', err);
    throw new HttpsError("internal", "Could not create payment order. Please try again.");
  }
});

/**
 * Razorpay Webhook - Robust Background Processing
 * This ensures users get upgraded even if their app crashes after payment.
 */
exports.razorpayWebhook = onRequest({ secrets: [razorpayKeySecret] }, async (req, res) => {
  const secret = razorpayKeySecret.value();
  const signature = req.headers['x-razorpay-signature'];

  // 1. Verify Signature
  const shasum = crypto.createHmac('sha256', secret);
  shasum.update(JSON.stringify(req.body));
  const digest = shasum.digest('hex');

  if (signature !== digest) {
    console.error('[Razorpay] Invalid signature');
    return res.status(400).send('Invalid signature');
  }

  const event = req.body.event;
  const payload = req.body.payload;

  console.log(`[Razorpay] Received event: ${event}`);

  const isSubscriptionEvent = event === 'subscription.activated' || event === 'subscription.charged';
  const isPaymentEvent = event === 'payment.captured' || event === 'order.paid';

  if (isPaymentEvent || isSubscriptionEvent) {
    let payment, notes;
    if (isSubscriptionEvent) {
      const sub = payload.subscription?.entity || {};
      notes = sub.notes || {};
      payment = { id: sub.id };
    } else {
      payment = payload.payment ? payload.payment.entity : payload.order.entity;
      notes = payment.notes || {};
    }
    const userId = notes.userId;
    const tierId = notes.tierId;
    const billingCycle = notes.billingCycle === 'yearly' ? 'yearly' : 'monthly';

    // For one-time orders, independently confirm the amount actually paid
    // matches the real price for this tier/cycle — never trust `notes.tierId`
    // alone, since notes are set at order-creation time and this webhook has
    // no other guarantee that step used the correct server-side price.
    // (Subscription events are priced via Razorpay's own Plan IDs, not this
    // table, so they're exempt from this specific check.)
    const expectedAmount = RAZORPAY_PRICES_PAISE[tierId] && RAZORPAY_PRICES_PAISE[tierId][billingCycle];
    const amountOk = isSubscriptionEvent || (expectedAmount && payment.amount === expectedAmount);

    if (userId && tierId && amountOk) {
      console.log(`[Razorpay] Upgrading user ${userId} to ${tierId}`);

      const updates = {
        tier: tierId,
        lastUpgradeAt: admin.firestore.FieldValue.serverTimestamp(),
        paymentId: payment.id,
        paymentStatus: 'captured'
      };

      if (tierId === 'premium' || tierId === 'pro') {
        updates.aiDailyLimit = tierId === 'pro' ? 999 : 50;
        updates.smartAdvisor = true;
      }

      if (!isSubscriptionEvent) {
        const durationDays = billingCycle === 'yearly' ? 365 : 30;
        updates.planExpiresAt = Date.now() + durationDays * 24 * 60 * 60 * 1000;
      }

      await db.collection('users').doc(userId).update(updates);

      // Record in activity logs
      await db.collection('activity_logs').add({
        userId: userId,
        userName: notes.userName || 'User',
        action: 'upgraded',
        entityType: 'subscription',
        entityName: tierId.toUpperCase(),
        timestamp: Date.now(),
        workspaceId: notes.workspaceId || userId,
        details: { method: 'webhook', paymentId: payment.id }
      });
    } else if (userId && tierId && !amountOk) {
      console.error(`[Razorpay] Amount mismatch for user ${userId}, tier ${tierId}: got ${payment.amount}, expected ${expectedAmount}. Refusing to upgrade.`);
    }
  }

  res.status(200).send('ok');
});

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
      return;
    }

    try {
      const response = await fetch('https://api.resend.com/emails', {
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

      if (response.ok) {
        const result = await response.json().catch(() => ({}));
        console.log(`[Invitation] Email sent to ${data.email} (Resend id: ${result.id || 'n/a'})`);
        await snapshot.ref.update({ emailSent: true, emailProvider: 'resend' }).catch(() => {});
      } else {
        const errorText = await response.text();
        console.error(`[Invitation] Resend error: ${response.status} - ${errorText}`);
      }
    } catch (error) {
      console.error("[Invitation] Error sending email:", error);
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
async function checkAiQuota(userId) {
  const userRef = db.collection('users').doc(userId);
  const userDoc = await userRef.get();
  if (!userDoc.exists) {
    throw new HttpsError("not-found", "User profile not found.");
  }

  const data = userDoc.data() || {};
  const tier = data.tier || 'free';

  // Pro is unlimited — matches the "UNLIMITED AI" badge shown in the app.
  if (tier === 'pro') return;

  // Same remote-config doc the client reads (system_config/ai_config), so
  // the limit shown in the UI and the limit enforced here never drift apart.
  const configSnap = await db.collection('system_config').doc('ai_config').get();
  const config = configSnap.data() || {};
  const defaultLimit = tier === 'premium' ? (config.premiumDailyLimit ?? 20) : (config.freeDailyLimit ?? 5);
  const dailyLimit = data.aiDailyLimit ?? defaultLimit;

  const today = new Date().toISOString().split('T')[0];
  const lastDate = data.lastAiUsageDate || '';
  let currentUsage = data.aiUsageCount || 0;

  if (lastDate !== today) currentUsage = 0;

  if (currentUsage >= dailyLimit) {
    throw new HttpsError("resource-exhausted",
      `Daily AI limit reached (${dailyLimit}/${dailyLimit}). Upgrade to ${tier === 'free' ? 'Savvy or Pro' : 'Pro'} for higher limits.`);
  }

  // Atomically increment usage counter
  await userRef.set({
    aiUsageCount: FieldValue.increment(1),
    lastAiUsageDate: today,
  }, { merge: true });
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
  await checkAiQuota(request.auth.uid);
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
  const userRef = db.collection('users').doc(request.auth.uid);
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

  return { ok: true };
});

/**
 * Intelligent Key Rotation + Auto-Initialization
 */
async function callGeminiWithRotation(executeTask) {
  const configRef = db.collection('system_config').doc('ai_keys');
  let configDoc = await configRef.get();
  let keys = configDoc.data()?.keys || [];

  // AUTO-INITIALIZATION: If no keys exist, seed the DB with your provided key
  if (keys.length === 0) {
    console.log("No keys found. Initializing with provided seed key...");
    const seedKey = 'AIzaSyCJ1cnlysYEkISXYdphsKMX4ekYbrR23tc';
    await configRef.set({
      keys: [seedKey],
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      initializedBy: 'system-auto-setup'
    });
    keys = [seedKey];
  }

  let startIndex = Math.floor(Math.random() * keys.length);
  let lastError;

  for (let i = 0; i < keys.length; i++) {
    const currentIndex = (startIndex + i) % keys.length;
    const apiKey = keys[currentIndex];

    try {
      const genAI = new GoogleGenerativeAI(apiKey);
      const model = genAI.getGenerativeModel({ model: "gemini-1.5-flash" });
      return await executeTask(model);
    } catch (error) {
      lastError = error;
      if (error.message?.includes('429') || error.message?.includes('503')) {
        console.warn(`Key index ${currentIndex} exhausted. Rotating...`);
        continue;
      }
      throw new HttpsError("internal", error.message);
    }
  }

  throw new HttpsError("resource-exhausted", "All AI keys are at their limit.");
}

exports.getFinancialAdvice = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
  await checkAiQuota(request.auth.uid);
  const { message, context, language, currencySymbol } = request.data;
  const lang = language === 'hi' ? 'Hindi' : 'English';

  return await callGeminiWithRotation(async (model) => {
    const prompt = `You are a financial coach. User Data: ${context}. Question: ${message}. Respond in ${lang} with Markdown.`;
    const result = await model.generateContent(prompt);
    return { text: result.response.text() };
  });
});

exports.parseTransaction = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
  await checkAiQuota(request.auth.uid);
  return await callGeminiWithRotation(async (model) => {
    const prompt = `Parse input: "${request.data.transcript}". JSON ONLY: {amount:number, category:string, type:string, note:string, date:string, isRecurring:boolean}`;
    const result = await model.generateContent(prompt);
    let text = result.response.text().replace(/```json/g, '').replace(/```/g, '').trim();
    return JSON.parse(text);
  });
});

exports.scanReceipt = onCall({ region: "us-central1" }, async (request) => {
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
 * UNIVERSAL RULE-BASED NOTIFICATION TRIGGER
 */
exports.onTransactionCreated = onDocumentCreated("transactions/{transactionId}", async (event) => {
  const snapshot = event.data;
  if (!snapshot) return;

  const txData = snapshot.data();
  const userId = txData.userId;
  const category = txData.category;
  const amount = txData.amount;

  // 1. AUTO-SETUP: Create default configs if they don't exist
  await initializeNotificationConfigs();

  // 2. Get User Profile for Personalization
  const userDoc = await db.collection('users').doc(userId).get();
  const userData = userDoc.data() || {};
  const userName = userData.displayName || "there";

  // 3. Fetch active rules
  const configsSnapshot = await db.collection('notification_configs')
    .where('isActive', '==', true)
    .get();

  if (configsSnapshot.empty) return;

  for (const doc of configsSnapshot.docs) {
    const config = doc.data();

    try {
      // RULE: Overspending Alert
      if (doc.id === 'budget_alert' && txData.type === 'expense') {
        const budgetSnap = await db.collection('categories')
          .where('userId', '==', userId)
          .where('name', '==', category)
          .limit(1)
          .get();

        if (!budgetSnap.empty) {
          const budget = budgetSnap.docs[0].data();
          const limit = budget.budgetLimit;

          if (amount > (limit * 0.5)) {
            await sendPersonalizedNotification(userId, config.message, {
              '{{name}}': userName,
              '{{category}}': category,
              '{{limit}}': limit.toString()
            });
          }
        }
      }

      // RULE: Savings Milestone
      if (doc.id === 'savings_milestone' && txData.type === 'income') {
        const allTx = await db.collection('transactions')
          .where('userId', '==', userId)
          .get();

        let totalBalance = 0;
        allTx.forEach(t => {
          const d = t.data();
          totalBalance += (d.type === 'income' ? d.amount : -d.amount);
        });

        if (totalBalance >= (config.threshold || 50000)) {
          await sendPersonalizedNotification(userId, config.message, {
            '{{name}}': userName,
            '{{amount}}': totalBalance.toLocaleString('en-IN')
          });
        }
      }
    } catch (err) {
      console.error(`Rule ${doc.id} failed:`, err);
    }
  }
});

/**
 * Bootstraps the notification_configs collection with default values
 */
async function initializeNotificationConfigs() {
  const configRef = db.collection('notification_configs');
  const budgetAlert = await configRef.doc('budget_alert').get();

  if (!budgetAlert.exists) {
    console.log("Initializing notification configurations...");
    await configRef.doc('budget_alert').set({
      isActive: true,
      message: "Hey {{name}}, you are about to overspend in {{category}}. Please purchase our plan so that you can stay on track!",
      updatedAt: admin.firestore.FieldValue.serverTimestamp()
    });

    await configRef.doc('savings_milestone').set({
      isActive: true,
      threshold: 50000,
      message: "Hey {{name}}, you achieved a great total balance of ₹{{amount}}! Now, for next month, would you actually want to achieve your goals? Purchase this plan.",
      updatedAt: admin.firestore.FieldValue.serverTimestamp()
    });
  }
}

/**
 * Helper to replace placeholders and send the FCM
 */
async function sendPersonalizedNotification(userId, template, placeholders) {
  let messageBody = template;
  Object.keys(placeholders).forEach(key => {
    // Global replacement for placeholders
    messageBody = messageBody.split(key).join(placeholders[key]);
  });

  await sendFCMNotification(userId, {
    title: "Financial Insight 💡",
    body: messageBody,
    data: { type: "promotion", screen: "premium_upgrade" }
  });
}

async function sendFCMNotification(userId, notification) {
  const userDoc = await db.collection('users').doc(userId).get();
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
    const response = await admin.messaging().sendEachForMulticast(message);
    console.log(`[FCM] Successfully sent ${response.successCount} messages; ${response.failureCount} errors.`);
  } catch (error) {
    console.error("[FCM] Error sending messages:", error);
  }
}

/**
 * BROADCAST — Send a notification to every user of the app.
 * 
 * Uses TWO delivery mechanisms:
 *   1. pending_push (Firestore) — reliable, works for all users even without FCM tokens.
 *      The app listens to users/{uid}/pending_push and shows local notifications.
 *   2. FCM (push notification) — for background delivery when app is closed.
 *      Stale/invalid FCM tokens are cleaned up automatically.
 */
async function sendToAllUsers(title, body, data) {
  const usersSnapshot = await db.collection('users').get();
  let fcmSent = 0, fcmFailed = 0, fcmReached = 0, cleaned = 0;
  let pushDelivered = 0;

  for (const userDoc of usersSnapshot.docs) {
    const userData = userDoc.data() || {};
    const userId = userDoc.id;

    // Method 1: Write to pending_push (Firestore-based, most reliable)
    // The app's pending_push listener picks this up and shows a local notification.
    try {
      await userDoc.ref.collection('pending_push').add({
        title,
        body,
        payload: JSON.stringify(data || { type: 'broadcast' }),
        data: data || { type: 'broadcast' },
        expiresAt: admin.firestore.Timestamp.fromDate(new Date(Date.now() + 7 * 24 * 60 * 60 * 1000)), // 7 days
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      pushDelivered++;
    } catch (err) {
      console.error(`[Broadcast] pending_push error for user ${userId}:`, err.message);
    }

    // Method 2: FCM (push notification for background delivery)
    const tokens = userData.fcmTokens || [];
    if (tokens.length === 0) continue;
    fcmReached++;

    try {
      const response = await admin.messaging().sendEachForMulticast({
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
          fcmTokens: admin.firestore.FieldValue.arrayRemove(...invalidTokens)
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
    pushDelivered,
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

  const { title, body, data } = request.data;
  if (!title || !body) throw new HttpsError("invalid-argument", "title and body are required.");

  const result = await sendToAllUsers(title, body, data);
  console.log(`[Broadcast] Complete. ${result.totalUsers} total users, ${result.pushDelivered} pending_push sent, ${result.fcmSent} FCM sent, ${result.fcmFailed} FCM failed, ${result.cleaned} stale tokens removed.`);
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
  const providedSecret = req.query.secret || req.body?.secret;
  if (expectedSecret && providedSecret !== expectedSecret) {
    return res.status(403).send('Forbidden: invalid secret');
  }

  const title = req.body?.title || req.query.title || 'Update from Anush';
  const body = req.body?.body || req.query.body || 'Thank you for using Advanced Money Tracker!';
  const data = req.body?.data || (req.query.data ? JSON.parse(req.query.data) : { type: 'broadcast' });

  const result = await sendToAllUsers(title, body, data);
  res.status(200).send(`Broadcast complete. ${result.totalUsers} total users, ${result.pushDelivered} pending_push, ${result.fcmSent} FCM sent, ${result.fcmFailed} FCM failed, ${result.cleaned} stale tokens removed.`);
});

/**
 * Send a push notification to a specific user by their Firebase UID.
 * Callable from the Flutter/web client. Uses Admin SDK to look up
 * the user's FCM tokens and send via sendEachForMulticast.
 * Also writes to pending_push for guaranteed foreground delivery.
 */
exports.sendPushNotification = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

  const { userId, title, body, data } = request.data;
  if (!userId || !title || !body) {
    throw new HttpsError("invalid-argument", "userId, title, and body are required.");
  }

  // Reuse the existing private helper that sends via Admin SDK
  await sendFCMNotification(userId, { title, body, data: data || {} });

  // Also write to pending_push for guaranteed in-app delivery
  try {
    await db.collection("users").doc(userId).collection("pending_push").add({
      title,
      body,
      payload: JSON.stringify(data || {}),
      data: data || {},
      expiresAt: admin.firestore.Timestamp.fromDate(
        new Date(Date.now() + 7 * 24 * 60 * 60 * 1000)
      ),
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  } catch (err) {
    console.error("[sendPushNotification] pending_push error:", err.message);
  }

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
    const response = await admin.messaging().subscribeToTopic(tokens, topic);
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
    const response = await admin.messaging().unsubscribeFromTopic(tokens, topic);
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

  const message = {
    notification: { title, body },
    data: (data || {}),
    topic: topic,
  };

  try {
    const response = await admin.messaging().send(message);
    console.log(`[Topic] Sent to topic "${topic}": ${response}`);
    return { success: true, messageId: response };
  } catch (err) {
    console.error("[Topic] sendToTopic error:", err);
    throw new HttpsError("internal", "Failed to send to topic.");
  }
});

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

    // Method 1: Write to pending_push for guaranteed in-app delivery
    try {
      await db.collection("users").doc(userId).collection("pending_push").add({
        title,
        body,
        payload: JSON.stringify(data),
        data: data,
        expiresAt: admin.firestore.Timestamp.fromDate(
          new Date(Date.now() + 7 * 24 * 60 * 60 * 1000)
        ),
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    } catch (err) {
      console.error("[onNotificationCreated] pending_push error:", err.message);
    }

    // Method 2: Send FCM push for background delivery
    try {
      await sendFCMNotification(userId, {
        title,
        body,
        data: { type: data.type || "notification", ...(data.link ? { link: data.link } : {}) },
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
 * Notify on new error log
 */
exports.onErrorLogCreated = onDocumentCreated('error_logs/{docId}', async (event) => {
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




