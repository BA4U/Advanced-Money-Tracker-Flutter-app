const { execSync } = require('child_process');
const https = require('https');

async function setup() {
  console.log('--- Initializing AI Key Rotation (Token Mode) ---');

  try {
    // 1. Get the access token from your logged-in CLI
    console.log('Fetching access token...');
    const token = execSync('firebase auth:print-access-token').toString().trim();

    const projectId = 'advanced-money-tracker';
    const collection = 'system_config';
    const docId = 'ai_keys';

    // 2. Prepare the Firestore REST API payload
    const data = {
      fields: {
        keys: {
          arrayValue: {
            values: [
              { stringValue: 'AIzaSyCJ1cnlysYEkISXYdphsKMX4ekYbrR23tc' }
            ]
          }
        },
        updatedAt: { timestampValue: new Date().toISOString() }
      }
    };

    const body = JSON.stringify(data);

    const options = {
      hostname: 'firestore.googleapis.com',
      path: `/v1/projects/${projectId}/databases/(default)/documents/${collection}/${docId}`,
      method: 'PATCH', // PATCH with no updateMask creates or overwrites the doc
      headers: {
        'Authorization': `Bearer ${token}`,
        'Content-Type': 'application/json',
        'Content-Length': body.length
      }
    };

    // 3. Send the request
    console.log('Writing to Firestore...');
    const req = https.request(options, (res) => {
      let responseBody = '';
      res.on('data', (chunk) => responseBody += chunk);
      res.on('end', () => {
        if (res.statusCode === 200) {
          console.log('\n✅ Success! system_config/ai_keys is now live in Firestore.');
        } else {
          console.error('\n❌ API Error:', res.statusCode);
          console.log(responseBody);
        }
      });
    });

    req.on('error', (e) => console.error('Request error:', e));
    req.write(body);
    req.end();

  } catch (error) {
    console.error('\n❌ Failed to get token.');
    console.log('Are you sure you ran "firebase login"?');
  }
}

setup();
