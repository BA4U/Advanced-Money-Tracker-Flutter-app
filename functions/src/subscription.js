/**
 * Subscription Manager
 * 
 * Handles Razorpay subscription creation and management.
 */

const Razorpay = require('razorpay');
const functions = require('firebase-functions');
const referralManager = require('./referral');

const COLLECTIONS = {
  USERS: 'users',
};

const config = functions.config();
const razorpayConfig = config.razorpay || {};

// Initialize Razorpay client
function getRazorpayClient() {
  const keyId = razorpayConfig.key_id;
  const keySecret = razorpayConfig.key_secret;

  if (!keyId || !keySecret) {
    throw new Error('Razorpay credentials not configured');
  }

  return new Razorpay({
    key_id: keyId,
    key_secret: keySecret,
  });
}

// Plan configuration
const PLANS = {
  monthly: {
    planId: razorpayConfig.plan_monthly,
    name: 'Monthly Premium',
    amount: 9900,
    interval: 'month',
    period: 1,
  },
  yearly: {
    planId: razorpayConfig.plan_yearly,
    name: 'Yearly Premium',
    amount: 79900,
    interval: 'year',
    period: 1,
  },
};

/**
 * Create a new Razorpay subscription for a user
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {string} planType - 'monthly' or 'yearly'
 * @param {object} db - Firestore database instance
 * @returns {object} - { shortUrl: string, subscriptionId: string }
 */
async function createSubscription(uid, planType, db) {
  const razorpay = getRazorpayClient();
  const plan = PLANS[planType];

  if (!plan) {
    throw new Error(`Invalid plan type: ${planType}`);
  }

  // Get user data
  const userDoc = await db.collection(COLLECTIONS.USERS).doc(uid).get();
  const userData = userDoc.exists ? userDoc.data() : {};

  // Get or create Razorpay customer
  let customerId = userData.razorpayCustomerId;

  if (!customerId) {
    // Create new customer
    // Note: In production, you'd get email/name from user profile
    const customer = await razorpay.customers.create({
      name: userData.displayName || 'AMT User',
      email: userData.email || '',
      fail_existing: '0',
    });
    customerId = customer.id;

    // Save customer ID to user document
    await db.collection(COLLECTIONS.USERS).doc(uid).update({
      razorpayCustomerId: customerId,
    });
  }

  // Consume any available referral credits that would offset this billing cycle
  const { creditConsumed } = await referralManager.consumeReferralCredit(uid, db);

  // Create subscription
  const subscriptionNotes = {
    firebase_uid: uid,
    plan_type: planType,
  };
  if (creditConsumed > 0) {
    subscriptionNotes.referral_credit_consumed = String(creditConsumed);
  }

  const subscription = await razorpay.subscriptions.create({
    plan_id: plan.planId,
    customer_notify: 1, // Send notifications to customer
    total_count: 12, // 12 billing cycles for monthly (renews), 12 for yearly (1 year = 12 months billing)
    quantity: 1,
    customer_id: customerId,
    notes: subscriptionNotes,
  });

  // Save subscription ID to user document
  await db.collection(COLLECTIONS.USERS).doc(uid).update({
    razorpaySubscriptionId: subscription.id,
    pendingSubscriptionId: subscription.id,
  });

  // Log credit consumption
  if (creditConsumed > 0) {
    console.log(`User ${uid} consumed Rs${creditConsumed} referral credit before subscription ${subscription.id}`);
  }

  console.log(`Subscription created for user ${uid}: ${subscription.id}`);

  return {
    shortUrl: subscription.short_url,
    subscriptionId: subscription.id,
    status: subscription.status,
    creditConsumed,
  };
}

/**
 * Cancel a user's Razorpay subscription
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {object} db - Firestore database instance
 * @param {string} reason - Cancellation reason
 */
async function cancelSubscription(uid, db, reason = 'user_requested') {
  const razorpay = getRazorpayClient();

  const userDoc = await db.collection(COLLECTIONS.USERS).doc(uid).get();
  if (!userDoc.exists) {
    throw new Error('User not found');
  }

  const userData = userDoc.data();
  const subscriptionId = userData.razorpaySubscriptionId;

  if (!subscriptionId) {
    throw new Error('No active subscription found');
  }

  // Cancel subscription at end of current billing cycle
  await razorpay.subscriptions.cancel(subscriptionId, {
    cancel_at_cycle_end: 1,
  });

  // Update user document
  await db.collection(COLLECTIONS.USERS).doc(uid).update({
    subscriptionStatus: 'cancelled',
    cancelledAt: new Date().toISOString(),
    cancellationReason: reason,
  });

  console.log(`Subscription cancelled for user ${uid}: ${subscriptionId}`);
}

/**
 * Get subscription details for a user
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {object} db - Firestore database instance
 * @returns {object} - Subscription details
 */
async function getSubscriptionDetails(uid, db) {
  const razorpay = getRazorpayClient();

  const userDoc = await db.collection(COLLECTIONS.USERS).doc(uid).get();
  if (!userDoc.exists) {
    return null;
  }

  const userData = userDoc.data();
  const subscriptionId = userData.razorpaySubscriptionId;

  if (!subscriptionId) {
    return null;
  }

  try {
    const subscription = await razorpay.subscriptions.fetch(subscriptionId);
    return {
      id: subscription.id,
      status: subscription.status,
      planId: subscription.plan_id,
      currentStart: subscription.current_start,
      currentEnd: subscription.current_end,
      endedAt: subscription.ended_at,
      totalCount: subscription.total_count,
      paidCount: subscription.paid_count,
    };
  } catch (error) {
    console.error(`Failed to fetch subscription ${subscriptionId}:`, error);
    return null;
  }
}

module.exports = {
  createSubscription,
  cancelSubscription,
  getSubscriptionDetails,
  PLANS,
};
