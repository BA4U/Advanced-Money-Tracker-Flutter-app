/**
 * Razorpay Webhook Handler
 * 
 * Processes webhook events from Razorpay and updates Firestore accordingly.
 * Implements idempotency to prevent duplicate processing.
 */

const crypto = require('crypto');
const admin = require('firebase-admin');
const functions = require('firebase-functions');
const referralManager = require('./referral');

// Razorpay webhook event types
const EVENT_TYPES = {
  SUBSCRIPTION_CHARGED: 'subscription.charged',
  SUBSCRIPTION_CANCELLED: 'subscription.cancelled',
  SUBSCRIPTION_HALTED: 'subscription.halted',
  PAYMENT_FAILED: 'payment.failed',
};

// Firestore collection names
const COLLECTIONS = {
  USERS: 'users',
  RAZORPAY_EVENTS: 'razorpay_events',
  PAYMENT_LOGS: 'payment_logs',
};

/**
 * Verify Razorpay webhook signature
 * 
 * @param {string} body - Raw request body
 * @param {string} signature - X-Razorpay-Signature header value
 * @param {string} webhookSecret - Razorpay webhook secret
 * @returns {boolean} - Whether the signature is valid
 */
function verifyWebhookSignature(body, signature, webhookSecret) {
  const expectedSignature = crypto
    .createHmac('sha256', webhookSecret)
    .update(body)
    .digest('hex');

  // Ensure both buffers have the same length for timingSafeEqual
  if (signature.length !== expectedSignature.length) {
    return false;
  }

  return crypto.timingSafeEqual(
    Buffer.from(signature),
    Buffer.from(expectedSignature)
  );
}

/**
 * Check if event has already been processed (idempotency)
 * 
 * @param {string} eventId - Razorpay event ID
 * @param {object} db - Firestore database instance
 * @returns {boolean} - Whether the event was already processed
 */
async function isEventProcessed(eventId, db) {
  const doc = await db.collection(COLLECTIONS.RAZORPAY_EVENTS).doc(eventId).get();
  return doc.exists;
}

/**
 * Mark event as processed
 * 
 * @param {string} eventId - Razorpay event ID
 * @param {object} eventData - Event data to store
 * @param {object} db - Firestore database instance
 */
async function markEventProcessed(eventId, eventData, db) {
  await db.collection(COLLECTIONS.RAZORPAY_EVENTS).doc(eventId).set({
    eventId,
    eventType: eventData.type,
    processedAt: admin.firestore.FieldValue.serverTimestamp(),
    payload: eventData,
  });
}

/**
 * Handle subscription.charged event
 * 
 * Updates user's premium status when a subscription payment is successful.
 * 
 * @param {object} payload - Webhook payload
 * @param {object} db - Firestore database instance
 */
async function handleSubscriptionCharged(payload, db) {
  const { subscription_id, payment_id } = payload.payload.subscription.entity;

  // Find user by Razorpay subscription ID
  const usersRef = db.collection(COLLECTIONS.USERS);
  const snapshot = await usersRef
    .where('razorpaySubscriptionId', '==', subscription_id)
    .limit(1)
    .get();

  if (snapshot.empty) {
    console.warn(`No user found for subscription: ${subscription_id}`);
    return { success: false, error: 'User not found' };
  }

  const userDoc = snapshot.docs[0];
  const userData = userDoc.data();

  const isFirstPayment = !userData.isPremium || userData.subscriptionStatus !== 'active';

  // Update user's premium status
  await userDoc.ref.update({
    isPremium: true,
    subscriptionStatus: 'active',
    subscriptionId: subscription_id,
    razorpaySubscriptionId: subscription_id,
    premiumSince: userData.premiumSince || admin.firestore.FieldValue.serverTimestamp(),
    lastPaymentAt: admin.firestore.FieldValue.serverTimestamp(),
    lastPaymentId: payment_id,
  });

  // Process referral conversion on first payment only
  if (isFirstPayment) {
    await referralManager.processReferralConversion(userDoc.id, db);
  }

  // Log the payment
  await db.collection(COLLECTIONS.PAYMENT_LOGS).add({
    userId: userDoc.id,
    paymentId: payment_id,
    subscriptionId: subscription_id,
    amount: payload.payload.payment?.entity?.amount,
    currency: payload.payload.payment?.entity?.currency,
    status: 'success',
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  console.log(`Premium activated for user ${userDoc.id} via subscription ${subscription_id}`);
  return { success: true };
}

/**
 * Handle subscription.cancelled event
 * 
 * Marks subscription as cancelled but keeps premium active until period ends.
 * 
 * @param {object} payload - Webhook payload
 * @param {object} db - Firestore database instance
 */
async function handleSubscriptionCancelled(payload, db) {
  const { subscription_id } = payload.payload.subscription.entity;

  const usersRef = db.collection(COLLECTIONS.USERS);
  const snapshot = await usersRef
    .where('razorpaySubscriptionId', '==', subscription_id)
    .limit(1)
    .get();

  if (snapshot.empty) {
    console.warn(`No user found for cancelled subscription: ${subscription_id}`);
    return { success: false, error: 'User not found' };
  }

  const userDoc = snapshot.docs[0];

  // Mark as cancelled but keep premium active until current period ends
  await userDoc.ref.update({
    subscriptionStatus: 'cancelled',
    cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  console.log(`Subscription cancelled for user ${userDoc.id}`);
  return { success: true };
}

/**
 * Handle subscription.halted event
 * 
 * Downgrades user to free tier when subscription is halted (e.g., payment failures).
 * 
 * @param {object} payload - Webhook payload
 * @param {object} db - Firestore database instance
 */
async function handleSubscriptionHalted(payload, db) {
  const { subscription_id } = payload.payload.subscription.entity;

  const usersRef = db.collection(COLLECTIONS.USERS);
  const snapshot = await usersRef
    .where('razorpaySubscriptionId', '==', subscription_id)
    .limit(1)
    .get();

  if (snapshot.empty) {
    console.warn(`No user found for halted subscription: ${subscription_id}`);
    return { success: false, error: 'User not found' };
  }

  const userDoc = snapshot.docs[0];

  // Downgrade to free tier
  await userDoc.ref.update({
    isPremium: false,
    subscriptionStatus: 'expired',
    haltedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  console.log(`Subscription halted for user ${userDoc.id}, downgraded to free`);
  return { success: true };
}

/**
 * Handle payment.failed event
 * 
 * Logs the failed payment for monitoring and potential retry.
 * 
 * @param {object} payload - Webhook payload
 * @param {object} db - Firestore database instance
 */
async function handlePaymentFailed(payload, db) {
  const { payment_id } = payload.payload.payment.entity;
  const subscription_id = payload.payload.payment.entity.subscription_id;

  // Log the failed payment
  await db.collection(COLLECTIONS.PAYMENT_LOGS).add({
    paymentId: payment_id,
    subscriptionId: subscription_id || null,
    amount: payload.payload.payment.entity.amount,
    currency: payload.payload.payment.entity.currency,
    status: 'failed',
    failureReason: payload.payload.payment.entity.error_description || 'Unknown',
    failureCode: payload.payload.payment.entity.error_code || null,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  console.log(`Payment failed: ${payment_id}, reason: ${payload.payload.payment.entity.error_description}`);
  return { success: true };
}

/**
 * Main webhook handler function
 * 
 * @param {object} req - Express request object
 * @param {object} res - Express response object
 * @param {object} db - Firestore database instance
 * @returns {object} - Result of webhook processing
 */
async function handleWebhook(req, res, db) {
  try {
    // Get webhook secret from environment
    const config = functions.config();
    const webhookSecret = (config.razorpay && config.razorpay.webhook_secret) || process.env.RAZORPAY_WEBHOOK_SECRET;
    if (!webhookSecret) {
      console.error('RAZORPAY_WEBHOOK_SECRET not configured');
      return { success: false, statusCode: 500, error: 'Webhook secret not configured' };
    }

    // Verify signature
    const signature = req.headers['x-razorpay-signature'];
    if (!signature) {
      return { success: false, statusCode: 401, error: 'Missing signature header' };
    }

    const rawBody = JSON.stringify(req.body);
    if (!verifyWebhookSignature(rawBody, signature, webhookSecret)) {
      return { success: false, statusCode: 401, error: 'Invalid signature' };
    }

    // Extract event data
    const { event, entity, created_at } = req.body;
    const eventId = req.body.id || `${entity}_${created_at}`;

    // Check for idempotency
    if (await isEventProcessed(eventId, db)) {
      console.log(`Event ${eventId} already processed, skipping`);
      return { success: true, eventId };
    }

    // Process event based on type
    let result;
    switch (event) {
      case EVENT_TYPES.SUBSCRIPTION_CHARGED:
        result = await handleSubscriptionCharged(req.body, db);
        break;
      case EVENT_TYPES.SUBSCRIPTION_CANCELLED:
        result = await handleSubscriptionCancelled(req.body, db);
        break;
      case EVENT_TYPES.SUBSCRIPTION_HALTED:
        result = await handleSubscriptionHalted(req.body, db);
        break;
      case EVENT_TYPES.PAYMENT_FAILED:
        result = await handlePaymentFailed(req.body, db);
        break;
      default:
        console.log(`Unhandled event type: ${event}`);
        result = { success: true, error: 'Event type not handled' };
    }

    // Mark event as processed
    if (result.success) {
      await markEventProcessed(eventId, req.body, db);
    }

    return { ...result, eventId };
  } catch (error) {
    console.error('Webhook processing error:', error);
    return { success: false, statusCode: 500, error: error.message };
  }
}

module.exports = {
  handleWebhook,
  verifyWebhookSignature,
  isEventProcessed,
  markEventProcessed,
  handleSubscriptionCharged,
  handleSubscriptionCancelled,
  handleSubscriptionHalted,
  handlePaymentFailed,
};
