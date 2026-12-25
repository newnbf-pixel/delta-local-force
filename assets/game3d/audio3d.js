// Procedural 3D Tactical Audio Engine v3.0 (Web Audio API — 6 Weapons + Pickups + Canyon Reverb)
window.DeltaAudio3D = (function () {
  let ctx = null;
  let masterGain = null;
  let reverbNode = null;
  let noiseBuffer = null;
  let windSource = null;
  let muted = false;
  let lastStepDist = 0;

  function ensureContext() {
    if (!ctx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      ctx = new AC();

      masterGain = ctx.createGain();
      masterGain.gain.value = muted ? 0 : 0.88;
      masterGain.connect(ctx.destination);

      const len = ctx.sampleRate * 2;
      noiseBuffer = ctx.createBuffer(1, len, ctx.sampleRate);
      const data = noiseBuffer.getChannelData(0);
      for (let i = 0; i < len; i++) {
        data[i] = Math.random() * 2 - 1;
      }

      // Outdoor desert valley / depot acoustic reverb
      reverbNode = ctx.createConvolver();
      const irLen = Math.floor(ctx.sampleRate * 1.15);
      const irBuf = ctx.createBuffer(2, irLen, ctx.sampleRate);
      for (let ch = 0; ch < 2; ch++) {
        const ir = irBuf.getChannelData(ch);
        for (let i = 0; i < irLen; i++) {
          const decay = Math.pow(1 - i / irLen, 2.7);
          ir[i] = (Math.random() * 2 - 1) * decay * 0.34;
        }
      }
      reverbNode.buffer = irBuf;
      const revGain = ctx.createGain();
      revGain.gain.value = 0.4;
      reverbNode.connect(revGain);
      revGain.connect(masterGain);

      startAmbientWind();
    }
    if (ctx.state === 'suspended') {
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
    filter.frequency.value = 250;
    filter.Q.value = 1.5;

    const windGain = ctx.createGain();
    windGain.gain.value = 0.04;

    windSource.connect(filter);
    filter.connect(windGain);
    windGain.connect(masterGain);
    windSource.start();
  }

  function setMuted(isMuted) {
    muted = !!isMuted;
    if (masterGain && ctx) {
      masterGain.gain.setTargetAtTime(muted ? 0 : 0.88, ctx.currentTime, 0.03);
    }
  }

  function spatialGainAndPan(sx, sz, lx, lz, lYaw) {
    const dx = sx - lx;
    const dz = sz - lz;
    const dist = Math.hypot(dx, dz);
    const atten = Math.max(0.0, Math.min(1.0, 1.0 - dist / 1200.0));
    const gain = atten * atten;
    const rx = -Math.sin(lYaw);
    const rz = Math.cos(lYaw);
    const pan = dist > 5 ? Math.max(-0.9, Math.min(0.9, (dx * rx + dz * rz) / dist)) : 0;
    return { gain, pan, dist };
  }

  function connectSpatial(node, pan, gainVal, useReverb) {
    const g = ctx.createGain();
    g.gain.value = gainVal;
    node.connect(g);
    if (typeof ctx.createStereoPanner === 'function') {
      const p = ctx.createStereoPanner();
      p.pan.value = pan;
      g.connect(p);
      p.connect(masterGain);
      if (useReverb && reverbNode) p.connect(reverbNode);
    } else {
      g.connect(masterGain);
      if (useReverb && reverbNode) g.connect(reverbNode);
    }
  }

  function playMechanicalClick(when, vol, freq) {
    if (!ctx || muted) return;
    const nSrc = ctx.createBufferSource();
    nSrc.buffer = noiseBuffer;
    const bp = ctx.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.value = freq;
    bp.Q.value = 5.0;
    const env = ctx.createGain();
    env.gain.setValueAtTime(vol, when);
    env.gain.exponentialRampToValueAtTime(0.001, when + 0.045);
    nSrc.connect(bp);
    bp.connect(env);
    env.connect(masterGain);
    nSrc.start(when);
    nSrc.stop(when + 0.05);
  }

  function playWeaponShot(weapon, sx, sz, lx, lz, lYaw) {
    const c = ensureContext();
    if (!c || muted) return;
    const sp = spatialGainAndPan(sx, sz, lx, lz, lYaw);
    if (sp.gain < 0.015) return;
    const now = c.currentTime;

    if (weapon === 'sniper') {
      const osc = c.createOscillator();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(145, now);
      osc.frequency.exponentialRampToValueAtTime(26, now + 0.26);
      const oEnv = c.createGain();
      oEnv.gain.setValueAtTime(1.15 * sp.gain, now);
      oEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.28);
      osc.connect(oEnv);
      connectSpatial(oEnv, sp.pan, 1.0, true);
      osc.start(now); osc.stop(now + 0.3);

      const nSrc = c.createBufferSource();
      nSrc.buffer = noiseBuffer;
      const bp = c.createBiquadFilter();
      bp.type = 'bandpass';
      bp.frequency.setValueAtTime(1400, now);
      bp.frequency.exponentialRampToValueAtTime(240, now + 0.36);
      bp.Q.value = 0.7;
      const nEnv = c.createGain();
      nEnv.gain.setValueAtTime(1.3 * sp.gain, now);
      nEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.38);
      nSrc.connect(bp); bp.connect(nEnv);
      connectSpatial(nEnv, sp.pan, 1.0, true);
      nSrc.start(now); nSrc.stop(now + 0.4);

      if (sp.dist < 70) {
        playMechanicalClick(now + 0.45, 0.32, 920);
        playMechanicalClick(now + 0.60, 0.28, 1320);
      }
    } else if (weapon === 'shotgun') {
      // Heavy chest-thumping double-layer blast + pump action clack
      const osc = c.createOscillator();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(115, now);
      osc.frequency.exponentialRampToValueAtTime(24, now + 0.22);
      const oEnv = c.createGain();
      oEnv.gain.setValueAtTime(1.35 * sp.gain, now);
      oEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.25);
      osc.connect(oEnv);
      connectSpatial(oEnv, sp.pan, 1.0, true);
      osc.start(now); osc.stop(now + 0.27);

      const nSrc = c.createBufferSource();
      nSrc.buffer = noiseBuffer;
      const lp = c.createBiquadFilter();
      lp.type = 'lowpass';
      lp.frequency.setValueAtTime(2100, now);
      lp.frequency.exponentialRampToValueAtTime(320, now + 0.28);
      const nEnv = c.createGain();
      nEnv.gain.setValueAtTime(1.35 * sp.gain, now);
      nEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.30);
      nSrc.connect(lp); lp.connect(nEnv);
      connectSpatial(nEnv, sp.pan, 1.0, true);
      nSrc.start(now); nSrc.stop(now + 0.32);

      if (sp.dist < 70) {
        playMechanicalClick(now + 0.32, 0.36, 750);
        playMechanicalClick(now + 0.44, 0.34, 1050);
      }
    } else if (weapon === 'assault') {
      // Crisp M4A1 automatic rifle crack
      const osc = c.createOscillator();
      osc.type = 'sawtooth';
      osc.frequency.setValueAtTime(185, now);
      osc.frequency.exponentialRampToValueAtTime(48, now + 0.085);
      const oEnv = c.createGain();
      oEnv.gain.setValueAtTime(0.75 * sp.gain, now);
      oEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.1);
      osc.connect(oEnv);
      connectSpatial(oEnv, sp.pan, 1.0, true);
      osc.start(now); osc.stop(now + 0.11);

      const nSrc = c.createBufferSource();
      nSrc.buffer = noiseBuffer;
      const bp = c.createBiquadFilter();
      bp.type = 'bandpass';
      bp.frequency.setValueAtTime(1750, now);
      bp.frequency.exponentialRampToValueAtTime(460, now + 0.12);
      bp.Q.value = 0.85;
      const nEnv = c.createGain();
      nEnv.gain.setValueAtTime(1.0 * sp.gain, now);
      nEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.14);
      nSrc.connect(bp); bp.connect(nEnv);
      connectSpatial(nEnv, sp.pan, 1.0, true);
      nSrc.start(now); nSrc.stop(now + 0.15);
    } else if (weapon === 'smg') {
      // Tight suppressed tactical MP5 burst
      const nSrc = c.createBufferSource();
      nSrc.buffer = noiseBuffer;
      const bp = c.createBiquadFilter();
      bp.type = 'bandpass';
      bp.frequency.setValueAtTime(2400, now);
      bp.frequency.exponentialRampToValueAtTime(700, now + 0.07);
      bp.Q.value = 1.6;
      const nEnv = c.createGain();
      nEnv.gain.setValueAtTime(0.72 * sp.gain, now);
      nEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.08);
      nSrc.connect(bp); bp.connect(nEnv);
      connectSpatial(nEnv, sp.pan, 1.0, false);
      nSrc.start(now); nSrc.stop(now + 0.09);
    } else {
      // Pistol crisp tactical pop
      const osc = c.createOscillator();
      osc.type = 'sawtooth';
      osc.frequency.setValueAtTime(220, now);
      osc.frequency.exponentialRampToValueAtTime(58, now + 0.08);
      const oEnv = c.createGain();
      oEnv.gain.setValueAtTime(0.62 * sp.gain, now);
      oEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.1);
      osc.connect(oEnv);
      connectSpatial(oEnv, sp.pan, 1.0, true);
      osc.start(now); osc.stop(now + 0.11);

      const nSrc = c.createBufferSource();
      nSrc.buffer = noiseBuffer;
      const bp = c.createBiquadFilter();
      bp.type = 'bandpass';
      bp.frequency.setValueAtTime(1900, now);
      bp.frequency.exponentialRampToValueAtTime(520, now + 0.11);
      const nEnv = c.createGain();
      nEnv.gain.setValueAtTime(0.88 * sp.gain, now);
      nEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.13);
      nSrc.connect(bp); bp.connect(nEnv);
      connectSpatial(nEnv, sp.pan, 1.0, true);
      nSrc.start(now); nSrc.stop(now + 0.14);
    }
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
    bp.frequency.setValueAtTime(2900, now);
    bp.frequency.exponentialRampToValueAtTime(640, now + 0.15);
    bp.Q.value = 2.4;
    const env = c.createGain();
    env.gain.setValueAtTime(0.01, now);
    env.gain.linearRampToValueAtTime(0.65 * sp.gain, now + 0.04);
    env.gain.exponentialRampToValueAtTime(0.001, now + 0.17);
    nSrc.connect(bp); bp.connect(env);
    connectSpatial(env, sp.pan, 1.0, false);
    nSrc.start(now); nSrc.stop(now + 0.19);
  }

  function playPickup() {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    [523, 659, 880].forEach((f, idx) => {
      const osc = c.createOscillator();
      osc.type = 'sine';
      osc.frequency.value = f;
      const env = c.createGain();
      env.gain.setValueAtTime(0.24, now + idx * 0.055);
      env.gain.exponentialRampToValueAtTime(0.001, now + idx * 0.055 + 0.14);
      osc.connect(env); env.connect(masterGain);
      osc.start(now + idx * 0.055);
      osc.stop(now + idx * 0.055 + 0.15);
    });
  }

  function playHitMarker() {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    const osc = c.createOscillator();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(2050, now);
    osc.frequency.exponentialRampToValueAtTime(2800, now + 0.055);
    const env = c.createGain();
    env.gain.setValueAtTime(0.34, now);
    env.gain.exponentialRampToValueAtTime(0.001, now + 0.065);
    osc.connect(env); env.connect(masterGain);
    osc.start(now); osc.stop(now + 0.07);
  }

  function playDamageHit() {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    const osc = c.createOscillator();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(115, now);
    osc.frequency.exponentialRampToValueAtTime(36, now + 0.16);
    const env = c.createGain();
    env.gain.setValueAtTime(0.78, now);
    env.gain.exponentialRampToValueAtTime(0.001, now + 0.18);
    osc.connect(env); env.connect(masterGain);
    osc.start(now); osc.stop(now + 0.2);
  }

  function playKillConfirm() {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    [660, 990, 1320].forEach((freq, i) => {
      const osc = c.createOscillator();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(freq, now + i * 0.07);
      const env = c.createGain();
      env.gain.setValueAtTime(0.26, now + i * 0.07);
      env.gain.exponentialRampToValueAtTime(0.001, now + i * 0.07 + 0.16);
      osc.connect(env); env.connect(masterGain);
      osc.start(now + i * 0.07);
      osc.stop(now + i * 0.07 + 0.18);
    });
  }

  function playWeaponSwitch() {
    const c = ensureContext();
    if (!c || muted) return;
    playMechanicalClick(c.currentTime, 0.35, 1100);
    playMechanicalClick(c.currentTime + 0.06, 0.25, 1600);
  }

  function playCountdownBeep(isGo) {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    const osc = c.createOscillator();
    osc.type = 'sine';
    osc.frequency.value = isGo ? 1046 : 620;
    const env = c.createGain();
    env.gain.setValueAtTime(0.26, now);
    env.gain.exponentialRampToValueAtTime(0.001, now + (isGo ? 0.28 : 0.12));
    osc.connect(env); env.connect(masterGain);
    osc.start(now); osc.stop(now + (isGo ? 0.3 : 0.14));
  }

  function updateFootsteps(distMoved, stance, sprinting) {
    const c = ensureContext();
    if (!c || muted) return;
    lastStepDist += distMoved;
    const stride = stance === 2 ? 62 : (stance === 1 ? 48 : (sprinting ? 30 : 38));
    if (lastStepDist >= stride) {
      lastStepDist = 0;
      const now = c.currentTime;
      const nSrc = ctx.createBufferSource();
      nSrc.buffer = noiseBuffer;
      const lp = ctx.createBiquadFilter();
      lp.type = 'bandpass';
      lp.frequency.value = 320 + Math.random() * 150;
      lp.Q.value = 1.6;
      const env = ctx.createGain();
      const vol = stance === 2 ? 0.05 : (stance === 1 ? 0.09 : (sprinting ? 0.24 : 0.17));
      env.gain.setValueAtTime(vol, now);
      env.gain.exponentialRampToValueAtTime(0.001, now + 0.075);
      nSrc.connect(lp); lp.connect(env); env.connect(masterGain);
      nSrc.start(now); nSrc.stop(now + 0.085);
    }
  }

  function setPaused(paused) {
    if (!ctx) return;
    if (paused) {
      ctx.suspend().catch(() => {});
    } else if (!muted) {
      ctx.resume().catch(() => {});
    }
  }

  function stopAll() {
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
    playKnifeSlash,
    playPickup,
    playHitMarker,
    playDamageHit,
    playKillConfirm,
    playWeaponSwitch,
    playCountdownBeep,
    updateFootsteps,
  };
})();
