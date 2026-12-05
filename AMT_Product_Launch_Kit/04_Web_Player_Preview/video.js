/**
 * Advanced Money Tracker — Cinematic Motion Graphics Video Engine
 * High-definition 60 FPS Canvas Renderer & Web Audio Synthesizer
 */

(function () {
  'use strict';

  // --- Constants & Config ---
  const TOTAL_DURATION = 33.0; // Seconds
  let isPlaying = false;
  let currentTime = 0;
  let lastTimestamp = 0;
  let isRecording = false;
  let mediaRecorder = null;
  let recordedChunks = [];
  let isVertical = false;

  // Canvas & DOM
  const canvas = document.getElementById('videoCanvas');
  const ctx = canvas.getContext('2d');
  const scrubberTrack = document.getElementById('scrubberTrack');
  const scrubberProgress = document.getElementById('scrubberProgress');
  const timeDisplay = document.getElementById('timeDisplay');
  const playPauseBtn = document.getElementById('playPauseBtn');
  const playIcon = document.getElementById('playIcon');
  const pauseIcon = document.getElementById('pauseIcon');
  const replayBtn = document.getElementById('replayBtn');
  const sceneNameTag = document.getElementById('sceneNameTag');
  const toggleAudioBtn = document.getElementById('toggleAudioBtn');
  const audioIcon = document.getElementById('audioIcon');
  const exportBtn = document.getElementById('exportBtn');
  const exportModal = document.getElementById('exportModal');
  const exportProgressBar = document.getElementById('exportProgressBar');
  const exportStatusText = document.getElementById('exportStatusText');
  const landscapeBtn = document.getElementById('landscapeBtn');
  const verticalBtn = document.getElementById('verticalBtn');
  const viewportContainer = document.getElementById('viewportContainer');
  const fullscreenBtn = document.getElementById('fullscreenBtn');

  // Asset Loading
  const assets = {
    logo: { src: 'assets/logo.png', img: new Image(), loaded: false },
    dashboard: { src: 'assets/dashboard.png', img: new Image(), loaded: false },
    ai_coach: { src: 'assets/ai_coach.jpeg', img: new Image(), loaded: false },
    goals: { src: 'assets/goals.jpeg', img: new Image(), loaded: false },
    workspace: { src: 'assets/workspace.jpeg', img: new Image(), loaded: false },
    transactions: { src: 'assets/transactions.jpeg', img: new Image(), loaded: false },
    report: { src: 'assets/report.jpeg', img: new Image(), loaded: false }
  };

  let loadedCount = 0;
  const totalAssets = Object.keys(assets).length;

  for (const key in assets) {
    assets[key].img.src = assets[key].src;
    assets[key].img.onload = () => {
      assets[key].loaded = true;
      loadedCount++;
      if (loadedCount === totalAssets) {
        requestAnimationFrame(renderCurrentFrame);
        // Check for URL auto-run
        const params = new URLSearchParams(window.location.search);
        if (params.get('export') === '1') {
          setTimeout(startRecording, 600);
        } else if (params.get('autoplay') === '1') {
          setTimeout(play, 400);
        }
      }
    };
  }

  // --- Particles Background ---
  const particles = [];
  const PARTICLE_COUNT = 75;
  for (let i = 0; i < PARTICLE_COUNT; i++) {
    particles.push({
      x: Math.random() * 1920,
      y: Math.random() * 1080,
      radius: Math.random() * 2 + 0.8,
      vx: (Math.random() - 0.5) * 0.4,
      vy: (Math.random() - 0.5) * 0.4,
      alpha: Math.random() * 0.6 + 0.2
    });
  }

  // --- Web Audio Synthesizer (Zero external dependencies) ---
  let audioCtx = null;
  let audioDestination = null;
  let isAudioEnabled = true;
  let nextChordTime = 0;
  let chordIndex = 0;

  // Dm - Bb - C - Dm progression frequencies
  const chords = [
    [146.83, 220.00, 261.63, 349.23], // Dm7
    [116.54, 174.61, 233.08, 293.66], // Bbmaj7
    [130.81, 196.00, 261.63, 329.63], // C7
    [146.83, 220.00, 293.66, 349.23]  // Dm9
  ];

  function initAudio() {
    if (!audioCtx) {
      const AudioContextClass = window.AudioContext || window.webkitAudioContext;
      audioCtx = new AudioContextClass();
      audioDestination = audioCtx.createMediaStreamDestination();
    }
    if (audioCtx.state === 'suspended') {
      audioCtx.resume();
    }
  }

  function playSynthChord(freqs, duration) {
    if (!audioCtx || !isAudioEnabled) return;
    freqs.forEach(freq => {
      const osc = audioCtx.createOscillator();
      const gain = audioCtx.createGain();
      const filter = audioCtx.createBiquadFilter();

      osc.type = 'sawtooth';
      osc.frequency.setValueAtTime(freq, audioCtx.currentTime);

      filter.type = 'lowpass';
      filter.frequency.setValueAtTime(800, audioCtx.currentTime);
      filter.frequency.exponentialRampToValueAtTime(1400, audioCtx.currentTime + 0.6);
      filter.frequency.exponentialRampToValueAtTime(400, audioCtx.currentTime + duration);

      gain.gain.setValueAtTime(0.001, audioCtx.currentTime);
      gain.gain.linearRampToValueAtTime(0.035, audioCtx.currentTime + 0.15);
      gain.gain.exponentialRampToValueAtTime(0.0001, audioCtx.currentTime + duration);

      osc.connect(filter);
      filter.connect(gain);
      gain.connect(audioCtx.destination);
      if (audioDestination) gain.connect(audioDestination);

      osc.start();
      osc.stop(audioCtx.currentTime + duration);
    });
  }

  function playBeep(freq, type = 'sine', duration = 0.15, vol = 0.05) {
    if (!audioCtx || !isAudioEnabled) return;
    const osc = audioCtx.createOscillator();
    const gain = audioCtx.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(freq, audioCtx.currentTime);

    gain.gain.setValueAtTime(vol, audioCtx.currentTime);
    gain.gain.exponentialRampToValueAtTime(0.0001, audioCtx.currentTime + duration);

    osc.connect(gain);
    gain.connect(audioCtx.destination);
    if (audioDestination) gain.connect(audioDestination);

    osc.start();
    osc.stop(audioCtx.currentTime + duration);
  }

  function playWhoosh() {
    if (!audioCtx || !isAudioEnabled) return;
    const osc = audioCtx.createOscillator();
    const gain = audioCtx.createGain();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(120, audioCtx.currentTime);
    osc.frequency.exponentialRampToValueAtTime(450, audioCtx.currentTime + 0.2);
    osc.frequency.exponentialRampToValueAtTime(80, audioCtx.currentTime + 0.45);

    gain.gain.setValueAtTime(0.001, audioCtx.currentTime);
    gain.gain.linearRampToValueAtTime(0.06, audioCtx.currentTime + 0.15);
    gain.gain.exponentialRampToValueAtTime(0.0001, audioCtx.currentTime + 0.45);

    osc.connect(gain);
    gain.connect(audioCtx.destination);
    if (audioDestination) gain.connect(audioDestination);

    osc.start();
    osc.stop(audioCtx.currentTime + 0.5);
  }

  // --- Helper Math & Easing ---
  function easeOutCubic(t) {
    return 1 - Math.pow(1 - t, 3);
  }

  function easeInOutQuad(t) {
    return t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
  }

  function clamp(v, min, max) {
    return Math.max(min, Math.min(max, v));
  }

  function roundRect(ctx, x, y, width, height, radius) {
    ctx.beginPath();
    ctx.moveTo(x + radius, y);
    ctx.lineTo(x + width - radius, y);
    ctx.quadraticCurveTo(x + width, y, x + width, y + radius);
    ctx.lineTo(x + width, y + height - radius);
    ctx.quadraticCurveTo(x + width, y + height, x + width - radius, y + height);
    ctx.lineTo(x + radius, y + height);
    ctx.quadraticCurveTo(x, y + height, x, y + height - radius);
    ctx.lineTo(x, y + radius);
    ctx.quadraticCurveTo(x, y, x + radius, y);
    ctx.closePath();
  }

  // --- Draw Phone Mockup ---
  function drawPhone(ctx, x, y, width, height, img, tiltDeg = 0, scale = 1, opacity = 1) {
    ctx.save();
    ctx.globalAlpha = opacity;
    ctx.translate(x, y);
    ctx.rotate((tiltDeg * Math.PI) / 180);
    ctx.scale(scale, scale);

    const cornerRadius = 38;
    const bezel = 12;

    // Outer Drop Shadow
    ctx.shadowColor = 'rgba(0, 0, 0, 0.75)';
    ctx.shadowBlur = 45;
    ctx.shadowOffsetY = 24;

    // Phone Body (Titanium dark border)
    const bodyGrad = ctx.createLinearGradient(-width / 2, -height / 2, width / 2, height / 2);
    bodyGrad.addColorStop(0, '#2D3748');
    bodyGrad.addColorStop(0.5, '#1A202C');
    bodyGrad.addColorStop(1, '#111827');
    ctx.fillStyle = bodyGrad;
    roundRect(ctx, -width / 2, -height / 2, width, height, cornerRadius);
    ctx.fill();

    // Reset shadow for inner elements
    ctx.shadowColor = 'transparent';

    // Metallic Outer Edge Highlight
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.15)';
    ctx.lineWidth = 1.5;
    roundRect(ctx, -width / 2, -height / 2, width, height, cornerRadius);
    ctx.stroke();

    // Inner Screen Area
    const screenX = -width / 2 + bezel;
    const screenY = -height / 2 + bezel;
    const screenW = width - bezel * 2;
    const screenH = height - bezel * 2;
    const screenRadius = cornerRadius - bezel / 2;

    ctx.save();
    roundRect(ctx, screenX, screenY, screenW, screenH, screenRadius);
    ctx.clip();

    // Screen Background
    ctx.fillStyle = '#0B0F19';
    ctx.fillRect(screenX, screenY, screenW, screenH);

    // Draw Image Inside Phone
    if (img && img.complete) {
      ctx.drawImage(img, screenX, screenY, screenW, screenH);
    }

    // Dynamic Glass Screen Glare Reflection
    const glareGrad = ctx.createLinearGradient(screenX, screenY, screenX + screenW, screenY + screenH * 0.75);
    glareGrad.addColorStop(0, 'rgba(255, 255, 255, 0.12)');
    glareGrad.addColorStop(0.35, 'rgba(255, 255, 255, 0.03)');
    glareGrad.addColorStop(0.5, 'transparent');
    ctx.fillStyle = glareGrad;
    ctx.fillRect(screenX, screenY, screenW, screenH);

    ctx.restore();

    // Phone Camera Punch Hole & Speaker
    ctx.fillStyle = '#06090F';
    ctx.beginPath();
    ctx.arc(0, -height / 2 + bezel + 12, 5, 0, Math.PI * 2);
    ctx.fill();

    ctx.strokeStyle = 'rgba(255, 255, 255, 0.2)';
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.arc(0, -height / 2 + bezel + 12, 5, 0, Math.PI * 2);
    ctx.stroke();

    ctx.restore();
  }

  // --- Dynamic Floating Metric Card ---
  function drawMetricCard(ctx, x, y, width, height, title, value, subtitle, icon, accentColor = '#00A3FF', alpha = 1) {
    ctx.save();
    ctx.globalAlpha = alpha;
    ctx.translate(x, y);

    // Subtle Card Shadow
    ctx.shadowColor = accentColor;
    ctx.shadowBlur = 24;
    ctx.shadowOffsetY = 6;

    // Card Glass Surface
    ctx.fillStyle = 'rgba(17, 24, 39, 0.88)';
    roundRect(ctx, 0, 0, width, height, 14);
    ctx.fill();

    // Card Glow Border
    ctx.shadowColor = 'transparent';
    ctx.strokeStyle = accentColor;
    ctx.lineWidth = 1.2;
    roundRect(ctx, 0, 0, width, height, 14);
    ctx.stroke();

    // Top Header Icon & Title
    ctx.fillStyle = '#94A3B8';
    ctx.font = '600 12px "Plus Jakarta Sans", sans-serif';
    ctx.fillText(`${icon} ${title.toUpperCase()}`, 16, 26);

    // Metric Value
    ctx.fillStyle = '#FFFFFF';
    ctx.font = '800 24px "Plus Jakarta Sans", sans-serif';
    ctx.fillText(value, 16, 58);

    // Subtitle
    if (subtitle) {
      ctx.fillStyle = accentColor;
      ctx.font = '600 12px "Plus Jakarta Sans", sans-serif';
      ctx.fillText(subtitle, 16, 80);
    }

    ctx.restore();
  }

  // --- Draw Floating Chat Bubble ---
  function drawChatBubble(ctx, x, y, width, height, text, isAi = false, alpha = 1) {
    ctx.save();
    ctx.globalAlpha = alpha;
    ctx.translate(x, y);

    if (isAi) {
      ctx.shadowColor = 'rgba(0, 163, 255, 0.4)';
      ctx.shadowBlur = 18;
      ctx.fillStyle = 'rgba(11, 23, 42, 0.95)';
    } else {
      ctx.shadowColor = 'rgba(0, 0, 0, 0.4)';
      ctx.shadowBlur = 12;
      ctx.fillStyle = 'rgba(30, 41, 59, 0.95)';
    }

    roundRect(ctx, 0, 0, width, height, 14);
    ctx.fill();

    ctx.shadowColor = 'transparent';
    ctx.strokeStyle = isAi ? 'rgba(0, 163, 255, 0.6)' : 'rgba(255, 255, 255, 0.15)';
    ctx.lineWidth = 1.2;
    roundRect(ctx, 0, 0, width, height, 14);
    ctx.stroke();

    // AI Header Badge
    if (isAi) {
      ctx.fillStyle = '#00A3FF';
      ctx.font = '700 11px "Plus Jakarta Sans", sans-serif';
      ctx.fillText('✨ GEMINI AI COACH', 14, 22);
    }

    // Message Body
    ctx.fillStyle = '#F8FAFC';
    ctx.font = '500 13px "Plus Jakarta Sans", sans-serif';

    // Basic word wrap
    const words = text.split(' ');
    let line = '';
    let textY = isAi ? 42 : 28;
    const maxWidth = width - 28;

    for (let n = 0; n < words.length; n++) {
      const testLine = line + words[n] + ' ';
      const metrics = ctx.measureText(testLine);
      if (metrics.width > maxWidth && n > 0) {
        ctx.fillText(line, 14, textY);
        line = words[n] + ' ';
        textY += 20;
      } else {
        line = testLine;
      }
    }
    ctx.fillText(line, 14, textY);

    ctx.restore();
  }

  // --- Main Animation Frame Render ---
  function renderFrame(time) {
    const W = canvas.width;
    const H = canvas.height;

    // 1. Clear & Deep Navy Background
    ctx.fillStyle = '#0B0F19';
    ctx.fillRect(0, 0, W, H);

    // 2. Radial Vignette & Subtle Azure Glow
    const bgGlow = ctx.createRadialGradient(W / 2, H / 2, 50, W / 2, H / 2, W * 0.7);
    bgGlow.addColorStop(0, 'rgba(0, 163, 255, 0.14)');
    bgGlow.addColorStop(0.5, 'rgba(16, 185, 129, 0.05)');
    bgGlow.addColorStop(1, 'rgba(6, 9, 15, 0.95)');
    ctx.fillStyle = bgGlow;
    ctx.fillRect(0, 0, W, H);

    // 3. Ambient Floating Particles
    ctx.fillStyle = 'rgba(255, 255, 255, 0.6)';
    particles.forEach(p => {
      ctx.save();
      ctx.globalAlpha = p.alpha * (0.5 + 0.5 * Math.sin(time + p.x));
      ctx.beginPath();
      ctx.arc(p.x, p.y, p.radius, 0, Math.PI * 2);
      ctx.fill();
      ctx.restore();
    });

    // Sub-bass audio trigger tracker
    const currentChordStep = Math.floor(time / 4.0);
    if (isPlaying && currentChordStep !== chordIndex) {
      chordIndex = currentChordStep;
      playSynthChord(chords[chordIndex % chords.length], 3.8);
    }

    // ==========================================
    // SCENE ROUTING (0.0s – 33.0s)
    // ==========================================

    if (time < 5.0) {
      // ----------------------------------------
      // SCENE 1: HOOK & IDENTITY (0.0s – 5.0s)
      // ----------------------------------------
      sceneNameTag.textContent = 'SCENE 1: HOOK & IDENTITY';

      const t1 = clamp(time / 2.0, 0, 1);
      const ease1 = easeOutCubic(t1);

      // Kinetic Heading 1
      ctx.save();
      ctx.fillStyle = '#F8FAFC';
      ctx.textAlign = 'center';
      ctx.font = `800 ${isVertical ? '54px' : '72px'} "Plus Jakarta Sans", sans-serif`;
      ctx.letterSpacing = '2px';
      ctx.globalAlpha = ease1;
      ctx.fillText('YOUR MONEY.', W / 2, H / 2 - 80 + (1 - ease1) * 30);
      ctx.restore();

      // Kinetic Heading 2 ("DESERVES CLARITY.")
      if (time > 1.2) {
        const t2 = clamp((time - 1.2) / 1.5, 0, 1);
        const ease2 = easeOutCubic(t2);

        // Glowing Azure Laser Line
        ctx.save();
        ctx.shadowColor = '#00A3FF';
        ctx.shadowBlur = 24;
        ctx.strokeStyle = '#00A3FF';
        ctx.lineWidth = 3;
        const lineW = (isVertical ? 320 : 540) * ease2;
        ctx.beginPath();
        ctx.moveTo(W / 2 - lineW / 2, H / 2 - 35);
        ctx.lineTo(W / 2 + lineW / 2, H / 2 - 35);
        ctx.stroke();
        ctx.restore();

        // Text
        ctx.save();
        ctx.fillStyle = '#00A3FF';
        ctx.textAlign = 'center';
        ctx.font = `800 ${isVertical ? '48px' : '68px'} "Plus Jakarta Sans", sans-serif`;
        ctx.shadowColor = 'rgba(0, 163, 255, 0.5)';
        ctx.shadowBlur = 20;
        ctx.globalAlpha = ease2;
        ctx.fillText('DESERVES CLARITY.', W / 2, H / 2 + 40 + (1 - ease2) * 20);
        ctx.restore();
      }

      // Tagline Reveal
      if (time > 2.8) {
        const t3 = clamp((time - 2.8) / 1.2, 0, 1);
        ctx.save();
        ctx.globalAlpha = easeOutCubic(t3);
        ctx.fillStyle = '#94A3B8';
        ctx.textAlign = 'center';
        ctx.font = '600 22px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Sophisticated, AI-Powered Wealth Management.', W / 2, H / 2 + 110);
        ctx.restore();
      }

    } else if (time < 11.5) {
      // ----------------------------------------
      // SCENE 2: DASHBOARD & TRACKING (5.0s – 11.5s)
      // ----------------------------------------
      sceneNameTag.textContent = 'SCENE 2: REAL-TIME TRACKING';

      const st = time - 5.0;
      const easeIntro = easeOutCubic(clamp(st / 1.2, 0, 1));

      // Section Titles (Left or Top depending on aspect)
      ctx.save();
      ctx.globalAlpha = easeIntro;
      if (!isVertical) {
        ctx.textAlign = 'left';
        ctx.fillStyle = '#00A3FF';
        ctx.font = '700 14px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('● REAL-TIME ENGINE', 140, 260);

        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 48px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Instant Financial', 140, 320);
        ctx.fillText('Clarity.', 140, 375);

        ctx.fillStyle = '#94A3B8';
        ctx.font = '500 18px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Track every dollar, category limit,', 140, 425);
        ctx.fillText('and cash flow in real-time.', 140, 455);
      } else {
        ctx.textAlign = 'center';
        ctx.fillStyle = '#00A3FF';
        ctx.font = '700 13px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('● REAL-TIME ENGINE', W / 2, 140);
        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 38px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Instant Financial Clarity', W / 2, 190);
      }
      ctx.restore();

      // Phone Motion & Tilt
      const phoneX = isVertical ? W / 2 : W * 0.65;
      const phoneY = (isVertical ? H * 0.58 : H * 0.52) + Math.sin(time * 1.5) * 6;
      const phoneW = isVertical ? 380 : 420;
      const phoneH = isVertical ? 820 : 880;
      const tilt = -4 * (1 - clamp(st / 2, 0, 1));

      drawPhone(ctx, phoneX, phoneY, phoneW, phoneH, assets.dashboard.img, tilt, 0.95 + easeIntro * 0.05, easeIntro);

      // Metric Ticker Cards Hovering Alongside Phone
      if (st > 0.8) {
        const cardAlpha = easeOutCubic(clamp((st - 0.8) / 0.8, 0, 1));

        // Animated Balance Count-Up
        const countProgress = clamp((st - 0.8) / 2.0, 0, 1);
        const currentBalance = (12450.00 * easeOutCubic(countProgress)).toLocaleString('en-US', {
          minimumFractionDigits: 2,
          maximumFractionDigits: 2
        });

        const cardX = isVertical ? 30 : 140;
        const cardY = isVertical ? H - 280 : 540;

        drawMetricCard(
          ctx,
          cardX,
          cardY,
          isVertical ? W - 60 : 320,
          95,
          'Total Net Balance',
          `$${currentBalance}`,
          '▲ +18.4% this month',
          '💳',
          '#00A3FF',
          cardAlpha
        );
      }

      // Income vs Expense Badge
      if (st > 1.8) {
        const badgeAlpha = easeOutCubic(clamp((st - 1.8) / 0.8, 0, 1));
        const badgeX = isVertical ? 30 : 140;
        const badgeY = isVertical ? H - 165 : 660;

        drawMetricCard(
          ctx,
          badgeX,
          badgeY,
          isVertical ? W - 60 : 320,
          90,
          'Monthly Cash Flow',
          '+$6,800.00 Income',
          'Spent $2,430.00 (Safe Budget)',
          '📈',
          '#10B981',
          badgeAlpha
        );
      }

    } else if (time < 18.0) {
      // ----------------------------------------
      // SCENE 3: AI COACH POWERED BY GEMINI (11.5s – 18.0s)
      // ----------------------------------------
      sceneNameTag.textContent = 'SCENE 3: AI FINANCIAL COACH';

      const st = time - 11.5;
      const easeIntro = easeOutCubic(clamp(st / 1.0, 0, 1));

      // Titles
      ctx.save();
      ctx.globalAlpha = easeIntro;
      if (!isVertical) {
        ctx.textAlign = 'left';
        ctx.fillStyle = '#00A3FF';
        ctx.font = '700 14px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('● POWERED BY GOOGLE GEMINI', 140, 240);

        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 48px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Your Personal', 140, 300);
        ctx.fillText('AI Coach.', 140, 355);

        ctx.fillStyle = '#94A3B8';
        ctx.font = '500 18px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Intelligent feedback that actively', 140, 405);
        ctx.fillText('helps you save and build wealth.', 140, 435);
      } else {
        ctx.textAlign = 'center';
        ctx.fillStyle = '#00A3FF';
        ctx.font = '700 13px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('● POWERED BY GOOGLE GEMINI', W / 2, 130);
        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 38px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Your Personal AI Coach', W / 2, 180);
      }
      ctx.restore();

      // Central Phone (AI Coach Screen)
      const phoneX = isVertical ? W / 2 : W * 0.65;
      const phoneY = (isVertical ? H * 0.58 : H * 0.52) + Math.sin(time * 1.5) * 5;
      const phoneW = isVertical ? 380 : 420;
      const phoneH = isVertical ? 820 : 880;

      drawPhone(ctx, phoneX, phoneY, phoneW, phoneH, assets.ai_coach.img, 0, 1.0, easeIntro);

      // Floating Dialogue Bubbles
      if (st > 0.8) {
        const b1Alpha = easeOutCubic(clamp((st - 0.8) / 0.6, 0, 1));
        const bubbleX = isVertical ? 35 : 140;
        const bubbleY = isVertical ? H - 290 : 500;

        drawChatBubble(
          ctx,
          bubbleX,
          bubbleY,
          isVertical ? W - 70 : 380,
          75,
          'How is my dining budget looking this month?',
          false,
          b1Alpha
        );
      }

      if (st > 2.2) {
        const b2Alpha = easeOutCubic(clamp((st - 2.2) / 0.8, 0, 1));
        const bubbleX = isVertical ? 35 : 140;
        const bubbleY = isVertical ? H - 195 : 600;

        drawChatBubble(
          ctx,
          bubbleX,
          bubbleY,
          isVertical ? W - 70 : 400,
          105,
          'You spent 24% more on weekend dining. Trimming $120 puts your Japan Trip savings on track.',
          true,
          b2Alpha
        );
      }

    } else if (time < 24.5) {
      // ----------------------------------------
      // SCENE 4: GOALS & BUDGET HEALTH (18.0s – 24.5s)
      // ----------------------------------------
      sceneNameTag.textContent = 'SCENE 4: GOALS & BUDGET HEALTH';

      const st = time - 18.0;
      const easeIntro = easeOutCubic(clamp(st / 1.0, 0, 1));

      // Titles
      ctx.save();
      ctx.globalAlpha = easeIntro;
      if (!isVertical) {
        ctx.textAlign = 'left';
        ctx.fillStyle = '#10B981';
        ctx.font = '700 14px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('● TARGET MILESTONES', 140, 240);

        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 48px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Set Goals.', 140, 300);
        ctx.fillText('Crush Limits.', 140, 355);

        ctx.fillStyle = '#94A3B8';
        ctx.font = '500 18px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Visual progress bars and smart feasibility', 140, 405);
        ctx.fillText('predictions for every ambition.', 140, 435);
      } else {
        ctx.textAlign = 'center';
        ctx.fillStyle = '#10B981';
        ctx.font = '700 13px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('● TARGET MILESTONES', W / 2, 130);
        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 38px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Set Goals. Crush Limits.', W / 2, 180);
      }
      ctx.restore();

      // Phone Mockup (Goals Screen)
      const phoneX = isVertical ? W / 2 : W * 0.65;
      const phoneY = (isVertical ? H * 0.58 : H * 0.52) + Math.sin(time * 1.5) * 5;
      const phoneW = isVertical ? 380 : 420;
      const phoneH = isVertical ? 820 : 880;

      drawPhone(ctx, phoneX, phoneY, phoneW, phoneH, assets.goals.img, 0, 1.0, easeIntro);

      // Circular Animated Hologram Progress Ring
      if (st > 0.8) {
        const ringAlpha = easeOutCubic(clamp((st - 0.8) / 0.8, 0, 1));
        const progress = clamp((st - 0.8) / 2.5, 0, 0.78);

        const cardX = isVertical ? 35 : 140;
        const cardY = isVertical ? H - 280 : 510;

        drawMetricCard(
          ctx,
          cardX,
          cardY,
          isVertical ? W - 70 : 360,
          100,
          'Savings Goal Progress',
          `${Math.round(progress * 100)}% Reached`,
          '🎯 Target: $15,000 / $20,000 (Dec 2026)',
          '🏖️',
          '#10B981',
          ringAlpha
        );
      }

      // Budget Progress Bar
      if (st > 1.8) {
        const barAlpha = easeOutCubic(clamp((st - 1.8) / 0.8, 0, 1));
        const cardX = isVertical ? 35 : 140;
        const cardY = isVertical ? H - 160 : 635;

        drawMetricCard(
          ctx,
          cardX,
          cardY,
          isVertical ? W - 70 : 360,
          90,
          'Budget Health',
          'Green Safe Zone',
          'Monthly Spending at 64% of limit',
          '🛡️',
          '#00A3FF',
          barAlpha
        );
      }

    } else if (time < 28.5) {
      // ----------------------------------------
      // SCENE 5: SHARED WORKSPACES & BILLS (24.5s – 28.5s)
      // ----------------------------------------
      sceneNameTag.textContent = 'SCENE 5: SHARED WORKSPACES';

      const st = time - 24.5;
      const easeIntro = easeOutCubic(clamp(st / 0.8, 0, 1));

      // Titles
      ctx.save();
      ctx.globalAlpha = easeIntro;
      if (!isVertical) {
        ctx.textAlign = 'left';
        ctx.fillStyle = '#00A3FF';
        ctx.font = '700 14px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('● COLLABORATION SUITE', 140, 240);

        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 48px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Shared Finance.', 140, 300);
        ctx.fillText('Zero Drama.', 140, 355);

        ctx.fillStyle = '#94A3B8';
        ctx.font = '500 18px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Dedicated workspaces for couples,', 140, 405);
        ctx.fillText('roommates, and family members.', 140, 435);
      } else {
        ctx.textAlign = 'center';
        ctx.fillStyle = '#00A3FF';
        ctx.font = '700 13px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('● COLLABORATION SUITE', W / 2, 130);
        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 38px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('Shared Finance. Zero Drama.', W / 2, 180);
      }
      ctx.restore();

      // Phone Mockup (Workspace Screen)
      const phoneX = isVertical ? W / 2 : W * 0.65;
      const phoneY = (isVertical ? H * 0.58 : H * 0.52) + Math.sin(time * 1.5) * 5;
      const phoneW = isVertical ? 380 : 420;
      const phoneH = isVertical ? 820 : 880;

      drawPhone(ctx, phoneX, phoneY, phoneW, phoneH, assets.workspace.img, 0, 1.0, easeIntro);

      // Floating Workspace Badges
      if (st > 0.6) {
        const wAlpha = easeOutCubic(clamp((st - 0.6) / 0.6, 0, 1));
        const cardX = isVertical ? 35 : 140;
        const cardY = isVertical ? H - 250 : 520;

        drawMetricCard(
          ctx,
          cardX,
          cardY,
          isVertical ? W - 70 : 360,
          95,
          'Active Workspace',
          'Apt 4B Roommates',
          '👑 Owner • 🔑 Admin • 👤 Member',
          '👥',
          '#00A3FF',
          wAlpha
        );
      }

      if (st > 1.6) {
        const bAlpha = easeOutCubic(clamp((st - 1.6) / 0.6, 0, 1));
        const cardX = isVertical ? 35 : 140;
        const cardY = isVertical ? H - 140 : 640;

        drawMetricCard(
          ctx,
          cardX,
          cardY,
          isVertical ? W - 70 : 360,
          85,
          'Automated Bills',
          'Rent & Wi-Fi Due in 3 Days',
          'Split calculated automatically',
          '📅',
          '#10B981',
          bAlpha
        );
      }

    } else {
      // ----------------------------------------
      // SCENE 6: OUTRO & CALL TO ACTION (28.5s – 33.0s)
      // ----------------------------------------
      sceneNameTag.textContent = 'SCENE 6: CALL TO ACTION';

      const st = time - 28.5;
      const easeIntro = easeOutCubic(clamp(st / 1.0, 0, 1));

      // Dual Phone Fans Framing Center
      if (!isVertical) {
        const p1X = W * 0.22 - (1 - easeIntro) * 60;
        const p2X = W * 0.78 + (1 - easeIntro) * 60;
        const pY = H * 0.58 + Math.sin(time * 1.5) * 4;

        drawPhone(ctx, p1X, pY, 340, 720, assets.dashboard.img, 6, 0.85, easeIntro * 0.8);
        drawPhone(ctx, p2X, pY, 340, 720, assets.ai_coach.img, -6, 0.85, easeIntro * 0.8);
      }

      // Central Brand Identity & Logo
      ctx.save();
      ctx.globalAlpha = easeIntro;
      ctx.textAlign = 'center';

      // Logo Image
      if (assets.logo.loaded) {
        const logoW = isVertical ? 360 : 480;
        const logoH = logoW * (420 / 2100);
        ctx.drawImage(assets.logo.img, W / 2 - logoW / 2, isVertical ? H * 0.22 : H * 0.22, logoW, logoH);
      } else {
        ctx.fillStyle = '#FFFFFF';
        ctx.font = '800 42px "Plus Jakarta Sans", sans-serif';
        ctx.fillText('ADVANCED MONEY TRACKER', W / 2, H * 0.25);
      }

      // Tagline
      ctx.fillStyle = '#00A3FF';
      ctx.font = '700 24px "Plus Jakarta Sans", sans-serif';
      ctx.shadowColor = 'rgba(0, 163, 255, 0.5)';
      ctx.shadowBlur = 18;
      ctx.fillText('Clarity for your Capital.', W / 2, isVertical ? H * 0.35 : H * 0.35);

      // Differentiator Badges
      const badgeY = isVertical ? H * 0.44 : H * 0.44;
      ctx.shadowColor = 'transparent';
      ctx.fillStyle = '#F8FAFC';
      ctx.font = '600 16px "Plus Jakarta Sans", sans-serif';
      ctx.fillText('✓ Zero Subscription   •   ✓ Google Gemini AI   •   ✓ Real-Time Sync', W / 2, badgeY);

      // Big Call to Action Button Box
      const btnW = isVertical ? 340 : 420;
      const btnH = 64;
      const btnX = W / 2 - btnW / 2;
      const btnY = isVertical ? H * 0.60 : H * 0.56;

      ctx.shadowColor = 'rgba(0, 163, 255, 0.6)';
      ctx.shadowBlur = 30;
      ctx.fillStyle = 'linear-gradient(135deg, #00A3FF, #0077CC)';
      roundRect(ctx, btnX, btnY, btnW, btnH, 32);
      ctx.fill();

      ctx.shadowColor = 'transparent';
      ctx.fillStyle = '#FFFFFF';
      ctx.font = '800 22px "Plus Jakarta Sans", sans-serif';
      ctx.fillText('advancemoneytracker.com', W / 2, btnY + 40);

      // Secondary Subtitle
      ctx.fillStyle = '#94A3B8';
      ctx.font = '500 15px "Plus Jakarta Sans", sans-serif';
      ctx.fillText('Available now on Web & Android', W / 2, btnY + 95);

      ctx.restore();
    }
  }

  // --- Animation Loop ---
  function loop(timestamp) {
    if (!lastTimestamp) lastTimestamp = timestamp;
    const delta = (timestamp - lastTimestamp) / 1000;
    lastTimestamp = timestamp;

    if (isPlaying) {
      currentTime += delta;
      if (currentTime >= TOTAL_DURATION) {
        currentTime = TOTAL_DURATION;
        pause();
        if (isRecording) {
          stopRecording();
        }
      }
    }

    renderCurrentFrame();

    if (isPlaying || isRecording) {
      requestAnimationFrame(loop);
    }
  }

  function renderCurrentFrame() {
    renderFrame(currentTime);
    updateUI();
  }

  function updateUI() {
    // Scrubber progress
    const pct = (currentTime / TOTAL_DURATION) * 100;
    scrubberProgress.style.width = `${pct}%`;

    // Time display
    const mins = Math.floor(currentTime / 60);
    const secs = (currentTime % 60).toFixed(1);
    timeDisplay.textContent = `${mins.toString().padStart(2, '0')}:${secs.padStart(4, '0')} / 00:33.0`;

    // Active Scene Marker Highlight
    const markers = document.querySelectorAll('.scene-marker-item');
    markers.forEach(m => {
      const mTime = parseFloat(m.getAttribute('data-time'));
      if (currentTime >= mTime && currentTime < mTime + 6) {
        m.classList.add('active');
      } else {
        m.classList.remove('active');
      }
    });

    // Play/Pause Icon Toggle
    if (isPlaying) {
      playIcon.style.display = 'none';
      pauseIcon.style.display = 'block';
    } else {
      playIcon.style.display = 'block';
      pauseIcon.style.display = 'none';
    }
  }

  // --- Transport Controls ---
  function play() {
    initAudio();
    if (currentTime >= TOTAL_DURATION) {
      currentTime = 0;
    }
    isPlaying = true;
    lastTimestamp = performance.now();
    requestAnimationFrame(loop);
  }

  function pause() {
    isPlaying = false;
    updateUI();
  }

  function togglePlay() {
    if (isPlaying) {
      pause();
    } else {
      play();
    }
  }

  playPauseBtn.addEventListener('click', togglePlay);
  replayBtn.addEventListener('click', () => {
    currentTime = 0;
    play();
  });

  // Spacebar hotkey
  window.addEventListener('keydown', (e) => {
    if (e.code === 'Space' && e.target === document.body) {
      e.preventDefault();
      togglePlay();
    }
  });

  // Scrubber scrubbing
  scrubberTrack.addEventListener('click', (e) => {
    const rect = scrubberTrack.getBoundingClientRect();
    const pos = (e.clientX - rect.left) / rect.width;
    currentTime = clamp(pos * TOTAL_DURATION, 0, TOTAL_DURATION);
    renderCurrentFrame();
  });

  // Scene markers
  document.querySelectorAll('.scene-marker-item').forEach(m => {
    m.addEventListener('click', () => {
      currentTime = parseFloat(m.getAttribute('data-time'));
      renderCurrentFrame();
    });
  });

  // Aspect ratio toggles
  landscapeBtn.addEventListener('click', () => {
    isVertical = false;
    landscapeBtn.classList.add('active');
    verticalBtn.classList.remove('active');
    viewportContainer.classList.remove('vertical');
    canvas.width = 1920;
    canvas.height = 1080;
    renderCurrentFrame();
  });

  verticalBtn.addEventListener('click', () => {
    isVertical = true;
    verticalBtn.classList.add('active');
    landscapeBtn.classList.remove('active');
    viewportContainer.classList.add('vertical');
    canvas.width = 1080;
    canvas.height = 1920;
    renderCurrentFrame();
  });

  // Fullscreen toggle
  fullscreenBtn.addEventListener('click', () => {
    if (!document.fullscreenElement) {
      viewportContainer.requestFullscreen().catch(() => {});
    } else {
      document.exitFullscreen().catch(() => {});
    }
  });

  // Sound toggle
  toggleAudioBtn.addEventListener('click', () => {
    isAudioEnabled = !isAudioEnabled;
    toggleAudioBtn.innerHTML = isAudioEnabled ? '<span>🔊</span> Sound: ON' : '<span>🔇</span> Sound: OFF';
    if (isAudioEnabled) initAudio();
  });

  // --- Video Recording & Export Engine ---
  exportBtn.addEventListener('click', startRecording);

  function startRecording() {
    initAudio();
    isRecording = true;
    recordedChunks = [];
    currentTime = 0;

    exportModal.classList.add('open');
    exportBtn.classList.add('recording');
    exportBtn.innerHTML = '<span>●</span> Recording...';

    // Capture Canvas Stream (60 FPS)
    const stream = canvas.captureStream(60);

    // Combine audio track if available
    if (audioDestination && isAudioEnabled) {
      const audioTracks = audioDestination.stream.getAudioTracks();
      if (audioTracks.length > 0) {
        stream.addTrack(audioTracks[0]);
      }
    }

    // Determine supported mime type
    let mimeType = 'video/webm;codecs=vp9,opus';
    if (!MediaRecorder.isTypeSupported(mimeType)) {
      mimeType = 'video/webm';
    }

    try {
      mediaRecorder = new MediaRecorder(stream, {
        mimeType: mimeType,
        videoBitsPerSecond: 12000000 // 12 Mbps high quality
      });
    } catch (e) {
      mediaRecorder = new MediaRecorder(stream);
    }

    mediaRecorder.ondataavailable = (event) => {
      if (event.data && event.data.size > 0) {
        recordedChunks.push(event.data);
      }
    };

    mediaRecorder.onstop = saveRecording;

    mediaRecorder.start();
    play();

    // Progress updater
    const progressInterval = setInterval(() => {
      if (!isRecording) {
        clearInterval(progressInterval);
        return;
      }
      const p = (currentTime / TOTAL_DURATION) * 100;
      exportProgressBar.style.width = `${p}%`;
      exportStatusText.textContent = `Rendering high-definition video: ${Math.round(p)}% complete (${currentTime.toFixed(1)}s / 33.0s)`;
    }, 100);
  }

  function stopRecording() {
    isRecording = false;
    if (mediaRecorder && mediaRecorder.state !== 'inactive') {
      mediaRecorder.stop();
    }
  }

  function saveRecording() {
    const blob = new Blob(recordedChunks, { type: 'video/webm' });
    window.videoRecordingComplete = true;
    window.recordedBlobSize = blob.size;
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.style.display = 'none';
    a.href = url;
    a.download = isVertical
      ? 'Advanced_Money_Tracker_Launch_Short_9x16.webm'
      : 'Advanced_Money_Tracker_Launch_Video_16x9.webm';
    document.body.appendChild(a);
    a.click();

    setTimeout(() => {
      document.body.removeChild(a);
      window.URL.revokeObjectURL(url);
      exportModal.classList.remove('open');
      exportBtn.classList.remove('recording');
      exportBtn.innerHTML = '<span>●</span> Export Video (.webm)';
      console.log('Video recording exported successfully, size:', blob.size);
    }, 500);
  }

})();
