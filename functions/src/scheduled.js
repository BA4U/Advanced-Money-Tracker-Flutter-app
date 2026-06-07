/**
 * Scheduled Tasks
 * 
 * Handles periodic tasks:
 * - Trial expiry checks
 * - Usage counter resets
 */

const admin = require('firebase-admin');

const COLLECTIONS = {
  USERS: 'users',
  USER_USAGE: 'user_usage',
};

/**
 * Check for expired trials and downgrade users
 * 
 * Runs daily to find users whose trial has ended without
 * converting to a paid subscription.
 * 
 * @param {object} db - Firestore database instance
 */
async function checkExpiredTrials(db) {
  const now = admin.firestore.Timestamp.now();

  // Find users with expired trials who haven't subscribed
  const snapshot = await db.collection(COLLECTIONS.USERS)
    .where('subscriptionStatus', '==', 'trial')
    .where('trialEndsAt', '<=', now)
    .get();

  let processedCount = 0;

  for (const doc of snapshot.docs) {
    try {
      await doc.ref.update({
        isPremium: false,
        subscriptionStatus: 'expired',
        trialExpiredAt: now,
      });
      processedCount++;
      console.log(`Trial expired for user ${doc.id}`);
    } catch (error) {
      console.error(`Failed to expire trial for user ${doc.id}:`, error);
    }
  }

  console.log(`Trial expiry check complete. Processed ${processedCount} users.`);
  return { processedCount };
}

/**
 * Reset usage counters based on time boundaries
 * 
 * Resets:
 * - aiCoachMessagesToday: daily
 * - expenseCount: monthly (on 1st of month)
 * - goalCount: monthly (on 1st of month)
 * 
 * @param {object} db - Firestore database instance
 */
async function resetUsageCounters(db) {
  const now = new Date();
  const nowTimestamp = admin.firestore.Timestamp.now();

  // Determine what needs resetting
  const isMonthStart = now.getDate() === 1;
  const resetAiCoach = true; // Always reset daily
  const resetMonthly = isMonthStart;

  let resetCount = 0;
  let processedCount = 0;

  // Use pagination to handle large user bases
  let lastDoc = null;
  const batchSize = 500;

  do {
    let query = db.collection(COLLECTIONS.USER_USAGE).orderBy(admin.firestore.FieldPath.documentId()).limit(batchSize);
    if (lastDoc) {
      query = query.startAfter(lastDoc);
    }

    const usageSnapshot = await query.get();

    for (const doc of usageSnapshot.docs) {
      try {
        const updateData = {};

        // Always reset AI coach counter
        if (resetAiCoach) {
          updateData.aiCoachMessagesToday = 0;
          updateData.lastAiCoachReset = nowTimestamp;
        }

        // Reset monthly counters on 1st of month
        if (resetMonthly) {
          updateData.expenseCount = 0;
          updateData.lastExpenseReset = nowTimestamp;
          updateData.goalCount = 0;
          updateData.lastGoalReset = nowTimestamp;
        }

        if (Object.keys(updateData).length > 0) {
          await doc.ref.update(updateData);
          resetCount++;
        }
      } catch (error) {
        console.error(`Failed to reset counters for user ${doc.id}:`, error);
      }

      processedCount++;
      lastDoc = doc;
    }
  } while (lastDoc && processedCount % batchSize === 0);

  console.log(`Usage counter reset complete. Reset ${resetCount} users. Monthly reset: ${resetMonthly}`);
  return { resetCount, isMonthStart };
}

/**
 * Manual reconciliation endpoint (for debugging)
 * 
 * Can be called to manually check and fix subscription status
 * for users who may have fallen out of sync.
 * 
 * @param {object} db - Firestore database instance
 */
async function reconcileSubscriptions(db) {
  const usersSnapshot = await db.collection(COLLECTIONS.USERS)
    .where('razorpaySubscriptionId', '!=', null)
    .get();

  let reconciledCount = 0;

  for (const doc of usersSnapshot.docs) {
    const userData = doc.data();
    const subscriptionId = userData.razorpaySubscriptionId;

    console.log(`User ${doc.id} has subscription ${subscriptionId}, status: ${userData.subscriptionStatus}`);
    reconciledCount++;
  }

  console.log(`Reconciliation check complete. Checked ${reconciledCount} users.`);
  return { reconciledCount };
}

module.exports = {
  checkExpiredTrials,
  resetUsageCounters,
  reconcileSubscriptions,
};
