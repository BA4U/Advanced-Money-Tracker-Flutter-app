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
 */
exports.onInviteCreated = onDocumentCreated(
  { document: "workspace_invites/{inviteId}", secrets: [resendApiKey] },
  async (event) => {
    const snapshot = event.data;
    if (!snapshot) return;

    const data = snapshot.data();
    const inviteId = event.params.inviteId;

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
  return await callGeminiWithRotation(async (model) => {
    const prompt = `Parse input: "${request.data.transcript}". JSON ONLY: {amount:number, category:string, type:string, note:string, date:string, isRecurring:boolean}`;
    const result = await model.generateContent(prompt);
    let text = result.response.text().replace(/```json/g, '').replace(/```/g, '').trim();
    return JSON.parse(text);
  });
});

exports.scanReceipt = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");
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
