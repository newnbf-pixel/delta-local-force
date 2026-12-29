// Procedural 3D Tactical Audio Engine v3.2 (Web Audio API — 100% Offline)
// Studio-grade waveshaped acoustic gunshots (no buzzy oscillators), canyon echoes,
// brass shell clinks, and authentic military walkie-talkie / radio comms simulation!
window.DeltaAudio3D = (function () {
  let ctx = null;
  let masterGain = null;
  let compressor = null;
  let reverbNode = null;
  let noiseBuffer = null;
  let impulseCurveSoft = null;
  let impulseCurveHard = null;
  let windSource = null;
  let radioInterval = null;
  let muted = false;
  let paused = false;
  let lastStepDist = 0;
  let lastRadioAt = 0;

  const RADIO_LINES = {
    start: [
      '📡 القيادة: ميدان نواف فراج العنزي جاهز، انطلقوا — حول',
      '📡 دلتا-1: جميع الوحدات في وضع الاستعداد القتالي — حول',
    ],
    kill: [
      '📡 دلتا-2: إصابة مؤكدة! تم تحييد الهدف — حول',
      '📡 المراقبة: هدف سقط، استمر بالتغطية — حول',
      '📡 القيادة: عمل ممتاز، انتقل للموقع التالي — حول',
    ],
    headshot: [
      '📡 القناص: إصابة رأس مباشرة! رمية احترافية — حول',
      '📡 دلتا-1: إصابة قاتلة دقيقة، أحسنت — حول',
    ],
    lowhp: [
      '📡 تنبيه لاسلكي: تتعرض لنيران كثيفة! احتمِ داخل المبنى — حول',
      '📡 المسعف: صحتك منخفضة، ابحث عن حقيبة إسعاف — حول',
    ],
    pickup: [
      '📡 الإمداد: تم تأمين الإمدادات التكتيكية بنجاح — حول',
    ],
    ambient: [
      '📡 دلتا-3: مراقبة الدور العلوي للمبنى الرئيسي، لا حركة — حول',
      '📡 الاستطلاع: القطاع الشرقي آمن، واصل التمشيط — حول',
      '📡 القيادة: تذكير: يمكنك الصعود للأدوار العليا للرصد — حول',
      '📡 برافو-2: رصد تحركات معادية قرب الخنادق — حول',
      '📡 دلتا-4: أسمعك بوضوح، بانتظار إشارتك — حول',
    ],
  };

  function makeSaturationCurve(drive) {
    const samples = 1024;
    const curve = new Float32Array(samples);
    for (let i = 0; i < samples; i++) {
      const x = (i * 2) / samples - 1;
      curve[i] = Math.tanh(x * drive);
    }
    return curve;
  }

  function showRadioBanner(text) {
    try {
      const box = document.getElementById('radio-hud');
      const txt = document.getElementById('radio-text');
      if (!box || !txt) return;
      txt.textContent = text;
      box.classList.add('active');
      clearTimeout(box._hideTimer);
      box._hideTimer = setTimeout(() => {
        box.classList.remove('active');
      }, 3400);
    } catch (_) {}
  }

  function ensureContext() {
    if (!ctx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      ctx = new AC();

      compressor = ctx.createDynamicsCompressor();
      compressor.threshold.value = -10;
      compressor.knee.value = 14;
      compressor.ratio.value = 6;
      compressor.attack.value = 0.002;
      compressor.release.value = 0.14;

      masterGain = ctx.createGain();
      masterGain.gain.value = muted ? 0 : 0.92;
      compressor.connect(masterGain);
      masterGain.connect(ctx.destination);

      impulseCurveSoft = makeSaturationCurve(3.4);
      impulseCurveHard = makeSaturationCurve(8.5);

      // High-density white noise buffer (3 seconds)
      const len = ctx.sampleRate * 3;
      noiseBuffer = ctx.createBuffer(1, len, ctx.sampleRate);
      const data = noiseBuffer.getChannelData(0);
      for (let i = 0; i < len; i++) {
        data[i] = Math.random() * 2 - 1;
      }

      // Outdoor desert canyon / compound multi-tap acoustic reverb
      reverbNode = ctx.createConvolver();
      const irLen = Math.floor(ctx.sampleRate * 1.45);
      const irBuf = ctx.createBuffer(2, irLen, ctx.sampleRate);
      const slap1 = Math.floor(ctx.sampleRate * 0.14);
      const slap2 = Math.floor(ctx.sampleRate * 0.29);
      for (let ch = 0; ch < 2; ch++) {
        const ir = irBuf.getChannelData(ch);
        for (let i = 0; i < irLen; i++) {
          const decay = Math.pow(1 - i / irLen, 3.1);
          let v = (Math.random() * 2 - 1) * decay * 0.28;
          if (i > slap1 && i < slap1 + 900) {
            v += (Math.random() * 2 - 1) * 0.32 * (1 - (i - slap1) / 900);
          }
          if (i > slap2 && i < slap2 + 1200) {
            v += (Math.random() * 2 - 1) * 0.18 * (1 - (i - slap2) / 1200);
          }
          ir[i] = v;
        }
      }
      reverbNode.buffer = irBuf;
      const revFilter = ctx.createBiquadFilter();
      revFilter.type = 'lowpass';
      revFilter.frequency.value = 1850;
      const revGain = ctx.createGain();
      revGain.gain.value = 0.42;
      reverbNode.connect(revFilter);
      revFilter.connect(revGain);
      revGain.connect(compressor);

      startAmbientWind();
      startAmbientRadioLoop();
    }
    if (ctx.state === 'suspended' && !paused) {
      ctx.resume().catch(() => {});
    }
    return ctx;
  }

  function startAmbientWind() {
    if (!ctx || !noiseBuffer || windSource) return;
    windSource = ctx.createBufferSource();
    windSource.buffer = noiseBuffer;
    windSource.loop = true;

    const filter = ctx.createBiquadFilter();
    filter.type = 'bandpass';
    filter.frequency.value = 230;
    filter.Q.value = 1.6;

    const windGain = ctx.createGain();
    windGain.gain.value = 0.032;

    windSource.connect(filter);
    filter.connect(windGain);
    windGain.connect(compressor);
    windSource.start();
  }

  function startAmbientRadioLoop() {
    if (radioInterval) return;
    radioInterval = setInterval(() => {
      if (paused || muted || !ctx || ctx.state !== 'running') return;
      const nowMs = Date.now();
      if (nowMs - lastRadioAt < 17000) return;
      playRadioBurst('ambient');
    }, 6000);
  }

  function setMuted(isMuted) {
    muted = !!isMuted;
    if (masterGain && ctx) {
      masterGain.gain.setTargetAtTime(muted ? 0 : 0.92, ctx.currentTime, 0.03);
    }
  }

  function spatialGainAndPan(sx, sz, lx, lz, lYaw) {
    const dx = sx - lx;
    const dz = sz - lz;
    const dist = Math.hypot(dx, dz);
    const atten = Math.max(0.0, Math.min(1.0, 1.0 - dist / 1450.0));
    const gain = Math.pow(atten, 1.65);
    const rx = -Math.sin(lYaw);
    const rz = Math.cos(lYaw);
    const pan = dist > 5 ? Math.max(-0.92, Math.min(0.92, (dx * rx + dz * rz) / dist)) : 0;
    return { gain, pan, dist };
  }

  function connectSpatial(node, pan, gainVal, reverbAmount) {
    const g = ctx.createGain();
    g.gain.value = gainVal;
    node.connect(g);
    if (typeof ctx.createStereoPanner === 'function') {
      const p = ctx.createStereoPanner();
      p.pan.value = pan;
      g.connect(p);
      p.connect(compressor);
      if (reverbAmount > 0 && reverbNode) {
        const rg = ctx.createGain();
        rg.gain.value = reverbAmount;
        p.connect(rg);
        rg.connect(reverbNode);
      }
    } else {
      g.connect(compressor);
      if (reverbAmount > 0 && reverbNode) {
        const rg = ctx.createGain();
        rg.gain.value = reverbAmount;
        g.connect(rg);
        rg.connect(reverbNode);
      }
    }
  }

  function playMechanicalClick(when, vol, freq, dur) {
    if (!ctx || muted) return;
    const nSrc = ctx.createBufferSource();
    nSrc.buffer = noiseBuffer;
    const bp = ctx.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.value = freq;
    bp.Q.value = 5.5;
    const env = ctx.createGain();
    env.gain.setValueAtTime(vol, when);
    env.gain.exponentialRampToValueAtTime(0.001, when + (dur || 0.04));
    nSrc.connect(bp);
    bp.connect(env);
    env.connect(compressor);
    nSrc.start(when, Math.random() * 1.5);
    nSrc.stop(when + (dur || 0.04) + 0.01);
  }

  function playShellClink(when, vol) {
    if (!ctx || muted) return;
    const freqs = [4200 + Math.random() * 700, 6100 + Math.random() * 900];
    freqs.forEach((f, idx) => {
      const osc = ctx.createOscillator();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(f, when + idx * 0.035);
      const env = ctx.createGain();
      env.gain.setValueAtTime(vol * (idx === 0 ? 1 : 0.55), when + idx * 0.035);
      env.gain.exponentialRampToValueAtTime(0.0008, when + idx * 0.035 + 0.055);
      osc.connect(env);
      env.connect(compressor);
      osc.start(when + idx * 0.035);
      osc.stop(when + idx * 0.035 + 0.06);
    });
  }

  // Core Realistic Acoustic Gunshot Builder (Explosive Crack + Barrel Punch + Sub Shock + Reverb Tail)
  function triggerGunBlast(cfg, sp) {
    const c = ctx;
    const now = c.currentTime;
    // Slight organic pitch variation per shot so automatic fire sounds truly alive!
    const jitter = 0.94 + Math.random() * 0.12;
    const distLowpass = Math.max(950, 9500 - sp.dist * 5.2);

    // 1. Muzzle Shockwave Crack (sharp distorted wideband transient, 12-28ms)
    const crackSrc = c.createBufferSource();
    crackSrc.buffer = noiseBuffer;
    const crackHp = c.createBiquadFilter();
    crackHp.type = 'highpass';
    crackHp.frequency.value = cfg.crackHp * jitter;
    const crackLp = c.createBiquadFilter();
    crackLp.type = 'lowpass';
    crackLp.frequency.value = Math.min(cfg.crackLp, distLowpass);
    const shaper = c.createWaveShaper();
    shaper.curve = cfg.hardClip ? impulseCurveHard : impulseCurveSoft;
    const crackEnv = c.createGain();
    crackEnv.gain.setValueAtTime(cfg.crackGain * sp.gain, now);
    crackEnv.gain.exponentialRampToValueAtTime(0.001, now + cfg.crackDur);

    crackSrc.connect(crackHp);
    crackHp.connect(crackLp);
    crackLp.connect(shaper);
    shaper.connect(crackEnv);
    connectSpatial(crackEnv, sp.pan, 1.0, cfg.reverb);
    crackSrc.start(now, Math.random() * 1.8);
    crackSrc.stop(now + cfg.crackDur + 0.02);

    // 2. Barrel Explosion Body (sweeping resonant gunpowder roar)
    const bodySrc = c.createBufferSource();
    bodySrc.buffer = noiseBuffer;
    const bodyBp = c.createBiquadFilter();
    bodyBp.type = 'bandpass';
    bodyBp.frequency.setValueAtTime(cfg.bodyStartHz * jitter, now);
    bodyBp.frequency.exponentialRampToValueAtTime(cfg.bodyEndHz, now + cfg.bodyDur);
    bodyBp.Q.value = cfg.bodyQ;
    const bodyShaper = c.createWaveShaper();
    bodyShaper.curve = impulseCurveSoft;
    const bodyEnv = c.createGain();
    bodyEnv.gain.setValueAtTime(cfg.bodyGain * sp.gain, now);
    bodyEnv.gain.exponentialRampToValueAtTime(0.001, now + cfg.bodyDur);

    bodySrc.connect(bodyBp);
    bodyBp.connect(bodyShaper);
    bodyShaper.connect(bodyEnv);
    connectSpatial(bodyEnv, sp.pan, 1.0, cfg.reverb * 1.15);
    bodySrc.start(now, Math.random() * 1.8);
    bodySrc.stop(now + cfg.bodyDur + 0.02);

    // 3. Pure Sub-Bass Percussion Impulse (felt in the chest, zero musical buzz!)
    if (cfg.subGain > 0) {
      const sub = c.createOscillator();
      sub.type = 'sine';
      sub.frequency.setValueAtTime(cfg.subStartHz * jitter, now);
      sub.frequency.exponentialRampToValueAtTime(cfg.subEndHz, now + cfg.subDur);
      const subEnv = c.createGain();
      subEnv.gain.setValueAtTime(cfg.subGain * sp.gain, now);
      subEnv.gain.exponentialRampToValueAtTime(0.001, now + cfg.subDur);
      sub.connect(subEnv);
      connectSpatial(subEnv, sp.pan, 1.0, cfg.reverb * 0.4);
      sub.start(now);
      sub.stop(now + cfg.subDur + 0.015);
    }
  }

  function playWeaponShot(weapon, sx, sz, lx, lz, lYaw) {
    const c = ensureContext();
    if (!c || muted) return;
    const sp = spatialGainAndPan(sx, sz, lx, lz, lYaw);
    if (sp.gain < 0.012) return;
    const now = c.currentTime;

    if (weapon === 'sniper') {
      // M24 7.62mm NATO — thunderous shockwave + massive canyon boom + bolt cycle
      triggerGunBlast({
        crackHp: 420, crackLp: 7800, crackGain: 1.55, crackDur: 0.048, hardClip: true,
        bodyStartHz: 1150, bodyEndHz: 145, bodyQ: 0.65, bodyGain: 1.45, bodyDur: 0.34,
        subStartHz: 105, subEndHz: 26, subGain: 1.35, subDur: 0.22,
        reverb: 1.15,
      }, sp);
      if (sp.dist < 80) {
        playMechanicalClick(now + 0.44, 0.34, 980, 0.055);
        playMechanicalClick(now + 0.59, 0.30, 1480, 0.045);
        playShellClink(now + 0.72, 0.085);
      }
    } else if (weapon === 'shotgun') {
      // M870 12-Gauge — heavy explosive low-mid blast + metallic pump action
      triggerGunBlast({
        crackHp: 260, crackLp: 6200, crackGain: 1.5, crackDur: 0.055, hardClip: true,
        bodyStartHz: 880, bodyEndHz: 120, bodyQ: 0.55, bodyGain: 1.55, bodyDur: 0.28,
        subStartHz: 96, subEndHz: 24, subGain: 1.45, subDur: 0.20,
        reverb: 0.95,
      }, sp);
      if (sp.dist < 80) {
        playMechanicalClick(now + 0.30, 0.40, 740, 0.06);
        playMechanicalClick(now + 0.43, 0.38, 1180, 0.05);
      }
    } else if (weapon === 'assault') {
      // M4A1 5.56mm NATO — crisp supersonic rifle crack + dry punch + bolt clack
      triggerGunBlast({
        crackHp: 680, crackLp: 8400, crackGain: 1.25, crackDur: 0.028, hardClip: true,
        bodyStartHz: 1450, bodyEndHz: 270, bodyQ: 0.75, bodyGain: 1.15, bodyDur: 0.14,
        subStartHz: 125, subEndHz: 38, subGain: 0.82, subDur: 0.085,
        reverb: 0.72,
      }, sp);
      if (sp.dist < 80) {
        playMechanicalClick(now + 0.025, 0.18, 2400, 0.025);
        playShellClink(now + 0.28 + Math.random() * 0.08, 0.055);
      }
    } else if (weapon === 'smg') {
      // MP5 Tactical 9mm (suppressed/tight) — sharp pneumatic snap + fast bolt
      triggerGunBlast({
        crackHp: 950, crackLp: 6500, crackGain: 0.85, crackDur: 0.022, hardClip: false,
        bodyStartHz: 1850, bodyEndHz: 460, bodyQ: 1.1, bodyGain: 0.72, bodyDur: 0.085,
        subStartHz: 130, subEndHz: 52, subGain: 0.42, subDur: 0.055,
        reverb: 0.25,
      }, sp);
      if (sp.dist < 80) {
        playMechanicalClick(now + 0.02, 0.22, 2900, 0.02);
      }
    } else {
      // M9 9mm Pistol — tight sharp snap + slide action
      triggerGunBlast({
        crackHp: 780, crackLp: 8200, crackGain: 1.1, crackDur: 0.024, hardClip: true,
        bodyStartHz: 1620, bodyEndHz: 340, bodyQ: 0.85, bodyGain: 0.95, bodyDur: 0.115,
        subStartHz: 135, subEndHz: 44, subGain: 0.65, subDur: 0.075,
        reverb: 0.60,
      }, sp);
      if (sp.dist < 80) {
        playMechanicalClick(now + 0.03, 0.20, 2600, 0.025);
        playShellClink(now + 0.34, 0.05);
      }
    }
  }

  // Authentic Military Tactical Walkie-Talkie / Radio Comms Simulation (100% Offline)
  function playRadioBurst(kind) {
    const c = ensureContext();
    if (!c || muted || paused) return;
    const nowMs = Date.now();
    // Avoid overlapping chatter bursts
    if (kind === 'ambient' && nowMs - lastRadioAt < 12000) return;
    if (kind !== 'start' && nowMs - lastRadioAt < 2600) return;
    lastRadioAt = nowMs;

    const lines = RADIO_LINES[kind] || RADIO_LINES.ambient;
    const line = lines[Math.floor(Math.random() * lines.length)];
    showRadioBanner(line);

    const now = c.currentTime;

    // Radio channel bandpass (classic narrowband VHF/UHF 380Hz - 2750Hz)
    const radioHp = c.createBiquadFilter();
    radioHp.type = 'highpass';
    radioHp.frequency.value = 380;
    const radioLp = c.createBiquadFilter();
    radioLp.type = 'lowpass';
    radioLp.frequency.value = 2750;
    const radioDrive = c.createWaveShaper();
    radioDrive.curve = impulseCurveSoft;
    const radioBus = c.createGain();
    radioBus.gain.value = kind === 'ambient' ? 0.24 : 0.34;

    radioHp.connect(radioLp);
    radioLp.connect(radioDrive);
    radioDrive.connect(radioBus);
    radioBus.connect(compressor);

    // 1. PTT Key-Up Click + Squelch Open Static Burst
    const openSrc = c.createBufferSource();
    openSrc.buffer = noiseBuffer;
    const openEnv = c.createGain();
    openEnv.gain.setValueAtTime(0.001, now);
    openEnv.gain.linearRampToValueAtTime(0.75, now + 0.012);
    openEnv.gain.exponentialRampToValueAtTime(0.14, now + 0.09);
    openSrc.connect(openEnv);
    openEnv.connect(radioHp);
    openSrc.start(now, Math.random());
    openSrc.stop(now + 0.11);

    // 2. Continuous subtle RF carrier static under the transmission
    const voiceSyllables = kind === 'start' ? 5 : (kind === 'lowhp' ? 4 : 3);
    const totalDur = 0.14 + voiceSyllables * 0.145 + 0.16;

    const carrierSrc = c.createBufferSource();
    carrierSrc.buffer = noiseBuffer;
    const carrierEnv = c.createGain();
    carrierEnv.gain.setValueAtTime(0.13, now + 0.06);
    carrierEnv.gain.setValueAtTime(0.13, now + totalDur - 0.12);
    carrierEnv.gain.linearRampToValueAtTime(0.001, now + totalDur);
    carrierSrc.connect(carrierEnv);
    carrierEnv.connect(radioHp);
    carrierSrc.start(now + 0.06, Math.random());
    carrierSrc.stop(now + totalDur + 0.02);

    // 3. Clipped Tactical Radio Voice Cadence (filtered formant bursts — authentic muffled radio chatter)
    for (let i = 0; i < voiceSyllables; i++) {
      const t0 = now + 0.11 + i * 0.145;
      const sylDur = 0.085 + (i % 2) * 0.03;

      const vSrc = c.createBufferSource();
      vSrc.buffer = noiseBuffer;
      const formant1 = c.createBiquadFilter();
      formant1.type = 'bandpass';
      formant1.frequency.setValueAtTime(620 + ((i * 190) % 480), t0);
      formant1.frequency.linearRampToValueAtTime(480 + ((i * 130) % 320), t0 + sylDur);
      formant1.Q.value = 4.2;

      const vEnv = c.createGain();
      vEnv.gain.setValueAtTime(0.001, t0);
      vEnv.gain.linearRampToValueAtTime(0.52, t0 + 0.015);
      vEnv.gain.setValueAtTime(0.45, t0 + sylDur * 0.65);
      vEnv.gain.exponentialRampToValueAtTime(0.001, t0 + sylDur);

      vSrc.connect(formant1);
      formant1.connect(vEnv);
      vEnv.connect(radioHp);
      vSrc.start(t0, Math.random());
      vSrc.stop(t0 + sylDur + 0.01);

      // Subtle male radio vocal pitch carrier inside bandpass
      const vocal = c.createOscillator();
      vocal.type = 'sawtooth';
      vocal.frequency.setValueAtTime(128 + (i % 3) * 14, t0);
      vocal.frequency.linearRampToValueAtTime(112 + (i % 2) * 10, t0 + sylDur);
      const vocalBp = c.createBiquadFilter();
      vocalBp.type = 'bandpass';
      vocalBp.frequency.value = 1150 + (i % 3) * 260;
      vocalBp.Q.value = 3.5;
      const vocalGain = c.createGain();
      vocalGain.gain.setValueAtTime(0.001, t0);
      vocalGain.gain.linearRampToValueAtTime(0.18, t0 + 0.015);
      vocalGain.gain.exponentialRampToValueAtTime(0.001, t0 + sylDur);

      vocal.connect(vocalBp);
      vocalBp.connect(vocalGain);
      vocalGain.connect(radioHp);
      vocal.start(t0);
      vocal.stop(t0 + sylDur + 0.01);
    }

    // 4. Iconic Military Roger Beep + Squelch Close Tail ("Kshhh-BEEP!")
    const beepAt = now + totalDur - 0.13;
    const beepFreqs = kind === 'lowhp' ? [1720, 1280] : (kind === 'start' ? [1240, 1660] : [1480]);
    beepFreqs.forEach((bf, idx) => {
      const bOsc = c.createOscillator();
      bOsc.type = 'sine';
      bOsc.frequency.value = bf;
      const bEnv = c.createGain();
      const bt = beepAt + idx * 0.055;
      bEnv.gain.setValueAtTime(0.28, bt);
      bEnv.gain.exponentialRampToValueAtTime(0.001, bt + 0.048);
      bOsc.connect(bEnv);
      bEnv.connect(radioBus);
      bOsc.start(bt);
      bOsc.stop(bt + 0.055);
    });

    // Final crisp squelch tail click
    const tailSrc = c.createBufferSource();
    tailSrc.buffer = noiseBuffer;
    const tailEnv = c.createGain();
    const tailAt = beepAt + beepFreqs.length * 0.052;
    tailEnv.gain.setValueAtTime(0.65, tailAt);
    tailEnv.gain.exponentialRampToValueAtTime(0.001, tailAt + 0.065);
    tailSrc.connect(tailEnv);
    tailEnv.connect(radioHp);
    tailSrc.start(tailAt, Math.random());
    tailSrc.stop(tailAt + 0.075);
  }

  function playKnifeSlash(sx, sz, lx, lz, lYaw) {
    const c = ensureContext();
    if (!c || muted) return;
    const sp = spatialGainAndPan(sx, sz, lx, lz, lYaw);
    if (sp.gain < 0.04) return;
    const now = c.currentTime;

    const nSrc = c.createBufferSource();
    nSrc.buffer = noiseBuffer;
    const bp = c.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.setValueAtTime(3100, now);
    bp.frequency.exponentialRampToValueAtTime(620, now + 0.15);
    bp.Q.value = 2.6;
    const env = c.createGain();
    env.gain.setValueAtTime(0.01, now);
    env.gain.linearRampToValueAtTime(0.68 * sp.gain, now + 0.035);
    env.gain.exponentialRampToValueAtTime(0.001, now + 0.16);
    nSrc.connect(bp); bp.connect(env);
    connectSpatial(env, sp.pan, 1.0, 0.12);
    nSrc.start(now, Math.random()); nSrc.stop(now + 0.18);
  }

  function playPickup() {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    playMechanicalClick(now, 0.28, 1500, 0.04);
    [587, 880].forEach((f, idx) => {
      const osc = c.createOscillator();
      osc.type = 'sine';
      osc.frequency.value = f;
      const env = c.createGain();
      env.gain.setValueAtTime(0.20, now + 0.03 + idx * 0.06);
      env.gain.exponentialRampToValueAtTime(0.001, now + 0.03 + idx * 0.06 + 0.12);
      osc.connect(env); env.connect(compressor);
      osc.start(now + 0.03 + idx * 0.06);
      osc.stop(now + 0.03 + idx * 0.06 + 0.13);
    });
  }

  function playHitMarker(isHeadshot) {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    // Crisp tactical flesh/helmet impact tick
    playMechanicalClick(now, isHeadshot ? 0.55 : 0.36, isHeadshot ? 3200 : 2100, 0.032);
    if (isHeadshot) {
      const osc = c.createOscillator();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(2400, now);
      osc.frequency.exponentialRampToValueAtTime(3400, now + 0.075);
      const env = c.createGain();
      env.gain.setValueAtTime(0.36, now);
      env.gain.exponentialRampToValueAtTime(0.001, now + 0.09);
      osc.connect(env); env.connect(compressor);
      osc.start(now); osc.stop(now + 0.1);
    }
  }

  function playDamageHit() {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    // Heavy ballistic Kevlar punch + sharp bullet crack
    const osc = c.createOscillator();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(125, now);
    osc.frequency.exponentialRampToValueAtTime(32, now + 0.17);
    const env = c.createGain();
    env.gain.setValueAtTime(0.88, now);
    env.gain.exponentialRampToValueAtTime(0.001, now + 0.19);
    osc.connect(env); env.connect(compressor);
    osc.start(now); osc.stop(now + 0.21);

    const nSrc = c.createBufferSource();
    nSrc.buffer = noiseBuffer;
    const bp = c.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.value = 1350;
    bp.Q.value = 1.4;
    const nEnv = c.createGain();
    nEnv.gain.setValueAtTime(0.45, now);
    nEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.065);
    nSrc.connect(bp); bp.connect(nEnv); nEnv.connect(compressor);
    nSrc.start(now, Math.random()); nSrc.stop(now + 0.075);
  }

  function playBulletImpactFlesh(sx, sz, lx, lz, lYaw, isHeadshot) {
    const c = ensureContext();
    if (!c || muted) return;
    const { gain, pan } = spatialGainAndPan(sx, sz, lx, lz, lYaw);
    if (gain < 0.03) return;
    const now = c.currentTime;
    const nSrc = c.createBufferSource();
    nSrc.buffer = noiseBuffer;
    const bp = c.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.value = isHeadshot ? 1950 : 620;
    bp.Q.value = isHeadshot ? 2.4 : 1.6;
    const env = c.createGain();
    env.gain.setValueAtTime((isHeadshot ? 0.62 : 0.42) * gain, now);
    env.gain.exponentialRampToValueAtTime(0.001, now + (isHeadshot ? 0.09 : 0.065));
    nSrc.connect(bp); bp.connect(env);
    connectSpatial(env, pan, 1.0, 0.12);
    nSrc.start(now, Math.random()); nSrc.stop(now + 0.10);
  }

  function playBulletRicochet(sx, sz, lx, lz, lYaw) {
    const c = ensureContext();
    if (!c || muted) return;
    const { gain, pan } = spatialGainAndPan(sx, sz, lx, lz, lYaw);
    if (gain < 0.04) return;
    const now = c.currentTime;
    const nSrc = c.createBufferSource();
    nSrc.buffer = noiseBuffer;
    const bp = c.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.value = 900 + Math.random() * 550;
    bp.Q.value = 2.2;
    const env = c.createGain();
    env.gain.setValueAtTime(0.24 * gain, now);
    env.gain.exponentialRampToValueAtTime(0.001, now + 0.055);
    nSrc.connect(bp); bp.connect(env);
    connectSpatial(env, pan, 1.0, 0.18);
    nSrc.start(now, Math.random()); nSrc.stop(now + 0.065);
  }

  function playKillConfirm(isHeadshot) {
    const c = ensureContext();
    if (!c || muted) return;
    playHitMarker(true);
    setTimeout(() => {
      playRadioBurst(isHeadshot ? 'headshot' : 'kill');
    }, 180);
  }

  function playWeaponSwitch() {
    const c = ensureContext();
    if (!c || muted) return;
    playMechanicalClick(c.currentTime, 0.34, 1150, 0.04);
    playMechanicalClick(c.currentTime + 0.06, 0.26, 1750, 0.035);
  }

  function playCountdownBeep(isGo) {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    const osc = c.createOscillator();
    osc.type = 'sine';
    osc.frequency.value = isGo ? 1180 : 720;
    const env = c.createGain();
    env.gain.setValueAtTime(0.24, now);
    env.gain.exponentialRampToValueAtTime(0.001, now + (isGo ? 0.24 : 0.11));
    osc.connect(env); env.connect(compressor);
    osc.start(now); osc.stop(now + (isGo ? 0.26 : 0.13));
    if (isGo) {
      setTimeout(() => playRadioBurst('start'), 240);
    }
  }

  function updateFootsteps(distMoved, stance, sprinting) {
    const c = ensureContext();
    if (!c || muted) return;
    lastStepDist += distMoved;
    const stride = stance === 2 ? 42 : (stance === 1 ? 38 : (sprinting ? 28 : 34));
    if (lastStepDist >= stride) {
      lastStepDist = 0;
      const now = c.currentTime;
      const nSrc = c.createBufferSource();
      nSrc.buffer = noiseBuffer;
      const lp = c.createBiquadFilter();
      lp.type = 'bandpass';
      lp.frequency.value = 340 + Math.random() * 170;
      lp.Q.value = 1.5;
      const env = c.createGain();
      const vol = stance === 2 ? 0.06 : (stance === 1 ? 0.09 : (sprinting ? 0.24 : 0.17));
      env.gain.setValueAtTime(vol, now);
      env.gain.exponentialRampToValueAtTime(0.001, now + 0.08);
      nSrc.connect(lp); lp.connect(env); env.connect(compressor);
      nSrc.start(now, Math.random()); nSrc.stop(now + 0.09);
    }
  }

  function setPaused(isPaused) {
    paused = !!isPaused;
    if (!ctx) return;
    if (paused) {
      ctx.suspend().catch(() => {});
    } else if (!muted) {
      ctx.resume().catch(() => {});
    }
  }

  function stopAll() {
    paused = true;
    if (radioInterval) {
      clearInterval(radioInterval);
      radioInterval = null;
    }
    try {
      if (windSource) {
        windSource.stop();
        windSource.disconnect();
        windSource = null;
      }
    } catch (_) {}
    try {
      if (ctx) {
        ctx.close().catch(() => {});
        ctx = null;
        masterGain = null;
        compressor = null;
        reverbNode = null;
      }
    } catch (_) {}
  }

  return {
    unlock: ensureContext,
    setMuted,
    setPaused,
    stopAll,
    playWeaponShot,
    playRadioBurst,
    playKnifeSlash,
    playPickup,
    playHitMarker,
    playDamageHit,
    playBulletImpactFlesh,
    playBulletRicochet,
    playKillConfirm,
    playWeaponSwitch,
    playCountdownBeep,
    updateFootsteps,
  };
})();
