/**
 * Goal Card PNG Generator
 * Generates branded 1080x1080 (square) and 1080x1920 (stories) PNG cards
 * summarizing a user's monthly savings achievement.
 */

const { createCanvas, registerFont } = require('canvas');
const admin = require('firebase-admin');

const BRAND = {
  orange: '#FB5113',
  blue: '#3688FB',
  dark: '#030712',
  light: '#F9FAFB',
};

/**
 * Draw a rounded rectangle path
 */
function roundRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.lineTo(x + w - r, y);
  ctx.arcTo(x + w, y, x + w, y + r, r);
  ctx.lineTo(x + w, y + h - r);
  ctx.arcTo(x + w, y + h, x + w - r, y + h, r);
  ctx.lineTo(x + r, y + h);
  ctx.arcTo(x, y + h, x, y + h - r, r);
  ctx.lineTo(x, y + r);
  ctx.arcTo(x, y, x + r, y, r);
  ctx.closePath();
}

/**
 * Draw gradient background
 */
function drawBackground(ctx, width, height) {
  // Dark base
  ctx.fillStyle = BRAND.dark;
  ctx.fillRect(0, 0, width, height);

  // Gradient overlay top-left to bottom-right
  const grad = ctx.createLinearGradient(0, 0, width, height);
  grad.addColorStop(0, 'rgba(251,81,19,0.15)');
  grad.addColorStop(1, 'rgba(54,136,251,0.15)');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, width, height);
}

/**
 * Draw decorative accent circle
 */
function drawAccent(ctx, width, height) {
  const grad = ctx.createRadialGradient(
    width * 0.85, height * 0.15, 0,
    width * 0.85, height * 0.15, width * 0.45,
  );
  grad.addColorStop(0, 'rgba(251,81,19,0.25)');
  grad.addColorStop(0.5, 'rgba(54,136,251,0.1)');
  grad.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.fillStyle = grad;
  ctx.fillRect(0, 0, width, height);
}

/**
 * Draw AMT logo text badge
 */
function drawLogo(ctx, x, y) {
  // Orange pill background
  const badgeW = 120;
  const badgeH = 36;
  const grad = ctx.createLinearGradient(x, y, x + badgeW, y);
  grad.addColorStop(0, BRAND.orange);
  grad.addColorStop(1, BRAND.blue);
  ctx.fillStyle = grad;
  roundRect(ctx, x, y, badgeW, badgeH, 18);
  ctx.fill();

  ctx.fillStyle = BRAND.light;
  ctx.font = 'bold 18px sans-serif';
  ctx.textAlign = 'center';
  ctx.fillText('AMT', x + badgeW / 2, y + 24);
}

/**
 * Build the card canvas
 */
function buildCard(data, width, height) {
  const canvas = createCanvas(width, height);
  const ctx = canvas.getContext('2d');
  const pad = Math.round(width * 0.09);

  drawBackground(ctx, width, height);
  drawAccent(ctx, width, height);

  // --- Content area ---
  const centerY = height / 2;

  // Emoji celebration
  ctx.font = `${Math.round(width * 0.1)}px sans-serif`;
  ctx.textAlign = 'center';
  ctx.fillText('🎉', width / 2, centerY - Math.round(height * 0.22));

  // Main headline
  const headlineSize = Math.round(width * 0.072);
  ctx.font = `bold ${headlineSize}px sans-serif`;
  ctx.fillStyle = BRAND.light;
  ctx.textAlign = 'center';

  const amountText = `I saved ₹${Number(data.savedAmount).toLocaleString('en-IN')}`;
  ctx.fillText(amountText, width / 2, centerY - Math.round(height * 0.1));

  const monthText = `in ${data.month}`;
  ctx.font = `${Math.round(headlineSize * 0.85)}px sans-serif`;
  ctx.fillStyle = 'rgba(249,250,251,0.75)';
  ctx.fillText(monthText, width / 2, centerY - Math.round(height * 0.04));

  // Brand gradient divider
  const divW = width - pad * 2;
  const divY = centerY + Math.round(height * 0.03);
  const divGrad = ctx.createLinearGradient(pad, divY, pad + divW, divY);
  divGrad.addColorStop(0, BRAND.orange);
  divGrad.addColorStop(1, BRAND.blue);
  ctx.fillStyle = divGrad;
  ctx.fillRect(pad, divY, divW, 3);

  // Sub-line: top saving category
  if (data.topCategory && data.topSaving) {
    const subSize = Math.round(width * 0.042);
    ctx.font = `${subSize}px sans-serif`;
    ctx.fillStyle = 'rgba(249,250,251,0.7)';
    ctx.textAlign = 'center';
    ctx.fillText(`My top saving: ${data.topCategory}`, width / 2, centerY + Math.round(height * 0.1));
    ctx.fillStyle = BRAND.orange;
    ctx.font = `bold ${subSize}px sans-serif`;
    ctx.fillText(`₹${Number(data.topSaving).toLocaleString('en-IN')} under budget`, width / 2, centerY + Math.round(height * 0.155));
  }

  // Logo badge
  drawLogo(ctx, pad, Math.round(height * 0.06));

  // Footer
  const footerY = height - Math.round(height * 0.06);
  ctx.font = `${Math.round(width * 0.032)}px sans-serif`;
  ctx.fillStyle = 'rgba(249,250,251,0.45)';
  ctx.textAlign = 'center';
  ctx.fillText('Advanced Money Tracker  •  amt.app', width / 2, footerY);

  return canvas;
}

/**
 * generateGoalCard - Firebase callable function
 *
 * Request: { userId, month } where month is "YYYY-MM"
 * Response: { squareUrl, storyUrl, caption }
 */
async function generateGoalCard(data, context) {
  const { userId, month } = data;

  if (!userId || !month) {
    throw new Error('userId and month are required');
  }

  // Fetch user's monthly summary from Firestore
  const db = admin.firestore();
  const summaryRef = db.doc(`users/${userId}/monthlySummaries/${month}`);
  const summarySnap = await summaryRef.get();

  let savedAmount = 0;
  let topCategory = null;
  let topSaving = null;
  let monthLabel = month;

  if (summarySnap.exists) {
    const summary = summarySnap.data();
    savedAmount = summary.totalSaved || summary.savedAmount || 0;
    topCategory = summary.topCategory || null;
    topSaving = summary.topSaving || null;
    // Format month label e.g. "May 2026"
    const d = new Date(`${month}-01`);
    monthLabel = d.toLocaleString('en-IN', { month: 'long', year: 'numeric' });
  }

  const cardData = { savedAmount, month: monthLabel, topCategory, topSaving };

  // Generate both sizes
  const squareCanvas = buildCard(cardData, 1080, 1080);
  const storyCanvas = buildCard(cardData, 1080, 1920);

  const bucket = admin.storage().bucket();
  const squarePath = `goalCards/${userId}/${month}-square.png`;
  const storyPath = `goalCards/${userId}/${month}-story.png`;

  async function uploadCanvas(canvas, storagePath) {
    const buffer = canvas.toBuffer('image/png');
    const file = bucket.file(storagePath);
    await file.save(buffer, { contentType: 'image/png', resumable: false });
    await file.makePublic();
    return `https://storage.googleapis.com/${bucket.name}/${storagePath}`;
  }

  const [squareUrl, storyUrl] = await Promise.all([
    uploadCanvas(squareCanvas, squarePath),
    uploadCanvas(storyCanvas, storyPath),
  ]);

  const caption = `I saved ₹${Number(savedAmount).toLocaleString('en-IN')} in ${monthLabel} with @AdvancedMoneyTracker 🎉 Try it free: amt.app`;

  return { squareUrl, storyUrl, caption };
}

module.exports = { generateGoalCard };
