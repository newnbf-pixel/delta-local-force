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
  let sniperZoom = 8; // Variable high-power magnification: 4x, 8x, 14x, 20x!

  // Smooth interpolated camera state (eliminates 20Hz jitter completely!)
  let smoothCamX = 4000;
  let smoothCamY = 32;
  let smoothCamZ = 3000;
  let smoothEyeH = 32.5;
  let camInitialized = false;

  // Scene dynamic maps
  const soldierMap = new Map();
  const projectileMeshes = new Map();
  const pickupMeshes = new Map();
  const dynamicEffects = [];
  const bushes = [];
  const trees = [];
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
  let crawlRollPhase = 0;

  // Latest authoritative snapshots
  let latestPlayers = [];
  let latestProjectiles = [];
  let latestPickups = [];
  let prevLocalHp = 100;
  let lastCountdownBeep = -1;

  // HUD DOM refs
  const labelsLayer = document.getElementById('labels-layer');
  const scopeOverlay = document.getElementById('scope-overlay');
  const scopeBadgeEl = document.getElementById('scope-badge');
  const scopeRangeEl = document.getElementById('scope-range');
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

  // Deterministic terrain & 3-story surface heights matching Dart's 8000x6000 GameMap identically!
  function terrainHeight(x, y) {
    if (!mapData) return 0;
    const w = mapData.width;
    const h = mapData.height;
    const cx = w * 0.5;
    const cy = h * 0.5;
    if (mapData.id === 'old_depot') {
      const nx = (x - cx) / (w * 0.5);
      const ny = (y - cy) / (h * 0.5);
      const edge = Math.max(0.0, (nx * nx + ny * ny) - 0.30);
      return edge * 85.0 + Math.sin(x * 0.0028) * Math.cos(y * 0.0032) * 8.0;
    }
    const dx = (x - cx) / 1450.0;
    const dy = (y - cy) / 1100.0;
    const r2 = dx * dx + dy * dy;
    const centerFlat = Math.max(0.03, Math.min(1.0, Math.max(0.0, r2 - 0.72) * 0.55));
    const outerRidge = Math.max(0.0, r2 - 1.15) * 28.0;
    const h1 = Math.sin(x * 0.0022) * Math.cos(y * 0.0025) * 32.0;
    const h2 = Math.sin((x + y) * 0.0015) * 18.0;
    const h3 = Math.cos(x * 0.006 - y * 0.0055) * 5.0;
    return (h1 + h2 + h3) * centerFlat + outerRidge;
  }

  function surfaceHeight(x, y, currentZ) {
    const base = terrainHeight(x, y);
    if (!mapData) return base;
    let bestRampZ = null;
    let bestRampDiff = Infinity;
    let floorHeight = null;

    // 1. Check walkable staircases FIRST (smooth 1st->2nd & 2nd->3rd floor climbing!)
    for (let i = 0; i < mapData.obstacles.length; i++) {
      const o = mapData.obstacles[i];
      if (o.t !== 'ramp' || x < o.x || x > o.x + o.w || y < o.y || y > o.y + o.h) continue;
      let f = 0.5;
      if (o.rd === 'posX') f = (x - o.x) / o.w;
      else if (o.rd === 'negX') f = 1 - (x - o.x) / o.w;
      else if (o.rd === 'posY') f = (y - o.y) / o.h;
      else if (o.rd === 'negY') f = 1 - (y - o.y) / o.h;
      const rampZ = base + (o.bz || 0) + o.h3d * Math.max(0, Math.min(1, f));
      if (currentZ == null) {
        if (bestRampZ == null || rampZ > bestRampZ) bestRampZ = rampZ;
      } else {
        const diff = Math.abs(rampZ - currentZ);
        if (diff <= 34.0 && diff < bestRampDiff) {
          bestRampDiff = diff;
          bestRampZ = rampZ;
        }
      }
    }
    if (bestRampZ != null) return bestRampZ;

    // 2. Check multi-story platforms & trenches
    for (let i = 0; i < mapData.obstacles.length; i++) {
      const o = mapData.obstacles[i];
      if (x < o.x || x > o.x + o.w || y < o.y || y > o.y + o.h) continue;
      const bz = o.bz || 0;
      if (o.t === 'platform') {
        const platZ = base + bz + o.h3d;
        if (currentZ == null || currentZ >= platZ - 26.0) {
          floorHeight = Math.max(floorHeight == null ? base : floorHeight, platZ);
        }
      } else if (o.t === 'trench') {
        if (currentZ == null || currentZ <= base + 16.0) {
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
    tex.anisotropy = 8;
    return tex;
  }

  // High-Resolution 512x512 Procedural PBR Diffuse + Bump Maps for Crisp Sniper-Game Fidelity!
  function buildTextures(isDepot) {
    const groundTex = makeCanvasTexture(512, (g, s) => {
      g.fillStyle = isDepot ? '#464d4a' : '#cda972';
      g.fillRect(0, 0, s, s);
      // Wind-swept Arabian sand ripples / asphalt grain
      for (let y = 0; y < s; y += 3) {
        const wave = Math.sin(y * 0.14) * 0.5 + 0.5;
        g.fillStyle = isDepot
          ? `rgba(255,255,255,${0.015 + hash2(y, 3) * 0.03})`
          : `rgba(128,88,40,${0.04 + wave * 0.08})`;
        g.fillRect(0, y, s, 3);
      }
      // Fine desert pebbles, dust speckles & sunlit sand highlights
      for (let i = 0; i < 6500; i++) {
        const x = hash2(i, 1) * s;
        const y = hash2(i, 2) * s;
        const r = 1 + hash2(i, 3) * 2.8;
        g.fillStyle = hash2(i, 4) > 0.52
          ? (isDepot ? 'rgba(22,26,24,0.34)' : 'rgba(96,66,30,0.26)')
          : (isDepot ? 'rgba(145,152,148,0.22)' : 'rgba(250,232,196,0.28)');
        g.fillRect(x, y, r, r);
      }
    }, 84, 64);

    const groundBump = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = '#808080';
      g.fillRect(0, 0, s, s);
      for (let y = 0; y < s; y += 2) {
        const v = Math.round(128 + Math.sin(y * 0.28) * 38);
        g.fillStyle = `rgb(${v},${v},${v})`;
        g.fillRect(0, y, s, 2);
      }
      for (let i = 0; i < 2200; i++) {
        const v = hash2(i, 9) > 0.5 ? 190 : 70;
        g.fillStyle = `rgb(${v},${v},${v})`;
        g.fillRect(hash2(i, 1) * s, hash2(i, 2) * s, 2, 2);
      }
    }, 84, 64);

    const wallTex = makeCanvasTexture(512, (g, s) => {
      g.fillStyle = isDepot ? '#565e5b' : '#c5aa82';
      g.fillRect(0, 0, s, s);
      const rows = 10, rh = s / rows;
      // Individual weathered sandstone/concrete blocks with subtle tonal variation
      for (let r = 0; r < rows; r++) {
        const y = r * rh;
        const off = (r % 2) * 48;
        for (let x = -48; x < s; x += 96) {
          const shade = (hash2(r * 13 + x, 2) - 0.5) * 22;
          const baseR = (isDepot ? 86 : 196) + shade;
          const baseG = (isDepot ? 94 : 168) + shade;
          const baseB = (isDepot ? 91 : 128) + shade;
          g.fillStyle = `rgb(${Math.round(baseR)},${Math.round(baseG)},${Math.round(baseB)})`;
          g.fillRect(x + off + 2, y + 2, 92, rh - 4);
        }
      }
      // Deep recessed mortar lines
      g.strokeStyle = isDepot ? 'rgba(20,24,23,0.62)' : 'rgba(78,58,34,0.55)';
      g.lineWidth = 3;
      for (let r = 0; r < rows; r++) {
        const y = r * rh;
        g.beginPath(); g.moveTo(0, y); g.lineTo(s, y); g.stroke();
        const off = (r % 2) * 48;
        for (let x = off; x < s; x += 96) {
          g.beginPath(); g.moveTo(x, y); g.lineTo(x, y + rh); g.stroke();
        }
      }
      // Weathering speckles & dusty ground grime
      for (let i = 0; i < 2400; i++) {
        g.fillStyle = hash2(i, 6) > 0.5 ? 'rgba(255,245,225,0.09)' : 'rgba(30,22,12,0.12)';
        g.fillRect(hash2(i, 7) * s, hash2(i, 8) * s, 3, 3);
      }
      const grad = g.createLinearGradient(0, s * 0.65, 0, s);
      grad.addColorStop(0, 'rgba(22,18,12,0)');
      grad.addColorStop(1, 'rgba(22,18,12,0.52)');
      g.fillStyle = grad;
      g.fillRect(0, s * 0.65, s, s * 0.35);
    }, 3, 1);

    const wallBump = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = '#d4d4d4';
      g.fillRect(0, 0, s, s);
      const rows = 10, rh = s / rows;
      g.strokeStyle = '#303030';
      g.lineWidth = 3;
      for (let r = 0; r < rows; r++) {
        const y = r * rh;
        g.beginPath(); g.moveTo(0, y); g.lineTo(s, y); g.stroke();
        const off = (r % 2) * 24;
        for (let x = off; x < s; x += 48) {
          g.beginPath(); g.moveTo(x, y); g.lineTo(x, y + rh); g.stroke();
        }
      }
    }, 3, 1);

    const houseTex = wallTex;

    const crateTex = makeCanvasTexture(512, (g, s) => {
      if (isDepot) {
        g.fillStyle = '#2d5547';
        g.fillRect(0, 0, s, s);
        for (let x = 0; x < s; x += 28) {
          g.fillStyle = 'rgba(0,0,0,0.28)'; g.fillRect(x, 0, 9, s);
          g.fillStyle = 'rgba(255,255,255,0.12)'; g.fillRect(x + 9, 0, 5, s);
        }
        g.strokeStyle = '#193028'; g.lineWidth = 22; g.strokeRect(11, 11, s - 22, s - 22);
      } else {
        g.fillStyle = '#8b6036';
        g.fillRect(0, 0, s, s);
        for (let y = 0; y < s; y += 64) {
          g.fillStyle = y % 128 === 0 ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.09)';
          g.fillRect(0, y, s, 64);
          g.fillStyle = 'rgba(32,18,6,0.55)'; g.fillRect(0, y, s, 4);
        }
        g.strokeStyle = '#472d15'; g.lineWidth = 26; g.strokeRect(13, 13, s - 26, s - 26);
        g.lineWidth = 18;
        g.beginPath(); g.moveTo(26, 26); g.lineTo(s - 26, s - 26); g.moveTo(s - 26, 26); g.lineTo(26, s - 26); g.stroke();
        g.fillStyle = 'rgba(255, 224, 130, 0.72)';
        g.font = '900 34px monospace';
        g.textAlign = 'center';
        g.fillText('DELTA-NAWAF', s / 2, s / 2 + 12);
      }
    }, 1, 1);

    const platformTex = makeCanvasTexture(512, (g, s) => {
      g.fillStyle = '#5a605b';
      g.fillRect(0, 0, s, s);
      for (let i = 0; i < 3200; i++) {
        g.fillStyle = hash2(i, 11) > 0.5 ? 'rgba(255,255,255,0.07)' : 'rgba(18,20,18,0.12)';
        g.fillRect(hash2(i, 12) * s, hash2(i, 13) * s, 3, 3);
      }
      g.strokeStyle = 'rgba(235,190,65,0.45)';
      g.lineWidth = 12;
      g.strokeRect(8, 8, s - 16, s - 16);
      g.strokeStyle = 'rgba(22,25,24,0.35)';
      g.lineWidth = 3;
      for (let i = 64; i < s; i += 64) {
        g.beginPath(); g.moveTo(i, 0); g.lineTo(i, s); g.stroke();
        g.beginPath(); g.moveTo(0, i); g.lineTo(s, i); g.stroke();
      }
    }, 3, 3);

    const trenchTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = '#58422d';
      g.fillRect(0, 0, s, s);
      for (let y = 0; y < s; y += 28) {
        g.fillStyle = y % 56 === 0 ? 'rgba(0,0,0,0.22)' : 'rgba(255,255,255,0.06)';
        g.fillRect(0, y, s, 24);
      }
    }, 4, 2);

    const rockTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = isDepot ? '#5c615e' : '#9c805d';
      g.fillRect(0, 0, s, s);
      for (let i = 0; i < 1600; i++) {
        g.fillStyle = hash2(i, 7) > 0.5 ? 'rgba(36,28,20,0.32)' : 'rgba(238,218,188,0.24)';
        g.fillRect(hash2(i, 5) * s, hash2(i, 6) * s, 5, 3);
      }
    }, 2, 2);

    return { groundTex, groundBump, wallTex, wallBump, houseTex, crateTex, platformTex, trenchTex, rockTex };
  }

  function initRenderer() {
    renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(window.innerWidth, window.innerHeight);
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.08;
    document.getElementById('canvas-host').appendChild(renderer.domElement);

    scene = new THREE.Scene();
    // 12,000 far plane so 20x sniper scope renders distant hills & towers razor-sharp across the 8000x6000 world!
    camera = new THREE.PerspectiveCamera(72, window.innerWidth / window.innerHeight, 0.08, 12000);
    scene.add(camera);

    buildAll6WeaponViewmodels();

    window.addEventListener('resize', () => {
      if (!renderer || !camera) return;
      camera.aspect = window.innerWidth / window.innerHeight;
      camera.updateProjectionMatrix();
      renderer.setSize(window.innerWidth, window.innerHeight);
    });
  }

  // Smooth Contoured Spec-Ops Tactical Gloved Hands & Camo Sleeves (Zero Blocky Cubes!)
  function addGlovedHands(parent, sleeveMat, gloveMat, knuckleMat, leftPos, rightPos) {
    // Right trigger hand + contoured forearm sleeve
    const rPalm = new THREE.Mesh(new THREE.SphereGeometry(0.056, 12, 10), gloveMat);
    rPalm.scale.set(0.95, 0.92, 1.35);
    rPalm.position.set(rightPos[0], rightPos[1], rightPos[2]);
    parent.add(rPalm);
    const rKnuckle = new THREE.Mesh(new THREE.CylinderGeometry(0.044, 0.044, 0.08, 10), knuckleMat);
    rKnuckle.rotation.z = Math.PI / 2;
    rKnuckle.position.set(rightPos[0], rightPos[1] + 0.025, rightPos[2] - 0.02);
    parent.add(rKnuckle);
    const rCuff = new THREE.Mesh(new THREE.CylinderGeometry(0.052, 0.056, 0.09, 12), gloveMat);
    rCuff.rotation.x = Math.PI / 2.35;
    rCuff.position.set(rightPos[0] + 0.015, rightPos[1] - 0.03, rightPos[2] + 0.085);
    parent.add(rCuff);
    const rArm = new THREE.Mesh(new THREE.CylinderGeometry(0.056, 0.068, 0.44, 12), sleeveMat);
    rArm.rotation.x = Math.PI / 2.35;
    rArm.position.set(rightPos[0] + 0.045, rightPos[1] - 0.11, rightPos[2] + 0.28);
    parent.add(rArm);

    if (leftPos) {
      const lPalm = new THREE.Mesh(new THREE.SphereGeometry(0.052, 12, 10), gloveMat);
      lPalm.scale.set(1.05, 0.85, 1.3);
      lPalm.position.set(leftPos[0], leftPos[1], leftPos[2]);
      parent.add(lPalm);
      const lThumb = new THREE.Mesh(new THREE.CylinderGeometry(0.018, 0.020, 0.07, 8), gloveMat);
      lThumb.rotation.z = -0.8;
      lThumb.position.set(leftPos[0] + 0.035, leftPos[1] + 0.03, leftPos[2] - 0.02);
      parent.add(lThumb);
      const lCuff = new THREE.Mesh(new THREE.CylinderGeometry(0.046, 0.052, 0.10, 12), gloveMat);
      lCuff.rotation.set(Math.PI / 2.15, 0.24, -0.26);
      lCuff.position.set(leftPos[0] - 0.03, leftPos[1] - 0.025, leftPos[2] + 0.07);
      parent.add(lCuff);
      const lArm = new THREE.Mesh(new THREE.CylinderGeometry(0.050, 0.064, 0.50, 12), sleeveMat);
      lArm.rotation.set(Math.PI / 2.15, 0.24, -0.26);
      lArm.position.set(leftPos[0] - 0.11, leftPos[1] - 0.085, leftPos[2] + 0.24);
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

    const gunMetal = new THREE.MeshStandardMaterial({ color: 0x22272a, metalness: 0.84, roughness: 0.24 });
    const matteSteel = new THREE.MeshStandardMaterial({ color: 0x353c40, metalness: 0.78, roughness: 0.34 });
    const darkPoly = new THREE.MeshStandardMaterial({ color: 0x181c1b, metalness: 0.24, roughness: 0.68 });
    const tanStock = new THREE.MeshStandardMaterial({ color: 0x8e7b56, metalness: 0.14, roughness: 0.64 });
    const woodMat = new THREE.MeshStandardMaterial({ color: 0x6b3e1f, roughness: 0.72 });
    const steelBlade = new THREE.MeshStandardMaterial({ color: 0xe6eff5, metalness: 0.96, roughness: 0.14 });
    const lensMat = new THREE.MeshStandardMaterial({ color: 0x1574d4, emissive: 0x0a2c54, emissiveIntensity: 0.45, metalness: 0.95, roughness: 0.06 });
    const redGlow = new THREE.MeshBasicMaterial({ color: 0xff3b3b });
    const greenGlow = new THREE.MeshBasicMaterial({ color: 0x69f0ae });
    const sleeveMat = new THREE.MeshStandardMaterial({ color: 0x57523b, roughness: 0.86 });
    const gloveMat = new THREE.MeshStandardMaterial({ color: 0x1f2220, roughness: 0.74 });
    const knuckleMat = new THREE.MeshStandardMaterial({ color: 0x343836, metalness: 0.35, roughness: 0.50 });

    // 1. M4A1 Tactical Assault Rifle (Detailed Cylindrical Barrel, Quad-Rail, Holographic Sight, Contoured Grip)
    const assault = new THREE.Group();
    addPart(assault, new THREE.CylinderGeometry(0.056, 0.062, 0.56, 12), gunMetal, 0, 0.02, -0.05, Math.PI / 2);
    addPart(assault, new THREE.CylinderGeometry(0.048, 0.052, 0.44, 12), tanStock, 0, 0.02, -0.52, Math.PI / 2); // Handguard
    addPart(assault, new THREE.CylinderGeometry(0.018, 0.022, 0.52, 12), gunMetal, 0, 0.025, -0.94, Math.PI / 2); // Barrel
    addPart(assault, new THREE.CylinderGeometry(0.025, 0.022, 0.11, 10), matteSteel, 0, 0.025, -1.22, Math.PI / 2); // Flash hider
    addPart(assault, new THREE.BoxGeometry(0.052, 0.24, 0.095), darkPoly, 0, -0.14, -0.18, 0.24); // Curved mag
    // Holographic EOTech-style sight hood + glowing reticle dot
    addPart(assault, new THREE.TorusGeometry(0.044, 0.009, 8, 16), darkPoly, 0, 0.115, -0.04);
    addPart(assault, new THREE.BoxGeometry(0.072, 0.026, 0.14), matteSteel, 0, 0.076, -0.04);
    addPart(assault, new THREE.CircleGeometry(0.008, 10), redGlow, 0, 0.115, -0.04);
    addGlovedHands(assault, sleeveMat, gloveMat, knuckleMat, [-0.04, -0.065, -0.44], [0.015, -0.105, 0.16]);
    assault.position.set(0.30, -0.33, -0.66);
    weaponRig.add(assault);
    weaponMeshes.assault = assault;

    // 2. M24 Long-Range Tactical Sniper Rifle (Sniper-Game Grade: Multi-Ring Scope, Fluted Barrel, Muzzle Brake, Bolt, Bipod!)
    const sniper = new THREE.Group();
    // Contoured ergonomic tan sniper chassis & cheek rest
    addPart(sniper, new THREE.CylinderGeometry(0.052, 0.065, 0.96, 12), tanStock, 0, -0.035, 0.08, Math.PI / 2);
    addPart(sniper, new THREE.CylinderGeometry(0.048, 0.054, 0.48, 12), gunMetal, 0, 0.028, -0.06, Math.PI / 2); // Action receiver
    // Precision bolt handle + spherical knob on right side
    addPart(sniper, new THREE.CylinderGeometry(0.010, 0.010, 0.09, 8), matteSteel, 0.06, 0.03, 0.04, 0, 0, Math.PI / 2.4);
    addPart(sniper, new THREE.SphereGeometry(0.020, 10, 8), darkPoly, 0.10, 0.01, 0.04);
    // Long fluted sniper barrel + heavy tactical muzzle brake
    addPart(sniper, new THREE.CylinderGeometry(0.019, 0.026, 1.24, 14), gunMetal, 0, 0.038, -0.84, Math.PI / 2);
    addPart(sniper, new THREE.CylinderGeometry(0.034, 0.032, 0.24, 12), matteSteel, 0, 0.038, -1.52, Math.PI / 2);
    // Folded twin bipod legs under forend
    addPart(sniper, new THREE.CylinderGeometry(0.011, 0.011, 0.34, 8), darkPoly, -0.042, -0.05, -0.78, Math.PI / 2);
    addPart(sniper, new THREE.CylinderGeometry(0.011, 0.011, 0.34, 8), darkPoly, 0.042, -0.05, -0.78, Math.PI / 2);
    // High-Magnification Telescopic Military Sniper Scope (scope rings, tube, turrets, flared objective & sapphire lens!)
    addPart(sniper, new THREE.CylinderGeometry(0.030, 0.030, 0.56, 16), gunMetal, 0, 0.132, -0.10, Math.PI / 2); // Scope body
    addPart(sniper, new THREE.CylinderGeometry(0.046, 0.032, 0.18, 16), gunMetal, 0, 0.132, -0.44, Math.PI / 2); // Objective bell
    addPart(sniper, new THREE.CylinderGeometry(0.038, 0.032, 0.12, 16), darkPoly, 0, 0.132, 0.20, Math.PI / 2); // Eyepiece
    addPart(sniper, new THREE.CylinderGeometry(0.016, 0.016, 0.035, 10), matteSteel, 0, 0.172, -0.08); // Elevation turret
    addPart(sniper, new THREE.CylinderGeometry(0.015, 0.015, 0.035, 10), matteSteel, 0.040, 0.132, -0.08, 0, 0, Math.PI / 2); // Windage turret
    addPart(sniper, new THREE.CylinderGeometry(0.036, 0.036, 0.025, 12), matteSteel, 0, 0.132, 0.02, Math.PI / 2); // Rear ring
    addPart(sniper, new THREE.CylinderGeometry(0.036, 0.036, 0.025, 12), matteSteel, 0, 0.132, -0.22, Math.PI / 2); // Front ring
    addPart(sniper, new THREE.CircleGeometry(0.033, 16), lensMat, 0, 0.132, 0.262); // Glowing anti-reflective lens
    addGlovedHands(sniper, sleeveMat, gloveMat, knuckleMat, [-0.04, -0.08, -0.46], [0.015, -0.105, 0.16]);
    sniper.position.set(0.31, -0.33, -0.68);
    weaponRig.add(sniper);
    weaponMeshes.sniper = sniper;

    // 3. MP5 Tactical Suppressed SMG
    const smg = new THREE.Group();
    addPart(smg, new THREE.CylinderGeometry(0.044, 0.048, 0.44, 12), darkPoly, 0, 0.02, -0.08, Math.PI / 2);
    addPart(smg, new THREE.CylinderGeometry(0.028, 0.028, 0.38, 12), gunMetal, 0, 0.02, -0.46, Math.PI / 2); // Suppressor
    addPart(smg, new THREE.BoxGeometry(0.042, 0.26, 0.062), gunMetal, 0, -0.15, -0.22, 0.26);
    addPart(smg, new THREE.TorusGeometry(0.032, 0.007, 8, 14), matteSteel, 0, 0.085, -0.08);
    addGlovedHands(smg, sleeveMat, gloveMat, knuckleMat, [-0.04, -0.065, -0.30], [0.015, -0.095, 0.12]);
    smg.position.set(0.28, -0.31, -0.60);
    weaponRig.add(smg);
    weaponMeshes.smg = smg;

    // 4. M870 Tactical Shotgun
    const shotgun = new THREE.Group();
    addPart(shotgun, new THREE.CylinderGeometry(0.054, 0.058, 0.50, 12), gunMetal, 0, 0.01, -0.04, Math.PI / 2);
    addPart(shotgun, new THREE.CylinderGeometry(0.026, 0.026, 0.94, 12), gunMetal, 0, 0.052, -0.68, Math.PI / 2);
    addPart(shotgun, new THREE.CylinderGeometry(0.022, 0.022, 0.82, 12), darkPoly, 0, -0.006, -0.62, Math.PI / 2);
    addPart(shotgun, new THREE.CylinderGeometry(0.048, 0.048, 0.30, 12), woodMat, 0, -0.015, -0.52, Math.PI / 2); // Contoured wood pump
    addGlovedHands(shotgun, sleeveMat, gloveMat, knuckleMat, [-0.03, -0.075, -0.52], [0.015, -0.105, 0.16]);
    shotgun.position.set(0.31, -0.34, -0.66);
    weaponRig.add(shotgun);
    weaponMeshes.shotgun = shotgun;

    // 5. M9 Tactical Pistol
    const pistol = new THREE.Group();
    addPart(pistol, new THREE.BoxGeometry(0.068, 0.078, 0.42), gunMetal, 0, 0.04, -0.08);
    addPart(pistol, new THREE.CylinderGeometry(0.018, 0.018, 0.12, 10), matteSteel, 0, 0.045, -0.31, Math.PI / 2);
    addPart(pistol, new THREE.BoxGeometry(0.060, 0.18, 0.10), darkPoly, 0, -0.08, 0.06, 0.22);
    addPart(pistol, new THREE.SphereGeometry(0.008, 8, 8), greenGlow, -0.02, 0.086, 0.11);
    addPart(pistol, new THREE.SphereGeometry(0.008, 8, 8), greenGlow, 0.02, 0.086, 0.11);
    addGlovedHands(pistol, sleeveMat, gloveMat, knuckleMat, null, [0.0, -0.095, 0.09]);
    pistol.position.set(0.27, -0.30, -0.62);
    weaponRig.add(pistol);
    weaponMeshes.pistol = pistol;

    // 6. Tactical Combat Knife
    const knife = new THREE.Group();
    addPart(knife, new THREE.CylinderGeometry(0.024, 0.028, 0.22, 10), darkPoly, 0, -0.04, 0.12, Math.PI / 2.2);
    addPart(knife, new THREE.BoxGeometry(0.085, 0.022, 0.022), gunMetal, 0, 0, 0.01);
    addPart(knife, new THREE.ConeGeometry(0.032, 0.38, 4), steelBlade, 0, 0.01, -0.19, -Math.PI / 2);
    addGlovedHands(knife, sleeveMat, gloveMat, knuckleMat, null, [0.0, -0.06, 0.14]);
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
    trees.length = 0;
    waypointBeacon = null;
    labelsLayer.innerHTML = '';

    const fogColor = isDepot ? 0x6f808a : 0xe4c595;
    scene.background = new THREE.Color(fogColor);
    // Crystal-clear long-range sniper visibility across the massive 8000x6000 open world!
    scene.fog = new THREE.FogExp2(fogColor, isDepot ? 0.00016 : 0.00011);

    // Realistic Atmospheric Sky Dome
    const skyMat = new THREE.ShaderMaterial({
      side: THREE.BackSide,
      depthWrite: false,
      uniforms: {
        topColor: { value: new THREE.Color(isDepot ? 0x263b4f : 0x15529c) },
        midColor: { value: new THREE.Color(isDepot ? 0x687c8a : 0x9ec6df) },
        bottomColor: { value: new THREE.Color(isDepot ? 0x8a979e : 0xf2d1a0) }
      },
      vertexShader: `varying vec3 vWP; void main(){ vec4 wp = modelMatrix * vec4(position,1.0); vWP=wp.xyz; gl_Position=projectionMatrix*viewMatrix*wp; }`,
      fragmentShader: `uniform vec3 topColor,midColor,bottomColor; varying vec3 vWP; void main(){ float h=normalize(vWP).y; vec3 c=mix(bottomColor,midColor,smoothstep(-0.04,0.20,h)); c=mix(c,topColor,smoothstep(0.16,0.72,h)); gl_FragColor=vec4(c,1.0); }`
    });
    scene.add(new THREE.Mesh(new THREE.SphereGeometry(10500, 32, 20), skyMat));

    scene.add(new THREE.HemisphereLight(isDepot ? 0xb8cede : 0xfff5e0, isDepot ? 0x353b38 : 0x8a6940, isDepot ? 0.90 : 1.00));

    sunLight = new THREE.DirectionalLight(isDepot ? 0xdbe6f0 : 0xfff0c8, isDepot ? 1.22 : 1.58);
    sunLight.position.set(map.width * 0.5 + 1600, 1550, map.height * 0.5 - 1250);
    sunLight.target.position.set(map.width * 0.5, 0, map.height * 0.5);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.width = 2048;
    sunLight.shadow.mapSize.height = 2048;
    sunLight.shadow.camera.near = 200;
    sunLight.shadow.camera.far = 5600;
    const d = 2200;
    sunLight.shadow.camera.left = -d; sunLight.shadow.camera.right = d;
    sunLight.shadow.camera.top = d; sunLight.shadow.camera.bottom = -d;
    sunLight.shadow.bias = -0.0006;
    scene.add(sunLight);
    scene.add(sunLight.target);

    if (!isDepot) {
      const sunDisc = new THREE.Mesh(
        new THREE.SphereGeometry(210, 18, 18),
        new THREE.MeshBasicMaterial({ color: 0xfff8dc, fog: false })
      );
      sunDisc.position.set(map.width * 0.5 + 4800, 2600, map.height * 0.5 - 3800);
      scene.add(sunDisc);
    }

    const tex = buildTextures(isDepot);

    // Massive Sculpted 3D Open-World Terrain Mesh (8000x6000 playable + rolling outer desert ridges!)
    const terrainGeo = new THREE.PlaneGeometry(map.width + 2400, map.height + 2400, 160, 120);
    terrainGeo.rotateX(-Math.PI / 2);
    const pos = terrainGeo.attributes.position;
    const colors = new Float32Array(pos.count * 3);
    const colLow = new THREE.Color(isDepot ? 0x484f4c : 0xd6b882);
    const colMid = new THREE.Color(isDepot ? 0x5c625e : 0xc0955a);
    const colHigh = new THREE.Color(isDepot ? 0x71756b : 0x9c7040);
    const colTrench = new THREE.Color(0x523f2c);
    const colOasis = new THREE.Color(isDepot ? 0x425243 : 0x898c53);
    const tmpCol = new THREE.Color();

    for (let i = 0; i < pos.count; i++) {
      const wx = pos.getX(i) + map.width * 0.5;
      const wz = pos.getZ(i) + map.height * 0.5;
      pos.setX(i, wx);
      pos.setZ(i, wz);

      const clampedX = Math.max(0, Math.min(map.width, wx));
      const clampedZ = Math.max(0, Math.min(map.height, wz));
      let wy = terrainHeight(clampedX, clampedZ);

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
        wy += (outDist * 0.24) + Math.sin(wx * 0.004) * Math.cos(wz * 0.004) * (34 + outDist * 0.10);
      }
      pos.setY(i, wy);

      if (inTrench) {
        tmpCol.copy(colTrench);
      } else {
        const hNorm = Math.max(0, Math.min(1, (wy + 18) / 86));
        tmpCol.copy(colLow).lerp(colMid, Math.min(1, hNorm * 1.25));
        if (hNorm > 0.52) tmpCol.lerp(colHigh, Math.min(1, (hNorm - 0.52) * 1.8));
        // Subtle natural desert scrub/oasis tint around outer hills
        const scrub = hash2(Math.floor(wx * 0.012), Math.floor(wz * 0.012));
        if (scrub > 0.84 && hNorm < 0.48) tmpCol.lerp(colOasis, 0.26);
      }
      colors[i * 3] = tmpCol.r; colors[i * 3 + 1] = tmpCol.g; colors[i * 3 + 2] = tmpCol.b;
    }
    terrainGeo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
    terrainGeo.computeVertexNormals();

    tex.groundTex.repeat.set(96, 72);
    if (tex.groundBump) tex.groundBump.repeat.set(96, 72);
    const terrainMesh = new THREE.Mesh(
      terrainGeo,
      new THREE.MeshStandardMaterial({
        map: tex.groundTex,
        bumpMap: tex.groundBump || null,
        bumpScale: 2.2,
        vertexColors: true,
        roughness: 0.92,
        metalness: 0.02
      })
    );
    terrainMesh.receiveShadow = true;
    scene.add(terrainMesh);

    // 360° Realistic Eroded Desert Mesas & Multi-Tiered Rocky Mountain Ridges framing the 8000x6000 open world!
    const mtnMat = new THREE.MeshStandardMaterial({ color: isDepot ? 0x525e66 : 0xb28a5c, roughness: 0.96, flatShading: true });
    const mtnDarkMat = new THREE.MeshStandardMaterial({ color: isDepot ? 0x414b52 : 0x916c44, roughness: 0.98, flatShading: true });
    const cx = map.width * 0.5, cz = map.height * 0.5;
    for (let i = 0; i < 54; i++) {
      const a = (i / 54) * Math.PI * 2;
      const dist = 5250 + hash2(i, 21) * 1850;
      const topR = 140 + hash2(i, 25) * 260;
      const botR = topR + 300 + hash2(i, 22) * 420;
      const mh = 280 + hash2(i, 23) * 440;
      // Flat-topped eroded Arabian desert mesa / jebel ridge
      const mesa = new THREE.Mesh(
        new THREE.CylinderGeometry(topR, botR, mh, 7),
        i % 3 === 0 ? mtnDarkMat : mtnMat
      );
      mesa.scale.set(1.0 + hash2(i, 26) * 0.95, 1.0, 0.65 + hash2(i, 27) * 0.65);
      mesa.position.set(cx + Math.cos(a) * dist, mh * 0.42 - 40, cz + Math.sin(a) * dist);
      mesa.rotation.y = hash2(i, 24) * Math.PI;
      scene.add(mesa);
    }

    // Shared realistic PBR architectural & organic nature materials (with procedural bump maps!)
    const wallMat = new THREE.MeshStandardMaterial({
      map: tex.wallTex,
      bumpMap: tex.wallBump || null,
      bumpScale: 1.8,
      roughness: 0.86
    });
    const houseMat = new THREE.MeshStandardMaterial({
      map: tex.houseTex,
      bumpMap: tex.wallBump || null,
      bumpScale: 1.4,
      roughness: 0.85
    });
    const roofMat = new THREE.MeshStandardMaterial({ color: isDepot ? 0x3b4447 : 0x9e845e, roughness: 0.90 });
    const ceilingMat = new THREE.MeshStandardMaterial({ color: isDepot ? 0x31383a : 0x7a6548, roughness: 0.94 });
    const crateMat = new THREE.MeshStandardMaterial({ map: tex.crateTex, roughness: 0.76, metalness: isDepot ? 0.38 : 0.08 });
    const platMat = new THREE.MeshStandardMaterial({
      map: tex.platformTex,
      bumpMap: tex.wallBump || null,
      bumpScale: 0.9,
      roughness: 0.72,
      metalness: 0.28
    });
    const steelMat = new THREE.MeshStandardMaterial({ color: 0x32393b, metalness: 0.70, roughness: 0.36 });
    const sandbagMat = new THREE.MeshStandardMaterial({ color: 0x9e8962, roughness: 0.94 });
    const trenchMat = new THREE.MeshStandardMaterial({ map: tex.trenchTex, roughness: 0.95 });
    const rockMat = new THREE.MeshStandardMaterial({ map: tex.rockTex, roughness: 0.94, flatShading: true });
    const bushDark = new THREE.MeshStandardMaterial({ color: isDepot ? 0x20421e : 0x2f5424, roughness: 0.92 });
    const bushLight = new THREE.MeshStandardMaterial({ color: isDepot ? 0x356430 : 0x4b7734, roughness: 0.88 });
    const palmBarkTex = makeCanvasTexture(128, (g, s) => {
      g.fillStyle = '#5a4028';
      g.fillRect(0, 0, s, s);
      for (let y = 0; y < s; y += 10) {
        g.fillStyle = y % 20 === 0 ? 'rgba(32,20,10,0.52)' : 'rgba(130,96,62,0.28)';
        g.fillRect(0, y, s, 5);
      }
    }, 1, 6);
    const palmBarkMat = new THREE.MeshStandardMaterial({ map: palmBarkTex, roughness: 0.95 });
    const acaciaBarkMat = new THREE.MeshStandardMaterial({ color: 0x4e3924, roughness: 0.94 });
    const palmLeafDark = new THREE.MeshStandardMaterial({ color: 0x295722, roughness: 0.82, side: THREE.DoubleSide });
    const palmLeafBright = new THREE.MeshStandardMaterial({ color: 0x437a2e, roughness: 0.78, side: THREE.DoubleSide });
    const dateClusterMat = new THREE.MeshStandardMaterial({ color: 0xb87622, roughness: 0.72 });
    const pineLeafMat = new THREE.MeshStandardMaterial({ color: 0x244828, roughness: 0.88, flatShading: true });
    const acaciaLeafMat = new THREE.MeshStandardMaterial({ color: 0x476b2d, roughness: 0.88, flatShading: true });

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
        // Prominent elevated Arabic signboard mounted cleanly above the 2nd-floor roof canopy!
        const signMats = makeSignboardMaterials(obs.lb || 'ميدان نواف فراج العنزي');
        const board = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d, Math.max(8, obs.h)), signMats);
        board.position.set(ox, gy + bz + h3d * 0.5, oz);
        board.castShadow = true;
        scene.add(board);

        // Twin sturdy steel roof pylons anchoring directly into the 2nd-floor roof deck below
        const strutH = 18;
        for (const sxOff of [-obs.w * 0.42, obs.w * 0.42]) {
          const strut = new THREE.Mesh(new THREE.CylinderGeometry(2.8, 3.4, strutH, 8), steelMat);
          strut.position.set(ox + sxOff, gy + bz - strutH * 0.4, oz);
          scene.add(strut);
        }
      } else if (obs.t === 'roof') {
        // Shaded overhead 2nd-floor building roof canopy + architectural cornice & water tank
        const slab = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d, obs.h), roofMat);
        slab.position.set(ox, gy + bz + h3d * 0.5, oz);
        slab.castShadow = true; slab.receiveShadow = true;
        scene.add(slab);

        const ceiling = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 6, 1.5, obs.h - 6), ceilingMat);
        ceiling.position.set(ox, gy + bz - 0.5, oz);
        scene.add(ceiling);

        // Subtle parapet lip around roof perimeter
        const lipH = 6;
        const lipN = new THREE.Mesh(new THREE.BoxGeometry(obs.w, lipH, 5), roofMat);
        lipN.position.set(ox, gy + bz + h3d + lipH * 0.5, obs.y + 2.5); scene.add(lipN);
        const lipS = lipN.clone(); lipS.position.z = obs.y + obs.h - 2.5; scene.add(lipS);
        const lipW = new THREE.Mesh(new THREE.BoxGeometry(5, lipH, obs.h), roofMat);
        lipW.position.set(obs.x + 2.5, gy + bz + h3d + lipH * 0.5, oz); scene.add(lipW);
        const lipE = lipW.clone(); lipE.position.x = obs.x + obs.w - 2.5; scene.add(lipE);

        // Realistic rooftop tactical props (water tank + comms mast on HQ)
        const tank = new THREE.Mesh(new THREE.CylinderGeometry(11, 11, 20, 12), steelMat);
        tank.position.set(ox + obs.w * 0.30, gy + bz + h3d + 10, oz - obs.h * 0.25);
        tank.castShadow = true; scene.add(tank);
        if (obs.lb) {
          const mast = new THREE.Mesh(new THREE.CylinderGeometry(1.4, 2.6, 68, 8), steelMat);
          mast.position.set(ox - obs.w * 0.35, gy + bz + h3d + 34, oz - obs.h * 0.28);
          scene.add(mast);
          const dish = new THREE.Mesh(new THREE.SphereGeometry(9, 12, 8, 0, Math.PI * 2, 0, Math.PI * 0.45), roofMat);
          dish.position.set(ox - obs.w * 0.35 + 5, gy + bz + h3d + 52, oz - obs.h * 0.28);
          dish.rotation.z = -0.8; scene.add(dish);
        }
      } else if (obs.t === 'wall') {
        if (bz > 2) {
          // Upper-floor windowed wall segments (sill, piers, lintels) — leaves ground floor open!
          const mesh = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d, obs.h), wallMat);
          mesh.position.set(ox, gy + bz + h3d * 0.5, oz);
          mesh.castShadow = true; mesh.receiveShadow = true;
          scene.add(mesh);

          // Crisp architectural window sill ledge on waist-high firing walls
          if (h3d <= 22) {
            const sill = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 4, 3.2, obs.h + 5), roofMat);
            sill.position.set(ox, gy + bz + h3d + 1.2, oz);
            scene.add(sill);
          }
        } else {
          // Ground-floor building wall or compound perimeter wall
          const sink = 16;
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
        // Walkable multi-story building deck (supports Floor 2 and Floor 3+!)
        const deck = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 4, 7, obs.h + 4), platMat);
        deck.position.set(ox, gy + bz + h3d - 3.5, oz);
        deck.castShadow = true; deck.receiveShadow = true;
        scene.add(deck);

        if (bz < 2) {
          const groundSlab = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 14, 2.5, obs.h - 14), roofMat);
          groundSlab.position.set(ox, gy + 0.8, oz);
          groundSlab.receiveShadow = true;
          scene.add(groundSlab);
        }

        const pCorners = [[-1, -1], [1, -1], [-1, 1], [1, 1]];
        const colH = bz < 2 ? (h3d + 12) : h3d;
        const colY = bz < 2 ? (gy + (h3d - 12) * 0.5) : (gy + bz + h3d * 0.5);
        for (const [cxS, czS] of pCorners) {
          const pil = new THREE.Mesh(new THREE.BoxGeometry(12, colH, 12), steelMat);
          pil.position.set(ox + cxS * (obs.w * 0.5 - 9), colY, oz + czS * (obs.h * 0.5 - 9));
          pil.castShadow = true;
          scene.add(pil);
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
      } else if (obs.t === 'tree') {
        const treeGroup = new THREE.Group();
        const kind = obs.lb || (isDepot ? 'pine' : 'palm');
        const hT = h3d || 112;

        if (kind === 'palm') {
          // Realistic Arabian Date Palm: gently curving segmented fibrous trunk + hanging dates + 11 arched fronds!
          const segs = 6;
          const leanX = (hash2(idx, 31) - 0.5) * 18;
          const leanZ = (hash2(idx, 32) - 0.5) * 18;
          let topX = 0, topY = 0, topZ = 0;
          for (let s = 0; s < segs; s++) {
            const f0 = s / segs, f1 = (s + 1) / segs;
            const y0 = f0 * hT, y1 = f1 * hT;
            const x0 = leanX * f0 * f0, x1 = leanX * f1 * f1;
            const z0 = leanZ * f0 * f0, z1 = leanZ * f1 * f1;
            const rBot = 6.2 - f0 * 2.4;
            const rTop = 6.2 - f1 * 2.4;
            const segH = Math.hypot(x1 - x0, y1 - y0, z1 - z0);
            const trunkSeg = new THREE.Mesh(new THREE.CylinderGeometry(rTop, rBot, segH + 2, 9), palmBarkMat);
            trunkSeg.position.set((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5);
            trunkSeg.rotation.z = -(x1 - x0) / segH;
            trunkSeg.rotation.x = (z1 - z0) / segH;
            trunkSeg.castShadow = true;
            treeGroup.add(trunkSeg);
            topX = x1; topY = y1; topZ = z1;
          }

          // Crown & Date Clusters
          const crown = new THREE.Group();
          crown.position.set(topX, topY, topZ);
          const heart = new THREE.Mesh(new THREE.SphereGeometry(5.5, 10, 8), palmBarkMat);
          crown.add(heart);
          for (let dI = 0; dI < 4; dI++) {
            const da = (dI / 4) * Math.PI * 2 + 0.4;
            const dates = new THREE.Mesh(new THREE.SphereGeometry(3.4, 8, 6), dateClusterMat);
            dates.scale.set(0.75, 1.5, 0.75);
            dates.position.set(Math.cos(da) * 5.2, -5.5, Math.sin(da) * 5.2);
            crown.add(dates);
          }

          // 11 Graceful Multi-Segment Arched Palm Fronds!
          const frondCount = 11;
          for (let f = 0; f < frondCount; f++) {
            const ang = (f / frondCount) * Math.PI * 2 + hash2(idx, f + 40) * 0.25;
            const tierUp = f % 2 === 0 ? 0.34 : 0.14;
            const frond = new THREE.Group();
            frond.rotation.y = ang;
            const leafMat = f % 2 === 0 ? palmLeafBright : palmLeafDark;

            // Inner arching frond blade
            const blade1 = new THREE.Mesh(new THREE.ConeGeometry(8.5, 34, 4), leafMat);
            blade1.scale.set(0.9, 1.0, 0.18);
            blade1.rotation.z = -(Math.PI * 0.42 - tierUp);
            blade1.position.set(15, 5 + tierUp * 14, 0);
            blade1.castShadow = true;
            frond.add(blade1);

            // Outer drooping frond tip
            const blade2 = new THREE.Mesh(new THREE.ConeGeometry(6.8, 30, 4), leafMat);
            blade2.scale.set(0.85, 1.0, 0.14);
            blade2.rotation.z = -(Math.PI * 0.70 - tierUp * 0.4);
            blade2.position.set(36, 1 + tierUp * 12, 0);
            blade2.castShadow = true;
            frond.add(blade2);

            crown.add(frond);
          }
          treeGroup.add(crown);
          treeGroup.userData.crown = crown;
        } else if (kind === 'acacia') {
          // Realistic Desert Acacia: gnarled multi-branched trunk + flat-topped layered canopy!
          const mainTrunk = new THREE.Mesh(new THREE.CylinderGeometry(4.5, 6.8, hT * 0.48, 9), acaciaBarkMat);
          mainTrunk.position.y = hT * 0.24;
          mainTrunk.castShadow = true;
          treeGroup.add(mainTrunk);

          const crown = new THREE.Group();
          crown.position.y = hT * 0.45;
          for (let b = 0; b < 4; b++) {
            const ba = (b / 4) * Math.PI * 2 + hash2(idx, b + 50) * 0.5;
            const brLen = hT * 0.38;
            const branch = new THREE.Mesh(new THREE.CylinderGeometry(2.1, 3.6, brLen, 7), acaciaBarkMat);
            branch.position.set(Math.cos(ba) * brLen * 0.36, brLen * 0.36, Math.sin(ba) * brLen * 0.36);
            branch.rotation.z = -Math.cos(ba) * 0.65;
            branch.rotation.x = Math.sin(ba) * 0.65;
            branch.castShadow = true;
            crown.add(branch);

            const canopy = new THREE.Mesh(new THREE.DodecahedronGeometry(22 + hash2(idx, b + 60) * 10, 1), b % 2 === 0 ? acaciaLeafMat : bushLight);
            canopy.scale.set(1.35, 0.42, 1.35);
            canopy.position.set(Math.cos(ba) * brLen * 0.72, brLen * 0.72, Math.sin(ba) * brLen * 0.72);
            canopy.castShadow = true;
            crown.add(canopy);
          }
          const topCanopy = new THREE.Mesh(new THREE.DodecahedronGeometry(28, 1), acaciaLeafMat);
          topCanopy.scale.set(1.4, 0.44, 1.4);
          topCanopy.position.y = hT * 0.36;
          topCanopy.castShadow = true;
          crown.add(topCanopy);
          treeGroup.add(crown);
          treeGroup.userData.crown = crown;
        } else {
          // Realistic Tactical Conifer / Pine Tree: textured bark trunk + 4 irregular foliage tiers!
          const trunk = new THREE.Mesh(new THREE.CylinderGeometry(3.2, 6.2, hT * 0.5, 8), acaciaBarkMat);
          trunk.position.y = hT * 0.25;
          trunk.castShadow = true;
          treeGroup.add(trunk);

          const crown = new THREE.Group();
          for (let tier = 0; tier < 4; tier++) {
            const r = (34 - tier * 6.5);
            const ch = (34 - tier * 3.5);
            const cone = new THREE.Mesh(new THREE.ConeGeometry(r, ch, 8), tier % 2 === 0 ? pineLeafMat : bushDark);
            cone.position.y = hT * 0.34 + tier * 20;
            cone.rotation.y = tier * 0.65 + idx;
            cone.castShadow = true;
            crown.add(cone);
          }
          treeGroup.add(crown);
          treeGroup.userData.crown = crown;
        }

        treeGroup.position.set(ox, gy - 2, oz);
        treeGroup.userData.phase = idx * 1.1;
        scene.add(treeGroup);
        trees.push(treeGroup);
      } else if (obs.t === 'trench') {
        // Trench floor planks & protective rounded sandbag lips along the trench edges
        const floor = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 4, 3, obs.h - 4), trenchMat);
        floor.position.set(ox, gy - Math.abs(h3d) + 1.5, oz);
        floor.receiveShadow = true;
        scene.add(floor);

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
        // Multi-stem organic desert shrub / tactical bush with woody branches + layered foliage
        const bGroup = new THREE.Group();
        for (let st = 0; st < 3; st++) {
          const stem = new THREE.Mesh(new THREE.CylinderGeometry(1.4, 2.2, 16, 6), acaciaBarkMat);
          stem.position.set((st - 1) * 10, 6, (st % 2 - 0.5) * 8);
          stem.rotation.z = (st - 1) * 0.32;
          bGroup.add(stem);
        }
        for (let k = 0; k < 10; k++) {
          const r = 10 + hash2(idx * 10 + k, 1) * 11;
          const bx = (hash2(idx * 10 + k, 2) - 0.5) * (obs.w * 0.78);
          const bz = (hash2(idx * 10 + k, 3) - 0.5) * (obs.h * 0.78);
          const tuft = new THREE.Mesh(new THREE.DodecahedronGeometry(r, 1), k % 3 === 0 ? bushDark : (k % 3 === 1 ? bushLight : acaciaLeafMat));
          tuft.position.set(bx, r * 0.72 + 2, bz);
          tuft.scale.set(1.15, 0.78 + hash2(idx * 10 + k, 4) * 0.32, 1.15);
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
    const goggleMat = new THREE.MeshStandardMaterial({ color: 0xe68419, metalness: 0.88, roughness: 0.14 });
    const maskMat = new THREE.MeshStandardMaterial({ color: 0x1a1e1b, roughness: 0.92 });
    const scleraMat = new THREE.MeshStandardMaterial({ color: 0xf4f0e8, roughness: 0.32 });
    const irisMat = new THREE.MeshStandardMaterial({ color: 0x3b2616, roughness: 0.20, metalness: 0.08 });
    const pupilMat = new THREE.MeshBasicMaterial({ color: 0x070707 });
    const glintMat = new THREE.MeshBasicMaterial({ color: 0xffffff });
    const browMat = new THREE.MeshStandardMaterial({ color: 0x1e1610, roughness: 0.85 });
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

    // Full-Face Spec-Ops Tactical Balaclava Ski Mask Showing Realistic Expressive Eyes Only!
    const neck = new THREE.Mesh(new THREE.CylinderGeometry(2.05, 2.45, 3.6, 12), maskMat);
    neck.position.set(0.2, 14.9, 0); upper.add(neck);

    // Full sculpted oval head wrapped snugly in dark charcoal tactical balaclava fabric
    const head = new THREE.Mesh(new THREE.SphereGeometry(3.68, 20, 16), maskMat);
    head.scale.set(1.04, 1.17, 0.95);
    head.position.set(0.3, 18.6, 0); head.castShadow = true; upper.add(head);

    // Subtle contoured nose-bridge cloth contour under the balaclava
    const noseBridge = new THREE.Mesh(new THREE.ConeGeometry(0.72, 1.55, 8), maskMat);
    noseBridge.rotation.z = -Math.PI * 0.42;
    noseBridge.position.set(4.02, 18.15, 0); upper.add(noseBridge);

    // Curved narrow eye-slit opening revealing warm skin strictly around the eyes!
    const eyeSlit = new THREE.Mesh(
      new THREE.CylinderGeometry(3.76, 3.76, 1.72, 20, 1, true, Math.PI * 0.5 - 0.58, 1.16),
      skinMat
    );
    eyeSlit.position.set(0.36, 19.12, 0); upper.add(eyeSlit);

    // Stitched dark balaclava trim borders framing top & bottom of the eye-slit cleanly
    const slitTrimTop = new THREE.Mesh(
      new THREE.CylinderGeometry(3.84, 3.84, 0.24, 18, 1, true, Math.PI * 0.5 - 0.60, 1.20),
      maskMat
    );
    slitTrimTop.position.set(0.36, 19.96, 0); upper.add(slitTrimTop);
    const slitTrimBot = slitTrimTop.clone();
    slitTrimBot.position.y = 18.28; upper.add(slitTrimBot);

    // Realistic Focused Eyes inside the Balaclava Eye-Slit (Sclera + Dark Iris + Pupil + Specular Glint + Stern Eyebrows!)
    for (const side of [-1, 1]) {
      const ez = side * 1.16;
      // Almond white sclera
      const sclera = new THREE.Mesh(new THREE.SphereGeometry(0.62, 12, 10), scleraMat);
      sclera.scale.set(0.55, 0.72, 1.08);
      sclera.position.set(4.02, 19.06, ez); upper.add(sclera);

      // Rich dark brown iris
      const iris = new THREE.Mesh(new THREE.SphereGeometry(0.36, 10, 8), irisMat);
      iris.scale.set(0.54, 0.94, 0.94);
      iris.position.set(4.24, 19.06, ez); upper.add(iris);

      // Crisp black pupil
      const pupil = new THREE.Mesh(new THREE.SphereGeometry(0.18, 8, 8), pupilMat);
      pupil.position.set(4.36, 19.06, ez); upper.add(pupil);

      // Lifelike tiny white catchlight specular gleam
      const glint = new THREE.Mesh(new THREE.SphereGeometry(0.07, 6, 6), glintMat);
      glint.position.set(4.44, 19.16, ez - 0.09); upper.add(glint);

      // Focused slightly-angled tactical eyebrow
      const brow = new THREE.Mesh(new THREE.BoxGeometry(0.28, 0.22, 1.24), browMat);
      brow.position.set(4.12, 19.68, ez);
      brow.rotation.x = side * 0.14;
      upper.add(brow);
    }

    // Curved Spec-Ops FAST Ballistic Helmet
    const helmet = new THREE.Mesh(
      new THREE.SphereGeometry(4.28, 18, 12, 0, Math.PI * 2, 0, Math.PI * 0.54),
      helmetMat
    );
    helmet.scale.set(1.08, 1.04, 1.02);
    helmet.position.set(0.1, 19.45, 0); helmet.castShadow = true; upper.add(helmet);

    // Tactical comms earcup headset
    const earL = new THREE.Mesh(new THREE.CylinderGeometry(1.35, 1.35, 1.1, 12), vestMat);
    earL.rotation.x = Math.PI / 2;
    earL.position.set(-0.2, 18.9, -3.9); upper.add(earL);
    const earR = earL.clone(); earR.position.z = 3.9; upper.add(earR);

    // Reflective amber ballistic goggles perched UP on the FAST helmet brow (eyes remain 100% clear & sharp!)
    const goggleFrame = new THREE.Mesh(
      new THREE.CylinderGeometry(4.34, 4.38, 1.48, 18, 1, true, Math.PI * 0.5 - 0.62, 1.24),
      vestMat
    );
    goggleFrame.position.set(0.32, 21.12, 0); upper.add(goggleFrame);
    const visor = new THREE.Mesh(
      new THREE.CylinderGeometry(4.40, 4.42, 1.06, 18, 1, true, Math.PI * 0.5 - 0.54, 1.08),
      goggleMat
    );
    visor.position.set(0.34, 21.12, 0); upper.add(visor);

    // Sleek dual-tube NVG night-vision mount folded on top of helmet brow
    const nvgBase = new THREE.Mesh(new THREE.CylinderGeometry(0.85, 1.05, 1.6, 10), bootMat);
    nvgBase.rotation.z = Math.PI / 2;
    nvgBase.position.set(3.8, 22.8, 0); upper.add(nvgBase);
    for (const nz of [-0.90, 0.90]) {
      const tube = new THREE.Mesh(new THREE.CylinderGeometry(0.52, 0.56, 2.2, 10), bootMat);
      tube.rotation.z = Math.PI / 2.6;
      tube.position.set(4.5, 23.1, nz); upper.add(tube);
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
        skinMat, helmetMat, goggleMat, maskMat, scleraMat, irisMat,
        pupilMat, glintMat, browMat, gunMat, tanAccentMat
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
      if (o.t === 'bush' || o.t === 'trench' || o.t === 'platform' || o.t === 'ramp' || o.t === 'signboard' || o.t === 'tree') continue;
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
      if (obs.t === 'roof' || obs.t === 'signboard') continue;
      if (obs.t === 'bush' || obs.t === 'tree') radarCtx.fillStyle = 'rgba(55,145,55,0.75)';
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

    // Wind sway on bushes, palm fronds, and trees + drifting desert dust
    for (const b of bushes) b.rotation.z = Math.sin(tSec * 1.7 + b.userData.phase) * 0.032;
    for (const tr of trees) {
      if (tr.userData.crown) {
        tr.userData.crown.rotation.z = Math.sin(tSec * 1.15 + tr.userData.phase) * 0.028;
        tr.userData.crown.rotation.x = Math.cos(tSec * 0.9 + tr.userData.phase) * 0.018;
      }
    }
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

    // Local camera & 60FPS silky smooth stance interpolation (Stand / Sprint / Crouch / Low Prone Crawl!)
    let localP = latestPlayers.find(p => p.id === localPlayerId);
    const isSpectating = !localP || !localP.al;
    let camTarget = (localP && localP.al) ? localP : latestPlayers.find(p => p.al && p.cn) || localP;

    let speedMoved = 0;
    let isSprinting = false;
    let localStance = 0;
    if (camTarget) {
      const targetGroundY = typeof camTarget.z === 'number'
        ? camTarget.z
        : surfaceHeight(camTarget.x, camTarget.y, smoothCamY);
      localStance = camTarget.st || 0;
      // Dramatic, realistic eye-height contrast: Standing 32.5, Crouching 20.0, Prone belly-crawl 7.5!
      const targetEyeH = localStance === 2 ? 7.5 : (localStance === 1 ? 20.0 : 32.5);
      isSprinting = !!camTarget.sp && localStance === 0;

      if (!camInitialized || Math.hypot(camTarget.x - smoothCamX, camTarget.y - smoothCamZ) > 240) {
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
        smoothEyeH += (targetEyeH - smoothEyeH) * Math.min(1.0, dt * 10.0);

        if (localP && localP.al) {
          const moved = Math.hypot(smoothCamX - prevX, smoothCamZ - prevZ);
          speedMoved = moved / Math.max(dt, 0.008);
          if (moved > 0.08) {
            window.DeltaAudio3D.updateFootsteps(moved, localStance, isSprinting);
            if (localStance === 2) {
              crawlRollPhase += moved * 0.22;
              walkBobPhase += moved * 0.14;
            } else {
              walkBobPhase += moved * (isSprinting ? 0.18 : (localStance === 1 ? 0.11 : 0.13));
            }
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

      const bobAmp = isSprinting ? 1.85 : (localStance === 2 ? 0.55 : (localStance === 1 ? 0.42 : 0.90));
      const bobY = (localP && localP.al && speedMoved > 8) ? Math.sin(walkBobPhase) * bobAmp : 0;
      const crawlRoll = (localP && localP.al && localStance === 2 && speedMoved > 6 && !isScoped)
        ? Math.sin(crawlRollPhase) * 0.042
        : 0;

      if (isSpectating) {
        const yaw = camTarget.a;
        camera.up.set(0, 1, 0);
        camera.position.set(smoothCamX - Math.cos(yaw) * 90, smoothCamY + 78, smoothCamZ - Math.sin(yaw) * 90);
        camera.lookAt(smoothCamX, smoothCamY + 22, smoothCamZ);
        if (weaponRig) weaponRig.visible = false;
      } else {
        camera.position.set(smoothCamX, smoothCamY + smoothEyeH + bobY, smoothCamZ);
        // Steep downward pitch (-1.05 rad) allows shooting cleanly DOWN out of 2nd-floor windows!
        const pitchR = Math.max(-1.05, Math.min(0.85, localPitch + recoilAmount * 0.05));
        // Apply realistic subtle roll tilt when crawling prone on the ground
        camera.up.set(-Math.sin(localYaw) * Math.sin(crawlRoll), Math.cos(crawlRoll), Math.cos(localYaw) * Math.sin(crawlRoll));
        camera.lookAt(
          smoothCamX + Math.cos(localYaw) * Math.cos(pitchR) * 100,
          (smoothCamY + smoothEyeH + bobY) + Math.sin(pitchR) * 100,
          smoothCamZ + Math.sin(localYaw) * Math.cos(pitchR) * 100
        );
        if (weaponRig) weaponRig.visible = true;
      }

      updateCompass(isSpectating ? camTarget.a : localYaw, localP);
    }

    // Variable Ultra-High-Power Sniper Scope FOV (4x / 8x / 14x / 20x!) + Sprint FOV punch!
    let targetFov = isSprinting ? 79 : (localStance === 2 ? 68 : 72);
    if (isScoped) {
      if (currentWeapon === 'sniper') {
        targetFov = sniperZoom >= 20 ? 3.8 : (sniperZoom >= 14 ? 5.4 : (sniperZoom >= 8 ? 9.5 : 18.0));
      } else if (currentWeapon === 'assault') {
        targetFov = 42;
      } else {
        targetFov = 50;
      }
    }
    if (Math.abs(camera.fov - targetFov) > 0.08) {
      camera.fov += (targetFov - camera.fov) * Math.min(1, dt * 15);
      camera.updateProjectionMatrix();
    }

    // First-person weapon stance posture: Upright / Tactical Sprint Carry / Tight Crouch / Canted Prone Crawl!
    recoilAmount = Math.max(0, recoilAmount - dt * 5.8);
    knifeSlashProgress = Math.max(0, knifeSlashProgress - dt * 5.0);
    muzzleTimer = Math.max(0, muzzleTimer - dt);

    if (weaponRig && weaponRig.visible) {
      const swayX = Math.sin(walkBobPhase * 0.5) * (isSprinting ? 0.044 : (localStance === 2 ? 0.024 : 0.014));
      const swayY = Math.abs(Math.cos(walkBobPhase * 0.5)) * (isSprinting ? -0.036 : (localStance === 2 ? -0.018 : -0.013)) + Math.sin(tSec * 2.2) * 0.004;
      const stanceOffX = isSprinting ? -0.065 : (localStance === 1 ? -0.032 : (localStance === 2 ? -0.05 : 0));
      const stanceOffY = isSprinting ? -0.04 : (localStance === 1 ? 0.015 : (localStance === 2 ? -0.048 : 0));

      weaponRig.position.set(swayX + stanceOffX, swayY + stanceOffY, recoilAmount * 0.13);
      weaponRig.rotation.x = recoilAmount * 0.16 + (isSprinting ? -0.18 : (localStance === 2 ? -0.06 : 0));
      weaponRig.rotation.y = isSprinting ? 0.34 : (localStance === 2 ? 0.14 : 0);
      weaponRig.rotation.z = localStance === 2 ? (0.28 + Math.sin(crawlRollPhase) * 0.08) : (localStance === 1 ? 0.05 : 0);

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

    // Update 3D Spec-Ops Soldiers with distinct Stand / Sprint / Crouch / Prone-Crawl animations + Sniper Rangefinder!
    const seenIds = new Set();
    const visibleEnemies = [];
    const projVec = new THREE.Vector3();
    let crosshairLockedOnEnemy = false;
    let scopedTargetRangeM = null;

    const localEyeZ = localP
      ? (typeof localP.z === 'number' ? localP.z : smoothCamY) + (localP.st === 2 ? 7.5 : (localP.st === 1 ? 20 : 32.5))
      : smoothCamY + 32.5;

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
      if (!ud.initialized || Math.hypot(p.x - ud.sx, p.y - ud.sz) > 220) {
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
        if (moved > 0.08 && p.al) ud.stride += moved * (p.sp ? 0.30 : 0.22);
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

      // Full 3D Line of Sight (supports 2nd-floor windows & long-range 20x sniping!)
      let visible = true;
      let opacity = 1.0;
      if (!isSpectating && localP) {
        const targetEyeZ = targetY + (p.st === 2 ? 8 : (p.st === 1 ? 19 : 28));
        if (!hasLineOfSight(localP.x, localP.y, p.x, p.y, localEyeZ, targetEyeZ)) {
          visible = false;
        } else if (p.hd && !p.rv) {
          const dist = Math.hypot(p.x - localP.x, p.y - localP.y);
          if (dist > 135) visible = false;
          else opacity = Math.max(0.25, Math.min(0.85, (135 - dist) / 55));
        }
      }

      sMesh.visible = visible;
      for (const m of ud.materials) {
        m.transparent = opacity < 0.99;
        m.opacity = opacity;
      }

      if (visible) {
        visibleEnemies.push(p);

        // Distinct 3D Opponent Animations: Standing / Athletic Sprint / Bent Crouch / Belly-Down Prone Crawl!
        const isProne = p.st === 2;
        const isCrouch = p.st === 1;
        const oppSprint = !!p.sp && !isProne && !isCrouch;
        ud.proneLerp += ((isProne ? 1 : 0) - ud.proneLerp) * Math.min(1, dt * 10);
        ud.bodyRoot.rotation.z = -ud.proneLerp * (Math.PI * 0.47);
        ud.bodyRoot.position.y = ud.proneLerp * 4.6;
        ud.upper.position.y += ((isCrouch ? 9.2 : 14.8) - ud.upper.position.y) * Math.min(1, dt * 12);
        ud.upper.rotation.z = isProne ? 0.25 : (oppSprint ? -0.14 : (isCrouch ? -0.18 : 0));

        const swingAmp = isProne ? 0.16 : (oppSprint ? 0.78 : (isCrouch ? 0.34 : 0.52));
        const swing = Math.sin(ud.stride) * swingAmp;
        ud.leftLeg.rotation.z = swing + (isCrouch ? 0.35 : 0);
        ud.rightLeg.rotation.z = -swing + (isCrouch ? -0.22 : 0);
        ud.rifle.scale.x = p.w === 'sniper' ? 1.38 : (p.w === 'knife' ? 0.36 : (p.w === 'pistol' ? 0.58 : 1.0));

        // Project enemy center chest & head for Crosshair Lock & Sniper Laser Rangefinder!
        const chestH = isProne ? 8 : (isCrouch ? 19 : 25);
        const headH = isProne ? 10 : (isCrouch ? 25 : 34);
        for (const hOff of [chestH, headH]) {
          projVec.set(ud.sx, ud.sy + hOff, ud.sz);
          projVec.project(camera);
          if (projVec.z < 1.0 && Math.abs(projVec.x) < 0.082 && Math.abs(projVec.y) < 0.12) {
            crosshairLockedOnEnemy = true;
            if (localP) {
              scopedTargetRangeM = Math.round(Math.hypot(p.x - localP.x, p.y - localP.y) * 0.08);
            }
            break;
          }
        }

        // Project callsign + HP bar above helmet
        projVec.set(ud.sx, ud.sy + (isProne ? 17 : (isCrouch ? 34 : 44)), ud.sz);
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
    if (isScoped && currentWeapon === 'sniper' && scopeRangeEl) {
      scopeRangeEl.textContent = scopedTargetRangeM != null ? `TGT ${scopedTargetRangeM}m` : 'RNG ---m';
      scopeRangeEl.style.color = scopedTargetRangeM != null ? '#ff5252' : '#ffd54f';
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

    updateLook(yaw, pitch, weapon, scoped, zoomLevel) {
      localYaw = yaw;
      localPitch = pitch;
      if (typeof zoomLevel === 'number' && zoomLevel >= 4) {
        sniperZoom = zoomLevel;
        if (scopeBadgeEl) scopeBadgeEl.textContent = `${sniperZoom}.0x MIL-DOT`;
      }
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
      handleEvents(snap.events, lp ? lp.x : 4000, lp ? lp.y : 3000, localYaw);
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
