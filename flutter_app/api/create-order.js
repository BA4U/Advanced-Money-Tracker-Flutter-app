// Vercel Serverless Function — creates a Razorpay order server-side
// Deployed at: https://your-app.vercel.app/api/create-order
// Called by Flutter before opening Razorpay checkout (required for live payments)

const https = require('https');

const KEY_ID     = process.env.RAZORPAY_KEY_ID;
const KEY_SECRET = process.env.RAZORPAY_KEY_SECRET;

module.exports = async (req, res) => {
  // CORS — allow Flutter web + mobile to call this
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

  if (req.method === 'OPTIONS') return res.status(200).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'Method not allowed' });

  const { amount, tierId, userId } = req.body;

  if (!amount || amount <= 0) {
    return res.status(400).json({ error: 'Invalid amount' });
  }

  if (!KEY_ID || !KEY_SECRET) {
    return res.status(500).json({ error: 'Payment not configured' });
  }

  const orderData = JSON.stringify({
    amount: Math.round(amount),
    currency: 'INR',
    receipt: `rcpt_${userId || 'anon'}_${Date.now()}`,
    notes: { userId: userId || 'anonymous', tierId: tierId || 'premium' },
  });

  const auth = Buffer.from(`${KEY_ID}:${KEY_SECRET}`).toString('base64');

  return new Promise((resolve) => {
    const options = {
      hostname: 'api.razorpay.com',
      path: '/v1/orders',
      method: 'POST',
      headers: {
        'Authorization': `Basic ${auth}`,
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(orderData),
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
              orderId: data.id,
              amount: data.amount,
              currency: data.currency,
              userId: userId || 'anonymous',
              tierId: tierId || 'premium',
            });
          } else {
            console.error('[CreateOrder] Razorpay error:', rzpRes.statusCode, body);
            res.status(rzpRes.statusCode).json({ error: data.error?.description || 'Order creation failed' });
          }
        } catch {
          res.status(500).json({ error: 'Invalid response from payment gateway' });
        }
        resolve();
      });
    });

    rzpReq.on('error', (e) => {
      res.status(500).json({ error: 'Payment gateway unreachable' });
      resolve();
    });

    rzpReq.write(orderData);
    rzpReq.end();
  });
};
