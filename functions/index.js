const { onCall, HttpsError, onRequest } = require("firebase-functions/v2/https");
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { GoogleGenerativeAI } = require("@google/generative-ai");
const admin = require('firebase-admin');
const crypto = require('crypto');
const Razorpay = require('razorpay');
const { defineSecret } = require('firebase-functions/params');

admin.initializeApp();
const db = admin.firestore();

// Credentials stored in Firebase Secret Manager — never hardcoded
const razorpayKeyId = defineSecret('RAZORPAY_KEY_ID');
const razorpayKeySecret = defineSecret('RAZORPAY_KEY_SECRET');

/**
 * createRazorpayOrder — Called by Flutter BEFORE opening checkout.
 * Returns a signed order_id required for live Razorpay payments.
 * Set secrets with: firebase functions:secrets:set RAZORPAY_KEY_ID
 *                   firebase functions:secrets:set RAZORPAY_KEY_SECRET
 */
exports.createRazorpayOrder = onCall(
  { region: "us-central1", secrets: [razorpayKeyId, razorpayKeySecret] },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Please sign in.");

    const { amount, tierId, userId } = request.data;
    if (!amount || amount <= 0) throw new HttpsError("invalid-argument", "Invalid amount.");

    const rzp = new Razorpay({
      key_id: razorpayKeyId.value(),
      key_secret: razorpayKeySecret.value(),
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
  }
);

/**
 * Razorpay Webhook - Robust Background Processing
 * This ensures users get upgraded even if their app crashes after payment.
 */
exports.razorpayWebhook = onRequest(
  { secrets: [razorpayKeySecret] },
  async (req, res) => {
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

  if (event === 'payment.captured' || event === 'order.paid') {
    const payment = payload.payment ? payload.payment.entity : payload.order.entity;
    const notes = payment.notes || {};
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
  }
);

/**
 * Automatically send invitation email when a new invite document is created
 */
exports.onInviteCreated = onDocumentCreated("workspace_invites/{inviteId}", async (event) => {
  const snapshot = event.data;
  if (!snapshot) return;

  const data = snapshot.data();
  const inviteId = event.params.inviteId;

  // 1. Smart Name Extraction from Email
  // e.g., "ram.kumar@gmail.com" -> "Ram Kumar"
  const emailPrefix = data.email.split('@')[0];
  const toName = emailPrefix
    .split(/[\._]/) // Split by dot or underscore
    .map(word => word.charAt(0).toUpperCase() + word.slice(1).replace(/[0-9]/g, '')) // Capitalize and remove numbers
    .join(' ')
    .trim() || "there";

  const inviterName = data.invitedByName || "A team member";
  const workspaceName = data.workspaceName || "Shared Workspace";
  const inviteLink = `https://advanced-money-tracker.web.app/invite?id=${inviteId}`;

  const templateParams = {
    to_email: data.email,
    to_name: toName,
    from_name: inviterName,
    workspace_name: workspaceName,
    role: data.role || "member",
    invite_link: inviteLink,
    subject: `${inviterName} invited you to join ${workspaceName}`
  };

  try {
    // EmailJS API credentials (extracted from your .env)
    const serviceId = 'service_l7av2ld';
    const templateId = 'template_fgs0qbv';
    const publicKey = 'X4rLpsRs2cxqfnAu-';

    const response = await fetch('https://api.emailjs.com/api/v1.0/email/send', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        service_id: serviceId,
        template_id: templateId,
        user_id: publicKey,
        template_params: templateParams
      })
    });

    if (response.ok) {
      console.log(`[Invitation] Email sent successfully to ${data.email}`);
    } else {
      const errorText = await response.text();
      console.error(`[Invitation] EmailJS error: ${response.status} - ${errorText}`);
    }
  } catch (error) {
    console.error("[Invitation] Error sending email:", error);
  }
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
