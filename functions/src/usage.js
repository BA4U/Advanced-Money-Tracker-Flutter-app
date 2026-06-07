/**
 * Usage Tracker
 * 
 * Manages free tier usage counters and enforces limits.
 * Uses Firestore transactions for atomic increments.
 */

const admin = require('firebase-admin');

const COLLECTIONS = {
  USERS: 'users',
  USER_USAGE: 'user_usage',
};

// Free tier limits
const LIMITS = {
  EXPENSE_PER_MONTH: 50,
  GOAL_PER_MONTH: 2,
  AI_COACH_PER_DAY: 3,
};

// Counter type to field mapping
const COUNTER_FIELDS = {
  expense: 'expenseCount',
  goal: 'goalCount',
  ai_coach: 'aiCoachMessagesToday',
};

// Counter type to limit mapping
const COUNTER_LIMITS = {
  expense: LIMITS.EXPENSE_PER_MONTH,
  goal: LIMITS.GOAL_PER_MONTH,
  ai_coach: LIMITS.AI_COACH_PER_DAY,
};

/**
 * Increment a usage counter atomically
 * 
 * Checks if user is premium (unlimited) or within free tier limits.
 * Uses Firestore transaction to prevent race conditions.
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {string} counterType - 'expense', 'goal', or 'ai_coach'
 * @param {object} db - Firestore database instance
 * @returns {object} - { allowed: boolean, currentCount: number, limit: number }
 */
async function incrementCounter(uid, counterType, db) {
  const usageRef = db.collection(COLLECTIONS.USER_USAGE).doc(uid);
  const userRef = db.collection(COLLECTIONS.USERS).doc(uid);

  const result = await db.runTransaction(async (transaction) => {
    // Get user data to check premium status
    const userDoc = await transaction.get(userRef);
    const userData = userDoc.exists ? userDoc.data() : {};
    const isPremium = userData.isPremium || false;

    // Get usage data
    const usageDoc = await transaction.get(usageRef);

    // Initialize usage doc if it doesn't exist
    if (!usageDoc.exists) {
      const now = admin.firestore.FieldValue.serverTimestamp();
      transaction.set(usageRef, {
        expenseCount: 0,
        goalCount: 0,
        aiCoachMessagesToday: 0,
        lastExpenseReset: now,
        lastGoalReset: now,
        lastAiCoachReset: now,
      });
    }

    const usageData = usageDoc.exists ? usageDoc.data() : {};
    const field = COUNTER_FIELDS[counterType];
    const limit = COUNTER_LIMITS[counterType];
    const currentCount = usageData[field] || 0;

    // Premium users have unlimited usage
    if (isPremium) {
      transaction.update(usageRef, {
        [field]: admin.firestore.FieldValue.increment(1),
      });
      return {
        allowed: true,
        currentCount: currentCount + 1,
        limit: null, // null means unlimited
      };
    }

    // Check if limit is reached
    if (currentCount >= limit) {
      return {
        allowed: false,
        currentCount,
        limit,
      };
    }

    // Increment counter
    transaction.update(usageRef, {
      [field]: admin.firestore.FieldValue.increment(1),
    });

    return {
      allowed: true,
      currentCount: currentCount + 1,
      limit,
    };
  });

  return result;
}

/**
 * Get usage summary for a user
 * 
 * Returns current usage counts and limits for all counter types.
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {object} db - Firestore database instance
 * @returns {object} - Usage summary
 */
async function getUsageSummary(uid, db) {
  const [userDoc, usageDoc] = await Promise.all([
    db.collection(COLLECTIONS.USERS).doc(uid).get(),
    db.collection(COLLECTIONS.USER_USAGE).doc(uid).get(),
  ]);

  const userData = userDoc.exists ? userDoc.data() : {};
  const usageData = usageDoc.exists ? usageDoc.data() : {};
  const isPremium = userData.isPremium || false;

  return {
    isPremium,
    subscriptionStatus: userData.subscriptionStatus || null,
    expenseCount: usageData.expenseCount || 0,
    expenseLimit: isPremium ? null : LIMITS.EXPENSE_PER_MONTH,
    goalCount: usageData.goalCount || 0,
    goalLimit: isPremium ? null : LIMITS.GOAL_PER_MONTH,
    aiCoachMessagesToday: usageData.aiCoachMessagesToday || 0,
    aiCoachLimit: isPremium ? null : LIMITS.AI_COACH_PER_DAY,
    trialEndsAt: userData.trialEndsAt || null,
  };
}

/**
 * Reset usage counters for a user
 * 
 * Called by scheduled function to reset counters based on time boundaries.
 * 
 * @param {string} uid - Firebase Auth user ID
 * @param {object} db - Firestore database instance
 * @param {object} resetFlags - Which counters to reset
 */
async function resetCounters(uid, db, resetFlags = {}) {
  const usageRef = db.collection(COLLECTIONS.USER_USAGE).doc(uid);
  const now = admin.firestore.FieldValue.serverTimestamp();

  const updateData = {};

  if (resetFlags.expense) {
    updateData.expenseCount = 0;
    updateData.lastExpenseReset = now;
  }

  if (resetFlags.goal) {
    updateData.goalCount = 0;
    updateData.lastGoalReset = now;
  }

  if (resetFlags.aiCoach) {
    updateData.aiCoachMessagesToday = 0;
    updateData.lastAiCoachReset = now;
  }

  if (Object.keys(updateData).length > 0) {
    await usageRef.update(updateData);
  }
}

/**
 * Get the limit for a specific counter type
 * 
 * @param {string} counterType - Counter type
 * @param {boolean} isPremium - Whether user is premium
 * @returns {number|null} - Limit (null for unlimited)
 */
function getLimit(counterType, isPremium) {
  if (isPremium) return null;
  return COUNTER_LIMITS[counterType];
}

module.exports = {
  incrementCounter,
  getUsageSummary,
  resetCounters,
  getLimit,
  LIMITS,
};
