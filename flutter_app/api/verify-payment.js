const https = require('https');
const crypto = require('crypto');

const RAZORPAY_KEY_ID = process.env.RAZORPAY_KEY_ID;
const RAZORPAY_KEY_SECRET = process.env.RAZORPAY_KEY_SECRET;

const DURATION_DAYS = { monthly: 30, yearly: 365 };
const AI_DAILY_LIMIT = { premium: 20, pro: 999 };

// Server-fixed prices in INR paise — the independent source of truth this
// endpoint checks the order against. Don't rely solely on "order.amount ==
// payment.amount" (that only proves internal consistency, not that the
// amount was ever correct) — some other order-creation path could have been
// tricked into creating a cheap order in the first place. Keep in sync with
// create-order.js and functions/index.js's RAZORPAY_PRICES_PAISE.
const EXPECTED_PRICE_PAISE = {
  premium: { monthly: 49900, yearly: 399900 },
  pro: { monthly: 99900, yearly: 799900 },
};

module.exports = async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });

  const { paymentId, orderId, signature, userId } = req.body;

  if (!paymentId || !orderId || !signature || !userId) {
    return res.status(400).json({ error: 'Missing required fields' });
  }

  if (!RAZORPAY_KEY_SECRET) {
    return res.status(500).json({ error: 'Payment not configured' });
  }

  try {
    // Step 1: Verify HMAC-SHA256 signature
    const expectedSig = crypto
      .createHmac('sha256', RAZORPAY_KEY_SECRET)
      .update(`${orderId}|${paymentId}`)
      .digest('hex');

    if (signature !== expectedSig) {
      return res.status(400).json({ error: 'Invalid payment signature', verified: false });
    }

    // Step 2: Fetch the ORDER from Razorpay — this is the authoritative
    // record of what was actually purchased (tierId/billingCycle live in
    // its notes, set by create-order.js, never touched by the client). We
    // never trust a tierId the client sends at verification time.
    const order = await razorpayGet(`/v1/orders/${orderId}`);
    if (!order || !order.notes || !order.notes.tierId) {
      return res.status(400).json({ error: 'Order not found', verified: false });
    }
    if (order.notes.userId !== userId) {
      return res.status(400).json({ error: 'Order does not belong to this user', verified: false });
    }

    const tierId = order.notes.tierId;
    const billingCycle = order.notes.billingCycle === 'yearly' ? 'yearly' : 'monthly';
    if (!AI_DAILY_LIMIT[tierId]) {
      return res.status(400).json({ error: 'Order has no valid tier', verified: false });
    }

    // Independent price check: whatever created this order, the amount must
    // match the real price for this tier/cycle — not just be internally
    // consistent with the payment.
    const expectedAmount = EXPECTED_PRICE_PAISE[tierId] && EXPECTED_PRICE_PAISE[tierId][billingCycle];
    if (!expectedAmount || order.amount !== expectedAmount) {
      console.error(`[VerifyPayment] Amount mismatch for order ${orderId}: got ${order.amount}, expected ${expectedAmount} for ${tierId}/${billingCycle}`);
      return res.status(400).json({ error: 'Order amount does not match the expected price', verified: false });
    }

    // Step 3: Fetch the payment and confirm it's captured, for this exact
    // order, at the order's own (server-fixed) amount.
    const payment = await razorpayGet(`/v1/payments/${paymentId}`);

    if (!payment || payment.status !== 'captured') {
      return res.status(400).json({
        error: `Payment not captured (status: ${payment?.status})`,
        verified: false,
      });
    }

    if (payment.order_id !== orderId || payment.amount !== order.amount) {
      return res.status(400).json({ error: 'Payment does not match order', verified: false });
    }

    // Step 4: Grant tier via Admin SDK — bypasses firestore.rules, which
    // deliberately blocks clients from writing these fields directly.
    const admin = require('firebase-admin');

    if (admin.apps.length === 0) {
      const serviceAccount = process.env.FIREBASE_SERVICE_ACCOUNT_KEY;
      if (!serviceAccount) {
        return res.status(500).json({ error: 'Server configuration error', verified: false });
      }
      admin.initializeApp({
        credential: admin.credential.cert(JSON.parse(serviceAccount)),
      });
    }

    const db = admin.firestore();
    const now = Date.now();
    const expiresAt = now + DURATION_DAYS[billingCycle] * 24 * 60 * 60 * 1000;

    const updates = {
      tier: tierId,
      aiDailyLimit: AI_DAILY_LIMIT[tierId],
      smartAdvisor: true,
      planExpiresAt: expiresAt,
      paymentStatus: 'captured',
      paymentId: paymentId,
      lastUpgradeAt: admin.firestore.FieldValue.serverTimestamp(),
    };

    await db.collection('users').doc(userId).update(updates);

    // Record activity log
    await db.collection('activity_logs').add({
      userId: userId,
      userName: req.body.userName || 'User',
      action: 'upgraded',
      entityType: 'subscription',
      entityName: tierId.toUpperCase(),
      timestamp: now,
      workspaceId: userId,
      details: { method: 'verify-payment', paymentId: paymentId, billingCycle },
    });

    console.log(`[VerifyPayment] User ${userId} upgraded to ${tierId} (${billingCycle}), payment ${paymentId}`);
    return res.status(200).json({ verified: true, tier: tierId, expiresAt });
  } catch (err) {
    console.error('[VerifyPayment] Error:', err);
    return res.status(500).json({ error: 'Verification failed. Please contact support.', verified: false });
  }
};

function razorpayGet(path) {
  return new Promise((resolve, reject) => {
    const auth = Buffer.from(`${RAZORPAY_KEY_ID}:${RAZORPAY_KEY_SECRET}`).toString('base64');

    const options = {
      hostname: 'api.razorpay.com',
      path: path,
      method: 'GET',
      headers: {
        'Authorization': `Basic ${auth}`,
      },
    };

    const reqHttps = https.request(options, (rzpRes) => {
      let body = '';
      rzpRes.on('data', (chunk) => (body += chunk));
      rzpRes.on('end', () => {
        try {
          resolve(JSON.parse(body));
        } catch {
          reject(new Error('Invalid response from Razorpay'));
        }
      });
    });

    reqHttps.on('error', reject);
    reqHttps.end();
  });
}
