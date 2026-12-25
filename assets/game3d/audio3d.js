// Procedural 3D Tactical Audio Engine (Web Audio API — 100% Offline, Zero External Files)
window.DeltaAudio3D = (function () {
  let ctx = null;
  let masterGain = null;
  let reverbNode = null;
  let noiseBuffer = null;
  let windSource = null;
  let windGain = null;
  let muted = false;
  let lastStepDist = 0;

  function ensureContext() {
    if (!ctx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      ctx = new AC();

      masterGain = ctx.createGain();
      masterGain.gain.value = muted ? 0 : 0.85;
      masterGain.connect(ctx.destination);

      // Build shared white-noise buffer (2 seconds)
      const len = ctx.sampleRate * 2;
      noiseBuffer = ctx.createBuffer(1, len, ctx.sampleRate);
      const data = noiseBuffer.getChannelData(0);
      for (let i = 0; i < len; i++) {
        data[i] = Math.random() * 2 - 1;
      }

      // Outdoor canyon / valley reverb impulse response
      reverbNode = ctx.createConvolver();
      const irLen = Math.floor(ctx.sampleRate * 1.15);
      const irBuf = ctx.createBuffer(2, irLen, ctx.sampleRate);
      for (let ch = 0; ch < 2; ch++) {
        const ir = irBuf.getChannelData(ch);
        for (let i = 0; i < irLen; i++) {
          const decay = Math.pow(1 - i / irLen, 2.8);
          ir[i] = (Math.random() * 2 - 1) * decay * 0.35;
        }
      }
      reverbNode.buffer = irBuf;
      const revGain = ctx.createGain();
      revGain.gain.value = 0.42;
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
    filter.frequency.value = 260;
    filter.Q.value = 1.4;

    windGain = ctx.createGain();
    windGain.gain.value = 0.045;

    windSource.connect(filter);
    filter.connect(windGain);
    windGain.connect(masterGain);
    windSource.start();
  }

  function setMuted(isMuted) {
    muted = !!isMuted;
    if (masterGain && ctx) {
      masterGain.gain.setTargetAtTime(muted ? 0 : 0.85, ctx.currentTime, 0.03);
    }
  }

  // Distance attenuation & stereo panner relative to listener position/yaw
  function spatialGainAndPan(sx, sz, lx, lz, lYaw) {
    const dx = sx - lx;
    const dz = sz - lz;
    const dist = Math.hypot(dx, dz);
    const atten = Math.max(0.0, Math.min(1.0, 1.0 - dist / 820.0));
    const gain = atten * atten;
    // Right vector for listener yaw is (-sin(yaw), cos(yaw))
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

  function playSniperShot(sx, sz, lx, lz, lYaw) {
    const c = ensureContext();
    if (!c || muted) return;
    const sp = spatialGainAndPan(sx, sz, lx, lz, lYaw);
    if (sp.gain < 0.02) return;
    const now = c.currentTime;

    // 1. Sub-bass chest punch
    const osc = c.createOscillator();
    osc.type = 'triangle';
    osc.frequency.setValueAtTime(145, now);
    osc.frequency.exponentialRampToValueAtTime(28, now + 0.24);
    const oscEnv = c.createGain();
    oscEnv.gain.setValueAtTime(1.1 * sp.gain, now);
    oscEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.26);
    osc.connect(oscEnv);
    connectSpatial(oscEnv, sp.pan, 1.0, true);
    osc.start(now);
    osc.stop(now + 0.28);

    // 2. Supersonic crack noise burst
    const nSrc = c.createBufferSource();
    nSrc.buffer = noiseBuffer;
    const bp = c.createBiquadFilter();
    bp.type = 'bandpass';
    bp.frequency.setValueAtTime(1300, now);
    bp.frequency.exponentialRampToValueAtTime(260, now + 0.34);
    bp.Q.value = 0.75;
    const nEnv = c.createGain();
    nEnv.gain.setValueAtTime(1.25 * sp.gain, now);
    nEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.36);
    nSrc.connect(bp);
    bp.connect(nEnv);
    connectSpatial(nEnv, sp.pan, 1.0, true);
    nSrc.start(now);
    nSrc.stop(now + 0.38);

    // 3. Bolt-action metallic rack click if shot is local/close
    if (sp.dist < 60) {
      playMechanicalClick(now + 0.48, 0.32, 920);
      playMechanicalClick(now + 0.62, 0.28, 1280);
    }
  }

  function playPistolShot(sx, sz, lx, lz, lYaw) {
    const c = ensureContext();
    if (!c || muted) return;
    const sp = spatialGainAndPan(sx, sz, lx, lz, lYaw);
    if (sp.gain < 0.02) return;
    const now = c.currentTime;

    const osc = c.createOscillator();
    osc.type = 'sawtooth';
    osc.frequency.setValueAtTime(220, now);
    osc.frequency.exponentialRampToValueAtTime(55, now + 0.09);
    const oEnv = c.createGain();
    oEnv.gain.setValueAtTime(0.65 * sp.gain, now);
    oEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.11);
    osc.connect(oEnv);
    connectSpatial(oEnv, sp.pan, 1.0, true);
    osc.start(now);
    osc.stop(now + 0.12);

    const nSrc = c.createBufferSource();
    nSrc.buffer = noiseBuffer;
    const hp = c.createBiquadFilter();
    hp.type = 'bandpass';
    hp.frequency.setValueAtTime(1850, now);
    hp.frequency.exponentialRampToValueAtTime(480, now + 0.13);
    hp.Q.value = 0.9;
    const nEnv = c.createGain();
    nEnv.gain.setValueAtTime(0.95 * sp.gain, now);
    nEnv.gain.exponentialRampToValueAtTime(0.001, now + 0.15);
    nSrc.connect(hp);
    hp.connect(nEnv);
    connectSpatial(nEnv, sp.pan, 1.0, true);
    nSrc.start(now);
    nSrc.stop(now + 0.16);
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
    bp.frequency.setValueAtTime(2800, now);
    bp.frequency.exponentialRampToValueAtTime(620, now + 0.16);
    bp.Q.value = 2.4;
    const env = c.createGain();
    env.gain.setValueAtTime(0.01, now);
    env.gain.linearRampToValueAtTime(0.65 * sp.gain, now + 0.04);
    env.gain.exponentialRampToValueAtTime(0.001, now + 0.18);
    nSrc.connect(bp);
    bp.connect(env);
    connectSpatial(env, sp.pan, 1.0, false);
    nSrc.start(now);
    nSrc.stop(now + 0.2);
  }

  function playHitMarker() {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    const osc = c.createOscillator();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(1950, now);
    osc.frequency.exponentialRampToValueAtTime(2700, now + 0.055);
    const env = c.createGain();
    env.gain.setValueAtTime(0.32, now);
    env.gain.exponentialRampToValueAtTime(0.001, now + 0.065);
    osc.connect(env);
    env.connect(masterGain);
    osc.start(now);
    osc.stop(now + 0.07);
  }

  function playDamageHit() {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    const osc = c.createOscillator();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(110, now);
    osc.frequency.exponentialRampToValueAtTime(38, now + 0.16);
    const env = c.createGain();
    env.gain.setValueAtTime(0.75, now);
    env.gain.exponentialRampToValueAtTime(0.001, now + 0.18);
    osc.connect(env);
    env.connect(masterGain);
    osc.start(now);
    osc.stop(now + 0.2);
  }

  function playKillConfirm() {
    const c = ensureContext();
    if (!c || muted) return;
    const now = c.currentTime;
    [660, 990].forEach((freq, i) => {
      const osc = c.createOscillator();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(freq, now + i * 0.08);
      const env = c.createGain();
      env.gain.setValueAtTime(0.28, now + i * 0.08);
      env.gain.exponentialRampToValueAtTime(0.001, now + i * 0.08 + 0.16);
      osc.connect(env);
      env.connect(masterGain);
      osc.start(now + i * 0.08);
      osc.stop(now + i * 0.08 + 0.18);
    });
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

  function playWeaponSwitch() {
    const c = ensureContext();
    if (!c || muted) return;
    playMechanicalClick(c.currentTime, 0.35, 1100);
    playMechanicalClick(c.currentTime + 0.06, 0.25, 1550);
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
    osc.connect(env);
    env.connect(masterGain);
    osc.start(now);
    osc.stop(now + (isGo ? 0.3 : 0.14));
  }

  function updateFootsteps(distMoved, crouching) {
    const c = ensureContext();
    if (!c || muted) return;
    lastStepDist += distMoved;
    const stride = crouching ? 52 : 38;
    if (lastStepDist >= stride) {
      lastStepDist = 0;
      const now = c.currentTime;
      const nSrc = c.createBufferSource();
      nSrc.buffer = noiseBuffer;
      const lp = c.createBiquadFilter();
      lp.type = 'bandpass';
      lp.frequency.value = 340 + Math.random() * 140;
      lp.Q.value = 1.6;
      const env = c.createGain();
      const vol = crouching ? 0.08 : 0.19;
      env.gain.setValueAtTime(vol, now);
      env.gain.exponentialRampToValueAtTime(0.001, now + 0.075);
      nSrc.connect(lp);
      lp.connect(env);
      env.connect(masterGain);
      nSrc.start(now);
      nSrc.stop(now + 0.085);
    }
  }

  return {
    unlock: ensureContext,
    setMuted,
    playSniperShot,
    playPistolShot,
    playKnifeSlash,
    playHitMarker,
    playDamageHit,
    playKillConfirm,
    playWeaponSwitch,
    playCountdownBeep,
    updateFootsteps,
  };
})();
