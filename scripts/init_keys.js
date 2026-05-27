const admin = require('firebase-admin');

// Initialize with default credentials (your local firebase login)
admin.initializeApp({
  projectId: 'advanced-money-tracker'
});

const db = admin.firestore();

async function setup() {
  console.log('--- Initializing AI Key Rotation ---');

  const data = {
    keys: [
      'AIzaSyCJ1cnlysYEkISXYdphsKMX4ekYbrR23tc' // Your first key
      // You can add more keys here later!
    ],
    updatedAt: admin.firestore.FieldValue.serverTimestamp()
  };

  try {
    await db.collection('system_config').doc('ai_keys').set(data);
    console.log('✅ Success! system_config/ai_keys created in Firestore.');
    console.log('You can now add more keys to this list directly in the Firebase Console.');
  } catch (error) {
    console.error('❌ Error:', error.message);
    console.log('\nMake sure you are logged in to Firebase CLI: run "firebase login"');
  }
}

setup();
