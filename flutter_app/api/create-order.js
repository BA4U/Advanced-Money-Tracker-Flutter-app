// Vercel Serverless Function — creates a Razorpay Subscription
// Uses pre-configured monthly plans from Razorpay dashboard
// Returns a hosted short_url the user is redirected to for checkout

const https = require('https');

const KEY_ID     = process.env.RAZORPAY_KEY_ID;
const KEY_SECRET = process.env.RAZORPAY_KEY_SECRET;

// Map tier IDs → Razorpay plan IDs (created in Razorpay dashboard)
const PLAN_IDS = {
  'premium': 'plan_SwNml7GOmkLRlh', // Savvy Plan ₹499/month
  'pro':     'plan_SwNoxpVpdbvdeH', // Pro Plan ₹999/month
};

module.exports = async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });

  const { tierId, userId, userEmail, userName } = req.body;

  const planId = PLAN_IDS[tierId];
  if (!planId) {
    return res.status(400).json({ error: `Unknown tier: ${tierId}` });
  }

  if (!KEY_ID || !KEY_SECRET) {
    return res.status(500).json({ error: 'Payment not configured' });
  }

  const subscriptionData = JSON.stringify({
    plan_id: planId,
    total_count: 12,       // 12 months; Razorpay auto-renews
    quantity: 1,
    customer_notify: 1,    // Razorpay sends email receipts to customer
    notes: {
      userId:   userId   || 'anonymous',
      tierId:   tierId   || 'premium',
      userEmail: userEmail || '',
      userName:  userName  || '',
    },
  });

  const auth = Buffer.from(`${KEY_ID}:${KEY_SECRET}`).toString('base64');

  return new Promise((resolve) => {
    const options = {
      hostname: 'api.razorpay.com',
      path: '/v1/subscriptions',
      method: 'POST',
      headers: {
        'Authorization':  `Basic ${auth}`,
        'Content-Type':   'application/json',
        'Content-Length': Buffer.byteLength(subscriptionData),
      },
    };

    const rzpReq = https.request(options, (rzpRes) => {
      let body = '';
      rzpRes.on('data', (chunk) => body += chunk);
      rzpRes.on('end', () => {
        try {
          const data = JSON.parse(body);
          if (rzpRes.statusCode === 200) {
            const { userId, tierId } = req.body;
            res.status(200).json({
              subscriptionId: data.id,
              shortUrl:       data.short_url,  // hosted checkout page
              tierId:         tierId || 'premium',
              userId:         userId || 'anonymous',
            });
          } else {
            console.error('[Subscription] Razorpay error:', rzpRes.statusCode, body);
            res.status(rzpRes.statusCode).json({
              error: data.error?.description || 'Subscription creation failed',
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

    rzpReq.write(subscriptionData);
    rzpReq.end();
  });
};
