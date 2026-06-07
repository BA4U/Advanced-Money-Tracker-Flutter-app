/**
 * Premium Manager
 * 
 * Handles isPremium flag management in Firestore user documents.
 * Includes trial initialization, status checking, and premium lifecycle.
 */

const admin = require('firebase-admin');

const COLLECTIONS = {
  USERS: 'users',
  USER_USAGE: 'user_usage',
};

const TRIAL_DURATION_DAYS = 14;

/**
 * Initialize 14-day free trial for a new user
 * 
 * Called when a new user signs up via Firebase Auth.
 * Sets premium flags and trial end date.
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {object} db - Firestore database instance
 */
async function initializeTrial(uid, db) {
  const now = admin.firestore.FieldValue.serverTimestamp();
  const trialEndsAt = new Date();
  trialEndsAt.setDate(trialEndsAt.getDate() + TRIAL_DURATION_DAYS);

  // Create or update user document with trial status
  const userRef = db.collection(COLLECTIONS.USERS).doc(uid);

  // Use set with merge to avoid overwriting existing data
  await userRef.set({
    isPremium: true,
    subscriptionStatus: 'trial',
    trialEndsAt: admin.firestore.Timestamp.fromDate(trialEndsAt),
    premiumSince: now,
    razorpayCustomerId: null,
    razorpaySubscriptionId: null,
    subscriptionId: null,
  }, { merge: true });

  // Initialize usage counters
  const usageRef = db.collection(COLLECTIONS.USER_USAGE).doc(uid);
  await usageRef.set({
    expenseCount: 0,
    goalCount: 0,
    aiCoachMessagesToday: 0,
    lastExpenseReset: now,
    lastGoalReset: now,
    lastAiCoachReset: now,
  }, { merge: true });

  console.log(`Trial initialized for user ${uid}, ends at ${trialEndsAt.toISOString()}`);
}

/**
 * Get premium status for a user
 * 
 * Returns detailed premium status including trial information.
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {object} db - Firestore database instance
 * @returns {object} - Premium status details
 */
async function getPremiumStatus(uid, db) {
  const userRef = db.collection(COLLECTIONS.USERS).doc(uid);
  const userDoc = await userRef.get();

  if (!userDoc.exists) {
    return {
      isPremium: false,
      subscriptionStatus: null,
      trialEndsAt: null,
      premiumSince: null,
      daysRemainingInTrial: null,
    };
  }

  const userData = userDoc.data();
  let daysRemainingInTrial = null;

  // Calculate trial days remaining if in trial
  if (userData.subscriptionStatus === 'trial' && userData.trialEndsAt) {
    const trialEndsAt = userData.trialEndsAt.toDate();
    const now = new Date();
    const diffTime = trialEndsAt.getTime() - now.getTime();
    daysRemainingInTrial = Math.max(0, Math.ceil(diffTime / (1000 * 60 * 60 * 24)));

    // Auto-expire trial if ended
    if (daysRemainingInTrial === 0) {
      await userRef.update({
        isPremium: false,
        subscriptionStatus: 'expired',
      });
      return {
        isPremium: false,
        subscriptionStatus: 'expired',
        trialEndsAt: userData.trialEndsAt,
        premiumSince: userData.premiumSince,
        daysRemainingInTrial: 0,
      };
    }
  }

  return {
    isPremium: userData.isPremium || false,
    subscriptionStatus: userData.subscriptionStatus || null,
    trialEndsAt: userData.trialEndsAt,
    premiumSince: userData.premiumSince,
    daysRemainingInTrial,
    razorpayCustomerId: userData.razorpayCustomerId || null,
    razorpaySubscriptionId: userData.razorpaySubscriptionId || null,
  };
}

/**
 * Activate premium for a user (after successful payment)
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {object} data - Premium activation data
 * @param {object} db - Firestore database instance
 */
async function activatePremium(uid, data, db) {
  const updateData = {
    isPremium: true,
    subscriptionStatus: 'active',
    premiumSince: admin.firestore.FieldValue.serverTimestamp(),
  };

  if (data.subscriptionId) {
    updateData.subscriptionId = data.subscriptionId;
    updateData.razorpaySubscriptionId = data.subscriptionId;
  }

  if (data.customerId) {
    updateData.razorpayCustomerId = data.customerId;
  }

  await db.collection(COLLECTIONS.USERS).doc(uid).update(updateData);
  console.log(`Premium activated for user ${uid}`);
}

/**
 * Deactivate premium for a user
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {string} reason - Reason for deactivation
 * @param {object} db - Firestore database instance
 */
async function deactivatePremium(uid, reason, db) {
  await db.collection(COLLECTIONS.USERS).doc(uid).update({
    isPremium: false,
    subscriptionStatus: reason === 'cancelled' ? 'cancelled' : 'expired',
    deactivatedAt: admin.firestore.FieldValue.serverTimestamp(),
    deactivationReason: reason,
  });
  console.log(`Premium deactivated for user ${uid}, reason: ${reason}`);
}

/**
 * Check if user has active premium (including trial)
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {object} db - Firestore database instance
 * @returns {boolean} - Whether user has active premium
 */
async function hasActivePremium(uid, db) {
  const status = await getPremiumStatus(uid, db);
  return status.isPremium;
}

module.exports = {
  initializeTrial,
  getPremiumStatus,
  activatePremium,
  deactivatePremium,
  hasActivePremium,
  TRIAL_DURATION_DAYS,
};
