// Delta Local Force v3.0 — AAA Open-World 3D FPS WebGL Engine (Three.js, 100% Offline)
// Features: Houses & Facilities, Dug-Out Trenches, Elevated Platforms & Ramps, Corridors,
// Glowing Rewards, 3D Sky Waypoint Beacon, 6 Weapons w/ Tactical Gloved Hands,
// Detailed Spec-Ops 3D Soldiers (Stand/Crouch/Prone), 60FPS Smooth Interpolation, Target Lock Crosshair.
(function () {
  const SQUAD_COLORS = [
    0x4caf50, 0x2196f3, 0xff9800, 0xe91e63,
    0x00bcd4, 0x9c27b0, 0xffeb3b, 0xff5722
  ];

  let renderer, scene, camera, sunLight;
  let mapData = null;
  let localPlayerId = null;
  let localPlayerName = '';
  let localYaw = 0;
  let localPitch = 0;
  let isScoped = false;

  // Smooth interpolated camera state (eliminates 20Hz jitter completely!)
  let smoothCamX = 1200;
  let smoothCamY = 32;
  let smoothCamZ = 900;
  let smoothEyeH = 32.5;
  let camInitialized = false;

  // Scene dynamic maps
  const soldierMap = new Map();
  const projectileMeshes = new Map();
  const pickupMeshes = new Map();
  const dynamicEffects = [];
  const bushes = [];
  let dustParticles = null;
  let waypointBeacon = null;
  let waypointTarget = null; // {x, y}

  // First-person weapon rig & all 6 weapons
  let weaponRig = null;
  const weaponMeshes = {};
  let muzzleFlashMesh = null;
  let muzzleLight = null;
  let currentWeapon = 'assault';
  let recoilAmount = 0;
  let knifeSlashProgress = 0;
  let muzzleTimer = 0;
  let walkBobPhase = 0;

  // Latest authoritative snapshots
  let latestPlayers = [];
  let latestProjectiles = [];
  let latestPickups = [];
  let prevLocalHp = 100;
  let lastCountdownBeep = -1;

  // HUD DOM refs
  const labelsLayer = document.getElementById('labels-layer');
  const scopeOverlay = document.getElementById('scope-overlay');
  const redDotOverlay = document.getElementById('reddot-overlay');
  const crosshairEl = document.getElementById('crosshair');
  const hitmarkerEl = document.getElementById('hitmarker');
  const damageVignette = document.getElementById('damage-vignette');
  const compassStrip = document.getElementById('compass-text');
  const waypointHud = document.getElementById('waypoint-dist');
  const radarCanvas = document.getElementById('radar');
  const radarCtx = radarCanvas ? radarCanvas.getContext('2d') : null;

  let hitmarkerTimer = 0;
  let damageFlash = 0;

  // Deterministic terrain & surface heights matching Dart's GameMap identically!
  function terrainHeight(x, y) {
    if (!mapData) return 0;
    const w = mapData.width;
    const h = mapData.height;
    if (mapData.id === 'old_depot') {
      const nx = (x - w * 0.5) / (w * 0.5);
      const ny = (y - h * 0.5) / (h * 0.5);
      const edge = Math.max(0.0, (nx * nx + ny * ny) - 0.58);
      return edge * 24.0 + Math.sin(x * 0.0045) * Math.cos(y * 0.005) * 4.5;
    }
    const h1 = Math.sin(x * 0.0042) * Math.cos(y * 0.0048) * 18.0;
    const h2 = Math.sin((x + y) * 0.0028) * 10.0;
    const h3 = Math.cos(x * 0.011 - y * 0.009) * 3.5;
    const dx = (x - w * 0.5) / 520.0;
    const dy = (y - h * 0.5) / 400.0;
    const centerFlat = Math.max(0.18, Math.min(1.0, dx * dx + dy * dy));
    return (h1 + h2 + h3) * centerFlat;
  }

  function surfaceHeight(x, y) {
    const base = terrainHeight(x, y);
    if (!mapData) return base;
    for (let i = 0; i < mapData.obstacles.length; i++) {
      const o = mapData.obstacles[i];
      if (x < o.x || x > o.x + o.w || y < o.y || y > o.y + o.h) continue;
      if (o.t === 'platform') return base + o.h3d;
      if (o.t === 'ramp') {
        let f = 0.5;
        if (o.rd === 'posX') f = (x - o.x) / o.w;
        else if (o.rd === 'negX') f = 1 - (x - o.x) / o.w;
        else if (o.rd === 'posY') f = (y - o.y) / o.h;
        else if (o.rd === 'negY') f = 1 - (y - o.y) / o.h;
        return base + o.h3d * Math.max(0, Math.min(1, f));
      }
      if (o.t === 'trench') return base - Math.abs(o.h3d);
    }
    return base;
  }

  function hash2(x, y) {
    const s = Math.sin(x * 127.1 + y * 311.7) * 43758.5453;
    return s - Math.floor(s);
  }

  function makeCanvasTexture(size, drawFn, repeatX, repeatY) {
    const c = document.createElement('canvas');
    c.width = size; c.height = size;
    drawFn(c.getContext('2d'), size);
    const tex = new THREE.CanvasTexture(c);
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    if (repeatX && repeatY) tex.repeat.set(repeatX, repeatY);
    tex.anisotropy = 4;
    return tex;
  }

  function buildTextures(isDepot) {
    const groundTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = isDepot ? '#49504c' : '#c7a46c';
      g.fillRect(0, 0, s, s);
      for (let y = 0; y < s; y += 2) {
        g.fillStyle = isDepot
          ? `rgba(255,255,255,${0.02 + hash2(y, 3) * 0.035})`
          : `rgba(145,105,52,${0.06 + Math.sin(y * 0.16) * 0.045})`;
        g.fillRect(0, y, s, 2);
      }
      for (let i = 0; i < 1800; i++) {
        const x = hash2(i, 1) * s;
        const y = hash2(i, 2) * s;
        const r = 1 + hash2(i, 3) * 2.5;
        g.fillStyle = hash2(i, 4) > 0.5
          ? (isDepot ? 'rgba(28,32,30,0.32)' : 'rgba(105,74,36,0.28)')
          : (isDepot ? 'rgba(135,144,138,0.2)' : 'rgba(244,220,178,0.26)');
        g.fillRect(x, y, r, r);
      }
    }, 28, 20);

    const wallTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = isDepot ? '#5c6461' : '#bea37c';
      g.fillRect(0, 0, s, s);
      const rows = 8, rh = s / rows;
      g.strokeStyle = isDepot ? 'rgba(28,32,31,0.45)' : 'rgba(92,72,46,0.42)';
      g.lineWidth = 2;
      for (let r = 0; r < rows; r++) {
        const y = r * rh;
        g.beginPath(); g.moveTo(0, y); g.lineTo(s, y); g.stroke();
        const off = (r % 2) * 32;
        for (let x = off; x < s; x += 64) {
          g.beginPath(); g.moveTo(x, y); g.lineTo(x, y + rh); g.stroke();
        }
      }
      const grad = g.createLinearGradient(0, s * 0.65, 0, s);
      grad.addColorStop(0, 'rgba(18,16,12,0)');
      grad.addColorStop(1, 'rgba(18,16,12,0.48)');
      g.fillStyle = grad;
      g.fillRect(0, s * 0.65, s, s * 0.35);
    }, 2, 1);

    const houseTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = isDepot ? '#4e5859' : '#d1ba95';
      g.fillRect(0, 0, s, s);
      // Horizontal floor molding
      g.fillStyle = isDepot ? '#333b3c' : '#a88f68';
      g.fillRect(0, s * 0.48, s, 8);
      // Recessed tactical windows with shutters/frames
      const winPositions = [
        [34, 42], [110, 42], [186, 42],
        [34, 152], [186, 152]
      ];
      for (const [wx, wy] of winPositions) {
        g.fillStyle = '#1b2428';
        g.fillRect(wx, wy, 38, 48);
        g.strokeStyle = isDepot ? '#788486' : '#7a5d3b';
        g.lineWidth = 4;
        g.strokeRect(wx, wy, 38, 48);
        g.fillStyle = 'rgba(255,220,160,0.14)';
        g.fillRect(wx + 4, wy + 4, 14, 18);
      }
      // Doorway at bottom center
      g.fillStyle = '#2d2116';
      g.fillRect(104, 156, 48, 100);
      g.strokeStyle = '#6c4f31';
      g.lineWidth = 4;
      g.strokeRect(104, 156, 48, 100);
      // Grime base
      const grad = g.createLinearGradient(0, s * 0.78, 0, s);
      grad.addColorStop(0, 'rgba(0,0,0,0)');
      grad.addColorStop(1, 'rgba(0,0,0,0.38)');
      g.fillStyle = grad;
      g.fillRect(0, s * 0.78, s, s * 0.22);
    }, 1, 1);

    const crateTex = makeCanvasTexture(256, (g, s) => {
      if (isDepot) {
        g.fillStyle = '#33594a';
        g.fillRect(0, 0, s, s);
        for (let x = 0; x < s; x += 16) {
          g.fillStyle = 'rgba(0,0,0,0.24)'; g.fillRect(x, 0, 5, s);
          g.fillStyle = 'rgba(255,255,255,0.11)'; g.fillRect(x + 5, 0, 3, s);
        }
        g.strokeStyle = '#20382e'; g.lineWidth = 12; g.strokeRect(6, 6, s - 12, s - 12);
      } else {
        g.fillStyle = '#8d6238';
        g.fillRect(0, 0, s, s);
        for (let y = 0; y < s; y += 32) {
          g.fillStyle = y % 64 === 0 ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.08)';
          g.fillRect(0, y, s, 32);
          g.fillStyle = 'rgba(40,22,8,0.45)'; g.fillRect(0, y, s, 2);
        }
        g.strokeStyle = '#4e3319'; g.lineWidth = 14; g.strokeRect(7, 7, s - 14, s - 14);
        g.lineWidth = 10;
        g.beginPath(); g.moveTo(14, 14); g.lineTo(s - 14, s - 14); g.moveTo(s - 14, 14); g.lineTo(14, s - 14); g.stroke();
      }
    }, 1, 1);

    const platformTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = '#535a56';
      g.fillRect(0, 0, s, s);
      g.strokeStyle = 'rgba(255,200,60,0.5)';
      g.lineWidth = 8;
      g.strokeRect(6, 6, s - 12, s - 12);
      g.strokeStyle = 'rgba(255,255,255,0.08)';
      g.lineWidth = 2;
      for (let i = 32; i < s; i += 32) {
        g.beginPath(); g.moveTo(i, 0); g.lineTo(i, s); g.stroke();
        g.beginPath(); g.moveTo(0, i); g.lineTo(s, i); g.stroke();
      }
    }, 2, 2);

    const trenchTex = makeCanvasTexture(128, (g, s) => {
      g.fillStyle = '#5d4732';
      g.fillRect(0, 0, s, s);
      for (let y = 0; y < s; y += 16) {
        g.fillStyle = y % 32 === 0 ? 'rgba(0,0,0,0.18)' : 'rgba(255,255,255,0.05)';
        g.fillRect(0, y, s, 14);
      }
    }, 4, 2);

    const rockTex = makeCanvasTexture(128, (g, s) => {
      g.fillStyle = isDepot ? '#626663' : '#a18664';
      g.fillRect(0, 0, s, s);
      for (let i = 0; i < 600; i++) {
        g.fillStyle = hash2(i, 7) > 0.5 ? 'rgba(40,34,26,0.28)' : 'rgba(235,215,185,0.22)';
        g.fillRect(hash2(i, 5) * s, hash2(i, 6) * s, 4, 3);
      }
    }, 2, 2);

    return { groundTex, wallTex, houseTex, crateTex, platformTex, trenchTex, rockTex };
  }

  function initRenderer() {
    renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(window.innerWidth, window.innerHeight);
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.1;
    document.getElementById('canvas-host').appendChild(renderer.domElement);

    scene = new THREE.Scene();
    camera = new THREE.PerspectiveCamera(72, window.innerWidth / window.innerHeight, 1.5, 4200);
    scene.add(camera);

    buildAll6WeaponViewmodels();

    window.addEventListener('resize', () => {
      if (!renderer || !camera) return;
      camera.aspect = window.innerWidth / window.innerHeight;
      camera.updateProjectionMatrix();
      renderer.setSize(window.innerWidth, window.innerHeight);
    });
  }

  function addGlovedHands(parent, sleeveMat, gloveMat, leftPos, rightPos) {
    const rHand = new THREE.Mesh(new THREE.BoxGeometry(0.11, 0.11, 0.16), gloveMat);
    rHand.position.set(rightPos[0], rightPos[1], rightPos[2]);
    parent.add(rHand);
    const rArm = new THREE.Mesh(new THREE.CylinderGeometry(0.055, 0.065, 0.42, 8), sleeveMat);
    rArm.rotation.x = Math.PI / 2.4;
    rArm.position.set(rightPos[0] + 0.04, rightPos[1] - 0.1, rightPos[2] + 0.24);
    parent.add(rArm);

    if (leftPos) {
      const lHand = new THREE.Mesh(new THREE.BoxGeometry(0.10, 0.10, 0.15), gloveMat);
      lHand.position.set(leftPos[0], leftPos[1], leftPos[2]);
      parent.add(lHand);
      const lArm = new THREE.Mesh(new THREE.CylinderGeometry(0.05, 0.062, 0.46, 8), sleeveMat);
      lArm.rotation.set(Math.PI / 2.2, 0.35, -0.35);
      lArm.position.set(leftPos[0] - 0.16, leftPos[1] - 0.12, leftPos[2] + 0.22);
      parent.add(lArm);
    }
  }

  function buildAll6WeaponViewmodels() {
    weaponRig = new THREE.Group();
    camera.add(weaponRig);

    const gunMetal = new THREE.MeshStandardMaterial({ color: 0x262b2d, metalness: 0.78, roughness: 0.30 });
    const darkPoly = new THREE.MeshStandardMaterial({ color: 0x1a1e1d, metalness: 0.22, roughness: 0.75 });
    const tanStock = new THREE.MeshStandardMaterial({ color: 0x867452, metalness: 0.12, roughness: 0.72 });
    const woodMat = new THREE.MeshStandardMaterial({ color: 0x6f4324, roughness: 0.78 });
    const steelBlade = new THREE.MeshStandardMaterial({ color: 0xe1ecf2, metalness: 0.94, roughness: 0.16 });
    const lensMat = new THREE.MeshStandardMaterial({ color: 0x1d68b5, metalness: 0.95, roughness: 0.08 });
    const redGlow = new THREE.MeshBasicMaterial({ color: 0xff3b3b });
    const greenGlow = new THREE.MeshBasicMaterial({ color: 0x69f0ae });
    const sleeveMat = new THREE.MeshStandardMaterial({ color: 0x5c533c, roughness: 0.88 });
    const gloveMat = new THREE.MeshStandardMaterial({ color: 0x242724, roughness: 0.8 });

    // 1. M4A1 Tactical Assault Rifle
    const assault = new THREE.Group();
    assault.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.11, 0.13, 0.56), gunMetal), { position: new THREE.Vector3(0, 0.02, -0.05) }));
    assault.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.11, 0.42), tanStock), { position: new THREE.Vector3(0, 0.01, -0.52) }));
    const aBarrel = new THREE.Mesh(new THREE.CylinderGeometry(0.02, 0.024, 0.46, 10), gunMetal);
    aBarrel.rotation.x = Math.PI / 2; aBarrel.position.set(0, 0.03, -0.92); assault.add(aBarrel);
    const aMag = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.24, 0.10), darkPoly);
    aMag.position.set(0, -0.14, -0.18); aMag.rotation.x = 0.22; assault.add(aMag);
    const aOptic = new THREE.Mesh(new THREE.BoxGeometry(0.075, 0.075, 0.14), darkPoly);
    aOptic.position.set(0, 0.125, -0.04); assault.add(aOptic);
    const aDot = new THREE.Mesh(new THREE.CircleGeometry(0.01, 8), redGlow);
    aDot.position.set(0, 0.125, 0.035); assault.add(aDot);
    addGlovedHands(assault, sleeveMat, gloveMat, [-0.04, -0.07, -0.44], [0.02, -0.11, 0.16]);
    assault.position.set(0.30, -0.33, -0.66);
    weaponRig.add(assault);
    weaponMeshes.assault = assault;

    // 2. M24 Tactical Sniper Rifle
    const sniper = new THREE.Group();
    sniper.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.11, 0.14, 0.95), tanStock), { position: new THREE.Vector3(0, -0.04, 0.12) }));
    sniper.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.11, 0.45), gunMetal), { position: new THREE.Vector3(0, 0.03, -0.05) }));
    const sBarrel = new THREE.Mesh(new THREE.CylinderGeometry(0.022, 0.028, 1.15, 10), gunMetal);
    sBarrel.rotation.x = Math.PI / 2; sBarrel.position.set(0, 0.04, -0.78); sniper.add(sBarrel);
    const sSupp = new THREE.Mesh(new THREE.CylinderGeometry(0.035, 0.035, 0.28, 10), darkPoly);
    sSupp.rotation.x = Math.PI / 2; sSupp.position.set(0, 0.04, -1.42); sniper.add(sSupp);
    const sScope = new THREE.Mesh(new THREE.CylinderGeometry(0.042, 0.036, 0.48, 12), gunMetal);
    sScope.rotation.x = Math.PI / 2; sScope.position.set(0, 0.135, -0.08); sniper.add(sScope);
    const sLens = new THREE.Mesh(new THREE.CircleGeometry(0.034, 12), lensMat);
    sLens.position.set(0, 0.135, 0.165); sniper.add(sLens);
    addGlovedHands(sniper, sleeveMat, gloveMat, [-0.04, -0.09, -0.46], [0.02, -0.11, 0.16]);
    sniper.position.set(0.32, -0.34, -0.68);
    weaponRig.add(sniper);
    weaponMeshes.sniper = sniper;

    // 3. MP5 Tactical SMG
    const smg = new THREE.Group();
    smg.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.11, 0.42), darkPoly), { position: new THREE.Vector3(0, 0.02, -0.08) }));
    const smgSupp = new THREE.Mesh(new THREE.CylinderGeometry(0.03, 0.03, 0.34, 10), gunMetal);
    smgSupp.rotation.x = Math.PI / 2; smgSupp.position.set(0, 0.02, -0.44); smg.add(smgSupp);
    const smgMag = new THREE.Mesh(new THREE.BoxGeometry(0.045, 0.26, 0.065), gunMetal);
    smgMag.position.set(0, -0.15, -0.22); smgMag.rotation.x = 0.26; smg.add(smgMag);
    addGlovedHands(smg, sleeveMat, gloveMat, [-0.04, -0.07, -0.30], [0.02, -0.10, 0.12]);
    smg.position.set(0.28, -0.31, -0.60);
    weaponRig.add(smg);
    weaponMeshes.smg = smg;

    // 4. M870 Tactical Shotgun
    const shotgun = new THREE.Group();
    shotgun.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.11, 0.13, 0.50), gunMetal), { position: new THREE.Vector3(0, 0.01, -0.04) }));
    const sgTop = new THREE.Mesh(new THREE.CylinderGeometry(0.028, 0.028, 0.92, 10), gunMetal);
    sgTop.rotation.x = Math.PI / 2; sgTop.position.set(0, 0.055, -0.68); shotgun.add(sgTop);
    const sgTube = new THREE.Mesh(new THREE.CylinderGeometry(0.024, 0.024, 0.80, 10), darkPoly);
    sgTube.rotation.x = Math.PI / 2; sgTube.position.set(0, -0.005, -0.62); shotgun.add(sgTube);
    const sgPump = new THREE.Mesh(new THREE.BoxGeometry(0.10, 0.09, 0.28), woodMat);
    sgPump.position.set(0, -0.02, -0.52); shotgun.add(sgPump);
    addGlovedHands(shotgun, sleeveMat, gloveMat, [-0.03, -0.08, -0.52], [0.02, -0.11, 0.16]);
    shotgun.position.set(0.31, -0.34, -0.66);
    weaponRig.add(shotgun);
    weaponMeshes.shotgun = shotgun;

    // 5. M9 Tactical Pistol
    const pistol = new THREE.Group();
    pistol.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.075, 0.085, 0.42), gunMetal), { position: new THREE.Vector3(0, 0.04, -0.08) }));
    const pGrip = new THREE.Mesh(new THREE.BoxGeometry(0.068, 0.19, 0.11), darkPoly);
    pGrip.position.set(0, -0.08, 0.06); pGrip.rotation.x = 0.22; pistol.add(pGrip);
    pistol.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.012, 0.014, 0.012), greenGlow), { position: new THREE.Vector3(-0.02, 0.09, 0.11) }));
    pistol.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.012, 0.014, 0.012), greenGlow), { position: new THREE.Vector3(0.02, 0.09, 0.11) }));
    addGlovedHands(pistol, sleeveMat, gloveMat, null, [0.0, -0.10, 0.09]);
    pistol.position.set(0.27, -0.30, -0.62);
    weaponRig.add(pistol);
    weaponMeshes.pistol = pistol;

    // 6. Combat Knife
    const knife = new THREE.Group();
    const kHandle = new THREE.Mesh(new THREE.CylinderGeometry(0.025, 0.028, 0.22, 8), darkPoly);
    kHandle.rotation.x = Math.PI / 2.2; kHandle.position.set(0, -0.04, 0.12); knife.add(kHandle);
    knife.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.025, 0.025), gunMetal), { position: new THREE.Vector3(0, 0, 0.01) }));
    knife.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(0.012, 0.058, 0.38), steelBlade), { position: new THREE.Vector3(0, 0.01, -0.19) }));
    addGlovedHands(knife, sleeveMat, gloveMat, null, [0.0, -0.06, 0.14]);
    knife.position.set(0.32, -0.28, -0.58);
    knife.rotation.set(0.15, 0.25, -0.2);
    weaponRig.add(knife);
    weaponMeshes.knife = knife;

    // Muzzle flash star & point light
    const flashMat = new THREE.MeshBasicMaterial({
      color: 0xffe082, transparent: true, opacity: 0.95,
      blending: THREE.AdditiveBlending, depthWrite: false
    });
    muzzleFlashMesh = new THREE.Mesh(new THREE.OctahedronGeometry(0.14, 0), flashMat);
    muzzleFlashMesh.visible = false;
    weaponRig.add(muzzleFlashMesh);

    muzzleLight = new THREE.PointLight(0xffb74d, 0, 140);
    muzzleLight.position.set(0.28, -0.15, -1.2);
    camera.add(muzzleLight);

    setActiveWeaponMesh('assault');
  }

  function setActiveWeaponMesh(w) {
    currentWeapon = w;
    for (const [key, mesh] of Object.entries(weaponMeshes)) {
      mesh.visible = !isScoped && key === w;
    }
    if (isScoped && w !== 'sniper' && w !== 'assault' && w !== 'smg') {
      setScoped(false);
    }
  }

  function setScoped(scoped) {
    const canScope = currentWeapon === 'sniper' || currentWeapon === 'assault' || currentWeapon === 'smg';
    isScoped = !!scoped && canScope;
    const isSniperScope = isScoped && currentWeapon === 'sniper';
    const isRedDot = isScoped && !isSniperScope;

    if (scopeOverlay) scopeOverlay.style.display = isSniperScope ? 'block' : 'none';
    if (redDotOverlay) redDotOverlay.style.display = isRedDot ? 'block' : 'none';
    if (crosshairEl) crosshairEl.style.display = isScoped ? 'none' : 'block';
    for (const [key, mesh] of Object.entries(weaponMeshes)) {
      mesh.visible = !isScoped && key === currentWeapon;
    }
  }

  function buildWorld(map) {
    mapData = map;
    const isDepot = map.id === 'old_depot';

    for (let i = scene.children.length - 1; i >= 0; i--) {
      if (scene.children[i] !== camera) scene.remove(scene.children[i]);
    }
    soldierMap.clear();
    projectileMeshes.clear();
    pickupMeshes.clear();
    dynamicEffects.length = 0;
    bushes.length = 0;
    waypointBeacon = null;
    labelsLayer.innerHTML = '';

    const fogColor = isDepot ? 0x6c7c86 : 0xe0ba84;
    scene.background = new THREE.Color(fogColor);
    scene.fog = new THREE.FogExp2(fogColor, isDepot ? 0.00062 : 0.00052);

    // Realistic Atmospheric Sky Dome
    const skyMat = new THREE.ShaderMaterial({
      side: THREE.BackSide,
      depthWrite: false,
      uniforms: {
        topColor: { value: new THREE.Color(isDepot ? 0x35485a : 0x1e5ea8) },
        midColor: { value: new THREE.Color(isDepot ? 0x6d7d88 : 0xbad0db) },
        bottomColor: { value: new THREE.Color(isDepot ? 0x89949a : 0xedc68d) }
      },
      vertexShader: `varying vec3 vWP; void main(){ vec4 wp = modelMatrix * vec4(position,1.0); vWP=wp.xyz; gl_Position=projectionMatrix*viewMatrix*wp; }`,
      fragmentShader: `uniform vec3 topColor,midColor,bottomColor; varying vec3 vWP; void main(){ float h=normalize(vWP).y; vec3 c=mix(bottomColor,midColor,smoothstep(-0.04,0.22,h)); c=mix(c,topColor,smoothstep(0.18,0.72,h)); gl_FragColor=vec4(c,1.0); }`
    });
    scene.add(new THREE.Mesh(new THREE.SphereGeometry(3500, 24, 16), skyMat));

    scene.add(new THREE.HemisphereLight(isDepot ? 0xb4cadb : 0xfff2d6, isDepot ? 0x383d3b : 0x8c6c44, isDepot ? 0.88 : 0.96));

    sunLight = new THREE.DirectionalLight(isDepot ? 0xdbe6f0 : 0xfff0c8, isDepot ? 1.15 : 1.48);
    sunLight.position.set(map.width * 0.5 + 800, 860, map.height * 0.5 - 640);
    sunLight.target.position.set(map.width * 0.5, 0, map.height * 0.5);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.width = 1024;
    sunLight.shadow.mapSize.height = 1024;
    sunLight.shadow.camera.near = 150;
    sunLight.shadow.camera.far = 2800;
    const d = 1280;
    sunLight.shadow.camera.left = -d; sunLight.shadow.camera.right = d;
    sunLight.shadow.camera.top = d; sunLight.shadow.camera.bottom = -d;
    sunLight.shadow.bias = -0.0008;
    scene.add(sunLight);
    scene.add(sunLight.target);

    if (!isDepot) {
      const sunDisc = new THREE.Mesh(
        new THREE.SphereGeometry(85, 16, 16),
        new THREE.MeshBasicMaterial({ color: 0xfff8d6, fog: false })
      );
      sunDisc.position.set(map.width * 0.5 + 1850, 1250, map.height * 0.5 - 1400);
      scene.add(sunDisc);
    }

    const tex = buildTextures(isDepot);

    // Huge Sculpted 3D Open-World Terrain Mesh (2400x1800 + rolling hills beyond)
    const terrainGeo = new THREE.PlaneGeometry(map.width + 1100, map.height + 1100, 112, 84);
    terrainGeo.rotateX(-Math.PI / 2);
    const pos = terrainGeo.attributes.position;
    const colors = new Float32Array(pos.count * 3);
    const colLow = new THREE.Color(isDepot ? 0x4b514e : 0xd2b37d);
    const colMid = new THREE.Color(isDepot ? 0x5c625e : 0xbf955c);
    const colHigh = new THREE.Color(isDepot ? 0x71756b : 0xa17644);
    const colTrench = new THREE.Color(0x523f2c);
    const tmpCol = new THREE.Color();

    for (let i = 0; i < pos.count; i++) {
      const wx = pos.getX(i) + map.width * 0.5;
      const wz = pos.getZ(i) + map.height * 0.5;
      pos.setX(i, wx);
      pos.setZ(i, wz);

      const clampedX = Math.max(0, Math.min(map.width, wx));
      const clampedZ = Math.max(0, Math.min(map.height, wz));
      let wy = terrainHeight(clampedX, clampedZ);

      // Carve actual sunken 3D trenches right into the terrain mesh!
      let inTrench = false;
      for (const o of map.obstacles) {
        if (o.t === 'trench' && wx >= o.x && wx <= o.x + o.w && wz >= o.y && wz <= o.y + o.h) {
          wy -= Math.abs(o.h3d);
          inTrench = true;
          break;
        }
      }

      const outX = Math.max(0, -wx, wx - map.width);
      const outZ = Math.max(0, -wz, wz - map.height);
      const outDist = Math.hypot(outX, outZ);
      if (outDist > 0) {
        wy += (outDist * 0.18) + Math.sin(wx * 0.008) * Math.cos(wz * 0.008) * (20 + outDist * 0.08);
      }
      pos.setY(i, wy);

      if (inTrench) {
        tmpCol.copy(colTrench);
      } else {
        const hNorm = Math.max(0, Math.min(1, (wy + 18) / 56));
        tmpCol.copy(colLow).lerp(colMid, Math.min(1, hNorm * 1.4));
        if (hNorm > 0.55) tmpCol.lerp(colHigh, (hNorm - 0.55) * 2.0);
      }
      colors[i * 3] = tmpCol.r; colors[i * 3 + 1] = tmpCol.g; colors[i * 3 + 2] = tmpCol.b;
    }
    terrainGeo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
    terrainGeo.computeVertexNormals();

    const terrainMesh = new THREE.Mesh(
      terrainGeo,
      new THREE.MeshStandardMaterial({ map: tex.groundTex, vertexColors: true, roughness: 0.94, metalness: 0.02 })
    );
    terrainMesh.receiveShadow = true;
    scene.add(terrainMesh);

    // 360° Distant Open-World Mountain Peaks
    const mtnMat = new THREE.MeshStandardMaterial({ color: isDepot ? 0x525e66 : 0xa67e51, roughness: 0.96, flatShading: true });
    const cx = map.width * 0.5, cz = map.height * 0.5;
    for (let i = 0; i < 42; i++) {
      const a = (i / 42) * Math.PI * 2;
      const dist = 1750 + hash2(i, 21) * 700;
      const r = 240 + hash2(i, 22) * 320;
      const mh = 260 + hash2(i, 23) * 360;
      const peak = new THREE.Mesh(new THREE.ConeGeometry(r, mh, 6), mtnMat);
      peak.position.set(cx + Math.cos(a) * dist, mh * 0.36 - 30, cz + Math.sin(a) * dist);
      peak.rotation.y = hash2(i, 24) * Math.PI;
      scene.add(peak);
    }

    // Shared architectural materials
    const wallMat = new THREE.MeshStandardMaterial({ map: tex.wallTex, roughness: 0.88 });
    const houseMat = new THREE.MeshStandardMaterial({ map: tex.houseTex, roughness: 0.86 });
    const roofMat = new THREE.MeshStandardMaterial({ color: isDepot ? 0x3b4447 : 0x9c825c, roughness: 0.9 });
    const crateMat = new THREE.MeshStandardMaterial({ map: tex.crateTex, roughness: 0.78, metalness: isDepot ? 0.38 : 0.08 });
    const platMat = new THREE.MeshStandardMaterial({ map: tex.platformTex, roughness: 0.72, metalness: 0.35 });
    const steelMat = new THREE.MeshStandardMaterial({ color: 0x363d3f, metalness: 0.65, roughness: 0.42 });
    const sandbagMat = new THREE.MeshStandardMaterial({ color: 0x9c8861, roughness: 0.94 });
    const trenchMat = new THREE.MeshStandardMaterial({ map: tex.trenchTex, roughness: 0.95 });
    const rockMat = new THREE.MeshStandardMaterial({ map: tex.rockTex, roughness: 0.94, flatShading: true });
    const bushDark = new THREE.MeshStandardMaterial({ color: isDepot ? 0x244622 : 0x355b28, roughness: 0.9, transparent: true, opacity: 0.92 });
    const bushLight = new THREE.MeshStandardMaterial({ color: isDepot ? 0x3a6734 : 0x527d3a, roughness: 0.88, transparent: true, opacity: 0.9 });

    // Build every obstacle with rich 3D architectural craftsmanship
    for (let idx = 0; idx < map.obstacles.length; idx++) {
      const obs = map.obstacles[idx];
      const ox = obs.x + obs.w * 0.5;
      const oz = obs.y + obs.h * 0.5;
      const gy = terrainHeight(ox, oz);
      const h3d = obs.h3d || 42;

      if (obs.t === 'house') {
        const bGroup = new THREE.Group();
        const body = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d + 20, obs.h), houseMat);
        body.position.y = (h3d - 20) * 0.5;
        body.castShadow = true; body.receiveShadow = true;
        bGroup.add(body);

        // Roof slab + parapet walls
        const roof = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 6, 6, obs.h + 6), roofMat);
        roof.position.y = h3d + 3;
        roof.castShadow = true; roof.receiveShadow = true;
        bGroup.add(roof);

        // Rooftop parapet trim
        const pH = 12;
        const pFront = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 6, pH, 5), roofMat);
        pFront.position.set(0, h3d + 9, obs.h * 0.5); bGroup.add(pFront);
        const pBack = pFront.clone(); pBack.position.z = -obs.h * 0.5; bGroup.add(pBack);

        // Rooftop AC unit & military radio mast!
        const ac = new THREE.Mesh(new THREE.BoxGeometry(26, 16, 22), steelMat);
        ac.position.set(obs.w * 0.22, h3d + 14, -obs.h * 0.18); bGroup.add(ac);
        const mast = new THREE.Mesh(new THREE.CylinderGeometry(1.2, 2.2, 58, 6), steelMat);
        mast.position.set(-obs.w * 0.28, h3d + 34, obs.h * 0.22); bGroup.add(mast);

        bGroup.position.set(ox, gy, oz);
        scene.add(bGroup);
      } else if (obs.t === 'wall') {
        const mesh = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d + 18, obs.h), wallMat);
        mesh.position.set(ox, gy + (h3d - 18) * 0.5, oz);
        mesh.castShadow = true; mesh.receiveShadow = true;
        scene.add(mesh);

        const cap = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 4, 5, obs.h + 4), roofMat);
        cap.position.set(ox, gy + h3d + 2, oz);
        cap.castShadow = true;
        scene.add(cap);
      } else if (obs.t === 'platform') {
        // Elevated walkable platform deck + support pillars + corner sandbags
        const deck = new THREE.Mesh(new THREE.BoxGeometry(obs.w, 8, obs.h), platMat);
        deck.position.set(ox, gy + h3d - 4, oz);
        deck.castShadow = true; deck.receiveShadow = true;
        scene.add(deck);

        const pCorners = [[-1, -1], [1, -1], [-1, 1], [1, 1]];
        for (const [cxS, czS] of pCorners) {
          const pil = new THREE.Mesh(new THREE.BoxGeometry(14, h3d + 14, 14), steelMat);
          pil.position.set(ox + cxS * (obs.w * 0.5 - 10), gy + (h3d - 14) * 0.5, oz + czS * (obs.h * 0.5 - 10));
          pil.castShadow = true;
          scene.add(pil);
        }
        // Tactical low sandbag cover blocks at platform corners
        const sb = new THREE.Mesh(new THREE.BoxGeometry(34, 12, 12), sandbagMat);
        sb.position.set(ox - obs.w * 0.28, gy + h3d + 6, oz - obs.h * 0.44); scene.add(sb);
        const sb2 = sb.clone(); sb2.position.set(ox + obs.w * 0.28, gy + h3d + 6, oz + obs.h * 0.44); scene.add(sb2);
      } else if (obs.t === 'ramp') {
        // Sloped walkable 3D ramp connecting ground up to platform!
        const horiz = (obs.rd === 'posX' || obs.rd === 'negX') ? obs.w : obs.h;
        const widthR = (obs.rd === 'posX' || obs.rd === 'negX') ? obs.h : obs.w;
        const len = Math.hypot(horiz, h3d);
        const slopeAngle = Math.atan2(h3d, horiz);
        const rampMesh = new THREE.Mesh(new THREE.BoxGeometry(len, 7, widthR), platMat);
        rampMesh.position.set(ox, gy + h3d * 0.5 - 3, oz);
        if (obs.rd === 'posX') rampMesh.rotation.z = slopeAngle;
        else if (obs.rd === 'negX') rampMesh.rotation.z = -slopeAngle;
        else if (obs.rd === 'posY') { rampMesh.rotation.y = -Math.PI / 2; rampMesh.rotation.z = slopeAngle; }
        else if (obs.rd === 'negY') { rampMesh.rotation.y = Math.PI / 2; rampMesh.rotation.z = slopeAngle; }
        rampMesh.castShadow = true; rampMesh.receiveShadow = true;
        scene.add(rampMesh);
      } else if (obs.t === 'trench') {
        // Trench floor planks & protective low sandbag lips along the trench edges
        const floor = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 4, 3, obs.h - 4), trenchMat);
        floor.position.set(ox, gy - Math.abs(h3d) + 1.5, oz);
        floor.receiveShadow = true;
        scene.add(floor);

        // Low sandbag rims along the long sides (walkable/vaultable visual trench rim)
        if (obs.w > obs.h) {
          const rim1 = new THREE.Mesh(new THREE.BoxGeometry(obs.w, 6, 8), sandbagMat);
          rim1.position.set(ox, gy + 2, obs.y - 2); scene.add(rim1);
          const rim2 = rim1.clone(); rim2.position.z = obs.y + obs.h + 2; scene.add(rim2);
        } else {
          const rim1 = new THREE.Mesh(new THREE.BoxGeometry(8, 6, obs.h), sandbagMat);
          rim1.position.set(obs.x - 2, gy + 2, oz); scene.add(rim1);
          const rim2 = rim1.clone(); rim2.position.x = obs.x + obs.w + 2; scene.add(rim2);
        }
      } else if (obs.t === 'crate') {
        const mesh = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d + 10, obs.h), crateMat);
        mesh.position.set(ox, gy + (h3d - 10) * 0.5, oz);
        mesh.castShadow = true; mesh.receiveShadow = true;
        scene.add(mesh);
      } else if (obs.t === 'rock') {
        const rx = obs.w * 0.54, rz = obs.h * 0.54, mr = Math.max(rx, rz);
        const rMesh = new THREE.Mesh(new THREE.DodecahedronGeometry(mr, 1), rockMat);
        rMesh.scale.set(obs.w / (2 * mr), h3d / (1.5 * mr), obs.h / (2 * mr));
        rMesh.rotation.set(hash2(idx, 1), hash2(idx, 2) * 3, hash2(idx, 3));
        rMesh.position.set(ox, gy + h3d * 0.35, oz);
        rMesh.castShadow = true; rMesh.receiveShadow = true;
        scene.add(rMesh);
      } else if (obs.t === 'bush') {
        const bGroup = new THREE.Group();
        for (let k = 0; k < 7; k++) {
          const r = 13 + hash2(idx * 10 + k, 1) * 12;
          const bx = (hash2(idx * 10 + k, 2) - 0.5) * (obs.w * 0.72);
          const bz = (hash2(idx * 10 + k, 3) - 0.5) * (obs.h * 0.72);
          const tuft = new THREE.Mesh(new THREE.DodecahedronGeometry(r, 1), k % 2 === 0 ? bushDark : bushLight);
          tuft.position.set(bx, r * 0.65, bz);
          tuft.scale.y = 0.85 + hash2(idx * 10 + k, 4) * 0.35;
          tuft.castShadow = true;
          bGroup.add(tuft);
        }
        bGroup.position.set(ox, gy - 2, oz);
        bGroup.userData.phase = idx * 0.9;
        scene.add(bGroup);
        bushes.push(bGroup);
      }
    }

    // Atmospheric drifting dust motes
    const pCount = 280;
    const pPos = new Float32Array(pCount * 3);
    for (let i = 0; i < pCount; i++) {
      pPos[i * 3] = Math.random() * map.width;
      pPos[i * 3 + 1] = 12 + Math.random() * 140;
      pPos[i * 3 + 2] = Math.random() * map.height;
    }
    const pGeo = new THREE.BufferGeometry();
    pGeo.setAttribute('position', new THREE.BufferAttribute(pPos, 3));
    dustParticles = new THREE.Points(pGeo, new THREE.PointsMaterial({
      color: isDepot ? 0xcfd8dc : 0xffe4b5, size: 2.5, transparent: true, opacity: 0.44
    }));
    scene.add(dustParticles);
  }

  // Build Glowing 3D Collectible Reward Mesh
  function createPickupMesh(type) {
    const g = new THREE.Group();
    const colorMap = { gold: 0xffd54f, medkit: 0x4caf50, armor: 0x29b6f6, boost: 0xff7043 };
    const col = colorMap[type] || 0xffd54f;

    const coreMat = new THREE.MeshStandardMaterial({
      color: col, emissive: col, emissiveIntensity: 0.55, metalness: 0.5, roughness: 0.25
    });

    if (type === 'medkit') {
      const box = new THREE.Mesh(new THREE.BoxGeometry(16, 12, 12), new THREE.MeshStandardMaterial({ color: 0xffffff, roughness: 0.4 }));
      g.add(box);
      const crossMat = new THREE.MeshBasicMaterial({ color: 0xe53935 });
      g.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(9, 3, 13), crossMat)));
      g.add(Object.assign(new THREE.Mesh(new THREE.BoxGeometry(3, 9, 13), crossMat)));
    } else if (type === 'gold') {
      const gem = new THREE.Mesh(new THREE.OctahedronGeometry(11, 0), coreMat);
      g.add(gem);
    } else if (type === 'armor') {
      const shield = new THREE.Mesh(new THREE.CylinderGeometry(10, 8, 15, 6), coreMat);
      g.add(shield);
    } else {
      const star = new THREE.Mesh(new THREE.DodecahedronGeometry(10, 0), coreMat);
      g.add(star);
    }

    // Glowing ground halo ring + subtle vertical beacon
    const ring = new THREE.Mesh(
      new THREE.RingGeometry(12, 16, 20),
      new THREE.MeshBasicMaterial({ color: col, side: THREE.DoubleSide, transparent: true, opacity: 0.7 })
    );
    ring.rotation.x = -Math.PI / 2;
    ring.position.y = -11;
    g.add(ring);

    const beam = new THREE.Mesh(
      new THREE.CylinderGeometry(2.5, 6, 95, 8, 1, true),
      new THREE.MeshBasicMaterial({ color: col, transparent: true, opacity: 0.16, depthWrite: false, side: THREE.DoubleSide })
    );
    beam.position.y = 36;
    g.add(beam);

    scene.add(g);
    return g;
  }

  // Create Upgraded Heroic 3D Spec-Ops Soldier Character!
  function createSoldierMesh(colorIndex, name) {
    const group = new THREE.Group();
    const squadHex = SQUAD_COLORS[colorIndex % SQUAD_COLORS.length];

    const camoMat = new THREE.MeshStandardMaterial({ color: 0x525641, roughness: 0.86 });
    const vestMat = new THREE.MeshStandardMaterial({ color: 0x2b3029, roughness: 0.72 });
    const packMat = new THREE.MeshStandardMaterial({ color: 0x3f4232, roughness: 0.84 });
    const bootMat = new THREE.MeshStandardMaterial({ color: 0x1d1b18, roughness: 0.85 });
    const squadMat = new THREE.MeshStandardMaterial({ color: squadHex, emissive: squadHex, emissiveIntensity: 0.22, roughness: 0.5 });
    const skinMat = new THREE.MeshStandardMaterial({ color: 0xcaa076, roughness: 0.8 });
    const helmetMat = new THREE.MeshStandardMaterial({ color: 0x3b4235, roughness: 0.58 });
    const goggleMat = new THREE.MeshStandardMaterial({ color: 0xd97b18, metalness: 0.85, roughness: 0.14 });
    const maskMat = new THREE.MeshStandardMaterial({ color: 0x222622, roughness: 0.9 });
    const gunMat = new THREE.MeshStandardMaterial({ color: 0x1f2426, metalness: 0.75, roughness: 0.32 });

    // Body root (tilts flat to horizontal when Prone!)
    const bodyRoot = new THREE.Group();
    group.add(bodyRoot);

    // Articulated Legs with Combat Boots
    function makeLeg(zOff) {
      const leg = new THREE.Group();
      leg.position.set(0, 14, zOff);
      const thigh = new THREE.Mesh(new THREE.BoxGeometry(5.8, 11, 5.8), camoMat);
      thigh.position.y = -5.5; thigh.castShadow = true; leg.add(thigh);
      const boot = new THREE.Mesh(new THREE.BoxGeometry(7.5, 4.2, 5.8), bootMat);
      boot.position.set(1.2, -12, 0); boot.castShadow = true; leg.add(boot);
      return leg;
    }
    const leftLeg = makeLeg(-4.2);
    const rightLeg = makeLeg(4.2);
    bodyRoot.add(leftLeg);
    bodyRoot.add(rightLeg);

    // Upper Torso & Spec-Ops Gear
    const upper = new THREE.Group();
    upper.position.y = 14;
    bodyRoot.add(upper);

    const torso = new THREE.Mesh(new THREE.BoxGeometry(10.5, 14.5, 14.5), vestMat);
    torso.position.y = 7.2; torso.castShadow = true; upper.add(torso);

    // Ammo pouches on chest
    for (let pz = -4; pz <= 4; pz += 4) {
      const pouch = new THREE.Mesh(new THREE.BoxGeometry(2.6, 5.2, 3.0), packMat);
      pouch.position.set(6.0, 5.5, pz);
      upper.add(pouch);
    }

    // Tactical Radio Backpack + Whip Antenna
    const pack = new THREE.Mesh(new THREE.BoxGeometry(5.5, 11, 10.5), packMat);
    pack.position.set(-7.2, 8, 0); pack.castShadow = true; upper.add(pack);
    const ant = new THREE.Mesh(new THREE.CylinderGeometry(0.4, 0.5, 16, 5), bootMat);
    ant.position.set(-8.5, 19, -3.5); upper.add(ant);

    // Squad-colored Armored Shoulder Pads
    const padL = new THREE.Mesh(new THREE.BoxGeometry(7.2, 4.5, 3.8), squadMat);
    padL.position.set(0, 12.2, -8.8); upper.add(padL);
    const padR = padL.clone(); padR.position.z = 8.8; upper.add(padR);

    // Articulated Arms
    const armL = new THREE.Mesh(new THREE.BoxGeometry(11, 4.2, 4.2), camoMat);
    armL.position.set(6.5, 9.8, -7.8); armL.rotation.y = -0.35; upper.add(armL);
    const armR = new THREE.Mesh(new THREE.BoxGeometry(11, 4.2, 4.2), camoMat);
    armR.position.set(6.5, 9.8, 7.8); armR.rotation.y = 0.25; upper.add(armR);

    // Head + Balaclava Mask + FAST Helmet + Reflective Goggles + NVG Mount
    const head = new THREE.Mesh(new THREE.BoxGeometry(7.2, 7.4, 7.2), skinMat);
    head.position.y = 18.4; head.castShadow = true; upper.add(head);
    const mask = new THREE.Mesh(new THREE.BoxGeometry(7.5, 3.6, 7.5), maskMat);
    mask.position.y = 16.5; upper.add(mask);
    const helmet = new THREE.Mesh(new THREE.SphereGeometry(5.1, 12, 8, 0, Math.PI * 2, 0, Math.PI * 0.58), helmetMat);
    helmet.position.y = 19.6; helmet.castShadow = true; upper.add(helmet);
    const goggles = new THREE.Mesh(new THREE.BoxGeometry(2.2, 2.5, 6.8), goggleMat);
    goggles.position.set(3.5, 19.0, 0); upper.add(goggles);
    const nvg = new THREE.Mesh(new THREE.BoxGeometry(2.4, 2.4, 2.6), bootMat);
    nvg.position.set(4.5, 22.4, 0); upper.add(nvg);

    // Equipped 3D Weapon Barrel pointing along +X
    const rifle = new THREE.Mesh(new THREE.BoxGeometry(23, 2.6, 2.4), gunMat);
    rifle.position.set(14, 9.6, 4.2); rifle.castShadow = true; upper.add(rifle);

    // Floating tactical callsign + HP & Armor bars
    const labelEl = document.createElement('div');
    labelEl.className = 'enemy-tag';
    labelEl.innerHTML = `<div class="enemy-name"></div><div class="enemy-hp-bg"><div class="enemy-hp-fill"></div></div>`;
    labelEl.querySelector('.enemy-name').textContent = name;
    labelsLayer.appendChild(labelEl);

    group.userData = {
      bodyRoot, leftLeg, rightLeg, upper, rifle, labelEl,
      hpFill: labelEl.querySelector('.enemy-hp-fill'),
      sx: 0, sy: 0, sz: 0, sYaw: 0, initialized: false,
      stride: 0, deadTilt: 0, proneLerp: 0,
      materials: [camoMat, vestMat, packMat, bootMat, squadMat, skinMat, helmetMat, goggleMat, maskMat, gunMat]
    };

    scene.add(group);
    return group;
  }

  function hasLineOfSight(x1, y1, x2, y2) {
    if (!mapData) return true;
    for (let i = 0; i < mapData.obstacles.length; i++) {
      const o = mapData.obstacles[i];
      if (o.t === 'bush' || o.t === 'trench' || o.t === 'platform' || o.t === 'ramp') continue;
      if (segIntersectsRect(x1, y1, x2, y2, o)) return false;
    }
    return true;
  }

  function segIntersectsRect(x1, y1, x2, y2, r) {
    const dx = x2 - x1, dy = y2 - y1;
    let tMin = 0, tMax = 1;
    if (Math.abs(dx) < 1e-6) {
      if (x1 < r.x || x1 > r.x + r.w) return false;
    } else {
      let t1 = (r.x - x1) / dx, t2 = (r.x + r.w - x1) / dx;
      if (t1 > t2) { const tmp = t1; t1 = t2; t2 = tmp; }
      tMin = Math.max(tMin, t1); tMax = Math.min(tMax, t2);
      if (tMin > tMax) return false;
    }
    if (Math.abs(dy) < 1e-6) {
      if (y1 < r.y || y1 > r.y + r.h) return false;
    } else {
      let t1 = (r.y - y1) / dy, t2 = (r.y + r.h - y1) / dy;
      if (t1 > t2) { const tmp = t1; t1 = t2; t2 = tmp; }
      tMin = Math.max(tMin, t1); tMax = Math.min(tMax, t2);
      if (tMin > tMax) return false;
    }
    return tMin <= 1 && tMax >= 0;
  }

  function spawnImpactBurst(x, z, colorHex, count) {
    const gy = surfaceHeight(x, z) + 20;
    const mat = new THREE.MeshBasicMaterial({ color: colorHex, transparent: true, opacity: 0.92 });
    const geo = new THREE.BoxGeometry(2.8, 2.8, 2.8);
    for (let i = 0; i < count; i++) {
      const m = new THREE.Mesh(geo, mat.clone());
      m.position.set(x, gy, z);
      scene.add(m);
      dynamicEffects.push({
        mesh: m,
        vx: (Math.random() - 0.5) * 100,
        vy: 35 + Math.random() * 80,
        vz: (Math.random() - 0.5) * 100,
        age: 0, dur: 0.36 + Math.random() * 0.2
      });
    }
  }

  function handleEvents(events, listenerX, listenerZ, listenerYaw) {
    if (!events || !events.length) return;
    for (const ev of events) {
      if (ev.t === 'shot') {
        window.DeltaAudio3D.playWeaponShot(ev.w || 'assault', ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        if (ev.an === localPlayerName) {
          recoilAmount = ev.w === 'sniper' ? 1.0 : (ev.w === 'shotgun' ? 0.9 : (ev.w === 'assault' ? 0.35 : 0.28));
          muzzleTimer = 0.06;
        }
      } else if (ev.t === 'knife') {
        window.DeltaAudio3D.playKnifeSlash(ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        if (ev.an === localPlayerName) knifeSlashProgress = 1.0;
      } else if (ev.t === 'pickup') {
        spawnImpactBurst(ev.x, ev.y, 0xffd54f, 10);
        if (ev.an === localPlayerName) window.DeltaAudio3D.playPickup();
      } else if (ev.t === 'hit') {
        spawnImpactBurst(ev.x, ev.y, 0xff5252, 7);
        if (ev.an === localPlayerName) {
          hitmarkerTimer = 0.24;
          window.DeltaAudio3D.playHitMarker();
        }
        if (ev.tn === localPlayerName) {
          damageFlash = 0.85;
          window.DeltaAudio3D.playDamageHit();
        }
      } else if (ev.t === 'kill') {
        spawnImpactBurst(ev.x, ev.y, 0xffb74d, 16);
        if (ev.an === localPlayerName) window.DeltaAudio3D.playKillConfirm();
      }
    }
  }

  function updateCompass(yawRad, localP) {
    if (compassStrip) {
      let deg = Math.round(((yawRad * 180 / Math.PI) + 90) % 360);
      if (deg < 0) deg += 360;
      const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
      compassStrip.textContent = `${dirs[Math.round(deg / 45) % 8]}  ${String(deg).padStart(3, '0')}°`;
    }
    if (waypointHud) {
      if (waypointTarget && localP) {
        const distM = Math.round(Math.hypot(waypointTarget.x - localP.x, waypointTarget.y - localP.y) * 0.08);
        waypointHud.style.display = 'block';
        waypointHud.textContent = `★ ${distM}m`;
      } else {
        waypointHud.style.display = 'none';
      }
    }
  }

  function renderRadar(localP, visibleEnemies) {
    if (!radarCtx || !mapData) return;
    const w = radarCanvas.width, h = radarCanvas.height;
    const sx = w / mapData.width, sy = h / mapData.height;

    radarCtx.clearRect(0, 0, w, h);
    radarCtx.fillStyle = 'rgba(10, 18, 13, 0.8)';
    radarCtx.fillRect(0, 0, w, h);

    for (const obs of mapData.obstacles) {
      if (obs.t === 'bush') radarCtx.fillStyle = 'rgba(65,140,55,0.65)';
      else if (obs.t === 'trench') radarCtx.fillStyle = 'rgba(120,90,55,0.7)';
      else if (obs.t === 'platform' || obs.t === 'ramp') radarCtx.fillStyle = 'rgba(100,175,215,0.65)';
      else if (obs.t === 'house') radarCtx.fillStyle = 'rgba(210,180,125,0.85)';
      else radarCtx.fillStyle = 'rgba(150,160,155,0.72)';
      radarCtx.fillRect(obs.x * sx, obs.y * sy, Math.max(1.5, obs.w * sx), Math.max(1.5, obs.h * sy));
    }

    // Active pickups as golden dots
    for (const pk of latestPickups) {
      radarCtx.fillStyle = pk.t === 'medkit' ? '#4caf50' : (pk.t === 'armor' ? '#29b6f6' : '#ffd54f');
      radarCtx.beginPath(); radarCtx.arc(pk.x * sx, pk.y * sy, 2.2, 0, Math.PI * 2); radarCtx.fill();
    }

    // Waypoint marker
    if (waypointTarget) {
      radarCtx.strokeStyle = '#ffd54f';
      radarCtx.lineWidth = 1.6;
      radarCtx.beginPath();
      radarCtx.arc(waypointTarget.x * sx, waypointTarget.y * sy, 4.5, 0, Math.PI * 2);
      radarCtx.stroke();
    }

    for (const e of visibleEnemies) {
      radarCtx.fillStyle = '#ff5252';
      radarCtx.beginPath(); radarCtx.arc(e.x * sx, e.y * sy, 3.0, 0, Math.PI * 2); radarCtx.fill();
    }

    if (localP && localP.al) {
      const px = localP.x * sx, py = localP.y * sy;
      radarCtx.strokeStyle = 'rgba(105, 240, 174, 0.5)';
      radarCtx.lineWidth = 1.3;
      radarCtx.beginPath();
      radarCtx.moveTo(px, py); radarCtx.lineTo(px + Math.cos(localYaw - 0.5) * 18, py + Math.sin(localYaw - 0.5) * 18);
      radarCtx.moveTo(px, py); radarCtx.lineTo(px + Math.cos(localYaw + 0.5) * 18, py + Math.sin(localYaw + 0.5) * 18);
      radarCtx.stroke();

      radarCtx.fillStyle = '#69f0ae';
      radarCtx.beginPath(); radarCtx.arc(px, py, 3.6, 0, Math.PI * 2); radarCtx.fill();
    }
  }

  let lastFrameTime = performance.now();
  function animate(now) {
    requestAnimationFrame(animate);
    const dt = Math.min(0.05, (now - lastFrameTime) / 1000);
    lastFrameTime = now;

    if (!renderer || !scene || !mapData) return;
    const tSec = now * 0.001;

    // Wind sway & dust drift
    for (const b of bushes) b.rotation.z = Math.sin(tSec * 1.7 + b.userData.phase) * 0.035;
    if (dustParticles) {
      const arr = dustParticles.geometry.attributes.position.array;
      for (let i = 0; i < arr.length; i += 3) {
        arr[i] += dt * 13;
        if (arr[i] > mapData.width) arr[i] = 0;
      }
      dustParticles.geometry.attributes.position.needsUpdate = true;
    }

    // Update spinning glowing 3D reward pickups
    const seenPickups = new Set();
    for (const pk of latestPickups) {
      seenPickups.add(pk.id);
      let m = pickupMeshes.get(pk.id);
      if (!m) {
        m = createPickupMesh(pk.t);
        pickupMeshes.set(pk.id, m);
      }
      const gy = surfaceHeight(pk.x, pk.y);
      m.position.set(pk.x, gy + 15 + Math.sin(tSec * 3.2 + pk.id) * 3.5, pk.y);
      m.rotation.y = tSec * 1.8 + pk.id;
    }
    for (const [id, m] of pickupMeshes.entries()) {
      if (!seenPickups.has(id)) { scene.remove(m); pickupMeshes.delete(id); }
    }

    if (waypointBeacon) {
      waypointBeacon.rotation.y = tSec * 1.5;
    }

    // Local camera & 60FPS silky smooth position interpolation!
    let localP = latestPlayers.find(p => p.id === localPlayerId);
    const isSpectating = !localP || !localP.al;
    let camTarget = (localP && localP.al) ? localP : latestPlayers.find(p => p.al && p.cn) || localP;

    let speedMoved = 0;
    let isSprinting = false;
    if (camTarget) {
      const targetGroundY = surfaceHeight(camTarget.x, camTarget.y);
      const targetEyeH = camTarget.st === 2 ? 10.5 : (camTarget.st === 1 ? 20.5 : 32.5);
      isSprinting = !!camTarget.sp;

      if (!camInitialized || Math.hypot(camTarget.x - smoothCamX, camTarget.y - smoothCamZ) > 200) {
        smoothCamX = camTarget.x;
        smoothCamZ = camTarget.y;
        smoothCamY = targetGroundY;
        smoothEyeH = targetEyeH;
        camInitialized = true;
      } else {
        const lerpF = Math.min(1.0, dt * 18.0);
        const prevX = smoothCamX, prevZ = smoothCamZ;
        smoothCamX += (camTarget.x - smoothCamX) * lerpF;
        smoothCamZ += (camTarget.y - smoothCamZ) * lerpF;
        smoothCamY += (targetGroundY - smoothCamY) * Math.min(1.0, dt * 15.0);
        smoothEyeH += (targetEyeH - smoothEyeH) * Math.min(1.0, dt * 12.0);

        if (localP && localP.al) {
          const moved = Math.hypot(smoothCamX - prevX, smoothCamZ - prevZ);
          speedMoved = moved / Math.max(dt, 0.008);
          if (moved > 0.12) {
            window.DeltaAudio3D.updateFootsteps(moved, localP.st || 0, isSprinting);
            walkBobPhase += moved * (isSprinting ? 0.16 : 0.13);
          }
          if (localP.hp < prevLocalHp) damageFlash = Math.min(1.0, damageFlash + 0.55);
          prevLocalHp = localP.hp;
        }
      }

      const bobAmp = isSprinting ? 1.35 : ((localP && localP.st === 2) ? 0.35 : 0.85);
      const bobY = (localP && localP.al && speedMoved > 10) ? Math.sin(walkBobPhase) * bobAmp : 0;

      if (isSpectating) {
        const yaw = camTarget.a;
        camera.position.set(smoothCamX - Math.cos(yaw) * 90, smoothCamY + 78, smoothCamZ - Math.sin(yaw) * 90);
        camera.lookAt(smoothCamX, smoothCamY + 22, smoothCamZ);
        if (weaponRig) weaponRig.visible = false;
      } else {
        camera.position.set(smoothCamX, smoothCamY + smoothEyeH + bobY, smoothCamZ);
        const pitchR = Math.max(-0.62, Math.min(0.62, localPitch + recoilAmount * 0.065));
        camera.lookAt(
          smoothCamX + Math.cos(localYaw) * Math.cos(pitchR) * 100,
          (smoothCamY + smoothEyeH + bobY) + Math.sin(pitchR) * 100,
          smoothCamZ + Math.sin(localYaw) * Math.cos(pitchR) * 100
        );
        if (weaponRig) weaponRig.visible = true;
      }

      updateCompass(isSpectating ? camTarget.a : localYaw, localP);
    }

    // Smooth FOV for Scope / Red-Dot / Sprint!
    const targetFov = isScoped
      ? (currentWeapon === 'sniper' ? 18 : (currentWeapon === 'assault' ? 44 : 52))
      : (isSprinting ? 78 : 72);
    if (Math.abs(camera.fov - targetFov) > 0.1) {
      camera.fov += (targetFov - camera.fov) * Math.min(1, dt * 14);
      camera.updateProjectionMatrix();
    }

    // First-person weapon sway, sprint tilt, recoil & knife slash
    recoilAmount = Math.max(0, recoilAmount - dt * 5.8);
    knifeSlashProgress = Math.max(0, knifeSlashProgress - dt * 5.0);
    muzzleTimer = Math.max(0, muzzleTimer - dt);

    if (weaponRig && weaponRig.visible) {
      const swayX = Math.sin(walkBobPhase * 0.5) * (isSprinting ? 0.032 : 0.015);
      const swayY = Math.abs(Math.cos(walkBobPhase * 0.5)) * (isSprinting ? -0.028 : -0.014) + Math.sin(tSec * 2.2) * 0.004;
      weaponRig.position.set(swayX, swayY, recoilAmount * 0.13);
      weaponRig.rotation.x = recoilAmount * 0.16 + (isSprinting ? -0.14 : 0);
      weaponRig.rotation.y = isSprinting ? 0.22 : 0;

      const kMesh = weaponMeshes.knife;
      if (kMesh && kMesh.visible) {
        const s = Math.sin(knifeSlashProgress * Math.PI);
        kMesh.position.set(0.32 - s * 0.36, -0.28 + s * 0.06, -0.58 - s * 0.30);
        kMesh.rotation.set(0.15 + s * 0.65, 0.25 + s * 1.15, -0.2 - s * 0.75);
      }

      if (muzzleFlashMesh) {
        muzzleFlashMesh.visible = muzzleTimer > 0 && !isScoped && currentWeapon !== 'knife';
        if (muzzleFlashMesh.visible) {
          const zOff = currentWeapon === 'sniper' ? -2.25 : (currentWeapon === 'pistol' ? -0.95 : -1.55);
          muzzleFlashMesh.position.set(0.30, -0.28, zOff);
          muzzleFlashMesh.rotation.z = Math.random() * Math.PI;
          const sc = (currentWeapon === 'sniper' || currentWeapon === 'shotgun') ? 1.55 : 0.92;
          muzzleFlashMesh.scale.set(sc, sc, sc);
        }
      }
      if (muzzleLight) {
        muzzleLight.intensity = muzzleTimer > 0 ? 3.8 : 0;
      }
    }

    // Update 3D Spec-Ops Soldiers with smooth 60FPS interpolation & crosshair lock detection!
    const seenIds = new Set();
    const visibleEnemies = [];
    const projVec = new THREE.Vector3();
    let crosshairLockedOnEnemy = false;

    for (const p of latestPlayers) {
      seenIds.add(p.id);
      if (p.id === localPlayerId && !isSpectating) {
        const ex = soldierMap.get(p.id);
        if (ex) { ex.visible = false; ex.userData.labelEl.style.display = 'none'; }
        continue;
      }

      let sMesh = soldierMap.get(p.id);
      if (!sMesh) {
        sMesh = createSoldierMesh(p.ci || 0, p.n || 'Soldier');
        soldierMap.set(p.id, sMesh);
      }

      const ud = sMesh.userData;
      const targetY = surfaceHeight(p.x, p.y);
      if (!ud.initialized || Math.hypot(p.x - ud.sx, p.y - ud.sz) > 200) {
        ud.sx = p.x; ud.sy = targetY; ud.sz = p.y; ud.sYaw = p.a;
        ud.initialized = true;
      } else {
        const lf = Math.min(1.0, dt * 16.0);
        const prevX = ud.sx, prevZ = ud.sz;
        ud.sx += (p.x - ud.sx) * lf;
        ud.sy += (targetY - ud.sy) * lf;
        ud.sz += (p.y - ud.sz) * lf;
        let da = p.a - ud.sYaw;
        while (da > Math.PI) da -= Math.PI * 2;
        while (da < -Math.PI) da += Math.PI * 2;
        ud.sYaw += da * lf;

        const moved = Math.hypot(ud.sx - prevX, ud.sz - prevZ);
        if (moved > 0.08 && p.al) ud.stride += moved * 0.24;
        else ud.stride *= 0.9;
      }

      sMesh.position.set(ud.sx, ud.sy, ud.sz);
      sMesh.rotation.y = -ud.sYaw;

      if (!p.al) {
        ud.deadTilt = Math.min(Math.PI * 0.48, ud.deadTilt + dt * 4.5);
        ud.bodyRoot.rotation.z = ud.deadTilt;
        ud.bodyRoot.position.y = 4;
        ud.labelEl.style.display = 'none';
        sMesh.visible = true;
        continue;
      } else {
        ud.deadTilt = 0;
      }

      // LOS & stealth concealment
      let visible = true;
      let opacity = 1.0;
      if (!isSpectating && localP) {
        if (!hasLineOfSight(localP.x, localP.y, p.x, p.y)) {
          visible = false;
        } else if (p.hd && !p.rv) {
          const dist = Math.hypot(p.x - localP.x, p.y - localP.y);
          if (dist > 125) visible = false;
          else opacity = Math.max(0.2, Math.min(0.85, (125 - dist) / 55));
        }
      }

      sMesh.visible = visible;
      for (const m of ud.materials) {
        m.transparent = opacity < 0.99;
        m.opacity = opacity;
      }

      if (visible) {
        visibleEnemies.push(p);

        // Smooth 3-stance posture (Standing / Crouching / Prone!)
        const isProne = p.st === 2;
        const isCrouch = p.st === 1;
        ud.proneLerp += ((isProne ? 1 : 0) - ud.proneLerp) * Math.min(1, dt * 10);
        ud.bodyRoot.rotation.z = -ud.proneLerp * (Math.PI * 0.44);
        ud.bodyRoot.position.y = ud.proneLerp * 5.5;
        ud.upper.position.y += ((isCrouch ? 9.0 : 14.0) - ud.upper.position.y) * Math.min(1, dt * 12);

        const swing = isProne ? 0 : Math.sin(ud.stride) * 0.58;
        ud.leftLeg.rotation.z = swing;
        ud.rightLeg.rotation.z = -swing;
        ud.rifle.scale.x = p.w === 'sniper' ? 1.45 : (p.w === 'knife' ? 0.42 : (p.w === 'pistol' ? 0.65 : 1.05));

        // Project enemy center chest to screen to test exact Crosshair Lock!
        const chestH = isProne ? 9 : (isCrouch ? 19 : 24);
        projVec.set(ud.sx, ud.sy + chestH, ud.sz);
        projVec.project(camera);
        if (projVec.z < 1.0 && Math.abs(projVec.x) < 0.065 && Math.abs(projVec.y) < 0.11) {
          crosshairLockedOnEnemy = true;
        }

        // Project callsign + HP bar above helmet
        projVec.set(ud.sx, ud.sy + (isProne ? 18 : (isCrouch ? 34 : 43)), ud.sz);
        projVec.project(camera);
        if (projVec.z < 1.0 && Math.abs(projVec.x) <= 1.08 && Math.abs(projVec.y) <= 1.08) {
          const sx = (projVec.x * 0.5 + 0.5) * window.innerWidth;
          const sy = (-projVec.y * 0.5 + 0.5) * window.innerHeight;
          ud.labelEl.style.display = 'block';
          ud.labelEl.style.transform = `translate(-50%, -100%) translate(${sx}px, ${sy}px)`;
          ud.labelEl.style.opacity = String(opacity);
          const frac = Math.max(0, Math.min(100, p.hp));
          ud.hpFill.style.width = `${frac}%`;
          ud.hpFill.style.background = frac > 50 ? '#4caf50' : (frac > 25 ? '#ffb300' : '#ff5252');
        } else {
          ud.labelEl.style.display = 'none';
        }
      } else {
        ud.labelEl.style.display = 'none';
      }
    }

    if (crosshairEl) {
      crosshairEl.classList.toggle('locked', crosshairLockedOnEnemy);
    }

    for (const [id, mesh] of soldierMap.entries()) {
      if (!seenIds.has(id)) { scene.remove(mesh); mesh.userData.labelEl.remove(); soldierMap.delete(id); }
    }

    // Update 3D glowing bullet tracers
    const seenProj = new Set();
    for (const pr of latestProjectiles) {
      seenProj.add(pr.id);
      let mesh = projectileMeshes.get(pr.id);
      if (!mesh) {
        const isBig = pr.w === 'sniper' || pr.w === 'shotgun';
        const geo = new THREE.CylinderGeometry(isBig ? 0.95 : 0.65, isBig ? 0.95 : 0.65, isBig ? 34 : 20, 6);
        geo.rotateZ(Math.PI / 2);
        const mat = new THREE.MeshBasicMaterial({ color: pr.w === 'sniper' ? 0xfff59d : 0xffb74d });
        mesh = new THREE.Mesh(geo, mat);
        scene.add(mesh);
        projectileMeshes.set(pr.id, mesh);
      }
      mesh.position.set(pr.x, pr.z || (surfaceHeight(pr.x, pr.y) + 23), pr.y);
      mesh.rotation.y = -Math.atan2(pr.y - pr.py, pr.x - pr.px);
    }
    for (const [id, mesh] of projectileMeshes.entries()) {
      if (!seenProj.has(id)) { scene.remove(mesh); projectileMeshes.delete(id); }
    }

    // Impact sparks
    for (let i = dynamicEffects.length - 1; i >= 0; i--) {
      const fx = dynamicEffects[i];
      fx.age += dt;
      if (fx.age >= fx.dur) { scene.remove(fx.mesh); dynamicEffects.splice(i, 1); }
      else {
        fx.vy -= 230 * dt;
        fx.mesh.position.x += fx.vx * dt; fx.mesh.position.y += fx.vy * dt; fx.mesh.position.z += fx.vz * dt;
        fx.mesh.material.opacity = 1 - fx.age / fx.dur;
      }
    }

    if (hitmarkerTimer > 0) {
      hitmarkerTimer = Math.max(0, hitmarkerTimer - dt);
      if (hitmarkerEl) hitmarkerEl.style.opacity = hitmarkerTimer > 0 ? '1' : '0';
    }
    if (damageFlash > 0) {
      damageFlash = Math.max(0, damageFlash - dt * 1.8);
      if (damageVignette) damageVignette.style.opacity = String(damageFlash * 0.75);
    }

    renderRadar(localP, visibleEnemies);
    renderer.render(scene, camera);
  }

  window.DeltaEngine3D = {
    initMap(payload) {
      if (!renderer) initRenderer();
      localPlayerId = payload.localPlayerId;
      localPlayerName = payload.localPlayerName || '';
      camInitialized = false;
      prevLocalHp = 100;
      lastCountdownBeep = -1;
      buildWorld(payload.map);
    },

    setWaypoint(wx, wy) {
      if (waypointBeacon) { scene.remove(waypointBeacon); waypointBeacon = null; }
      if (wx == null || wy == null) { waypointTarget = null; return; }
      waypointTarget = { x: wx, y: wy };
      const gy = surfaceHeight(wx, wy);
      const g = new THREE.Group();
      const beam = new THREE.Mesh(
        new THREE.CylinderGeometry(4, 10, 420, 10, 1, true),
        new THREE.MeshBasicMaterial({ color: 0xffd54f, transparent: true, opacity: 0.32, side: THREE.DoubleSide, depthWrite: false })
      );
      beam.position.y = 210;
      g.add(beam);
      const diamond = new THREE.Mesh(
        new THREE.OctahedronGeometry(14, 0),
        new THREE.MeshBasicMaterial({ color: 0xffd54f })
      );
      diamond.position.y = 48;
      g.add(diamond);
      g.position.set(wx, gy, wy);
      scene.add(g);
      waypointBeacon = g;
    },

    updateLook(yaw, pitch, weapon, scoped) {
      localYaw = yaw;
      localPitch = pitch;
      if (weapon && weapon !== currentWeapon) {
        setActiveWeaponMesh(weapon);
        window.DeltaAudio3D.playWeaponSwitch();
      }
      if (typeof scoped === 'boolean' && scoped !== isScoped) {
        setScoped(scoped);
      }
    },

    updateState(snap) {
      latestPlayers = snap.players || [];
      latestProjectiles = snap.projectiles || [];
      latestPickups = snap.pickups || [];

      if (snap.phase === 'countdown') {
        const sec = Math.ceil(snap.countdownSec || 0);
        if (sec !== lastCountdownBeep && sec >= 1 && sec <= 3) {
          lastCountdownBeep = sec;
          window.DeltaAudio3D.playCountdownBeep(false);
        }
      } else if (snap.phase === 'playing' && lastCountdownBeep !== 0) {
        lastCountdownBeep = 0;
        window.DeltaAudio3D.playCountdownBeep(true);
      }

      const lp = latestPlayers.find(p => p.id === localPlayerId);
      handleEvents(snap.events, lp ? lp.x : 1200, lp ? lp.y : 900, localYaw);
    },

    unlockAudio() { window.DeltaAudio3D.unlock(); },
    setMuted(muted) { window.DeltaAudio3D.setMuted(muted); }
  };

  initRenderer();
  requestAnimationFrame(animate);
})();
