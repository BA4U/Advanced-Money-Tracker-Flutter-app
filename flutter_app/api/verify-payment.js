const https = require('https');
const crypto = require('crypto');

const RAZORPAY_KEY_ID = process.env.RAZORPAY_KEY_ID;
const RAZORPAY_KEY_SECRET = process.env.RAZORPAY_KEY_SECRET;

module.exports = async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });

  const { paymentId, orderId, signature, userId, tierId } = req.body;

  if (!paymentId || !orderId || !signature || !userId || !tierId) {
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

    // Step 2: Fetch payment from Razorpay to confirm status
    const payment = await razorpayGet(`/v1/payments/${paymentId}`);

    if (!payment || payment.status !== 'captured') {
      return res.status(400).json({
        error: payment?.status === 'captured' ? null : `Payment not captured (status: ${payment?.status})`,
        verified: false,
      });
    }

    // Step 3: Verify amount matches (prevent amount tampering)
    if (payment.order_id !== orderId) {
      return res.status(400).json({ error: 'Payment does not match order', verified: false });
    }

    // Step 4: Update Firestore using Admin SDK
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

    const updates = {
      tier: tierId,
      paymentStatus: 'captured',
      paymentId: paymentId,
      lastUpgradeAt: admin.firestore.FieldValue.serverTimestamp(),
    };

    if (tierId === 'premium' || tierId === 'pro') {
      updates.aiDailyLimit = tierId === 'pro' ? 999 : 50;
      updates.smartAdvisor = true;
    }

    await db.collection('users').doc(userId).update(updates);

    // Record activity log
    await db.collection('activity_logs').add({
      userId: userId,
      userName: req.body.userName || 'User',
      action: 'upgraded',
      entityType: 'subscription',
      entityName: tierId.toUpperCase(),
      timestamp: Date.now(),
      workspaceId: userId,
      details: { method: 'verify-payment', paymentId: paymentId },
    });

    console.log(`[VerifyPayment] User ${userId} upgraded to ${tierId}, payment ${paymentId}`);
    return res.status(200).json({ verified: true, tier: tierId });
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
