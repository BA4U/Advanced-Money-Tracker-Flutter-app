/**
 * Referral Program
 *
 * Handles referral link generation, tracking, credit application,
 * abuse caps, and conversion notifications.
 *
 * Mechanic:
 *  - Referrer gets Rs99 credit when referred friend makes first paid subscription
 *  - Referee gets Rs99 credit on their first paid month
 *  - Max 10 referral credits applied per user per month
 */

const admin = require('firebase-admin');

const COLLECTIONS = {
  USERS: 'users',
  REFERRALS: 'referrals',
  REFERRAL_CREDITS: 'referral_credits',
};

const CREDIT_AMOUNT = 99;          // Rs99 per successful referral
const MAX_CREDITS_PER_MONTH = 10;  // Abuse cap

/**
 * Generate (or retrieve existing) referral code for a user.
 * The referral code is the user's uid — simple and collision-free.
 *
 * @param {string} uid
 * @param {object} db
 * @returns {{ referralCode: string, referralUrl: string }}
 */
async function getReferralCode(uid, db) {
  const userRef = db.collection(COLLECTIONS.USERS).doc(uid);
  const userDoc = await userRef.get();

  let referralCode = uid;

  if (userDoc.exists) {
    const data = userDoc.data();
    if (!data.referralCode) {
      // Backfill referralCode field for existing users
      await userRef.update({ referralCode: uid });
    } else {
      referralCode = data.referralCode;
    }
  }

  const referralUrl =
    `https://amt.app/r/${referralCode}` +
    `?utm_source=referral&utm_medium=app&utm_campaign=july2026`;

  return { referralCode, referralUrl };
}

/**
 * Record a referral signup.
 * Called when a new user signs up via a referral link.
 *
 * @param {string} refereeUid   - the new user who signed up
 * @param {string} referrerId   - uid extracted from the referral link
 * @param {object} refereeInfo  - { email, displayName }
 * @param {object} db
 */
async function recordReferralSignup(refereeUid, referrerId, refereeInfo, db) {
  if (refereeUid === referrerId) {
    // Prevent self-referral
    console.warn(`Self-referral attempt by user ${refereeUid}, ignoring`);
    return { success: false, reason: 'self_referral' };
  }

  // Ensure the referrer actually exists
  const referrerDoc = await db.collection(COLLECTIONS.USERS).doc(referrerId).get();
  if (!referrerDoc.exists) {
    console.warn(`Referrer ${referrerId} does not exist`);
    return { success: false, reason: 'referrer_not_found' };
  }

  // Check whether this referee already has a referral record (prevent double-signup abuse)
  const existingSnapshot = await db
    .collection(COLLECTIONS.REFERRALS)
    .where('refereeId', '==', refereeUid)
    .limit(1)
    .get();

  if (!existingSnapshot.empty) {
    console.log(`Referral already recorded for user ${refereeUid}`);
    return { success: false, reason: 'already_referred' };
  }

  // Store on the new user document
  await db.collection(COLLECTIONS.USERS).doc(refereeUid).set(
    { referredBy: referrerId },
    { merge: true }
  );

  // Create referral tracking document
  const referralRef = await db.collection(COLLECTIONS.REFERRALS).add({
    referrerId,
    refereeId: refereeUid,
    refereeEmail: refereeInfo.email || null,
    refereeDisplayName: refereeInfo.displayName || null,
    status: 'pending',
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    convertedAt: null,
    referrerCreditApplied: false,
    refereeCreditApplied: false,
  });

  // Log Analytics event (via server-side, real events should be fired from client)
  console.log(`referral_signup: refereeUid=${refereeUid}, referrerId=${referrerId}`);

  return { success: true, referralId: referralRef.id };
}

/**
 * Process referral conversion on first paid subscription charge.
 *
 * Called from the webhook handler (subscription.charged) when a user's
 * isPremium flag transitions from non-active to active for the first time.
 *
 * @param {string} refereeUid - the user who just paid
 * @param {object} db
 */
async function processReferralConversion(refereeUid, db) {
  // Find the pending referral for this referee
  const snapshot = await db
    .collection(COLLECTIONS.REFERRALS)
    .where('refereeId', '==', refereeUid)
    .where('status', '==', 'pending')
    .limit(1)
    .get();

  if (snapshot.empty) {
    // No pending referral — nothing to do
    return { success: true, converted: false };
  }

  const referralDoc = snapshot.docs[0];
  const referral = referralDoc.data();
  const { referrerId } = referral;

  const batch = db.batch();

  // Mark referral as converted
  batch.update(referralDoc.ref, {
    status: 'converted',
    convertedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  // Apply Rs99 credit to referrer (subject to monthly cap)
  const referrerCreditApplied = await applyReferralCredit(referrerId, referralDoc.id, db, batch);

  // Apply Rs99 credit to referee
  const refereeCreditApplied = await applyReferralCredit(refereeUid, referralDoc.id, db, batch);

  // Update flags on the referral doc
  batch.update(referralDoc.ref, {
    referrerCreditApplied,
    refereeCreditApplied,
  });

  await batch.commit();

  // Send push notification to referrer
  if (referrerCreditApplied) {
    await sendConversionNotification(referrerId, referral.refereeDisplayName || referral.refereeEmail, db);
  }

  // Send email notification to referrer
  if (referrerCreditApplied) {
    await sendConversionEmail(referrerId, referral.refereeDisplayName || referral.refereeEmail, db);
  }

  console.log(
    `referral_converted: refereeUid=${refereeUid}, referrerId=${referrerId}`,
    `referrerCreditApplied=${referrerCreditApplied}, refereeCreditApplied=${refereeCreditApplied}`
  );

  return { success: true, converted: true, referrerCreditApplied, refereeCreditApplied };
}

/**
 * Apply a referral credit to a user, respecting the monthly abuse cap.
 *
 * Adds CREDIT_AMOUNT to the user's pending referral credit balance
 * if they haven't already hit MAX_CREDITS_PER_MONTH this month.
 *
 * Returns true if credit was applied, false if capped.
 *
 * @param {string} uid
 * @param {string} referralId  - for audit trail
 * @param {object} db
 * @param {FirebaseFirestore.WriteBatch} batch
 */
async function applyReferralCredit(uid, referralId, db, batch) {
  const creditRef = db.collection(COLLECTIONS.REFERRAL_CREDITS).doc(uid);
  const creditDoc = await creditRef.get();

  const now = new Date();
  const thisMonth = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`;

  if (!creditDoc.exists) {
    // First credit for this user
    batch.set(creditRef, {
      pendingCredits: CREDIT_AMOUNT,
      lifetimeCreditsEarned: CREDIT_AMOUNT,
      monthlyApplied: { [thisMonth]: 1 },
      creditHistory: [
        {
          referralId,
          amount: CREDIT_AMOUNT,
          month: thisMonth,
          appliedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
      ],
    });
    return true;
  }

  const creditData = creditDoc.data();
  const monthlyApplied = creditData.monthlyApplied || {};
  const thisMonthCount = monthlyApplied[thisMonth] || 0;

  if (thisMonthCount >= MAX_CREDITS_PER_MONTH) {
    console.log(`User ${uid} has hit monthly referral cap (${MAX_CREDITS_PER_MONTH}), skipping credit`);
    return false;
  }

  batch.update(creditRef, {
    pendingCredits: admin.firestore.FieldValue.increment(CREDIT_AMOUNT),
    lifetimeCreditsEarned: admin.firestore.FieldValue.increment(CREDIT_AMOUNT),
    [`monthlyApplied.${thisMonth}`]: admin.firestore.FieldValue.increment(1),
    creditHistory: admin.firestore.FieldValue.arrayUnion({
      referralId,
      amount: CREDIT_AMOUNT,
      month: thisMonth,
      appliedAt: new Date().toISOString(),
    }),
  });

  return true;
}

/**
 * Deduct referral credits from a user's balance before their Razorpay billing.
 *
 * Called by the subscription flow to reduce the chargeable amount.
 * Returns the credit amount that was consumed (0 if none available).
 *
 * @param {string} uid
 * @param {object} db
 * @returns {{ creditConsumed: number }}
 */
async function consumeReferralCredit(uid, db) {
  const creditRef = db.collection(COLLECTIONS.REFERRAL_CREDITS).doc(uid);
  const creditDoc = await creditRef.get();

  if (!creditDoc.exists) {
    return { creditConsumed: 0 };
  }

  const { pendingCredits = 0 } = creditDoc.data();
  if (pendingCredits <= 0) {
    return { creditConsumed: 0 };
  }

  const creditToConsume = Math.min(pendingCredits, CREDIT_AMOUNT);

  await creditRef.update({
    pendingCredits: admin.firestore.FieldValue.increment(-creditToConsume),
    totalCreditConsumed: admin.firestore.FieldValue.increment(creditToConsume),
  });

  return { creditConsumed: creditToConsume };
}

/**
 * Get referral dashboard data for a user.
 *
 * @param {string} uid
 * @param {object} db
 * @returns {{ referralCode, referralUrl, totalReferred, totalConverted, totalEarned, pendingCredits, referrals[] }}
 */
async function getReferralDashboard(uid, db) {
  const [codeResult, referralsSnapshot, creditDoc] = await Promise.all([
    getReferralCode(uid, db),
    db.collection(COLLECTIONS.REFERRALS).where('referrerId', '==', uid).orderBy('createdAt', 'desc').get(),
    db.collection(COLLECTIONS.REFERRAL_CREDITS).doc(uid).get(),
  ]);

  const referrals = referralsSnapshot.docs.map((doc) => {
    const d = doc.data();
    return {
      id: doc.id,
      refereeEmail: d.refereeEmail,
      refereeDisplayName: d.refereeDisplayName,
      status: d.status,
      createdAt: d.createdAt,
      convertedAt: d.convertedAt,
    };
  });

  const totalConverted = referrals.filter((r) => r.status === 'converted').length;
  const creditData = creditDoc.exists ? creditDoc.data() : {};
  const lifetimeCreditsEarned = creditData.lifetimeCreditsEarned || 0;
  const pendingCredits = creditData.pendingCredits || 0;

  return {
    referralCode: codeResult.referralCode,
    referralUrl: codeResult.referralUrl,
    totalReferred: referrals.length,
    totalConverted,
    totalEarned: lifetimeCreditsEarned,
    pendingCredits,
    referrals,
  };
}

/**
 * Send push notification to the referrer when their friend converts.
 *
 * Uses FCM via Firebase Admin if the user has stored an FCM token.
 *
 * @param {string} referrerId
 * @param {string} friendName
 * @param {object} db
 */
async function sendConversionNotification(referrerId, friendName, db) {
  try {
    const userDoc = await db.collection(COLLECTIONS.USERS).doc(referrerId).get();
    if (!userDoc.exists) return;

    const userData = userDoc.data();
    const fcmToken = userData.fcmToken;
    const friendLabel = friendName || 'Your friend';

    const notificationPayload = {
      notification: {
        title: 'Referral bonus earned!',
        body: `${friendLabel} just subscribed! Rs99 credit added to your account.`,
      },
      data: {
        type: 'referral_converted',
        friendName: friendLabel,
        creditAmount: String(CREDIT_AMOUNT),
      },
    };

    if (fcmToken) {
      await admin.messaging().send({ ...notificationPayload, token: fcmToken });
      console.log(`Push notification sent to referrer ${referrerId}`);
    } else {
      console.log(`No FCM token for referrer ${referrerId}, push notification skipped`);
    }
  } catch (error) {
    // Never let notification failures block the credit flow
    console.error(`Failed to send conversion notification to ${referrerId}:`, error.message);
  }
}

/**
 * Send email notification to the referrer when their friend converts.
 *
 * Uses Firebase's email extension (or logs when not configured).
 * In production, wire this to SendGrid / Mailgun / Firebase Extensions.
 *
 * @param {string} referrerId
 * @param {string} friendName
 * @param {object} db
 */
async function sendConversionEmail(referrerId, friendName, db) {
  try {
    const userDoc = await db.collection(COLLECTIONS.USERS).doc(referrerId).get();
    if (!userDoc.exists) return;

    const userData = userDoc.data();
    const email = userData.email;
    const friendLabel = friendName || 'Your friend';

    if (!email) {
      console.log(`No email for referrer ${referrerId}, email notification skipped`);
      return;
    }

    // Log the email that would be sent (seeded for email extension integration)
    const emailPayload = {
      to: email,
      message: {
        subject: `🎉 You earned Rs${CREDIT_AMOUNT} referral credit!`,
        html: `
          <div style="font-family:sans-serif;max-width:480px;margin:0 auto;">
            <h2 style="color:#F2C100;">Referral Bonus Earned!</h2>
            <p>${friendLabel} just subscribed to Advanced Money Tracker Premium!</p>
            <p style="font-size:18px;"><strong>Rs${CREDIT_AMOUNT} credit</strong> has been added to your account.</p>
            <p>Check your referral dashboard to see your progress.</p>
            <hr>
            <p style="font-size:12px;color:#888;">
              Max 10 referral credits applied per month. Credits cannot be cashed out.
            </p>
          </div>
        `,
      },
    };

    // Store email in a subcollection for a Firebase Extension to pick up
    // or log to console for now
    await db.collection('mail').add(emailPayload);
    console.log(`Referral conversion email queued for referrer ${referrerId} at ${email}`);
  } catch (error) {
    console.error(`Failed to queue conversion email for ${referrerId}:`, error.message);
  }
}

module.exports = {
  getReferralCode,
  recordReferralSignup,
  processReferralConversion,
  consumeReferralCredit,
  getReferralDashboard,
  sendConversionNotification,
  sendConversionEmail,
  CREDIT_AMOUNT,
  MAX_CREDITS_PER_MONTH,
};
