// Vercel Serverless Function — creates a one-time Razorpay Order at a
// server-fixed price. The client can never influence the amount charged;
// it only picks which tier/billing cycle it wants, and the price is looked
// up here from PRICES below.

const https = require('https');

const KEY_ID     = process.env.RAZORPAY_KEY_ID;
const KEY_SECRET = process.env.RAZORPAY_KEY_SECRET;

// Amounts in INR paise. Keep in sync with SubscriptionTier prices in
// flutter_app/lib/features/premium/providers/premium_provider.dart.
const PRICES = {
  premium: { monthly: 49900, yearly: 399900 },
  pro:     { monthly: 99900, yearly: 799900 },
};

module.exports = async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });

  const { tierId, billingCycle, userId, userEmail, userName } = req.body;
  const cycle = billingCycle === 'yearly' ? 'yearly' : 'monthly';
  const amount = PRICES[tierId] && PRICES[tierId][cycle];

  if (!amount) {
    return res.status(400).json({ error: `Unknown tier/cycle: ${tierId}/${cycle}` });
  }

  if (!KEY_ID || !KEY_SECRET) {
    return res.status(500).json({ error: 'Payment not configured' });
  }

  // tierId/billingCycle are stored in the order's own notes on Razorpay's
  // side. verify-payment.js reads them back from there (not from anything
  // the client sends at verification time) as the source of truth for what
  // was actually purchased.
  const orderData = JSON.stringify({
    amount,
    currency: 'INR',
    receipt: `${tierId}_${cycle}_${(userId || 'anon').slice(0, 20)}_${Date.now()}`,
    notes: {
      userId: userId || 'anonymous',
      tierId,
      billingCycle: cycle,
      userEmail: userEmail || '',
      userName: userName || '',
    },
  });

  const auth = Buffer.from(`${KEY_ID}:${KEY_SECRET}`).toString('base64');

  return new Promise((resolve) => {
    const options = {
      hostname: 'api.razorpay.com',
      path: '/v1/orders',
      method: 'POST',
      headers: {
        'Authorization':  `Basic ${auth}`,
        'Content-Type':   'application/json',
        'Content-Length': Buffer.byteLength(orderData),
      },
    };

    const rzpReq = https.request(options, (rzpRes) => {
      let body = '';
      rzpRes.on('data', (chunk) => (body += chunk));
      rzpRes.on('end', () => {
        try {
          const data = JSON.parse(body);
          if (rzpRes.statusCode === 200) {
            res.status(200).json({
              orderId:  data.id,
              amount:   data.amount,
              currency: data.currency,
              keyId:    KEY_ID,
              tierId,
              billingCycle: cycle,
            });
          } else {
            console.error('[CreateOrder] Razorpay error:', rzpRes.statusCode, body);
            res.status(rzpRes.statusCode).json({
              error: data.error?.description || 'Order creation failed',
            });
          }
        } catch {
          res.status(500).json({ error: 'Invalid response from payment gateway' });
        }
        resolve();
      });
    });

    rzpReq.on('error', () => {
      res.status(500).json({ error: 'Payment gateway unreachable' });
      resolve();
    });

    rzpReq.write(orderData);
    rzpReq.end();
  });
};
