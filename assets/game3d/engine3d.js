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
      return edge * 22.0 + Math.sin(x * 0.0045) * Math.cos(y * 0.005) * 4.0;
    }
    const h1 = Math.sin(x * 0.0042) * Math.cos(y * 0.0048) * 16.0;
    const h2 = Math.sin((x + y) * 0.0028) * 9.0;
    const h3 = Math.cos(x * 0.011 - y * 0.009) * 3.0;
    const dx = (x - w * 0.5) / 620.0;
    const dy = (y - h * 0.5) / 480.0;
    const centerFlat = Math.max(0.08, Math.min(1.0, dx * dx + dy * dy));
    return (h1 + h2 + h3) * centerFlat;
  }

  function surfaceHeight(x, y, currentZ) {
    const base = terrainHeight(x, y);
    if (!mapData) return base;
    let floorHeight = null;
    for (let i = 0; i < mapData.obstacles.length; i++) {
      const o = mapData.obstacles[i];
      if (x < o.x || x > o.x + o.w || y < o.y || y > o.y + o.h) continue;
      const bz = o.bz || 0;
      if (o.t === 'ramp') {
        let f = 0.5;
        if (o.rd === 'posX') f = (x - o.x) / o.w;
        else if (o.rd === 'negX') f = 1 - (x - o.x) / o.w;
        else if (o.rd === 'posY') f = (y - o.y) / o.h;
        else if (o.rd === 'negY') f = 1 - (y - o.y) / o.h;
        const rampZ = base + bz + o.h3d * Math.max(0, Math.min(1, f));
        if (currentZ == null || Math.abs(rampZ - currentZ) <= 28.0) {
          return rampZ;
        }
      } else if (o.t === 'platform') {
        const platZ = base + bz + o.h3d;
        if (currentZ == null || currentZ >= platZ - 20.0) {
          floorHeight = Math.max(floorHeight == null ? base : floorHeight, platZ);
        }
      } else if (o.t === 'trench') {
        if (currentZ == null || currentZ <= base + 14.0) {
          return base - Math.abs(o.h3d);
        }
      }
    }
    return floorHeight != null ? floorHeight : base;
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
    camera = new THREE.PerspectiveCamera(72, window.innerWidth / window.innerHeight, 0.08, 4200);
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

  function addPart(parent, geo, mat, x, y, z, rx, ry, rz) {
    const m = new THREE.Mesh(geo, mat);
    m.position.set(x || 0, y || 0, z || 0);
    if (rx) m.rotation.x = rx;
    if (ry) m.rotation.y = ry;
    if (rz) m.rotation.z = rz;
    parent.add(m);
    return m;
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
    addPart(assault, new THREE.BoxGeometry(0.11, 0.13, 0.56), gunMetal, 0, 0.02, -0.05);
    addPart(assault, new THREE.BoxGeometry(0.09, 0.11, 0.42), tanStock, 0, 0.01, -0.52);
    addPart(assault, new THREE.CylinderGeometry(0.02, 0.024, 0.46, 10), gunMetal, 0, 0.03, -0.92, Math.PI / 2);
    addPart(assault, new THREE.BoxGeometry(0.06, 0.24, 0.10), darkPoly, 0, -0.14, -0.18, 0.22);
    addPart(assault, new THREE.BoxGeometry(0.075, 0.075, 0.14), darkPoly, 0, 0.125, -0.04);
    addPart(assault, new THREE.CircleGeometry(0.01, 8), redGlow, 0, 0.125, 0.035);
    addGlovedHands(assault, sleeveMat, gloveMat, [-0.04, -0.07, -0.44], [0.02, -0.11, 0.16]);
    assault.position.set(0.30, -0.33, -0.66);
    weaponRig.add(assault);
    weaponMeshes.assault = assault;

    // 2. M24 Tactical Sniper Rifle
    const sniper = new THREE.Group();
    addPart(sniper, new THREE.BoxGeometry(0.11, 0.14, 0.95), tanStock, 0, -0.04, 0.12);
    addPart(sniper, new THREE.BoxGeometry(0.1, 0.11, 0.45), gunMetal, 0, 0.03, -0.05);
    addPart(sniper, new THREE.CylinderGeometry(0.022, 0.028, 1.15, 10), gunMetal, 0, 0.04, -0.78, Math.PI / 2);
    addPart(sniper, new THREE.CylinderGeometry(0.035, 0.035, 0.28, 10), darkPoly, 0, 0.04, -1.42, Math.PI / 2);
    addPart(sniper, new THREE.CylinderGeometry(0.042, 0.036, 0.48, 12), gunMetal, 0, 0.135, -0.08, Math.PI / 2);
    addPart(sniper, new THREE.CircleGeometry(0.034, 12), lensMat, 0, 0.135, 0.165);
    addGlovedHands(sniper, sleeveMat, gloveMat, [-0.04, -0.09, -0.46], [0.02, -0.11, 0.16]);
    sniper.position.set(0.32, -0.34, -0.68);
    weaponRig.add(sniper);
    weaponMeshes.sniper = sniper;

    // 3. MP5 Tactical SMG
    const smg = new THREE.Group();
    addPart(smg, new THREE.BoxGeometry(0.09, 0.11, 0.42), darkPoly, 0, 0.02, -0.08);
    addPart(smg, new THREE.CylinderGeometry(0.03, 0.03, 0.34, 10), gunMetal, 0, 0.02, -0.44, Math.PI / 2);
    addPart(smg, new THREE.BoxGeometry(0.045, 0.26, 0.065), gunMetal, 0, -0.15, -0.22, 0.26);
    addGlovedHands(smg, sleeveMat, gloveMat, [-0.04, -0.07, -0.30], [0.02, -0.10, 0.12]);
    smg.position.set(0.28, -0.31, -0.60);
    weaponRig.add(smg);
    weaponMeshes.smg = smg;

    // 4. M870 Tactical Shotgun
    const shotgun = new THREE.Group();
    addPart(shotgun, new THREE.BoxGeometry(0.11, 0.13, 0.50), gunMetal, 0, 0.01, -0.04);
    addPart(shotgun, new THREE.CylinderGeometry(0.028, 0.028, 0.92, 10), gunMetal, 0, 0.055, -0.68, Math.PI / 2);
    addPart(shotgun, new THREE.CylinderGeometry(0.024, 0.024, 0.80, 10), darkPoly, 0, -0.005, -0.62, Math.PI / 2);
    addPart(shotgun, new THREE.BoxGeometry(0.10, 0.09, 0.28), woodMat, 0, -0.02, -0.52);
    addGlovedHands(shotgun, sleeveMat, gloveMat, [-0.03, -0.08, -0.52], [0.02, -0.11, 0.16]);
    shotgun.position.set(0.31, -0.34, -0.66);
    weaponRig.add(shotgun);
    weaponMeshes.shotgun = shotgun;

    // 5. M9 Tactical Pistol
    const pistol = new THREE.Group();
    addPart(pistol, new THREE.BoxGeometry(0.075, 0.085, 0.42), gunMetal, 0, 0.04, -0.08);
    addPart(pistol, new THREE.BoxGeometry(0.068, 0.19, 0.11), darkPoly, 0, -0.08, 0.06, 0.22);
    addPart(pistol, new THREE.BoxGeometry(0.012, 0.014, 0.012), greenGlow, -0.02, 0.09, 0.11);
    addPart(pistol, new THREE.BoxGeometry(0.012, 0.014, 0.012), greenGlow, 0.02, 0.09, 0.11);
    addGlovedHands(pistol, sleeveMat, gloveMat, null, [0.0, -0.10, 0.09]);
    pistol.position.set(0.27, -0.30, -0.62);
    weaponRig.add(pistol);
    weaponMeshes.pistol = pistol;

    // 6. Combat Knife
    const knife = new THREE.Group();
    addPart(knife, new THREE.CylinderGeometry(0.025, 0.028, 0.22, 8), darkPoly, 0, -0.04, 0.12, Math.PI / 2.2);
    addPart(knife, new THREE.BoxGeometry(0.09, 0.025, 0.025), gunMetal, 0, 0, 0.01);
    addPart(knife, new THREE.BoxGeometry(0.012, 0.058, 0.38), steelBlade, 0, 0.01, -0.19);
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

    function makeSignboardMaterials(labelText) {
      const c = document.createElement('canvas');
      c.width = 1280;
      c.height = 180;
      const g = c.getContext('2d');

      // Deep military emerald/slate background gradient
      const bg = g.createLinearGradient(0, 0, 0, c.height);
      bg.addColorStop(0, '#0f2318');
      bg.addColorStop(0.5, '#173424');
      bg.addColorStop(1, '#0c1c13');
      g.fillStyle = bg;
      g.fillRect(0, 0, c.width, c.height);

      // Subtle tactical diagonal stripe texture
      g.strokeStyle = 'rgba(255,215,100,0.05)';
      g.lineWidth = 5;
      for (let x = -180; x < c.width + 180; x += 44) {
        g.beginPath(); g.moveTo(x, 0); g.lineTo(x + 180, c.height); g.stroke();
      }

      // Metallic gold double military plaque border
      g.strokeStyle = '#e6b84c';
      g.lineWidth = 8;
      g.strokeRect(10, 10, c.width - 20, c.height - 20);
      g.strokeStyle = 'rgba(255, 228, 130, 0.55)';
      g.lineWidth = 2.5;
      g.strokeRect(22, 22, c.width - 44, c.height - 44);

      // Corner mounting rivets & tactical stars
      g.fillStyle = '#e6b84c';
      for (const [rx, ry] of [[38, 38], [c.width - 38, 38], [38, c.height - 38], [c.width - 38, c.height - 38]]) {
        g.beginPath(); g.arc(rx, ry, 6, 0, Math.PI * 2); g.fill();
      }
      g.font = 'bold 34px sans-serif';
      g.textAlign = 'center';
      g.textBaseline = 'middle';
      g.fillText('★', 84, c.height / 2);
      g.fillText('★', c.width - 84, c.height / 2);

      // Ultra-crisp unstretched RTL Arabic title text
      g.direction = 'rtl';
      g.font = '900 72px "Noto Sans Arabic", "Droid Arabic Kufi", "Tahoma", "Arial", sans-serif';
      g.textAlign = 'center';
      g.textBaseline = 'middle';
      g.shadowColor = 'rgba(0, 0, 0, 0.92)';
      g.shadowBlur = 10;
      g.shadowOffsetX = 0;
      g.shadowOffsetY = 3;
      const textGrad = g.createLinearGradient(0, 38, 0, 146);
      textGrad.addColorStop(0, '#fff9e0');
      textGrad.addColorStop(0.55, '#ffe082');
      textGrad.addColorStop(1, '#e6b84c');
      g.fillStyle = textGrad;
      g.fillText(labelText, c.width / 2, c.height / 2 + 2, c.width - 220);

      const signTex = new THREE.CanvasTexture(c);
      signTex.anisotropy = 8;
      signTex.needsUpdate = true;

      const faceMat = new THREE.MeshStandardMaterial({
        map: signTex,
        emissiveMap: signTex,
        emissive: new THREE.Color(0xffffff),
        emissiveIntensity: 0.45,
        roughness: 0.35,
        metalness: 0.25,
      });
      const frameMat = new THREE.MeshStandardMaterial({ color: 0x262d28, metalness: 0.72, roughness: 0.38 });
      // BoxGeometry faces: +X, -X, +Y, -Y, +Z (front), -Z (back)
      return [frameMat, frameMat, frameMat, frameMat, faceMat, faceMat];
    }

    // Build every obstacle with rich 3D architectural craftsmanship
    for (let idx = 0; idx < map.obstacles.length; idx++) {
      const obs = map.obstacles[idx];
      const ox = obs.x + obs.w * 0.5;
      const oz = obs.y + obs.h * 0.5;
      const gy = terrainHeight(ox, oz);
      const bz = obs.bz || 0;
      const h3d = obs.h3d || 42;

      if (obs.t === 'house') {
        const bGroup = new THREE.Group();
        const body = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d + 20, obs.h), houseMat);
        body.position.y = (h3d - 20) * 0.5;
        body.castShadow = true; body.receiveShadow = true;
        bGroup.add(body);

        const roof = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 6, 6, obs.h + 6), roofMat);
        roof.position.y = h3d + 3;
        roof.castShadow = true; roof.receiveShadow = true;
        bGroup.add(roof);

        const pH = 12;
        const pFront = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 6, pH, 5), roofMat);
        pFront.position.set(0, h3d + 9, obs.h * 0.5); bGroup.add(pFront);
        const pBack = pFront.clone(); pBack.position.z = -obs.h * 0.5; bGroup.add(pBack);

        const ac = new THREE.Mesh(new THREE.BoxGeometry(26, 16, 22), steelMat);
        ac.position.set(obs.w * 0.22, h3d + 14, -obs.h * 0.18); bGroup.add(ac);
        const mast = new THREE.Mesh(new THREE.CylinderGeometry(1.2, 2.2, 58, 6), steelMat);
        mast.position.set(-obs.w * 0.28, h3d + 34, obs.h * 0.22); bGroup.add(mast);

        bGroup.position.set(ox, gy, oz);
        scene.add(bGroup);
      } else if (obs.t === 'signboard') {
        // Prominent elevated Arabic signboard arch mounted cleanly above 2nd-floor firing line!
        const signMats = makeSignboardMaterials(obs.lb || 'ميدان نواف فراج العنزي');
        const board = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d, Math.max(8, obs.h)), signMats);
        board.position.set(ox, gy + bz + h3d * 0.5, oz);
        board.castShadow = true;
        scene.add(board);

        // Twin sturdy steel roof pylons at outer edges so 2nd-floor center view stays 100% open
        const roofBase = 54;
        const strutH = Math.max(20, bz - roofBase + 4);
        for (const sxOff of [-obs.w * 0.45, obs.w * 0.45]) {
          const strut = new THREE.Mesh(new THREE.CylinderGeometry(2.6, 3.2, strutH, 8), steelMat);
          strut.position.set(ox + sxOff, gy + roofBase + strutH * 0.5, oz);
          scene.add(strut);
        }
      } else if (obs.t === 'wall') {
        if (bz > 2) {
          // Upper-floor waist-high tactical cover parapet (leaves ground floor completely open!)
          const mesh = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d, obs.h), wallMat);
          mesh.position.set(ox, gy + bz + h3d * 0.5, oz);
          mesh.castShadow = true; mesh.receiveShadow = true;
          scene.add(mesh);

          const cap = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 3, 3.5, obs.h + 3), roofMat);
          cap.position.set(ox, gy + bz + h3d + 1.5, oz);
          scene.add(cap);
        } else {
          // Ground-floor building wall or tactical barrier
          const sink = 14;
          const mesh = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d + sink, obs.h), wallMat);
          mesh.position.set(ox, gy + (h3d - sink) * 0.5, oz);
          mesh.castShadow = true; mesh.receiveShadow = true;
          scene.add(mesh);

          const cap = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 3, 4, obs.h + 3), roofMat);
          cap.position.set(ox, gy + h3d + 1.5, oz);
          cap.castShadow = true;
          scene.add(cap);
        }
      } else if (obs.t === 'platform') {
        // Walkable 2nd-floor building deck / roof with interior concrete floor slab!
        const deck = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 4, 7, obs.h + 4), platMat);
        deck.position.set(ox, gy + bz + h3d - 3.5, oz);
        deck.castShadow = true; deck.receiveShadow = true;
        scene.add(deck);

        // Clean interior ground-floor concrete floor tile inside enterable buildings
        const groundSlab = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 14, 2.5, obs.h - 14), roofMat);
        groundSlab.position.set(ox, gy + 0.8, oz);
        groundSlab.receiveShadow = true;
        scene.add(groundSlab);

        // Reinforced corner columns supporting the 2nd-floor deck
        const pCorners = [[-1, -1], [1, -1], [-1, 1], [1, 1]];
        for (const [cxS, czS] of pCorners) {
          const pil = new THREE.Mesh(new THREE.BoxGeometry(12, h3d + 12, 12), steelMat);
          pil.position.set(ox + cxS * (obs.w * 0.5 - 9), gy + (h3d - 12) * 0.5, oz + czS * (obs.h * 0.5 - 9));
          pil.castShadow = true;
          scene.add(pil);
        }

        // If this is the central HQ building, add military rooftop comms tower & tactical AC unit
        if (obs.lb) {
          const mast = new THREE.Mesh(new THREE.CylinderGeometry(1.4, 2.6, 72, 8), steelMat);
          mast.position.set(ox - obs.w * 0.36, gy + h3d + 36, oz - obs.h * 0.32);
          scene.add(mast);
          const dish = new THREE.Mesh(new THREE.SphereGeometry(9, 12, 8, 0, Math.PI * 2, 0, Math.PI * 0.45), roofMat);
          dish.position.set(ox - obs.w * 0.36 + 5, gy + h3d + 54, oz - obs.h * 0.32);
          dish.rotation.z = -0.8;
          scene.add(dish);
        } else {
          // Tactical low sandbag cover blocks on elevated platforms
          const sb = new THREE.Mesh(new THREE.BoxGeometry(30, 11, 10), sandbagMat);
          sb.position.set(ox - obs.w * 0.25, gy + h3d + 5.5, oz - obs.h * 0.42); scene.add(sb);
          const sb2 = sb.clone(); sb2.position.set(ox + obs.w * 0.25, gy + h3d + 5.5, oz + obs.h * 0.42); scene.add(sb2);
        }
      } else if (obs.t === 'ramp') {
        // Realistic stepped 3D concrete staircase with dual steel handrails!
        const steps = 12;
        const isX = obs.rd === 'posX' || obs.rd === 'negX';
        const horiz = isX ? obs.w : obs.h;
        const widthR = isX ? obs.h : obs.w;
        const stepRun = horiz / steps;
        const stepRise = h3d / steps;

        for (let s = 0; s < steps; s++) {
          const frac = (s + 0.5) / steps;
          const stepH = (s + 1) * stepRise;
          const t = (obs.rd === 'posX' || obs.rd === 'posY') ? frac : (1 - frac);
          const sx = isX ? (obs.x + t * obs.w) : ox;
          const sz = isX ? oz : (obs.y + t * obs.h);
          const stepGeo = isX
            ? new THREE.BoxGeometry(stepRun + 1.5, stepRise + 4, widthR - 4)
            : new THREE.BoxGeometry(widthR - 4, stepRise + 4, stepRun + 1.5);
          const stepMesh = new THREE.Mesh(stepGeo, platMat);
          stepMesh.position.set(sx, gy + bz + stepH - stepRise * 0.5 - 1.5, sz);
          stepMesh.castShadow = true;
          stepMesh.receiveShadow = true;
          scene.add(stepMesh);
        }

        // Sleek sloped steel handrails on both sides of the staircase
        const len = Math.hypot(horiz, h3d);
        const slopeAngle = Math.atan2(h3d, horiz);
        for (const side of [-1, 1]) {
          const rail = new THREE.Mesh(new THREE.BoxGeometry(len, 2.4, 2.4), steelMat);
          const rx = isX ? ox : ox + side * (widthR * 0.5 - 3);
          const rz = isX ? oz + side * (widthR * 0.5 - 3) : oz;
          rail.position.set(rx, gy + bz + h3d * 0.5 + 15, rz);
          if (obs.rd === 'posX') rail.rotation.z = slopeAngle;
          else if (obs.rd === 'negX') rail.rotation.z = -slopeAngle;
          else if (obs.rd === 'posY') { rail.rotation.y = -Math.PI / 2; rail.rotation.z = slopeAngle; }
          else if (obs.rd === 'negY') { rail.rotation.y = Math.PI / 2; rail.rotation.z = slopeAngle; }
          scene.add(rail);
        }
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
      g.add(new THREE.Mesh(new THREE.BoxGeometry(9, 3, 13), crossMat));
      g.add(new THREE.Mesh(new THREE.BoxGeometry(3, 9, 13), crossMat));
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

  // Create Realistic Smooth Anatomical 3D Spec-Ops Operator (Zero Minecraft Blocks!)
  function createSoldierMesh(colorIndex, name) {
    const group = new THREE.Group();
    const squadHex = SQUAD_COLORS[colorIndex % SQUAD_COLORS.length];

    const camoMat = new THREE.MeshStandardMaterial({ color: 0x5c5b43, roughness: 0.84 });
    const pantsMat = new THREE.MeshStandardMaterial({ color: 0x4b4c39, roughness: 0.88 });
    const vestMat = new THREE.MeshStandardMaterial({ color: 0x262b24, roughness: 0.68, metalness: 0.12 });
    const packMat = new THREE.MeshStandardMaterial({ color: 0x3a3e2e, roughness: 0.82 });
    const bootMat = new THREE.MeshStandardMaterial({ color: 0x1b1916, roughness: 0.82 });
    const squadMat = new THREE.MeshStandardMaterial({ color: squadHex, emissive: squadHex, emissiveIntensity: 0.25, roughness: 0.45 });
    const skinMat = new THREE.MeshStandardMaterial({ color: 0xc99c72, roughness: 0.72 });
    const helmetMat = new THREE.MeshStandardMaterial({ color: 0x363e31, roughness: 0.50, metalness: 0.16 });
    const goggleMat = new THREE.MeshStandardMaterial({ color: 0xe68419, metalness: 0.88, roughness: 0.12 });
    const maskMat = new THREE.MeshStandardMaterial({ color: 0x202420, roughness: 0.88 });
    const gunMat = new THREE.MeshStandardMaterial({ color: 0x1c2123, metalness: 0.80, roughness: 0.28 });
    const tanAccentMat = new THREE.MeshStandardMaterial({ color: 0x8d7a55, roughness: 0.72 });

    // Body root (tilts smoothly when Prone or Downed)
    const bodyRoot = new THREE.Group();
    group.add(bodyRoot);

    // Organic Articulated Legs (tapered thighs, rounded knee pads, tapered calves, contoured combat boots)
    function makeLeg(zOff) {
      const leg = new THREE.Group();
      leg.position.set(0, 15.2, zOff);

      // Hip joint sphere
      const hip = new THREE.Mesh(new THREE.SphereGeometry(2.6, 12, 10), pantsMat);
      hip.position.y = -0.8; leg.add(hip);

      // Tapered muscular thigh
      const thigh = new THREE.Mesh(new THREE.CylinderGeometry(2.65, 2.15, 7.6, 12), pantsMat);
      thigh.position.set(0.2, -4.4, 0); thigh.castShadow = true; leg.add(thigh);

      // Rounded spherical knee joint + armored tactical knee pad
      const knee = new THREE.Mesh(new THREE.SphereGeometry(2.15, 10, 8), pantsMat);
      knee.position.set(0.4, -8.0, 0); leg.add(knee);
      const kneePad = new THREE.Mesh(new THREE.SphereGeometry(1.7, 10, 8), vestMat);
      kneePad.scale.set(0.75, 1.05, 0.92);
      kneePad.position.set(1.7, -8.0, 0); leg.add(kneePad);

      // Tapered calf/shin
      const calf = new THREE.Mesh(new THREE.CylinderGeometry(2.05, 1.65, 6.2, 12), pantsMat);
      calf.position.set(0.0, -11.2, 0); calf.castShadow = true; leg.add(calf);

      // Contoured combat boot (rounded ankle cuff + organic oval toe)
      const ankle = new THREE.Mesh(new THREE.CylinderGeometry(1.8, 1.95, 2.8, 10), bootMat);
      ankle.position.set(0.2, -13.6, 0); ankle.castShadow = true; leg.add(ankle);
      const foot = new THREE.Mesh(new THREE.SphereGeometry(2.1, 12, 8), bootMat);
      foot.scale.set(1.85, 0.68, 0.92);
      foot.position.set(1.8, -14.6, 0); foot.castShadow = true; leg.add(foot);
      return leg;
    }
    const leftLeg = makeLeg(-3.3);
    const rightLeg = makeLeg(3.3);
    bodyRoot.add(leftLeg);
    bodyRoot.add(rightLeg);

    // Upper Torso & Realistic Contoured Spec-Ops Gear
    const upper = new THREE.Group();
    upper.position.y = 14.8;
    bodyRoot.add(upper);

    // Rounded pelvis & tactical utility belt
    const pelvis = new THREE.Mesh(new THREE.SphereGeometry(4.6, 14, 10), pantsMat);
    pelvis.scale.set(0.88, 0.62, 1.28);
    pelvis.position.set(0, 1.0, 0); upper.add(pelvis);

    const belt = new THREE.Mesh(new THREE.CylinderGeometry(4.8, 4.9, 1.8, 16), bootMat);
    belt.scale.set(0.84, 1.0, 1.24);
    belt.position.set(0, 2.3, 0); upper.add(belt);

    // Sculpted athletic V-tapered upper torso (wider shoulders, trimmer waist)
    const torso = new THREE.Mesh(new THREE.CylinderGeometry(5.6, 4.3, 12.2, 16), camoMat);
    torso.scale.set(0.76, 1.0, 1.22);
    torso.position.set(0, 8.2, 0); torso.castShadow = true; upper.add(torso);

    // Contoured ballistic plate carrier vest wrapping smoothly around chest & back
    const plateCarrier = new THREE.Mesh(new THREE.CylinderGeometry(5.8, 4.75, 9.6, 16), vestMat);
    plateCarrier.scale.set(0.82, 1.0, 1.12);
    plateCarrier.position.set(0.25, 8.6, 0); plateCarrier.castShadow = true; upper.add(plateCarrier);

    // Rounded shoulder trap collar & tactical neck guard
    const collar = new THREE.Mesh(new THREE.TorusGeometry(3.2, 0.95, 8, 16), vestMat);
    collar.rotation.x = Math.PI / 2;
    collar.position.set(0.2, 14.0, 0); upper.add(collar);

    // Rounded chest ammo mag pouches (cylindrical tactical pouches)
    for (let pz = -2.8; pz <= 2.8; pz += 2.8) {
      const pouch = new THREE.Mesh(new THREE.CylinderGeometry(1.1, 1.15, 4.2, 10), packMat);
      pouch.scale.set(0.7, 1.0, 1.05);
      pouch.position.set(4.9, 6.4, pz);
      upper.add(pouch);
    }

    // Contoured Tactical Radio Pack + Whip Antenna + Shoulder Mic
    const pack = new THREE.Mesh(new THREE.SphereGeometry(4.4, 14, 12), packMat);
    pack.scale.set(0.68, 1.35, 1.12);
    pack.position.set(-5.2, 8.8, 0); pack.castShadow = true; upper.add(pack);
    const ant = new THREE.Mesh(new THREE.CylinderGeometry(0.28, 0.42, 17, 6), bootMat);
    ant.position.set(-6.0, 19.5, -3.2); upper.add(ant);
    const radioMic = new THREE.Mesh(new THREE.CylinderGeometry(0.75, 0.75, 2.0, 8), bootMat);
    radioMic.position.set(3.8, 12.2, -3.4); upper.add(radioMic);

    // Smooth Rounded Anatomical Arms with Deltoid Shoulders, Elbows, Forearms & Gloved Hands
    function buildArm(side) {
      // side: -1 = left (-Z), +1 = right (+Z)
      const arm = new THREE.Group();
      arm.position.set(0.2, 12.6, side * 6.8);

      // Rounded deltoid shoulder + squad identification patch
      const shoulder = new THREE.Mesh(new THREE.SphereGeometry(2.35, 12, 10), camoMat);
      shoulder.castShadow = true; arm.add(shoulder);
      const patch = new THREE.Mesh(new THREE.CylinderGeometry(2.42, 2.42, 1.6, 12), squadMat);
      patch.position.set(0, -1.2, 0); arm.add(patch);

      // Upper arm angled slightly forward
      const upperArm = new THREE.Mesh(new THREE.CylinderGeometry(1.85, 1.55, 6.2, 10), camoMat);
      upperArm.position.set(1.6, -3.2, side * 0.2);
      upperArm.rotation.z = 0.46;
      upperArm.castShadow = true; arm.add(upperArm);

      // Rounded elbow joint
      const elbow = new THREE.Mesh(new THREE.SphereGeometry(1.55, 10, 8), vestMat);
      elbow.position.set(3.2, -5.6, side * 0.1); arm.add(elbow);

      // Tapered forearm reaching toward weapon grip
      const forearm = new THREE.Mesh(new THREE.CylinderGeometry(1.52, 1.25, 6.4, 10), camoMat);
      forearm.position.set(6.2, -4.7, -side * 1.6);
      forearm.rotation.z = -1.25;
      forearm.rotation.y = side * 0.48;
      forearm.castShadow = true; arm.add(forearm);

      // Rounded tactical gloved hand
      const hand = new THREE.Mesh(new THREE.SphereGeometry(1.45, 10, 8), bootMat);
      hand.scale.set(1.2, 0.9, 0.95);
      hand.position.set(9.1, -3.9, -side * 3.1); arm.add(hand);

      return arm;
    }
    upper.add(buildArm(-1));
    upper.add(buildArm(1));

    // Anatomical Neck + Sculpted Oval Head + Shemagh/Balaclava + Curved FAST Helmet + Curved Visor!
    const neck = new THREE.Mesh(new THREE.CylinderGeometry(1.9, 2.25, 3.2, 12), skinMat);
    neck.position.set(0.2, 15.0, 0); upper.add(neck);

    const head = new THREE.Mesh(new THREE.SphereGeometry(3.65, 18, 14), skinMat);
    head.scale.set(1.04, 1.16, 0.95);
    head.position.set(0.3, 18.6, 0); head.castShadow = true; upper.add(head);

    // Lower-face tactical balaclava / mask hugging jawline organically
    const mask = new THREE.Mesh(
      new THREE.SphereGeometry(3.78, 16, 10, 0, Math.PI * 2, Math.PI * 0.50, Math.PI * 0.42),
      maskMat
    );
    mask.scale.set(1.04, 1.15, 0.96);
    mask.position.set(0.3, 18.6, 0); upper.add(mask);

    // Curved Spec-Ops FAST Ballistic Helmet
    const helmet = new THREE.Mesh(
      new THREE.SphereGeometry(4.25, 18, 12, 0, Math.PI * 2, 0, Math.PI * 0.56),
      helmetMat
    );
    helmet.scale.set(1.08, 1.04, 1.02);
    helmet.position.set(0.1, 19.3, 0); helmet.castShadow = true; upper.add(helmet);

    // Squad-color tactical helmet band & comms earcup headset
    const earL = new THREE.Mesh(new THREE.CylinderGeometry(1.35, 1.35, 1.1, 12), vestMat);
    earL.rotation.x = Math.PI / 2;
    earL.position.set(-0.2, 18.9, -3.9); upper.add(earL);
    const earR = earL.clone(); earR.position.z = 3.9; upper.add(earR);

    // Curved reflective amber ballistic goggles wrapping organically across +X face!
    const visor = new THREE.Mesh(
      new THREE.CylinderGeometry(3.92, 3.92, 1.85, 18, 1, true, Math.PI * 0.5 - 0.72, 1.44),
      goggleMat
    );
    visor.position.set(0.4, 19.2, 0); upper.add(visor);

    // Sleek dual-tube NVG night-vision mount on helmet brow
    const nvgBase = new THREE.Mesh(new THREE.CylinderGeometry(0.95, 1.15, 1.8, 10), bootMat);
    nvgBase.rotation.z = Math.PI / 2;
    nvgBase.position.set(4.2, 21.8, 0); upper.add(nvgBase);
    for (const nz of [-0.95, 0.95]) {
      const tube = new THREE.Mesh(new THREE.CylinderGeometry(0.58, 0.62, 2.6, 10), bootMat);
      tube.rotation.z = Math.PI / 2;
      tube.position.set(5.1, 21.6, nz); upper.add(tube);
    }

    // Detailed Multi-Part 3D Tactical Rifle pointing cleanly along +X
    const rifle = new THREE.Group();
    rifle.position.set(10.0, 9.0, 2.2);
    addPart(rifle, new THREE.CylinderGeometry(0.85, 1.05, 8.0, 10), tanAccentMat, -4.0, -0.3, 0, 0, 0, Math.PI / 2); // Stock
    addPart(rifle, new THREE.CylinderGeometry(1.15, 1.15, 9.5, 10), gunMat, 2.5, 0.2, 0, 0, 0, Math.PI / 2); // Receiver
    addPart(rifle, new THREE.CylinderGeometry(0.9, 0.95, 7.2, 10), tanAccentMat, 9.6, 0.2, 0, 0, 0, Math.PI / 2); // Handguard
    addPart(rifle, new THREE.CylinderGeometry(0.42, 0.48, 8.8, 10), gunMat, 16.0, 0.35, 0, 0, 0, Math.PI / 2); // Barrel
    addPart(rifle, new THREE.CylinderGeometry(0.68, 0.72, 4.4, 8), vestMat, 4.5, -2.5, 0, 0, 0, 0.26); // Curved mag
    addPart(rifle, new THREE.CylinderGeometry(0.62, 0.56, 4.8, 10), gunMat, 2.2, 1.65, 0, 0, 0, Math.PI / 2); // Optic scope
    rifle.castShadow = true;
    upper.add(rifle);

    // Floating tactical callsign + HP bar
    const labelEl = document.createElement('div');
    labelEl.className = 'enemy-tag';
    labelEl.innerHTML = `<div class="enemy-name"></div><div class="enemy-hp-bg"><div class="enemy-hp-fill"></div></div>`;
    const nameEl = labelEl.querySelector('.enemy-name');
    nameEl.textContent = name;
    labelsLayer.appendChild(labelEl);

    group.userData = {
      bodyRoot, leftLeg, rightLeg, upper, rifle, labelEl, nameEl,
      hpFill: labelEl.querySelector('.enemy-hp-fill'),
      sx: 0, sy: 0, sz: 0, sYaw: 0, initialized: false,
      stride: 0, deadTilt: 0, proneLerp: 0,
      materials: [
        camoMat, pantsMat, vestMat, packMat, bootMat, squadMat,
        skinMat, helmetMat, goggleMat, maskMat, gunMat, tanAccentMat
      ]
    };

    scene.add(group);
    return group;
  }

  function segRectHitFraction(x1, y1, x2, y2, r) {
    const dx = x2 - x1, dy = y2 - y1;
    let tMin = 0, tMax = 1;
    if (Math.abs(dx) < 1e-6) {
      if (x1 < r.x || x1 > r.x + r.w) return null;
    } else {
      let t1 = (r.x - x1) / dx, t2 = (r.x + r.w - x1) / dx;
      if (t1 > t2) { const tmp = t1; t1 = t2; t2 = tmp; }
      tMin = Math.max(tMin, t1); tMax = Math.min(tMax, t2);
      if (tMin > tMax) return null;
    }
    if (Math.abs(dy) < 1e-6) {
      if (y1 < r.y || y1 > r.y + r.h) return null;
    } else {
      let t1 = (r.y - y1) / dy, t2 = (r.y + r.h - y1) / dy;
      if (t1 > t2) { const tmp = t1; t1 = t2; t2 = tmp; }
      tMin = Math.max(tMin, t1); tMax = Math.min(tMax, t2);
      if (tMin > tMax) return null;
    }
    if (tMin <= 1 && tMax >= 0) return Math.max(0, tMin);
    return null;
  }

  function hasLineOfSight(x1, y1, x2, y2, z1, z2) {
    if (!mapData) return true;
    const eye1 = z1 != null ? z1 : (terrainHeight(x1, y1) + 26.0);
    const eye2 = z2 != null ? z2 : (terrainHeight(x2, y2) + 26.0);

    for (let i = 0; i < mapData.obstacles.length; i++) {
      const o = mapData.obstacles[i];
      if (o.t === 'bush' || o.t === 'trench' || o.t === 'platform' || o.t === 'ramp' || o.t === 'signboard') continue;
      const t = segRectHitFraction(x1, y1, x2, y2, o);
      if (t == null) continue;
      const hitX = x1 + (x2 - x1) * t;
      const hitY = y1 + (y2 - y1) * t;
      const rayZ = eye1 + (eye2 - eye1) * t;
      const gZ = terrainHeight(hitX, hitY);
      const bz = o.bz || 0;
      const obsBottom = gZ + bz;
      const obsTop = gZ + bz + (o.h3d || 42);
      if (rayZ >= obsBottom - 2.0 && rayZ <= obsTop + 2.0) {
        return false;
      }
    }
    return true;
  }

  function spawnImpactBurst(x, z, colorHex, count, elevY) {
    const gy = elevY != null ? elevY : (surfaceHeight(x, z) + 20);
    const mat = new THREE.MeshBasicMaterial({ color: colorHex, transparent: true, opacity: 0.92 });
    const geo = new THREE.SphereGeometry(1.7, 6, 6);
    for (let i = 0; i < count; i++) {
      const m = new THREE.Mesh(geo, mat.clone());
      m.position.set(x, gy, z);
      scene.add(m);
      dynamicEffects.push({
        mesh: m,
        vx: (Math.random() - 0.5) * 105,
        vy: 35 + Math.random() * 85,
        vz: (Math.random() - 0.5) * 105,
        age: 0, dur: 0.34 + Math.random() * 0.18
      });
    }
  }

  function handleEvents(events, listenerX, listenerZ, listenerYaw) {
    if (!events || !events.length) return;
    for (const ev of events) {
      if (ev.t === 'shot') {
        window.DeltaAudio3D.playWeaponShot(ev.w || 'assault', ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        if (ev.an === localPlayerName) {
          recoilAmount = ev.w === 'sniper' ? 0.95 : (ev.w === 'shotgun' ? 0.85 : (ev.w === 'assault' ? 0.28 : 0.22));
          muzzleTimer = 0.055;
        }
      } else if (ev.t === 'knife') {
        window.DeltaAudio3D.playKnifeSlash(ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        if (ev.an === localPlayerName) knifeSlashProgress = 1.0;
      } else if (ev.t === 'pickup') {
        spawnImpactBurst(ev.x, ev.y, 0xffd54f, 10);
        if (ev.an === localPlayerName) {
          window.DeltaAudio3D.playPickup();
          window.DeltaAudio3D.playRadioBurst('pickup');
        }
      } else if (ev.t === 'hit') {
        const isHeadshot = ev.w === 'headshot';
        spawnImpactBurst(ev.x, ev.y, isHeadshot ? 0xffd54f : 0xff5252, isHeadshot ? 12 : 7);
        if (ev.an === localPlayerName) {
          hitmarkerTimer = isHeadshot ? 0.34 : 0.24;
          if (hitmarkerEl) hitmarkerEl.classList.toggle('headshot', isHeadshot);
          window.DeltaAudio3D.playHitMarker(isHeadshot);
        }
        if (ev.tn === localPlayerName) {
          damageFlash = 0.85;
          window.DeltaAudio3D.playDamageHit();
        }
      } else if (ev.t === 'kill') {
        const isHeadshot = ev.w === 'headshot';
        spawnImpactBurst(ev.x, ev.y, 0xffb74d, 16);
        if (ev.an === localPlayerName) window.DeltaAudio3D.playKillConfirm(isHeadshot);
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

  let rafId = null;
  let engineDisposed = false;
  let enginePaused = false;
  let lastFrameTime = performance.now();
  function animate(now) {
    if (engineDisposed) return;
    rafId = requestAnimationFrame(animate);
    if (enginePaused) {
      lastFrameTime = now;
      return;
    }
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
      const targetGroundY = typeof camTarget.z === 'number'
        ? camTarget.z
        : surfaceHeight(camTarget.x, camTarget.y, smoothCamY);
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
          if (localP.hp < prevLocalHp) {
            damageFlash = Math.min(1.0, damageFlash + 0.55);
            if (localP.hp <= 35 && prevLocalHp > 35) {
              window.DeltaAudio3D.playRadioBurst('lowhp');
            }
          }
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
        const pitchR = Math.max(-0.62, Math.min(0.62, localPitch + recoilAmount * 0.055));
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

    // Update 3D Spec-Ops Soldiers with smooth 60FPS interpolation & precision crosshair lock!
    const seenIds = new Set();
    const visibleEnemies = [];
    const projVec = new THREE.Vector3();
    let crosshairLockedOnEnemy = false;

    const localEyeZ = localP
      ? (typeof localP.z === 'number' ? localP.z : smoothCamY) + (localP.st === 2 ? 10 : (localP.st === 1 ? 20 : 32))
      : smoothCamY + 32;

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
      if (p.n && ud.nameEl && ud.nameEl.textContent !== p.n) {
        ud.nameEl.textContent = p.n;
      }
      const targetY = typeof p.z === 'number' ? p.z : surfaceHeight(p.x, p.y, ud.sy);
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

      // Full 3D Line of Sight (supports 2nd-floor rooftop battles!) & stealth concealment
      let visible = true;
      let opacity = 1.0;
      if (!isSpectating && localP) {
        const targetEyeZ = targetY + (p.st === 2 ? 9 : (p.st === 1 ? 19 : 28));
        if (!hasLineOfSight(localP.x, localP.y, p.x, p.y, localEyeZ, targetEyeZ)) {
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
        ud.upper.position.y += ((isCrouch ? 9.8 : 14.8) - ud.upper.position.y) * Math.min(1, dt * 12);

        const swing = isProne ? 0 : Math.sin(ud.stride) * 0.58;
        ud.leftLeg.rotation.z = swing;
        ud.rightLeg.rotation.z = -swing;
        ud.rifle.scale.x = p.w === 'sniper' ? 1.38 : (p.w === 'knife' ? 0.36 : (p.w === 'pistol' ? 0.58 : 1.0));

        // Project enemy center chest & head to screen for exact precision Crosshair Lock!
        const chestH = isProne ? 9 : (isCrouch ? 19 : 25);
        const headH = isProne ? 11 : (isCrouch ? 25 : 34);
        for (const hOff of [chestH, headH]) {
          projVec.set(ud.sx, ud.sy + hOff, ud.sz);
          projVec.project(camera);
          if (projVec.z < 1.0 && Math.abs(projVec.x) < 0.082 && Math.abs(projVec.y) < 0.12) {
            crosshairLockedOnEnemy = true;
            break;
          }
        }

        // Project callsign + HP bar above helmet
        projVec.set(ud.sx, ud.sy + (isProne ? 18 : (isCrouch ? 35 : 44)), ud.sz);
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

    // Update instant 3D glowing ballistic tracer beams from muzzle (px, py) to hit point (x, y)
    const seenProj = new Set();
    for (const pr of latestProjectiles) {
      seenProj.add(pr.id);
      let mesh = projectileMeshes.get(pr.id);
      const dx = pr.x - pr.px;
      const dz = pr.y - pr.py;
      const dist = Math.max(12, Math.hypot(dx, dz));
      if (!mesh) {
        const isBig = pr.w === 'sniper' || pr.w === 'shotgun';
        const geo = new THREE.CylinderGeometry(isBig ? 0.55 : 0.36, isBig ? 0.55 : 0.36, 1.0, 6);
        geo.rotateZ(Math.PI / 2);
        const mat = new THREE.MeshBasicMaterial({
          color: pr.w === 'sniper' ? 0xfff9c4 : 0xffcc80,
          transparent: true,
          opacity: 0.88,
        });
        mesh = new THREE.Mesh(geo, mat);
        scene.add(mesh);
        projectileMeshes.set(pr.id, mesh);
      }
      const elev = typeof pr.z === 'number' ? pr.z : (surfaceHeight(pr.x, pr.y) + 24);
      mesh.scale.set(dist, 1, 1);
      mesh.position.set((pr.px + pr.x) * 0.5, elev, (pr.py + pr.y) * 0.5);
      mesh.rotation.y = -Math.atan2(dz, dx);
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
      if (lp && lp.n) localPlayerName = lp.n;
      handleEvents(snap.events, lp ? lp.x : 1200, lp ? lp.y : 900, localYaw);
    },

    unlockAudio() { window.DeltaAudio3D.unlock(); },
    setMuted(muted) { window.DeltaAudio3D.setMuted(muted); },
    setPaused(paused) {
      enginePaused = !!paused;
      window.DeltaAudio3D.setPaused(enginePaused);
    },
    shutdown() {
      engineDisposed = true;
      if (rafId !== null) {
        cancelAnimationFrame(rafId);
        rafId = null;
      }
      window.DeltaAudio3D.stopAll();
      try {
        if (renderer) {
          renderer.dispose();
        }
      } catch (_) {}
    }
  };

  initRenderer();
  rafId = requestAnimationFrame(animate);
})();
