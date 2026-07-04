const { onCall, HttpsError, onRequest } = require("firebase-functions/v2/https");
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { defineSecret } = require("firebase-functions/params");
const { GoogleGenerativeAI } = require("@google/generative-ai");
const admin = require('firebase-admin');
const crypto = require('crypto');
const Razorpay = require('razorpay');

// Resend API key — stored securely as a Firebase secret (never in code or the app).
// Set it with:  firebase functions:secrets:set RESEND_API_KEY
const resendApiKey = defineSecret("RESEND_API_KEY");

admin.initializeApp();
const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;

/**
 * createRazorpayOrder — Called by Flutter BEFORE opening checkout.
 * Creates a signed Razorpay order server-side (required for live payments).
 * Credentials are loaded from functions/.env — never hardcoded.
 */
exports.createRazorpayOrder = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

  const { amount, tierId, userId } = request.data;
  if (!amount || amount <= 0) throw new HttpsError("invalid-argument", "Invalid amount.");

  const rzp = new Razorpay({
    key_id: process.env.RAZORPAY_KEY_ID,
    key_secret: process.env.RAZORPAY_KEY_SECRET,
  });

  try {
    const order = await rzp.orders.create({
      amount: Math.round(amount),
      currency: 'INR',
      receipt: `rcpt_${userId}_${Date.now()}`,
      notes: { userId: userId || 'anonymous', tierId: tierId || 'premium' },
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
exports.razorpayWebhook = onRequest(async (req, res) => {
  const secret = process.env.RAZORPAY_KEY_SECRET;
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

    if (userId && tierId) {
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

/** Build the branded HTML invite email. Design lives in code (version-controlled). */
function buildInviteEmailHtml({ toName, inviterName, workspaceName, roleDisplay, inviteLink }) {
  const safeToName = escapeHtml(toName);
  const safeInviter = escapeHtml(inviterName);
  const safeWorkspace = escapeHtml(workspaceName);
  const safeRole = escapeHtml(roleDisplay);
  return `<!DOCTYPE html>
<html>
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;padding:0;background:#f4f6f8;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f4f6f8;padding:32px 12px;">
    <tr><td align="center">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:480px;background:#ffffff;border-radius:16px;overflow:hidden;box-shadow:0 4px 24px rgba(0,0,0,0.06);">
        <tr><td style="background:#3B82F6;padding:28px 32px;text-align:center;">
          <div style="color:#ffffff;font-size:20px;font-weight:800;letter-spacing:-0.3px;">Advanced Money Tracker</div>
        </td></tr>
        <tr><td style="padding:36px 32px 8px;">
          <div style="font-size:22px;font-weight:800;color:#0f172a;text-align:center;margin-bottom:8px;">You're invited! 🎉</div>
          <p style="font-size:15px;line-height:1.6;color:#475569;text-align:center;margin:0 0 24px;">
            Hi ${safeToName},<br>
            <strong style="color:#0f172a;">${safeInviter}</strong> has invited you to join the workspace
            <strong style="color:#0f172a;">&quot;${safeWorkspace}&quot;</strong> as
            <strong style="color:#3B82F6;">${safeRole}</strong>.
          </p>
          <div style="text-align:center;margin:0 0 28px;">
            <a href="${inviteLink}" style="display:inline-block;padding:14px 32px;background:#3B82F6;color:#ffffff;text-decoration:none;border-radius:12px;font-weight:700;font-size:15px;">Accept Invitation</a>
          </div>
          <p style="font-size:12px;line-height:1.6;color:#94a3b8;text-align:center;margin:0;">
            Or paste this link into your browser:<br>
            <a href="${inviteLink}" style="color:#3B82F6;word-break:break-all;">${inviteLink}</a>
          </p>
        </td></tr>
        <tr><td style="padding:20px 32px 32px;border-top:1px solid #eef2f6;">
          <p style="font-size:11px;line-height:1.5;color:#b0b8c1;text-align:center;margin:0;">
            If you weren't expecting this invitation, you can safely ignore this email.<br>
            &copy; Advanced Money Tracker
          </p>
        </td></tr>
      </table>
    </td></tr>
  </table>
</body>
</html>`;
}

/**
 * Automatically send invitation email via Resend when a new invite document
 * is created. Sending is server-only — the Resend API key never touches the app.
 * Also enforces a server-side daily invite quota for Premium inviters.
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
  const dailyLimit = data.aiDailyLimit ?? (tier === 'pro' ? 999 : tier === 'premium' ? 50 : 5);
  const today = new Date().toISOString().split('T')[0];
  const lastDate = data.lastAiUsageDate || '';
  let currentUsage = data.aiUsageCount || 0;

  if (lastDate !== today) currentUsage = 0;

  // Pro users with a custom API key are exempt from server-side quota
  if (tier === 'pro') {
    const secureKey = data.geminiApiKey || '';
    if (secureKey.trim()) return; // PRO with own key = unlimited
  }

  if (currentUsage >= dailyLimit) {
    const planName = tier === 'pro' ? 'Pro' : tier === 'premium' ? 'Savvy' : 'Free';
    throw new HttpsError("permission-denied",
      `Daily AI limit reached (${dailyLimit}/${dailyLimit}). Upgrade to ${tier === 'free' ? 'Savvy or Pro' : 'Pro'} for higher limits.`);
  }

  // Atomically increment usage counter
  await userRef.set({
    aiUsageCount: FieldValue.increment(1),
    lastAiUsageDate: today,
  }, { merge: true });
}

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




