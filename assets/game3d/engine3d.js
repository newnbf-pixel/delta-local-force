// Delta NAWAF v4.2 — AAA Realism Dual-Pass 3D TPP/FPP WebGL Engine (Three.js r147, 100% Offline)
// Engineered for Rock-Solid Visual Stability (ZERO Z-fighting, ZERO popping, Cinema-Steady Focus),
// Selectable Third-Person (Over-The-Shoulder TPP) & First-Person (FPP) Camera,
// Customizable Spec-Ops Uniforms & Authentic Headwear (Saudi Red/White Shemagh, Cap, Helmet, Boonie, Headband),
// Massive 20,000x20,000 Open Desert World, 3-Story Enterable Buildings & True Ballistic Sniper Optics.
(function () {
  const SQUAD_COLORS = [
    0x4caf50, 0x2196f3, 0xff9800, 0xe91e63,
    0x00bcd4, 0x9c27b0, 0xffeb3b, 0xff5722
  ];

  let renderer, scene, camera, sunLight;
  let weaponScene, weaponCamera;
  let mapData = null;
  let localPlayerId = null;
  let localPlayerName = '';
  let localYaw = 0;
  let localPitch = 0;
  let isScoped = false;
  let sniperZoom = 8;
  let steadyBreath = false;

  // Live user settings (synced from SettingsScreen & SettingsService)
  const settings = {
    quality: 'high',
    shadows: true,
    fov: 68,
    cameraBob: false,
    showTelemetry: true,
    sound: true,
    trueBallistics: true,
    cameraMode: 'tpp',
    tppDistance: 88,
    localOutfit: 'desert_multicam',
    localHeadwear: 'red_shemagh'
  };

  // Cinema-steady interpolated camera state
  let smoothCamX = 10000;
  let smoothCamY = 32;
  let smoothCamZ = 10000;
  let smoothEyeH = 32.5;
  let camInitialized = false;
  let lastShadowSnapX = -999999;
  let lastShadowSnapZ = -999999;

  // FPS telemetry tracking
  let fpsFrames = 0;
  let fpsAccum = 0;
  let currentFps = 60;

  // Scene dynamic registries
  const soldierMap = new Map();
  const projectileMeshes = new Map();
  const pickupMeshes = new Map();
  const dynamicEffects = [];
  const bushes = [];
  const trees = [];
  let dustParticles = null;
  let skyDome = null;
  let waypointBeacon = null;
  let waypointTarget = null;
  let sharedCamoTex = null;
  let sharedVestTex = null;
  const outfitTexCache = new Map();
  const shemaghTexCache = new Map();
  let weaponSleeveMat = null;

  // First-person weapon rig (rendered in dedicated depth-cleared overlay pass!)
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
  const damagePopupsLayer = document.getElementById('damage-popups');
  const scopeOverlay = document.getElementById('scope-overlay');
  const scopeBadgeEl = document.getElementById('scope-badge');
  const scopeRangeEl = document.getElementById('scope-range');
  const scopeDropEl = document.getElementById('scope-drop');
  const redDotOverlay = document.getElementById('reddot-overlay');
  const crosshairEl = document.getElementById('crosshair');
  const crosshairZoneHintEl = document.getElementById('crosshair-zone-hint');
  const hitmarkerEl = document.getElementById('hitmarker');
  const hitDirEl = document.getElementById('hit-dir-indicator');
  const killBannerEl = document.getElementById('kill-banner');
  const damageVignette = document.getElementById('damage-vignette');
  const compassStrip = document.getElementById('compass-text');
  const waypointHud = document.getElementById('waypoint-dist');
  const telemetryHud = document.getElementById('telemetry-hud');
  const radarCanvas = document.getElementById('radar');
  const radarCtx = radarCanvas ? radarCanvas.getContext('2d') : null;

  let hitmarkerTimer = 0;
  let damageFlash = 0;
  let hitDirTimer = 0;
  let hitDirWorldAngle = 0;
  let killBannerTimer = 0;
  let camFlinch = 0;
  let camFlinchRoll = 0;
  let camFlinchYaw = 0;
  let camFlinchPitch = 0;
  const floatingPopups = [];

  // Offline AAA Skinned Soldier GLB Template (loaded from window.DELTA_SOLDIER_GLB_B64 with zero CORS/network!)
  let baseSoldierGltf = null;
  let soldierGltfReady = false;
  let soldierGltfFailed = false;

  function initSoldierGltfTemplate() {
    if (soldierGltfReady || soldierGltfFailed) return;
    if (!window.DELTA_SOLDIER_GLB_B64 || !THREE.GLTFLoader || !THREE.SkeletonUtils) {
      soldierGltfFailed = true;
      return;
    }
    try {
      const binStr = atob(window.DELTA_SOLDIER_GLB_B64);
      const bytes = new Uint8Array(binStr.length);
      for (let i = 0; i < binStr.length; i++) bytes[i] = binStr.charCodeAt(i);
      const loader = new THREE.GLTFLoader();
      loader.parse(bytes.buffer, '', function (gltf) {
        baseSoldierGltf = gltf;
        soldierGltfReady = true;
        // Free raw base64 string memory once parsed into Three.js geometry/textures
        try { window.DELTA_SOLDIER_GLB_B64 = null; } catch (_) {}
      }, function () {
        soldierGltfFailed = true;
      });
    } catch (_) {
      soldierGltfFailed = true;
    }
  }
  initSoldierGltfTemplate();

  // Deterministic terrain height matching Dart's 20,000x20,000 GameMap.terrainHeight identically!
  function terrainHeight(x, y) {
    if (!mapData) return 0;
    const w = mapData.width;
    const h = mapData.height;
    const cx = w * 0.5;
    const cy = h * 0.5;
    if (mapData.id === 'snow_fortress') {
      const dx = (x - cx) / 1450.0;
      const dy = (y - cy) / 1450.0;
      const r2 = dx * dx + dy * dy;
      const blend = Math.max(0.0, Math.min(1.0, Math.max(0.0, r2 - 0.85) * 0.42));
      return (Math.sin(x * 0.0011) * Math.cos(y * 0.00095) * 62.0 +
        Math.cos((x - y) * 0.00072) * 34.0 +
        Math.sin(x * 0.0022 + y * 0.0018) * 14.0) * blend;
    }
    if (mapData.id === 'urban_forest') {
      const dx = (x - cx) / 1650.0;
      const dy = (y - cy) / 1650.0;
      const r2 = dx * dx + dy * dy;
      const blend = Math.max(0.0, Math.min(1.0, Math.max(0.0, r2 - 0.90) * 0.36));
      return (Math.sin(x * 0.00088) * Math.sin(y * 0.00092) * 38.0 +
        Math.cos((x + y) * 0.00060) * 22.0) * blend;
    }
    if (mapData.id === 'old_depot') {
      const dx = (x - cx) / 1600.0;
      const dy = (y - cy) / 1600.0;
      const r2 = dx * dx + dy * dy;
      const blend = Math.max(0.0, Math.min(1.0, Math.max(0.0, r2 - 0.85) * 0.35));
      return (Math.sin(x * 0.00095) * Math.cos(y * 0.00105) * 42.0 +
        Math.sin((x - y) * 0.00065) * 24.0) * blend;
    }
    const dx = (x - cx) / 1550.0;
    const dy = (y - cy) / 1350.0;
    const r2 = dx * dx + dy * dy;
    const flatBlend = Math.max(0.0, Math.min(1.0, Math.max(0.0, r2 - 0.85) * 0.38));
    const h1 = Math.sin(x * 0.00095) * Math.cos(y * 0.00105) * 46.0;
    const h2 = Math.sin((x + y) * 0.00062) * 28.0;
    const h3 = Math.cos(x * 0.0024 - y * 0.0021) * 11.0;
    return (h1 + h2 + h3) * flatBlend;
  }

  function surfaceHeight(x, y, currentZ) {
    const base = terrainHeight(x, y);
    if (!mapData) return base;
    let bestRampZ = null;
    let bestRampDiff = Infinity;
    let floorHeight = null;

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

  function hash2(a, b) {
    const s = Math.sin(a * 127.1 + b * 311.7) * 43758.5453123;
    return s - Math.floor(s);
  }

  function makeCanvasTexture(size, drawFn, repeatX, repeatY) {
    const c = document.createElement('canvas');
    c.width = size; c.height = size;
    drawFn(c.getContext('2d'), size);
    const tex = new THREE.CanvasTexture(c);
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    tex.repeat.set(repeatX || 1, repeatY || 1);
    tex.generateMipmaps = true;
    tex.minFilter = THREE.LinearMipmapLinearFilter;
    tex.magFilter = THREE.LinearFilter;
    if (renderer) {
      tex.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy() || 4);
    }
    return tex;
  }

  // Authentic Tactical Uniform Color & Camo Palettes (matching SettingsService kOutfitPresets)
  const OUTFIT_STYLES = {
    desert_multicam: {
      base: '#9a8968',
      palette: ['#6e6447', '#b7a682', '#55523b', '#867352', '#c8ba98', '#464230'],
      vestHex: 0x3f3c2e,
      packHex: 0x5c533c,
      pantsTint: 0xded5c0,
      bootHex: 0x4b3e2c,
      helmetHex: 0x4b4736,
      capHex: 0x7a6a4e
    },
    black_ops: {
      base: '#1e2226',
      palette: ['#131619', '#2b3036', '#181c20', '#343b42', '#101215', '#24292e'],
      vestHex: 0x242a31,
      packHex: 0x2e3640,
      pantsTint: 0xd0d4d8,
      bootHex: 0x16181b,
      helmetHex: 0x20252b,
      capHex: 0x21272e
    },
    olive_ranger: {
      base: '#475438',
      palette: ['#313c26', '#5c6b47', '#26301d', '#6e7552', '#3d482f', '#4e5236'],
      vestHex: 0x2f3626,
      packHex: 0x3b442d,
      pantsTint: 0xd4d8c8,
      bootHex: 0x252019,
      helmetHex: 0x39442c,
      capHex: 0x414f32
    },
    sand_tan: {
      base: '#bfa57a',
      palette: ['#a68d63', '#cfb891', '#917a54', '#d8c5a3', '#b3996e', '#86714d'],
      vestHex: 0x6f5f44,
      packHex: 0x7d6c4f,
      pantsTint: 0xeae0cc,
      bootHex: 0x6a5539,
      helmetHex: 0x857354,
      capHex: 0x9b8560
    },
    urban_grey: {
      base: '#545c63',
      palette: ['#3c434a', '#6e7780', '#2d3338', '#838c94', '#464d54', '#606870'],
      vestHex: 0x282d32,
      packHex: 0x373e44,
      pantsTint: 0xdbe0e5,
      bootHex: 0x1c1f22,
      helmetHex: 0x3b4248,
      capHex: 0x454d54
    },
    navy_maritime: {
      base: '#24354a',
      palette: ['#182638', '#334863', '#131f2e', '#3e5573', '#1e2e42', '#2b3e57'],
      vestHex: 0x19232f,
      packHex: 0x223042,
      pantsTint: 0xd4dce6,
      bootHex: 0x171b20,
      helmetHex: 0x1e2c3d,
      capHex: 0x213247
    }
  };

  function getOutfitStyle(outfitId) {
    return OUTFIT_STYLES[outfitId] || OUTFIT_STYLES.desert_multicam;
  }

  function getOutfitTexture(outfitId) {
    const key = OUTFIT_STYLES[outfitId] ? outfitId : 'desert_multicam';
    if (outfitTexCache.has(key)) return outfitTexCache.get(key);
    const st = OUTFIT_STYLES[key];
    const tex = makeCanvasTexture(512, (g, s) => {
      g.fillStyle = st.base;
      g.fillRect(0, 0, s, s);
      const isSolid = (key === 'black_ops' || key === 'sand_tan' || key === 'navy_maritime');
      const count = isSolid ? 85 : 195;
      for (let i = 0; i < count; i++) {
        g.fillStyle = st.palette[i % st.palette.length];
        g.globalAlpha = isSolid ? 0.28 : 0.72;
        const cx = hash2(i, 1) * s;
        const cy = hash2(i, 2) * s;
        const rx = 14 + hash2(i, 3) * 46;
        const ry = 8 + hash2(i, 4) * 26;
        g.save();
        g.translate(cx, cy);
        g.rotate(hash2(i, 5) * Math.PI);
        g.beginPath();
        g.ellipse(0, 0, rx, ry, 0, 0, Math.PI * 2);
        g.fill();
        g.restore();
      }
      g.globalAlpha = 1.0;
      // Realistic ripstop BDU fabric cross-weave
      g.strokeStyle = key === 'black_ops' ? 'rgba(255,255,255,0.045)' : 'rgba(22,20,16,0.12)';
      g.lineWidth = 1;
      for (let p = 0; p < s; p += 8) {
        g.beginPath(); g.moveTo(p, 0); g.lineTo(p, s); g.stroke();
        g.beginPath(); g.moveTo(0, p); g.lineTo(s, p); g.stroke();
      }
      // Subtle seam stitching highlights
      g.strokeStyle = 'rgba(0,0,0,0.14)';
      g.lineWidth = 2;
      g.strokeRect(4, 4, s - 8, s - 8);
    }, 2, 2);
    outfitTexCache.set(key, tex);
    return tex;
  }

  // Authentic Saudi Red & White Checkered Shemagh / Crisp White Desert Ghutra Woven Textile
  function getShemaghTexture(kind) {
    const key = kind === 'white_shemagh' ? 'white_shemagh' : 'red_shemagh';
    if (shemaghTexCache.has(key)) return shemaghTexCache.get(key);
    const tex = makeCanvasTexture(512, (g, s) => {
      if (key === 'white_shemagh') {
        g.fillStyle = '#f3eee4';
        g.fillRect(0, 0, s, s);
        // Fine jacquard desert cotton weave
        for (let y = 0; y < s; y += 8) {
          g.fillStyle = y % 16 === 0 ? 'rgba(185,172,150,0.22)' : 'rgba(255,255,255,0.25)';
          g.fillRect(0, y, s, 3);
        }
        for (let x = 0; x < s; x += 8) {
          g.fillStyle = x % 16 === 0 ? 'rgba(175,162,140,0.18)' : 'rgba(255,255,255,0.20)';
          g.fillRect(x, 0, 3, s);
        }
        // Subtle woven edge border
        g.fillStyle = 'rgba(165,150,126,0.34)';
        g.fillRect(0, s - 28, s, 6);
        g.fillRect(0, s - 16, s, 4);
      } else {
        // Classic Saudi Red & White Checkered Shemagh (crisp bold crimson weave, never washed-out pink!)
        g.fillStyle = '#faf6ee';
        g.fillRect(0, 0, s, s);
        const cell = 32;
        for (let row = 0; row < s / cell; row++) {
          for (let col = 0; col < s / cell; col++) {
            const x = col * cell;
            const y = row * cell;
            const isCheck = (row + col) % 2 === 0;
            if (isCheck) {
              g.fillStyle = '#b9121b';
              g.fillRect(x + 2, y + 2, cell - 4, cell - 4);
              // Inner woven dark crimson diamond core
              g.fillStyle = '#820b12';
              g.fillRect(x + 7, y + 7, cell - 14, cell - 14);
              g.fillStyle = '#faf6ee';
              g.fillRect(x + 13, y + 13, 6, 6);
            } else {
              // Crisp crimson houndstooth cross-threads on white squares
              g.fillStyle = '#c41620';
              g.fillRect(x, y + 14, cell, 4);
              g.fillRect(x + 14, y, 4, cell);
            }
          }
        }
        // Authentic heavy crimson & white woven decorative border stripes
        g.fillStyle = '#8e0c14';
        g.fillRect(0, 0, s, 14);
        g.fillRect(0, s - 28, s, 16);
        g.fillStyle = '#faf6ee';
        g.fillRect(0, s - 34, s, 6);
      }
    }, 3, 3);
    shemaghTexCache.set(key, tex);
    return tex;
  }

  // Photorealistic Desert MultiCam & Woven Kevlar Fabric Textures (for 3D Soldiers & 1st-Person Sleeves!)
  function ensureTacticalFabricTextures() {
    if (!sharedCamoTex) {
      sharedCamoTex = getOutfitTexture('desert_multicam');
    }
    if (sharedVestTex) return;
    sharedVestTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = '#30342c';
      g.fillRect(0, 0, s, s);
      // MOLLE tactical webbing horizontal strips + Cordura weave
      for (let y = 0; y < s; y += 24) {
        g.fillStyle = 'rgba(16,18,14,0.58)';
        g.fillRect(0, y, s, 10);
        g.strokeStyle = 'rgba(128,132,114,0.32)';
        g.lineWidth = 1.5;
        g.strokeRect(0, y + 1, s, 9);
      }
      for (let x = 0; x < s; x += 28) {
        g.fillStyle = 'rgba(10,12,10,0.48)';
        g.fillRect(x, 0, 3, s);
      }
    }, 2, 2);
  }

  // High-Resolution Photorealistic 512x512 PBR Diffuse + Bump Maps for All 4 Environments!
  function buildTextures(mapId) {
    ensureTacticalFabricTextures();
    const isDepot = mapId === 'old_depot';
    const isSnow = mapId === 'snow_fortress';
    const isUrban = mapId === 'urban_forest';

    const groundTex = makeCanvasTexture(512, (g, s) => {
      g.fillStyle = isSnow ? '#dbe7f2' : (isUrban ? '#4b6b3e' : (isDepot ? '#4d5350' : '#c6a575'));
      g.fillRect(0, 0, s, s);
      // Soft natural surface variation (snowdrifts / grass blades / sand ripples)
      for (let y = 0; y < s; y += 10) {
        const grad = g.createLinearGradient(0, y, 0, y + 10);
        if (isSnow) {
          grad.addColorStop(0, 'rgba(155,182,210,0.11)');
          grad.addColorStop(0.5, 'rgba(255,255,255,0.16)');
          grad.addColorStop(1, 'rgba(0,0,0,0)');
        } else if (isUrban) {
          grad.addColorStop(0, 'rgba(32,54,26,0.11)');
          grad.addColorStop(0.5, 'rgba(116,154,78,0.09)');
          grad.addColorStop(1, 'rgba(0,0,0,0)');
        } else {
          grad.addColorStop(0, isDepot ? 'rgba(28,32,30,0.06)' : 'rgba(130,94,48,0.09)');
          grad.addColorStop(0.5, isDepot ? 'rgba(170,180,175,0.05)' : 'rgba(242,220,178,0.10)');
          grad.addColorStop(1, 'rgba(0,0,0,0)');
        }
        g.fillStyle = grad;
        g.beginPath();
        g.moveTo(0, y);
        for (let x = 0; x <= s; x += 32) {
          g.lineTo(x, y + Math.sin(x * 0.03 + y * 0.08) * 3.5);
        }
        g.lineTo(s, y + 10); g.lineTo(0, y + 10); g.closePath();
        g.fill();
      }
      for (let i = 0; i < 4200; i++) {
        const x = hash2(i, 1) * s;
        const y = hash2(i, 2) * s;
        const r = 0.8 + hash2(i, 3) * 1.6;
        if (isSnow) {
          g.fillStyle = hash2(i, 4) > 0.5 ? 'rgba(255,255,255,0.22)' : 'rgba(145,172,202,0.12)';
        } else if (isUrban) {
          g.fillStyle = hash2(i, 4) > 0.5 ? 'rgba(128,166,86,0.13)' : 'rgba(38,54,28,0.14)';
        } else {
          g.fillStyle = hash2(i, 4) > 0.5
            ? (isDepot ? 'rgba(205,212,208,0.07)' : 'rgba(244,225,186,0.09)')
            : (isDepot ? 'rgba(24,28,26,0.10)' : 'rgba(122,88,46,0.08)');
        }
        g.fillRect(x, y, r, r);
      }
    }, 140, 140);

    const groundBump = makeCanvasTexture(512, (g, s) => {
      g.fillStyle = '#808080';
      g.fillRect(0, 0, s, s);
      for (let y = 0; y < s; y += 10) {
        const grad = g.createLinearGradient(0, y, 0, y + 10);
        grad.addColorStop(0, '#6a6a6a');
        grad.addColorStop(0.5, '#9c9c9c');
        grad.addColorStop(1, '#787878');
        g.fillStyle = grad;
        g.fillRect(0, y, s, 10);
      }
      for (let i = 0; i < 2400; i++) {
        const v = Math.floor(110 + hash2(i, 7) * 38);
        g.fillStyle = `rgb(${v},${v},${v})`;
        g.fillRect(hash2(i, 8) * s, hash2(i, 9) * s, 2, 2);
      }
    }, 140, 140);

    // Environment-tailored Masonry: Frosted Arctic Concrete / Urban Brick & Stucco / Industrial Concrete / Sandstone
    const wallTex = makeCanvasTexture(512, (g, s) => {
      g.fillStyle = isSnow ? '#738291' : (isUrban ? '#8a6b58' : (isDepot ? '#565d61' : '#b79e78'));
      g.fillRect(0, 0, s, s);
      const rowH = isUrban ? 24 : 32;
      const colW = isUrban ? 64 : 88;
      for (let row = 0; row < s / rowH; row++) {
        const y = row * rowH;
        const off = (row % 2) * (colW * 0.5);
        for (let x = -colW; x < s + colW; x += colW) {
          const n = hash2(x, row) * 18 - 9;
          if (isSnow) {
            g.fillStyle = `rgb(${112 + n},${126 + n},${140 + n})`;
          } else if (isUrban) {
            g.fillStyle = `rgb(${138 + n},${104 + n * 0.8},${86 + n * 0.7})`;
          } else if (isDepot) {
            g.fillStyle = `rgb(${84 + n},${91 + n},${95 + n})`;
          } else {
            g.fillStyle = `rgb(${180 + n},${156 + n * 0.85},${118 + n * 0.7})`;
          }
          g.fillRect(x + off + 2, y + 2, colW - 4, rowH - 3);
        }
        g.fillStyle = isSnow ? 'rgba(215, 232, 248, 0.24)' : 'rgba(35, 28, 20, 0.28)';
        g.fillRect(0, y, s, 2.5);
      }
      for (let i = 0; i < 2800; i++) {
        g.fillStyle = hash2(i, 15) > 0.5
          ? (isSnow ? 'rgba(235,245,255,0.12)' : 'rgba(255,245,222,0.06)')
          : 'rgba(35,30,24,0.08)';
        g.fillRect(hash2(i, 16) * s, hash2(i, 17) * s, 4, 2.5);
      }
      // Frost crust on top of snow bunker walls or base dirt wash
      const wash = g.createLinearGradient(0, isSnow ? 0 : s * 0.72, 0, isSnow ? s * 0.28 : s);
      if (isSnow) {
        wash.addColorStop(0, 'rgba(236,246,255,0.45)');
        wash.addColorStop(1, 'rgba(236,246,255,0)');
        g.fillStyle = wash;
        g.fillRect(0, 0, s, s * 0.28);
      } else {
        wash.addColorStop(0, 'rgba(42,36,26,0)');
        wash.addColorStop(1, 'rgba(42,36,26,0.28)');
        g.fillStyle = wash;
        g.fillRect(0, s * 0.72, s, s * 0.28);
      }
    }, 2, 1);

    const wallBump = makeCanvasTexture(512, (g, s) => {
      g.fillStyle = '#8c8c8c';
      g.fillRect(0, 0, s, s);
      const rowH = isUrban ? 24 : 32;
      const colW = isUrban ? 64 : 88;
      for (let row = 0; row < s / rowH; row++) {
        const y = row * rowH;
        const off = (row % 2) * (colW * 0.5);
        g.fillStyle = '#383838';
        g.fillRect(0, y, s, 3);
        for (let x = -colW; x < s + colW; x += colW) {
          g.fillRect(x + off, y, 3, rowH);
        }
      }
    }, 2, 1);

    const crateTex = makeCanvasTexture(512, (g, s) => {
      if (isDepot || isSnow || isUrban) {
        g.fillStyle = isSnow ? '#2d465c' : (isUrban ? '#3d543c' : '#344c59');
        g.fillRect(0, 0, s, s);
        for (let x = 0; x < s; x += 32) {
          g.fillStyle = x % 64 === 0 ? 'rgba(255,255,255,0.08)' : 'rgba(0,0,0,0.18)';
          g.fillRect(x, 0, 16, s);
        }
        g.strokeStyle = isSnow ? '#1a2d3d' : (isUrban ? '#243323' : '#1d2d36');
        g.lineWidth = 18; g.strokeRect(9, 9, s - 18, s - 18);
        g.fillStyle = 'rgba(235, 224, 178, 0.62)';
        g.font = '900 30px monospace'; g.textAlign = 'center';
        g.fillText('DELTA-NAWAF', s / 2, s / 2 + 10);
      } else {
        g.fillStyle = '#73532d';
        g.fillRect(0, 0, s, s);
        for (let y = 0; y < s; y += 64) {
          g.fillStyle = y % 128 === 0 ? 'rgba(0,0,0,0.12)' : 'rgba(255,255,255,0.05)';
          g.fillRect(0, y, s, 64);
          g.fillStyle = 'rgba(28,16,6,0.5)'; g.fillRect(0, y, s, 4);
        }
        g.strokeStyle = '#472f16'; g.lineWidth = 24; g.strokeRect(12, 12, s - 24, s - 24);
        g.lineWidth = 16;
        g.beginPath(); g.moveTo(24, 24); g.lineTo(s - 24, s - 24); g.moveTo(s - 24, 24); g.lineTo(24, s - 24); g.stroke();
        g.fillStyle = 'rgba(240, 214, 130, 0.72)';
        g.font = '900 32px monospace'; g.textAlign = 'center';
        g.fillText('DELTA-NAWAF', s / 2, s / 2 + 10);
      }
    }, 1, 1);

    const platformTex = makeCanvasTexture(512, (g, s) => {
      g.fillStyle = isSnow ? '#8b99a8' : (isUrban ? '#5f6361' : '#656963');
      g.fillRect(0, 0, s, s);
      for (let i = 0; i < 3000; i++) {
        g.fillStyle = hash2(i, 11) > 0.5 ? 'rgba(255,255,255,0.08)' : 'rgba(18,20,18,0.10)';
        g.fillRect(hash2(i, 12) * s, hash2(i, 13) * s, 3, 3);
      }
      g.strokeStyle = 'rgba(25,28,26,0.32)';
      g.lineWidth = 3;
      for (let i = 64; i < s; i += 64) {
        g.beginPath(); g.moveTo(i, 0); g.lineTo(i, s); g.stroke();
        g.beginPath(); g.moveTo(0, i); g.lineTo(s, i); g.stroke();
      }
    }, 3, 3);

    const trenchTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = isSnow ? '#5c6c7d' : (isUrban ? '#444845' : '#55412e');
      g.fillRect(0, 0, s, s);
      for (let y = 0; y < s; y += 28) {
        g.fillStyle = y % 56 === 0 ? 'rgba(0,0,0,0.20)' : 'rgba(255,255,255,0.06)';
        g.fillRect(0, y, s, 24);
      }
    }, 4, 2);

    const rockTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = isSnow ? '#6c7c8c' : (isUrban ? '#565c55' : (isDepot ? '#5c615e' : '#967d5e'));
      g.fillRect(0, 0, s, s);
      for (let i = 0; i < 1600; i++) {
        g.fillStyle = hash2(i, 7) > 0.5
          ? 'rgba(34,26,18,0.26)'
          : (isSnow ? 'rgba(235,245,255,0.35)' : 'rgba(232,212,184,0.20)');
        g.fillRect(hash2(i, 5) * s, hash2(i, 6) * s, 5, 3);
      }
    }, 2, 2);

    return { groundTex, groundBump, wallTex, wallBump, crateTex, platformTex, trenchTex, rockTex };
  }

  function applyQualitySettings() {
    if (!renderer) return;
    const dpr = window.devicePixelRatio || 1;
    let maxDpr = 1.75;
    if (settings.quality === 'low') maxDpr = 1.0;
    else if (settings.quality === 'medium') maxDpr = 1.35;
    else if (settings.quality === 'high') maxDpr = 1.75;
    else if (settings.quality === 'ultra') maxDpr = 2.0;

    renderer.setPixelRatio(Math.min(dpr, maxDpr));
    renderer.setSize(window.innerWidth, window.innerHeight);

    const wantShadows = !!settings.shadows && settings.quality !== 'low';
    renderer.shadowMap.enabled = wantShadows;
    if (sunLight) {
      sunLight.castShadow = wantShadows;
    }

    if (telemetryHud) {
      telemetryHud.style.display = settings.showTelemetry ? 'inline' : 'none';
    }
    if (weaponSleeveMat) {
      weaponSleeveMat.map = getOutfitTexture(settings.localOutfit);
      weaponSleeveMat.needsUpdate = true;
    }
    if (window.DeltaAudio3D) {
      window.DeltaAudio3D.setMuted(!settings.sound);
    }
  }

  function initRenderer() {
    renderer = new THREE.WebGLRenderer({
      antialias: true,
      powerPreference: 'high-performance',
      precision: 'highp'
    });
    renderer.autoClear = false; // Dual-pass: World (near=2.5) + Depth-Cleared Weapon Overlay (near=0.05)!
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.02;
    document.getElementById('canvas-host').appendChild(renderer.domElement);

    // PASS 1: World Scene with HUGE 31x sharper depth precision (near = 2.5, far = 28000 -> ZERO Z-fighting!)
    scene = new THREE.Scene();
    camera = new THREE.PerspectiveCamera(settings.fov, window.innerWidth / window.innerHeight, 2.5, 28000);
    scene.add(camera);

    // PASS 2: Dedicated First-Person Weapon Overlay Scene (NEVER clips through walls/window sills!)
    weaponScene = new THREE.Scene();
    weaponCamera = new THREE.PerspectiveCamera(54, window.innerWidth / window.innerHeight, 0.05, 12);
    weaponScene.add(weaponCamera);
    weaponScene.add(new THREE.HemisphereLight(0xfff5e0, 0x6b563c, 0.92));
    const wSun = new THREE.DirectionalLight(0xfff2d2, 1.35);
    wSun.position.set(2.5, 4.0, 2.0);
    weaponScene.add(wSun);

    ensureTacticalFabricTextures();
    buildAll6WeaponViewmodels();
    applyQualitySettings();

    window.addEventListener('resize', () => {
      if (!renderer || !camera) return;
      const asp = window.innerWidth / window.innerHeight;
      camera.aspect = asp;
      camera.updateProjectionMatrix();
      if (weaponCamera) {
        weaponCamera.aspect = asp;
        weaponCamera.updateProjectionMatrix();
      }
      renderer.setSize(window.innerWidth, window.innerHeight);
    });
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

  // Seamless Contoured MultiCam Tactical Sleeves + Kevlar Mechanix Gloved Hands (Zero Floating Parts!)
  function addGlovedHands(parent, sleeveMat, gloveMat, knuckleMat, leftPos, rightPos) {
    // Right trigger hand
    const rPalm = new THREE.Mesh(new THREE.SphereGeometry(0.055, 14, 10), gloveMat);
    rPalm.scale.set(0.95, 0.90, 1.35);
    rPalm.position.set(rightPos[0], rightPos[1], rightPos[2]);
    parent.add(rPalm);
    const rKnuckle = new THREE.Mesh(new THREE.CylinderGeometry(0.042, 0.042, 0.078, 10), knuckleMat);
    rKnuckle.rotation.z = Math.PI / 2;
    rKnuckle.position.set(rightPos[0], rightPos[1] + 0.025, rightPos[2] - 0.02);
    parent.add(rKnuckle);
    const rCuff = new THREE.Mesh(new THREE.CylinderGeometry(0.050, 0.054, 0.11, 12), gloveMat);
    rCuff.rotation.x = Math.PI / 2.35;
    rCuff.position.set(rightPos[0] + 0.015, rightPos[1] - 0.03, rightPos[2] + 0.085);
    parent.add(rCuff);
    const rArm = new THREE.Mesh(new THREE.CylinderGeometry(0.055, 0.068, 0.48, 14), sleeveMat);
    rArm.rotation.x = Math.PI / 2.35;
    rArm.position.set(rightPos[0] + 0.048, rightPos[1] - 0.115, rightPos[2] + 0.29);
    parent.add(rArm);

    if (leftPos) {
      // Left support hand gripping forend / barrel stock seamlessly
      const lPalm = new THREE.Mesh(new THREE.SphereGeometry(0.052, 14, 10), gloveMat);
      lPalm.scale.set(1.05, 0.86, 1.32);
      lPalm.position.set(leftPos[0], leftPos[1], leftPos[2]);
      parent.add(lPalm);
      const lThumb = new THREE.Mesh(new THREE.CylinderGeometry(0.017, 0.019, 0.072, 8), gloveMat);
      lThumb.rotation.z = -0.8;
      lThumb.position.set(leftPos[0] + 0.034, leftPos[1] + 0.028, leftPos[2] - 0.02);
      parent.add(lThumb);
      const lCuff = new THREE.Mesh(new THREE.CylinderGeometry(0.046, 0.052, 0.12, 12), gloveMat);
      lCuff.rotation.set(Math.PI / 2.15, 0.22, -0.24);
      lCuff.position.set(leftPos[0] - 0.028, leftPos[1] - 0.025, leftPos[2] + 0.075);
      parent.add(lCuff);
      const lArm = new THREE.Mesh(new THREE.CylinderGeometry(0.052, 0.065, 0.52, 14), sleeveMat);
      lArm.rotation.set(Math.PI / 2.15, 0.22, -0.24);
      lArm.position.set(leftPos[0] - 0.105, leftPos[1] - 0.085, leftPos[2] + 0.255);
      parent.add(lArm);
    }
  }

  function buildAll6WeaponViewmodels() {
    weaponRig = new THREE.Group();
    weaponCamera.add(weaponRig);

    const gunMetal = new THREE.MeshStandardMaterial({ color: 0x1e2225, metalness: 0.82, roughness: 0.30 });
    const matteSteel = new THREE.MeshStandardMaterial({ color: 0x363d42, metalness: 0.88, roughness: 0.24 });
    const darkPoly = new THREE.MeshStandardMaterial({ color: 0x181b1a, metalness: 0.16, roughness: 0.72 });
    const odChassis = new THREE.MeshStandardMaterial({ color: 0x4b4d3b, metalness: 0.14, roughness: 0.68 });
    const fdeTan = new THREE.MeshStandardMaterial({ color: 0x8b7958, metalness: 0.14, roughness: 0.65 });
    const woodMat = new THREE.MeshStandardMaterial({ color: 0x56381e, roughness: 0.78 });
    const steelBlade = new THREE.MeshStandardMaterial({ color: 0xc8d4db, metalness: 0.94, roughness: 0.14 });
    const sleeveMat = new THREE.MeshStandardMaterial({ map: getOutfitTexture(settings.localOutfit), roughness: 0.86 });
    weaponSleeveMat = sleeveMat;
    const gloveMat = new THREE.MeshStandardMaterial({ map: sharedVestTex, color: 0x262926, roughness: 0.82 });
    const knuckleMat = new THREE.MeshStandardMaterial({ color: 0x343832, metalness: 0.28, roughness: 0.52 });
    const lensMat = new THREE.MeshStandardMaterial({ color: 0x1e4c6b, metalness: 0.92, roughness: 0.06, emissive: 0x0b2538, emissiveIntensity: 0.4 });
    const greenGlow = new THREE.MeshBasicMaterial({ color: 0x69f0ae });

    // 1. M4A1 Tactical Assault Carbine (MultiCam Sleeves + Holographic Sight + Rail)
    const assault = new THREE.Group();
    addPart(assault, new THREE.BoxGeometry(0.080, 0.105, 0.54), gunMetal, 0, 0, -0.05);
    addPart(assault, new THREE.CylinderGeometry(0.044, 0.044, 0.36, 12), fdeTan, 0, 0.012, -0.45, Math.PI / 2);
    addPart(assault, new THREE.BoxGeometry(0.048, 0.020, 0.44), matteSteel, 0, 0.062, -0.18);
    addPart(assault, new THREE.CylinderGeometry(0.020, 0.022, 0.44, 12), matteSteel, 0, 0.018, -0.82, Math.PI / 2);
    addPart(assault, new THREE.CylinderGeometry(0.027, 0.027, 0.09, 10), gunMetal, 0, 0.018, -1.04, Math.PI / 2);
    addPart(assault, new THREE.BoxGeometry(0.056, 0.24, 0.095), darkPoly, 0, -0.15, -0.16, 0.20);
    addPart(assault, new THREE.BoxGeometry(0.072, 0.085, 0.14), gunMetal, 0, 0.108, -0.04);
    addPart(assault, new THREE.SphereGeometry(0.008, 8, 8), greenGlow, 0, 0.108, -0.04);
    addGlovedHands(assault, sleeveMat, gloveMat, knuckleMat, [-0.045, -0.055, -0.46], [0.01, -0.10, 0.14]);
    assault.position.set(0.28, -0.29, -0.60);
    weaponRig.add(assault);
    weaponMeshes.assault = assault;

    // 2. M24 SWS Tactical Bolt-Action Sniper Rifle (OD-Green Chassis + Fluted Barrel + Multi-Ring Optic + Folded Bipod!)
    const sniper = new THREE.Group();
    addPart(sniper, new THREE.BoxGeometry(0.076, 0.098, 0.68), odChassis, 0, -0.016, -0.08);
    addPart(sniper, new THREE.BoxGeometry(0.074, 0.046, 0.26), darkPoly, 0, 0.046, 0.24); // Cheek riser
    addPart(sniper, new THREE.CylinderGeometry(0.040, 0.040, 0.34, 12), gunMetal, 0, 0.046, -0.16, Math.PI / 2); // Action
    addPart(sniper, new THREE.BoxGeometry(0.042, 0.018, 0.32), matteSteel, 0, 0.082, -0.14); // Picatinny rail
    addPart(sniper, new THREE.CylinderGeometry(0.020, 0.025, 1.06, 14), matteSteel, 0, 0.046, -0.84, Math.PI / 2); // Fluted barrel
    addPart(sniper, new THREE.CylinderGeometry(0.030, 0.026, 0.13, 10), gunMetal, 0, 0.046, -1.39, Math.PI / 2); // Muzzle brake
    // Bolt handle + spherical bolt knob
    addPart(sniper, new THREE.CylinderGeometry(0.010, 0.010, 0.09, 8), matteSteel, 0.055, 0.030, -0.04, 0, 0, Math.PI / 2.4);
    addPart(sniper, new THREE.SphereGeometry(0.022, 10, 8), gunMetal, 0.096, 0.012, -0.04);
    // Folded twin tactical bipod legs
    addPart(sniper, new THREE.CylinderGeometry(0.010, 0.010, 0.28, 8), darkPoly, -0.048, -0.042, -0.66, Math.PI / 2.08);
    addPart(sniper, new THREE.CylinderGeometry(0.010, 0.010, 0.28, 8), darkPoly, 0.048, -0.042, -0.66, Math.PI / 2.08);
    // Multi-ring long-range sniper optic + glass lens + elevation turret
    addPart(sniper, new THREE.CylinderGeometry(0.028, 0.028, 0.56, 16), gunMetal, 0, 0.146, -0.16, Math.PI / 2);
    addPart(sniper, new THREE.CylinderGeometry(0.048, 0.032, 0.19, 16), gunMetal, 0, 0.146, -0.49, Math.PI / 2);
    addPart(sniper, new THREE.CylinderGeometry(0.040, 0.040, 0.02, 16), lensMat, 0, 0.146, 0.14, Math.PI / 2);
    addPart(sniper, new THREE.CylinderGeometry(0.038, 0.038, 0.08, 14), matteSteel, 0, 0.146, 0.10, Math.PI / 2);
    addPart(sniper, new THREE.CylinderGeometry(0.017, 0.017, 0.045, 10), matteSteel, 0, 0.186, -0.16);
    addPart(sniper, new THREE.BoxGeometry(0.050, 0.068, 0.028), darkPoly, 0, 0.102, -0.04);
    addPart(sniper, new THREE.BoxGeometry(0.050, 0.068, 0.028), darkPoly, 0, 0.102, -0.28);
    addGlovedHands(sniper, sleeveMat, gloveMat, knuckleMat, [-0.032, -0.062, -0.46], [0.015, -0.095, 0.16]);
    sniper.position.set(0.28, -0.30, -0.58);
    weaponRig.add(sniper);
    weaponMeshes.sniper = sniper;

    // 3. MP5 Compact Tactical SMG
    const smg = new THREE.Group();
    addPart(smg, new THREE.BoxGeometry(0.068, 0.096, 0.44), darkPoly, 0, 0, -0.05);
    addPart(smg, new THREE.CylinderGeometry(0.022, 0.022, 0.24, 12), gunMetal, 0, 0.018, -0.36, Math.PI / 2);
    addPart(smg, new THREE.BoxGeometry(0.042, 0.22, 0.056), gunMetal, 0, -0.14, -0.17, 0.28);
    addPart(smg, new THREE.CylinderGeometry(0.026, 0.026, 0.11, 12), gunMetal, 0, 0.086, -0.05, Math.PI / 2);
    addGlovedHands(smg, sleeveMat, gloveMat, knuckleMat, [-0.035, -0.052, -0.28], [0.01, -0.095, 0.12]);
    smg.position.set(0.26, -0.28, -0.58);
    weaponRig.add(smg);
    weaponMeshes.smg = smg;

    // 4. M870 Tactical Pump Shotgun
    const shotgun = new THREE.Group();
    addPart(shotgun, new THREE.CylinderGeometry(0.052, 0.056, 0.48, 12), gunMetal, 0, 0.01, -0.04, Math.PI / 2);
    addPart(shotgun, new THREE.CylinderGeometry(0.025, 0.025, 0.90, 12), gunMetal, 0, 0.050, -0.66, Math.PI / 2);
    addPart(shotgun, new THREE.CylinderGeometry(0.021, 0.021, 0.78, 12), darkPoly, 0, -0.006, -0.60, Math.PI / 2);
    addPart(shotgun, new THREE.CylinderGeometry(0.046, 0.046, 0.28, 12), woodMat, 0, -0.015, -0.50, Math.PI / 2);
    addGlovedHands(shotgun, sleeveMat, gloveMat, knuckleMat, [-0.028, -0.068, -0.50], [0.015, -0.10, 0.16]);
    shotgun.position.set(0.28, -0.31, -0.60);
    weaponRig.add(shotgun);
    weaponMeshes.shotgun = shotgun;

    // 5. M9 Tactical Sidearm
    const pistol = new THREE.Group();
    addPart(pistol, new THREE.BoxGeometry(0.066, 0.076, 0.40), gunMetal, 0, 0.04, -0.08);
    addPart(pistol, new THREE.CylinderGeometry(0.017, 0.017, 0.12, 10), matteSteel, 0, 0.044, -0.30, Math.PI / 2);
    addPart(pistol, new THREE.BoxGeometry(0.058, 0.17, 0.095), darkPoly, 0, -0.075, 0.06, 0.22);
    addPart(pistol, new THREE.SphereGeometry(0.007, 8, 8), greenGlow, -0.02, 0.084, 0.10);
    addPart(pistol, new THREE.SphereGeometry(0.007, 8, 8), greenGlow, 0.02, 0.084, 0.10);
    addGlovedHands(pistol, sleeveMat, gloveMat, knuckleMat, null, [0.0, -0.09, 0.09]);
    pistol.position.set(0.24, -0.28, -0.56);
    weaponRig.add(pistol);
    weaponMeshes.pistol = pistol;

    // 6. Combat Knife
    const knife = new THREE.Group();
    addPart(knife, new THREE.CylinderGeometry(0.023, 0.027, 0.22, 10), darkPoly, 0, -0.04, 0.12, Math.PI / 2.2);
    addPart(knife, new THREE.BoxGeometry(0.082, 0.020, 0.020), gunMetal, 0, 0, 0.01);
    addPart(knife, new THREE.ConeGeometry(0.030, 0.36, 4), steelBlade, 0, 0.01, -0.18, -Math.PI / 2);
    addGlovedHands(knife, sleeveMat, gloveMat, knuckleMat, null, [0.0, -0.06, 0.14]);
    knife.position.set(0.28, -0.26, -0.54);
    knife.rotation.set(0.15, 0.25, -0.2);
    weaponRig.add(knife);
    weaponMeshes.knife = knife;

    // Crisp muzzle flash star & subtle barrel flash light
    const flashMat = new THREE.MeshBasicMaterial({
      color: 0xffe082, transparent: true, opacity: 0.94,
      blending: THREE.AdditiveBlending, depthWrite: false
    });
    muzzleFlashMesh = new THREE.Mesh(new THREE.OctahedronGeometry(0.12, 0), flashMat);
    muzzleFlashMesh.visible = false;
    weaponRig.add(muzzleFlashMesh);

    muzzleLight = new THREE.PointLight(0xffb74d, 0, 10);
    muzzleLight.position.set(0.25, -0.15, -1.1);
    weaponCamera.add(muzzleLight);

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
    const isSnow = map.id === 'snow_fortress';
    const isUrban = map.id === 'urban_forest';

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
    lastShadowSnapX = -999999;
    lastShadowSnapZ = -999999;
    if (labelsLayer) labelsLayer.innerHTML = '';

    // Environment-tailored Atmospheric Haze (Snow Alpine / Urban Woodland / Industrial / Desert)
    const fogColor = isSnow ? 0xd2e4f4 : (isUrban ? 0xc2d8c4 : (isDepot ? 0x7b8991 : 0xdec7a4));
    scene.background = new THREE.Color(fogColor);
    scene.fog = new THREE.FogExp2(fogColor, isSnow ? 0.000095 : (isUrban ? 0.000072 : (isDepot ? 0.00008 : 0.000055)));

    // Realistic Infinite Atmospheric Sky Dome (camera-locked local-space shader -> 100% seamless 360° horizon!)
    const skyMat = new THREE.ShaderMaterial({
      side: THREE.BackSide,
      depthWrite: false,
      fog: false,
      uniforms: {
        topColor: { value: new THREE.Color(isSnow ? 0x1e4370 : (isUrban ? 0x266396 : (isDepot ? 0x34495c : 0x2b5e96))) },
        midColor: { value: new THREE.Color(isSnow ? 0x8bb6da : (isUrban ? 0x8fc4d8 : (isDepot ? 0x72838f : 0x99b8cf))) },
        bottomColor: { value: new THREE.Color(isSnow ? 0xddebf7 : (isUrban ? 0xd2e3c8 : (isDepot ? 0x8e99a0 : 0xe5cca6))) }
      },
      vertexShader: `varying vec3 vLP; void main(){ vLP = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
      fragmentShader: `uniform vec3 topColor,midColor,bottomColor; varying vec3 vLP; void main(){ float h = vLP.y; vec3 c = mix(bottomColor, midColor, smoothstep(-0.02, 0.22, h)); c = mix(c, topColor, smoothstep(0.18, 0.72, h)); gl_FragColor = vec4(c, 1.0); }`
    });
    skyDome = new THREE.Mesh(new THREE.SphereGeometry(22000, 32, 20), skyMat);
    skyDome.frustumCulled = false;
    skyDome.position.set(map.width * 0.5, 0, map.height * 0.5);
    scene.add(skyDome);

    scene.add(new THREE.HemisphereLight(
      isSnow ? 0xe8f4ff : (isUrban ? 0xf4ffe8 : (isDepot ? 0xbfd0dc : 0xfff3db)),
      isSnow ? 0x6f859e : (isUrban ? 0x35502d : (isDepot ? 0x3b403d : 0x8a6d48)),
      isSnow ? 0.98 : (isUrban ? 0.92 : (isDepot ? 0.85 : 0.92))
    ));

    // Texel-Snapped Dynamic Sun Shadow Frustum (follows player across the entire 20,000x20,000 world!)
    sunLight = new THREE.DirectionalLight(
      isSnow ? 0xf0f7ff : (isUrban ? 0xfff7dc : (isDepot ? 0xdfe7ee : 0xfff0cc)),
      isSnow ? 1.28 : (isUrban ? 1.38 : (isDepot ? 1.15 : 1.48))
    );
    sunLight.position.set(map.width * 0.5 + 1400, 1450, map.height * 0.5 - 1100);
    sunLight.target.position.set(map.width * 0.5, 0, map.height * 0.5);
    sunLight.castShadow = !!settings.shadows && settings.quality !== 'low';
    const smSize = settings.quality === 'medium' ? 1024 : 2048;
    sunLight.shadow.mapSize.width = smSize;
    sunLight.shadow.mapSize.height = smSize;
    sunLight.shadow.camera.near = 250;
    sunLight.shadow.camera.far = 4200;
    const d = 1150;
    sunLight.shadow.camera.left = -d; sunLight.shadow.camera.right = d;
    sunLight.shadow.camera.top = d; sunLight.shadow.camera.bottom = -d;
    sunLight.shadow.bias = -0.0005;
    sunLight.shadow.normalBias = 0.04;
    scene.add(sunLight);
    scene.add(sunLight.target);

    if (!isDepot) {
      const sunDisc = new THREE.Mesh(
        new THREE.SphereGeometry(320, 16, 16),
        new THREE.MeshBasicMaterial({ color: isSnow ? 0xf5fbff : 0xfff8e2, fog: false })
      );
      sunDisc.position.set(map.width * 0.5 + 10500, 6200, map.height * 0.5 - 8800);
      scene.add(sunDisc);
    }

    const tex = buildTextures(map.id);

    // Massive 20,000 x 20,000 Sculpted Open-World Terrain Mesh + Horizon Apron (Zero Z-fighting!)
    const terrainGeo = new THREE.PlaneGeometry(map.width + 4800, map.height + 4800, 200, 200);
    terrainGeo.rotateX(-Math.PI / 2);
    const pos = terrainGeo.attributes.position;
    const colors = new Float32Array(pos.count * 3);
    const colLow = new THREE.Color(isSnow ? 0xc2d5e8 : (isUrban ? 0x4b6e39 : (isDepot ? 0x4b514e : 0xd3b788)));
    const colMid = new THREE.Color(isSnow ? 0xe4eff9 : (isUrban ? 0x5c7d42 : (isDepot ? 0x5c625e : 0xc09b68)));
    const colHigh = new THREE.Color(isSnow ? 0xf7fbff : (isUrban ? 0x6c7c52 : (isDepot ? 0x6f746c : 0xa1794e)));
    const colRoad = new THREE.Color(isSnow ? 0x8ea2b5 : (isUrban ? 0x3b4042 : (isDepot ? 0x414647 : 0x9c8664)));
    const colTrench = new THREE.Color(isSnow ? 0x596a7a : (isUrban ? 0x3a3e38 : 0x523f2c));
    const colOasis = new THREE.Color(isSnow ? 0x9cb4c9 : (isUrban ? 0x34592a : (isDepot ? 0x455346 : 0x8f8f5c)));
    const tmpCol = new THREE.Color();

    const cx = map.width * 0.5, cz = map.height * 0.5;
    for (let i = 0; i < pos.count; i++) {
      const wx = pos.getX(i) + cx;
      const wz = pos.getZ(i) + cz;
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
        wy += (outDist * 0.16) + Math.sin(wx * 0.002) * Math.cos(wz * 0.002) * 48;
      }
      pos.setY(i, wy);

      // Paved asphalt town streets & plaza in Urban Forest, or tactical roads in Snow/Desert!
      const roadHalfW = isUrban ? 145 : 120;
      const onRoadNS = Math.abs(wx - cx) < roadHalfW && Math.abs(wz - cz) < 7500;
      const onRoadEW = Math.abs(wz - cz) < roadHalfW && Math.abs(wx - cx) < 7500;
      const inUrbanPlaza = isUrban && Math.abs(wx - cx) < 760 && Math.abs(wz - cz) < 620;

      if (inTrench) {
        tmpCol.copy(colTrench);
      } else if (onRoadNS || onRoadEW || inUrbanPlaza) {
        tmpCol.copy(colRoad);
      } else {
        const hNorm = Math.max(0, Math.min(1, (wy + 35) / 110));
        tmpCol.copy(colLow).lerp(colMid, Math.min(1, hNorm * 1.2));
        if (hNorm > 0.55) tmpCol.lerp(colHigh, Math.min(1, (hNorm - 0.55) * 1.7));
        const scrub = hash2(Math.floor(wx * 0.006), Math.floor(wz * 0.006));
        if (scrub > 0.84 && hNorm < 0.45) tmpCol.lerp(colOasis, isUrban ? 0.35 : 0.22);
      }
      colors[i * 3] = tmpCol.r; colors[i * 3 + 1] = tmpCol.g; colors[i * 3 + 2] = tmpCol.b;
    }
    terrainGeo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
    terrainGeo.computeVertexNormals();

    const terrainMesh = new THREE.Mesh(
      terrainGeo,
      new THREE.MeshStandardMaterial({
        map: tex.groundTex,
        bumpMap: tex.groundBump,
        bumpScale: isSnow ? 0.45 : 0.65,
        vertexColors: true,
        roughness: isSnow ? 0.82 : 0.94,
        metalness: isSnow ? 0.06 : 0.02,
        polygonOffset: true,
        polygonOffsetFactor: 1,
        polygonOffsetUnits: 1
      })
    );
    terrainMesh.receiveShadow = true;
    scene.add(terrainMesh);

    // 360° Far Horizon Mountain Ranges (Snowy Alpine Peaks / Green Woodland Hills / Desert Mesas!)
    const mtnMat = new THREE.MeshStandardMaterial({
      color: isSnow ? 0xdbe9f6 : (isUrban ? 0x3f5e39 : (isDepot ? 0x57636b : 0xb59168)),
      roughness: 0.94, flatShading: true
    });
    const mtnDarkMat = new THREE.MeshStandardMaterial({
      color: isSnow ? 0x6e859c : (isUrban ? 0x2f4a2b : (isDepot ? 0x475259 : 0x96754e)),
      roughness: 0.96, flatShading: true
    });
    for (let i = 0; i < 64; i++) {
      const a = (i / 64) * Math.PI * 2;
      const dist = 12200 + hash2(i, 21) * 3200;
      const topR = isSnow ? (35 + hash2(i, 25) * 90) : (260 + hash2(i, 25) * 480);
      const botR = topR + 650 + hash2(i, 22) * 850;
      const mh = (isSnow ? 920 : 520) + hash2(i, 23) * (isSnow ? 1100 : 840);
      const mesa = new THREE.Mesh(
        new THREE.CylinderGeometry(topR, botR, mh, isSnow ? 6 : 7),
        i % 3 === 0 ? mtnDarkMat : mtnMat
      );
      mesa.scale.set(1.0 + hash2(i, 26) * 0.9, 1.0, 0.65 + hash2(i, 27) * 0.6);
      mesa.position.set(cx + Math.cos(a) * dist, mh * 0.42 - 80, cz + Math.sin(a) * dist);
      mesa.rotation.y = hash2(i, 24) * Math.PI;
      scene.add(mesa);
    }

    // Shared PBR architectural & natural materials (non-coplanar, crisp bump maps!)
    const wallMat = new THREE.MeshStandardMaterial({
      map: tex.wallTex, bumpMap: tex.wallBump, bumpScale: 1.5, roughness: 0.88
    });
    const roofMat = new THREE.MeshStandardMaterial({
      color: isSnow ? 0xe4eff8 : (isUrban ? 0x52575a : (isDepot ? 0x3b4447 : 0x9c8462)),
      roughness: isSnow ? 0.78 : 0.90
    });
    const ceilingMat = new THREE.MeshStandardMaterial({
      color: isSnow ? 0x3c4957 : (isUrban ? 0x3a3d3f : (isDepot ? 0x2a3032 : 0x5f4e39)),
      roughness: 0.96
    });
    const crateMat = new THREE.MeshStandardMaterial({
      map: tex.crateTex, roughness: 0.78, metalness: (isDepot || isSnow || isUrban) ? 0.32 : 0.06
    });
    const platMat = new THREE.MeshStandardMaterial({
      map: tex.platformTex, bumpMap: tex.wallBump, bumpScale: 0.7, roughness: 0.78, metalness: 0.22
    });
    const steelMat = new THREE.MeshStandardMaterial({ color: 0x33393b, metalness: 0.65, roughness: 0.38 });
    const sandbagMat = new THREE.MeshStandardMaterial({ color: isSnow ? 0xcad9e8 : (isUrban ? 0x626660 : 0x9b8763), roughness: 0.94 });
    const trenchMat = new THREE.MeshStandardMaterial({ map: tex.trenchTex, roughness: 0.95 });
    const rockMat = new THREE.MeshStandardMaterial({ map: tex.rockTex, roughness: 0.94, flatShading: true });
    const bushDark = new THREE.MeshStandardMaterial({ color: isSnow ? 0x24463c : (isUrban ? 0x214a22 : (isDepot ? 0x22411f : 0x335327)), roughness: 0.92 });
    const bushLight = new THREE.MeshStandardMaterial({ color: isSnow ? 0xcfe2f2 : (isUrban ? 0x3a7332 : (isDepot ? 0x345e2f : 0x4b6e35)), roughness: 0.86 });

    const palmBarkTex = makeCanvasTexture(128, (g, s) => {
      g.fillStyle = '#5b432b';
      g.fillRect(0, 0, s, s);
      for (let y = 0; y < s; y += 10) {
        g.fillStyle = y % 20 === 0 ? 'rgba(30,18,10,0.50)' : 'rgba(130,98,64,0.25)';
        g.fillRect(0, y, s, 5);
      }
    }, 1, 6);
    const palmBarkMat = new THREE.MeshStandardMaterial({ map: palmBarkTex, roughness: 0.95 });
    const acaciaBarkMat = new THREE.MeshStandardMaterial({ color: 0x4f3b26, roughness: 0.94 });
    const palmLeafDark = new THREE.MeshStandardMaterial({ color: 0x2a5323, roughness: 0.84, side: THREE.DoubleSide });
    const palmLeafBright = new THREE.MeshStandardMaterial({ color: 0x416e2d, roughness: 0.80, side: THREE.DoubleSide });
    const dateClusterMat = new THREE.MeshStandardMaterial({ color: 0xb07022, roughness: 0.74 });
    const pineLeafMat = new THREE.MeshStandardMaterial({ color: isSnow ? 0x1e4035 : 0x244627, roughness: 0.88, flatShading: true });
    const snowCapMat = new THREE.MeshStandardMaterial({ color: 0xeef6ff, roughness: 0.74, flatShading: true });
    const oakLeafDark = new THREE.MeshStandardMaterial({ color: 0x265425, roughness: 0.86, flatShading: true });
    const oakLeafLight = new THREE.MeshStandardMaterial({ color: 0x457c32, roughness: 0.84, flatShading: true });
    const acaciaLeafMat = new THREE.MeshStandardMaterial({ color: 0x47682e, roughness: 0.88, flatShading: true });

    function makeSignboardMaterials(labelText) {
      const c = document.createElement('canvas');
      c.width = 1280; c.height = 180;
      const g = c.getContext('2d');
      const bg = g.createLinearGradient(0, 0, 0, c.height);
      bg.addColorStop(0, '#0f2318');
      bg.addColorStop(0.5, '#173424');
      bg.addColorStop(1, '#0c1c13');
      g.fillStyle = bg;
      g.fillRect(0, 0, c.width, c.height);

      g.strokeStyle = '#e0b34c'; g.lineWidth = 8;
      g.strokeRect(10, 10, c.width - 20, c.height - 20);
      g.strokeStyle = 'rgba(255, 224, 130, 0.5)'; g.lineWidth = 2.5;
      g.strokeRect(22, 22, c.width - 44, c.height - 44);

      g.fillStyle = '#e0b34c';
      g.font = 'bold 34px sans-serif';
      g.textAlign = 'center'; g.textBaseline = 'middle';
      g.fillText('★', 84, c.height / 2);
      g.fillText('★', c.width - 84, c.height / 2);

      g.direction = 'rtl';
      g.font = '900 72px "Noto Sans Arabic", "Droid Arabic Kufi", "Tahoma", "Arial", sans-serif';
      g.textAlign = 'center'; g.textBaseline = 'middle';
      g.shadowColor = 'rgba(0, 0, 0, 0.9)'; g.shadowBlur = 8; g.shadowOffsetY = 3;
      const textGrad = g.createLinearGradient(0, 38, 0, 146);
      textGrad.addColorStop(0, '#fff9e0');
      textGrad.addColorStop(0.55, '#ffe082');
      textGrad.addColorStop(1, '#e0b34c');
      g.fillStyle = textGrad;
      g.fillText(labelText, c.width / 2, c.height / 2 + 2, c.width - 220);

      const signTex = new THREE.CanvasTexture(c);
      signTex.anisotropy = 8;
      const faceMat = new THREE.MeshStandardMaterial({
        map: signTex, emissiveMap: signTex, emissive: new THREE.Color(0xffffff),
        emissiveIntensity: 0.35, roughness: 0.38, metalness: 0.22
      });
      const frameMat = new THREE.MeshStandardMaterial({ color: 0x262d28, metalness: 0.72, roughness: 0.38 });
      return [frameMat, frameMat, frameMat, frameMat, faceMat, faceMat];
    }

    // Build all architectural obstacles with ZERO coplanar faces!
    for (let idx = 0; idx < map.obstacles.length; idx++) {
      const obs = map.obstacles[idx];
      const ox = obs.x + obs.w * 0.5;
      const oz = obs.y + obs.h * 0.5;
      const gy = terrainHeight(ox, oz);
      const bz = obs.bz || 0;
      const h3d = obs.h3d || 42;

      if (obs.t === 'signboard') {
        const signMats = makeSignboardMaterials(obs.lb || 'ميدان نواف فراج العنزي');
        const board = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d, Math.max(8, obs.h)), signMats);
        board.position.set(ox, gy + bz + h3d * 0.5, oz);
        board.castShadow = true;
        scene.add(board);

        const strutH = 18;
        for (const sxOff of [-obs.w * 0.42, obs.w * 0.42]) {
          const strut = new THREE.Mesh(new THREE.CylinderGeometry(2.6, 3.2, strutH, 8), steelMat);
          strut.position.set(ox + sxOff, gy + bz - strutH * 0.4, oz);
          scene.add(strut);
        }
      } else if (obs.t === 'roof') {
        const slab = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d, obs.h), roofMat);
        slab.position.set(ox, gy + bz + h3d * 0.5, oz);
        slab.castShadow = true; slab.receiveShadow = true;
        scene.add(slab);

        const ceiling = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 10, 1.5, obs.h - 10), ceilingMat);
        ceiling.position.set(ox, gy + bz - 1.2, oz);
        scene.add(ceiling);

        // Sturdy 4-corner roof support columns anchoring roof cleanly to the deck below (ZERO floating roofs!)
        const supH = 48;
        for (const [cxS, czS] of [[-1, -1], [1, -1], [-1, 1], [1, 1]]) {
          const post = new THREE.Mesh(new THREE.BoxGeometry(10, supH, 10), steelMat);
          post.position.set(ox + cxS * (obs.w * 0.5 - 16), gy + bz - supH * 0.5, oz + czS * (obs.h * 0.5 - 16));
          post.castShadow = true;
          scene.add(post);
        }

        // Clean parapet edges offset cleanly above slab top (zero Z-fighting!)
        const lipH = 6;
        const lipY = gy + bz + h3d + lipH * 0.5;
        const lipN = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 0.8, lipH, 5), roofMat);
        lipN.position.set(ox, lipY, obs.y + 3.0); scene.add(lipN);
        const lipS = lipN.clone(); lipS.position.z = obs.y + obs.h - 3.0; scene.add(lipS);
        const lipW = new THREE.Mesh(new THREE.BoxGeometry(5, lipH, obs.h - 11.2), roofMat);
        lipW.position.set(obs.x + 3.0, lipY, oz); scene.add(lipW);
        const lipE = lipW.clone(); lipE.position.x = obs.x + obs.w - 3.0; scene.add(lipE);

        const tank = new THREE.Mesh(new THREE.CylinderGeometry(11, 11, 20, 12), steelMat);
        tank.position.set(ox + obs.w * 0.30, gy + bz + h3d + 10, oz - obs.h * 0.25);
        tank.castShadow = true; scene.add(tank);
        if (obs.lb) {
          const mast = new THREE.Mesh(new THREE.CylinderGeometry(1.4, 2.5, 66, 8), steelMat);
          mast.position.set(ox - obs.w * 0.35, gy + bz + h3d + 33, oz - obs.h * 0.28);
          scene.add(mast);
          const dish = new THREE.Mesh(new THREE.SphereGeometry(9, 12, 8, 0, Math.PI * 2, 0, Math.PI * 0.45), roofMat);
          dish.position.set(ox - obs.w * 0.35 + 5, gy + bz + h3d + 50, oz - obs.h * 0.28);
          dish.rotation.z = -0.8; scene.add(dish);
        }
      } else if (obs.t === 'wall') {
        if (bz > 2) {
          // Upper-floor windowed walls: cleanly offset slightly vertically (h3d - 0.3) so piers/sills/lintels NEVER z-fight!
          const mesh = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d - 0.25, obs.h), wallMat);
          mesh.position.set(ox, gy + bz + h3d * 0.5, oz);
          mesh.castShadow = true; mesh.receiveShadow = true;
          scene.add(mesh);

          if (h3d <= 22) {
            const sill = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 3.0, 2.8, obs.h + 4.0), roofMat);
            sill.position.set(ox, gy + bz + h3d + 1.4, oz);
            scene.add(sill);
          }
        } else {
          const sink = 16;
          const mesh = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d + sink - 0.3, obs.h), wallMat);
          mesh.position.set(ox, gy + (h3d - sink) * 0.5, oz);
          mesh.castShadow = true; mesh.receiveShadow = true;
          scene.add(mesh);

          const cap = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 2.4, 3.6, obs.h + 2.4), roofMat);
          cap.position.set(ox, gy + h3d + 1.6, oz);
          cap.castShadow = true;
          scene.add(cap);
        }
      } else if (obs.t === 'platform') {
        // Inset deck horizontally by 1.6 units so it NEVER shares coplanar outer faces with walls!
        const deck = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 1.6, 6.2, obs.h - 1.6), platMat);
        deck.position.set(ox, gy + bz + h3d - 3.3, oz);
        deck.castShadow = true; deck.receiveShadow = true;
        scene.add(deck);

        if (bz < 2) {
          const slabMat = new THREE.MeshStandardMaterial({
            color: isDepot ? 0x454c4e : 0x9b8667, roughness: 0.92,
            polygonOffset: true, polygonOffsetFactor: -1, polygonOffsetUnits: -1
          });
          const groundSlab = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 16, 2.2, obs.h - 16), slabMat);
          groundSlab.position.set(ox, gy + 1.4, oz);
          groundSlab.receiveShadow = true;
          scene.add(groundSlab);
        }

        // Inset steel structural columns clearly inside corners (no Z-fighting with walls!)
        const pCorners = [[-1, -1], [1, -1], [-1, 1], [1, 1]];
        const colH = bz < 2 ? (h3d + 8) : (h3d - 6.6);
        const colY = bz < 2 ? (gy + (h3d - 8) * 0.5) : (gy + bz + h3d * 0.5 - 3.2);
        for (const [cxS, czS] of pCorners) {
          const pil = new THREE.Mesh(new THREE.BoxGeometry(10, colH, 10), steelMat);
          pil.position.set(ox + cxS * (obs.w * 0.5 - 15), colY, oz + czS * (obs.h * 0.5 - 15));
          pil.castShadow = true;
          scene.add(pil);
        }
      } else if (obs.t === 'ramp') {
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
            ? new THREE.BoxGeometry(stepRun + 0.8, stepRise + 3.2, widthR - 5)
            : new THREE.BoxGeometry(widthR - 5, stepRise + 3.2, stepRun + 0.8);
          const stepMesh = new THREE.Mesh(stepGeo, platMat);
          stepMesh.position.set(sx, gy + bz + stepH - stepRise * 0.5 - 1.6, sz);
          stepMesh.castShadow = true; stepMesh.receiveShadow = true;
          scene.add(stepMesh);
        }

        const len = Math.hypot(horiz, h3d);
        const slopeAngle = Math.atan2(h3d, horiz);
        for (const side of [-1, 1]) {
          const rail = new THREE.Mesh(new THREE.BoxGeometry(len, 2.2, 2.2), steelMat);
          const rx = isX ? ox : ox + side * (widthR * 0.5 - 3.5);
          const rz = isX ? oz + side * (widthR * 0.5 - 3.5) : oz;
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
        const hT = h3d || 116;

        if (kind === 'palm') {
          const segs = 6;
          const leanX = (hash2(idx, 31) - 0.5) * 16;
          const leanZ = (hash2(idx, 32) - 0.5) * 16;
          let topX = 0, topY = 0, topZ = 0;
          for (let s = 0; s < segs; s++) {
            const f0 = s / segs, f1 = (s + 1) / segs;
            const y0 = f0 * hT, y1 = f1 * hT;
            const x0 = leanX * f0 * f0, x1 = leanX * f1 * f1;
            const z0 = leanZ * f0 * f0, z1 = leanZ * f1 * f1;
            const rBot = 6.0 - f0 * 2.2, rTop = 6.0 - f1 * 2.2;
            const segH = Math.hypot(x1 - x0, y1 - y0, z1 - z0);
            const trunkSeg = new THREE.Mesh(new THREE.CylinderGeometry(rTop, rBot, segH + 1.5, 9), palmBarkMat);
            trunkSeg.position.set((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5);
            trunkSeg.rotation.z = -(x1 - x0) / segH;
            trunkSeg.rotation.x = (z1 - z0) / segH;
            trunkSeg.castShadow = true;
            treeGroup.add(trunkSeg);
            topX = x1; topY = y1; topZ = z1;
          }
          const crown = new THREE.Group();
          crown.position.set(topX, topY, topZ);
          crown.add(new THREE.Mesh(new THREE.SphereGeometry(5.2, 10, 8), palmBarkMat));
          for (let dI = 0; dI < 4; dI++) {
            const da = (dI / 4) * Math.PI * 2 + 0.4;
            const dates = new THREE.Mesh(new THREE.SphereGeometry(3.2, 8, 6), dateClusterMat);
            dates.scale.set(0.75, 1.45, 0.75);
            dates.position.set(Math.cos(da) * 5.0, -5.2, Math.sin(da) * 5.0);
            crown.add(dates);
          }
          for (let f = 0; f < 11; f++) {
            const ang = (f / 11) * Math.PI * 2 + hash2(idx, f + 40) * 0.25;
            const tierUp = f % 2 === 0 ? 0.34 : 0.14;
            const frond = new THREE.Group();
            frond.rotation.y = ang;
            const leafMat = f % 2 === 0 ? palmLeafBright : palmLeafDark;
            const blade1 = new THREE.Mesh(new THREE.ConeGeometry(8.2, 34, 4), leafMat);
            blade1.scale.set(0.9, 1.0, 0.18);
            blade1.rotation.z = -(Math.PI * 0.42 - tierUp);
            blade1.position.set(15, 5 + tierUp * 14, 0);
            blade1.castShadow = true;
            frond.add(blade1);
            const blade2 = new THREE.Mesh(new THREE.ConeGeometry(6.5, 29, 4), leafMat);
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
          const mainTrunk = new THREE.Mesh(new THREE.CylinderGeometry(4.4, 6.6, hT * 0.48, 9), acaciaBarkMat);
          mainTrunk.position.y = hT * 0.24; mainTrunk.castShadow = true;
          treeGroup.add(mainTrunk);
          const crown = new THREE.Group();
          crown.position.y = hT * 0.45;
          for (let b = 0; b < 4; b++) {
            const ba = (b / 4) * Math.PI * 2 + hash2(idx, b + 50) * 0.5;
            const brLen = hT * 0.38;
            const branch = new THREE.Mesh(new THREE.CylinderGeometry(2.0, 3.4, brLen, 7), acaciaBarkMat);
            branch.position.set(Math.cos(ba) * brLen * 0.36, brLen * 0.36, Math.sin(ba) * brLen * 0.36);
            branch.rotation.z = -Math.cos(ba) * 0.65;
            branch.rotation.x = Math.sin(ba) * 0.65;
            crown.add(branch);
            const canopy = new THREE.Mesh(new THREE.DodecahedronGeometry(22 + hash2(idx, b + 60) * 9, 1), b % 2 === 0 ? acaciaLeafMat : bushLight);
            canopy.scale.set(1.35, 0.42, 1.35);
            canopy.position.set(Math.cos(ba) * brLen * 0.72, brLen * 0.72, Math.sin(ba) * brLen * 0.72);
            canopy.castShadow = true;
            crown.add(canopy);
          }
          const topCanopy = new THREE.Mesh(new THREE.DodecahedronGeometry(27, 1), acaciaLeafMat);
          topCanopy.scale.set(1.4, 0.44, 1.4);
          topCanopy.position.y = hT * 0.36; topCanopy.castShadow = true;
          crown.add(topCanopy);
          treeGroup.add(crown);
          treeGroup.userData.crown = crown;
        } else if (kind === 'oak') {
          // Lush Woodland Oak Tree with thick bark trunk & multi-clustered rounded leafy canopy!
          const mainTrunk = new THREE.Mesh(new THREE.CylinderGeometry(5.2, 7.6, hT * 0.44, 9), acaciaBarkMat);
          mainTrunk.position.y = hT * 0.22; mainTrunk.castShadow = true;
          treeGroup.add(mainTrunk);
          const crown = new THREE.Group();
          crown.position.y = hT * 0.56;
          const mainBlob = new THREE.Mesh(new THREE.DodecahedronGeometry(32, 1), oakLeafDark);
          mainBlob.scale.set(1.15, 0.92, 1.15); mainBlob.castShadow = true;
          crown.add(mainBlob);
          for (let b = 0; b < 5; b++) {
            const ba = (b / 5) * Math.PI * 2 + hash2(idx, b + 70) * 0.5;
            const blob = new THREE.Mesh(new THREE.DodecahedronGeometry(20 + hash2(idx, b + 80) * 8, 1), b % 2 === 0 ? oakLeafLight : oakLeafDark);
            blob.position.set(Math.cos(ba) * 20, (b % 2 === 0 ? 8 : -4), Math.sin(ba) * 20);
            blob.scale.set(1.1, 0.85, 1.1); blob.castShadow = true;
            crown.add(blob);
          }
          treeGroup.add(crown);
          treeGroup.userData.crown = crown;
        } else if (kind === 'snow_pine') {
          // Snow-Capped Alpine Evergreen Pine Tree!
          const trunk = new THREE.Mesh(new THREE.CylinderGeometry(3.4, 6.2, hT * 0.48, 8), acaciaBarkMat);
          trunk.position.y = hT * 0.24; trunk.castShadow = true;
          treeGroup.add(trunk);
          const crown = new THREE.Group();
          for (let tier = 0; tier < 4; tier++) {
            const rad = 35 - tier * 6.8;
            const ch = 34 - tier * 3.5;
            const yT = hT * 0.34 + tier * 20;
            const cone = new THREE.Mesh(new THREE.ConeGeometry(rad, ch, 8), tier % 2 === 0 ? pineLeafMat : bushDark);
            cone.position.y = yT;
            cone.rotation.y = tier * 0.65 + idx;
            cone.castShadow = true;
            crown.add(cone);
            // White snow cap resting cleanly atop each pine tier!
            const snowCap = new THREE.Mesh(new THREE.ConeGeometry(rad * 0.78, ch * 0.46, 8), snowCapMat);
            snowCap.position.y = yT + ch * 0.28;
            snowCap.rotation.y = cone.rotation.y;
            crown.add(snowCap);
          }
          treeGroup.add(crown);
          treeGroup.userData.crown = crown;
        } else {
          const trunk = new THREE.Mesh(new THREE.CylinderGeometry(3.2, 6.0, hT * 0.5, 8), acaciaBarkMat);
          trunk.position.y = hT * 0.25; trunk.castShadow = true;
          treeGroup.add(trunk);
          const crown = new THREE.Group();
          for (let tier = 0; tier < 4; tier++) {
            const cone = new THREE.Mesh(new THREE.ConeGeometry(34 - tier * 6.5, 34 - tier * 3.5, 8), tier % 2 === 0 ? pineLeafMat : bushDark);
            cone.position.y = hT * 0.34 + tier * 20;
            cone.rotation.y = tier * 0.65 + idx;
            cone.castShadow = true;
            crown.add(cone);
          }
          treeGroup.add(crown);
          treeGroup.userData.crown = crown;
        }
        treeGroup.position.set(ox, gy - 3, oz);
        treeGroup.userData.phase = idx * 1.1;
        scene.add(treeGroup);
        trees.push(treeGroup);
      } else if (obs.t === 'trench') {
        const floor = new THREE.Mesh(new THREE.BoxGeometry(obs.w - 4, 2.5, obs.h - 4), trenchMat);
        floor.position.set(ox, gy - Math.abs(h3d) + 1.8, oz);
        floor.receiveShadow = true;
        scene.add(floor);
        if (obs.w > obs.h) {
          const rim1 = new THREE.Mesh(new THREE.BoxGeometry(obs.w, 6, 8), sandbagMat);
          rim1.position.set(ox, gy + 2.5, obs.y - 3); scene.add(rim1);
          const rim2 = rim1.clone(); rim2.position.z = obs.y + obs.h + 3; scene.add(rim2);
        } else {
          const rim1 = new THREE.Mesh(new THREE.BoxGeometry(8, 6, obs.h), sandbagMat);
          rim1.position.set(obs.x - 3, gy + 2.5, oz); scene.add(rim1);
          const rim2 = rim1.clone(); rim2.position.x = obs.x + obs.w + 3; scene.add(rim2);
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
        rMesh.position.set(ox, gy + h3d * 0.34, oz);
        rMesh.castShadow = true; rMesh.receiveShadow = true;
        scene.add(rMesh);
      } else if (obs.t === 'bush') {
        const bGroup = new THREE.Group();
        for (let st = 0; st < 3; st++) {
          const stem = new THREE.Mesh(new THREE.CylinderGeometry(1.3, 2.1, 15, 6), acaciaBarkMat);
          stem.position.set((st - 1) * 10, 6, (st % 2 - 0.5) * 8);
          stem.rotation.z = (st - 1) * 0.32;
          bGroup.add(stem);
        }
        for (let k = 0; k < 10; k++) {
          const r = 10 + hash2(idx * 10 + k, 1) * 10;
          const bx = (hash2(idx * 10 + k, 2) - 0.5) * (obs.w * 0.78);
          const bz = (hash2(idx * 10 + k, 3) - 0.5) * (obs.h * 0.78);
          const tuft = new THREE.Mesh(new THREE.DodecahedronGeometry(r, 1), k % 3 === 0 ? bushDark : (k % 3 === 1 ? bushLight : (isSnow ? pineLeafMat : acaciaLeafMat)));
          tuft.position.set(bx, r * 0.70 + 2, bz);
          tuft.scale.set(1.15, 0.78 + hash2(idx * 10 + k, 4) * 0.3, 1.15);
          tuft.castShadow = true;
          bGroup.add(tuft);
        }
        bGroup.position.set(ox, gy - 2, oz);
        bGroup.userData.phase = idx * 0.9;
        scene.add(bGroup);
        bushes.push(bGroup);
      }
    }

    // Atmospheric weather particles (Snowflakes in Snow Fortress / Pollen in Forest / Sand Dust in Desert!)
    const pCount = isSnow ? 520 : 260;
    const pPos = new Float32Array(pCount * 3);
    for (let i = 0; i < pCount; i++) {
      pPos[i * 3] = cx + (Math.random() - 0.5) * (isSnow ? 2400 : 4400);
      pPos[i * 3 + 1] = 10 + Math.random() * (isSnow ? 260 : 190);
      pPos[i * 3 + 2] = cz + (Math.random() - 0.5) * (isSnow ? 2400 : 4400);
    }
    const pGeo = new THREE.BufferGeometry();
    pGeo.setAttribute('position', new THREE.BufferAttribute(pPos, 3));
    dustParticles = new THREE.Points(pGeo, new THREE.PointsMaterial({
      color: isSnow ? 0xffffff : (isUrban ? 0xe8f5c8 : (isDepot ? 0xcfd8dc : 0xffe4b8)),
      size: isSnow ? 3.2 : 2.2,
      transparent: true,
      opacity: isSnow ? 0.72 : 0.30
    }));
    scene.add(dustParticles);
  }

  // Grounded Realistic Military Supply Crate / Medkit / Armor Case (NO fake arcade sky-beams!)
  function createPickupMesh(type) {
    const g = new THREE.Group();
    const colorMap = { gold: 0xd9a441, medkit: 0x4caf50, armor: 0x29b6f6, boost: 0xff7043 };
    const col = colorMap[type] || 0xd9a441;

    if (type === 'medkit') {
      const box = new THREE.Mesh(new THREE.BoxGeometry(16, 10, 12), new THREE.MeshStandardMaterial({ color: 0xeceee8, roughness: 0.45 }));
      box.position.y = 5.5; box.castShadow = true; g.add(box);
      const crossMat = new THREE.MeshBasicMaterial({ color: 0xd32f2f });
      const c1 = new THREE.Mesh(new THREE.BoxGeometry(8, 2.2, 2.2), crossMat);
      c1.position.set(0, 10.6, 0); g.add(c1);
      const c2 = new THREE.Mesh(new THREE.BoxGeometry(2.2, 2.2, 8), crossMat);
      c2.position.set(0, 10.6, 0); g.add(c2);
    } else if (type === 'armor') {
      const caseMesh = new THREE.Mesh(new THREE.BoxGeometry(18, 10, 14), new THREE.MeshStandardMaterial({ color: 0x243b4a, metalness: 0.4, roughness: 0.5 }));
      caseMesh.position.y = 5.5; caseMesh.castShadow = true; g.add(caseMesh);
      const stripe = new THREE.Mesh(new THREE.BoxGeometry(18.4, 2, 14.4), new THREE.MeshStandardMaterial({ color: col, emissive: col, emissiveIntensity: 0.35 }));
      stripe.position.y = 7.5; g.add(stripe);
    } else {
      const caseMesh = new THREE.Mesh(new THREE.BoxGeometry(18, 11, 13), new THREE.MeshStandardMaterial({ color: 0x3b442b, roughness: 0.68, metalness: 0.2 }));
      caseMesh.position.y = 6.0; caseMesh.castShadow = true; g.add(caseMesh);
      const latch = new THREE.Mesh(new THREE.BoxGeometry(18.5, 2.2, 13.5), new THREE.MeshStandardMaterial({ color: col, emissive: col, emissiveIntensity: 0.35, metalness: 0.5 }));
      latch.position.y = 9.5; g.add(latch);
    }

    // Subtle crisp ground halo ring (no sky beam cutting through buildings!)
    const ring = new THREE.Mesh(
      new THREE.RingGeometry(11, 13.5, 24),
      new THREE.MeshBasicMaterial({ color: col, side: THREE.DoubleSide, transparent: true, opacity: 0.55 })
    );
    ring.rotation.x = -Math.PI / 2;
    ring.position.y = 1.2;
    g.add(ring);

    scene.add(g);
    return g;
  }

  // Helper: mathematically connects two 3D points with a seamless tapered limb cylinder (ZERO gaps!)
  function addLimbSegment(parent, p1, p2, rTop, rBot, mat, castShadow) {
    const v1 = new THREE.Vector3(p1[0], p1[1], p1[2]);
    const v2 = new THREE.Vector3(p2[0], p2[1], p2[2]);
    const dir = new THREE.Vector3().subVectors(v2, v1);
    const len = dir.length();
    if (len < 1e-4) return null;
    const mesh = new THREE.Mesh(new THREE.CylinderGeometry(rTop, rBot, len, 12), mat);
    mesh.position.copy(v1).add(v2).multiplyScalar(0.5);
    mesh.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), dir.normalize());
    if (castShadow) mesh.castShadow = true;
    parent.add(mesh);
    return mesh;
  }

  // Authentic 3D Headwear Builder: Red Shemagh, White Shemagh, Tactical Cap, FAST Helmet, Boonie Hat, Red Headband
  function buildSoldierHeadwear(upper, headwearId, st, vestMat, bootMat, goggleMat, materialsOut) {
    const hw = headwearId || 'red_shemagh';
    if (hw === 'red_shemagh' || hw === 'white_shemagh') {
      const shTex = getShemaghTexture(hw);
      const shemaghMat = new THREE.MeshStandardMaterial({
        map: shTex, roughness: 0.90, side: THREE.DoubleSide
      });
      const agalMat = new THREE.MeshStandardMaterial({ color: 0x111214, roughness: 0.78 });
      materialsOut.push(shemaghMat, agalMat);

      // Draped crown wrap cleanly above the balaclava eye-slit (NEVER obscures face or eyes!)
      const crown = new THREE.Mesh(
        new THREE.SphereGeometry(4.02, 22, 14, 0, Math.PI * 2, 0, Math.PI * 0.46),
        shemaghMat
      );
      crown.scale.set(1.06, 1.06, 1.00);
      crown.position.set(0.16, 20.54, 0);
      crown.castShadow = true;
      upper.add(crown);

      // Folded brow band sitting cleanly above the balaclava eye opening (y = 20.56..21.48)
      const browWrap = new THREE.Mesh(
        new THREE.CylinderGeometry(3.96, 4.04, 0.92, 22, 1, true),
        shemaghMat
      );
      browWrap.position.set(0.22, 21.02, 0);
      upper.add(browWrap);

      // Authentic coiled black Agal (double ring cord resting atop the Shemagh)
      for (const dy of [0, 0.50]) {
        const agal = new THREE.Mesh(new THREE.TorusGeometry(3.58, 0.36, 10, 28), agalMat);
        agal.rotation.x = Math.PI / 2;
        agal.rotation.y = 0.08;
        agal.position.set(-0.08, 22.30 + dy, 0);
        agal.castShadow = true;
        upper.add(agal);
      }

      // Flowing rear & side drape cascading cleanly behind the head & over upper shoulders (front face 100% open!)
      const backDrape = new THREE.Mesh(
        new THREE.CylinderGeometry(3.96, 5.20, 7.6, 24, 1, true, Math.PI * 0.78, Math.PI * 1.44),
        shemaghMat
      );
      backDrape.position.set(-0.28, 17.10, 0);
      backDrape.rotation.z = 0.14;
      backDrape.castShadow = true;
      upper.add(backDrape);

      // Side cloth folds tucked cleanly over left & right shoulders
      for (const side of [-1, 1]) {
        const fold = new THREE.Mesh(new THREE.CylinderGeometry(1.12, 1.72, 5.2, 10), shemaghMat);
        fold.scale.set(0.62, 1.0, 1.12);
        fold.position.set(-0.35, 16.0, side * 3.85);
        fold.rotation.x = side * -0.26;
        fold.rotation.z = 0.18;
        fold.castShadow = true;
        upper.add(fold);
      }

      // Tactical wrapped scarf collar around the throat
      const neckScarf = new THREE.Mesh(new THREE.TorusGeometry(2.60, 0.84, 10, 20), shemaghMat);
      neckScarf.rotation.x = Math.PI / 2;
      neckScarf.position.set(0.32, 15.05, 0);
      upper.add(neckScarf);
      return;
    }

    if (hw === 'tactical_cap') {
      const capMat = new THREE.MeshStandardMaterial({ color: st.capHex, roughness: 0.82 });
      const patchMat = new THREE.MeshStandardMaterial({ color: 0xc2a258, roughness: 0.65 });
      materialsOut.push(capMat, patchMat);

      // 6-panel fitted tactical operator cap dome
      const dome = new THREE.Mesh(
        new THREE.SphereGeometry(3.98, 20, 12, 0, Math.PI * 2, 0, Math.PI * 0.50),
        capMat
      );
      dome.scale.set(1.06, 1.02, 0.98);
      dome.position.set(0.22, 20.52, 0);
      dome.castShadow = true;
      upper.add(dome);

      // Curved front visor brim extending forward along +X
      const brim = new THREE.Mesh(new THREE.CylinderGeometry(3.55, 3.78, 0.36, 18, 1, false, Math.PI * 0.04, Math.PI * 0.92), capMat);
      brim.scale.set(1.32, 1.0, 0.90);
      brim.position.set(2.85, 20.58, 0);
      brim.rotation.z = -0.18;
      brim.castShadow = true;
      upper.add(brim);

      // Front Velcro morale patch + top cap button
      const moralePatch = new THREE.Mesh(new THREE.BoxGeometry(0.35, 1.15, 2.2), patchMat);
      moralePatch.position.set(4.15, 21.35, 0);
      upper.add(moralePatch);

      // Sleek tactical comms headset earcups + over-cap headband
      const headband = new THREE.Mesh(new THREE.TorusGeometry(4.08, 0.28, 8, 20, Math.PI), bootMat);
      headband.rotation.y = Math.PI / 2;
      headband.position.set(0.1, 20.1, 0);
      upper.add(headband);
      for (const side of [-1, 1]) {
        const ear = new THREE.Mesh(new THREE.CylinderGeometry(1.22, 1.22, 0.95, 12), vestMat);
        ear.rotation.x = Math.PI / 2;
        ear.position.set(0.05, 19.35, side * 3.82);
        upper.add(ear);
      }
      return;
    }

    if (hw === 'boonie_hat') {
      const boonieMat = new THREE.MeshStandardMaterial({ map: getOutfitTexture('desert_multicam'), color: st.pantsTint, roughness: 0.88, side: THREE.DoubleSide });
      materialsOut.push(boonieMat);

      const crown = new THREE.Mesh(new THREE.CylinderGeometry(3.55, 4.05, 3.3, 18), boonieMat);
      crown.position.set(0.22, 21.85, 0);
      crown.castShadow = true;
      upper.add(crown);

      // Wide sniper recon brim
      const brim = new THREE.Mesh(new THREE.CylinderGeometry(4.05, 6.75, 0.52, 24, 1, true), boonieMat);
      brim.position.set(0.28, 20.38, 0);
      brim.rotation.z = -0.06;
      brim.castShadow = true;
      upper.add(brim);

      // Foliage loop strap band around crown
      const loopBand = new THREE.Mesh(new THREE.CylinderGeometry(3.92, 4.02, 0.72, 18), vestMat);
      loopBand.position.set(0.22, 20.85, 0);
      upper.add(loopBand);
      return;
    }

    if (hw === 'red_headband') {
      const bandMat = new THREE.MeshStandardMaterial({ color: 0xc62828, roughness: 0.82, side: THREE.DoubleSide });
      const darkBandMat = new THREE.MeshStandardMaterial({ color: 0x8e1717, roughness: 0.85, side: THREE.DoubleSide });
      materialsOut.push(bandMat, darkBandMat);

      // Bold crimson tactical headband wrapped cleanly over the masked forehead
      const band = new THREE.Mesh(new THREE.CylinderGeometry(3.90, 3.94, 1.32, 22, 1, true), bandMat);
      band.position.set(0.30, 20.72, 0);
      band.rotation.z = 0.05;
      upper.add(band);

      // Rear cloth knot + twin streaming headband tails (very recognizable in TPP!)
      const knot = new THREE.Mesh(new THREE.SphereGeometry(0.88, 10, 8), darkBandMat);
      knot.position.set(-3.75, 20.55, 0);
      upper.add(knot);

      for (const side of [-1, 1]) {
        const tail = new THREE.Mesh(new THREE.BoxGeometry(0.26, 4.8, 0.96), side < 0 ? bandMat : darkBandMat);
        tail.position.set(-4.35, 18.25, side * 0.85);
        tail.rotation.z = -0.26;
        tail.rotation.x = side * 0.22;
        tail.castShadow = true;
        upper.add(tail);
      }
      return;
    }

    // Default / 'fast_helmet': High-Cut Ops-Core FAST Helmet + ARC Rails + Comms Earcups + Amber Goggles + Dual NVG
    const helmetMat = new THREE.MeshStandardMaterial({ color: st.helmetHex, roughness: 0.54, metalness: 0.16 });
    materialsOut.push(helmetMat);

    const helmet = new THREE.Mesh(
      new THREE.SphereGeometry(4.24, 20, 12, 0, Math.PI * 2, 0, Math.PI * 0.55),
      helmetMat
    );
    helmet.scale.set(1.08, 1.04, 1.02);
    helmet.position.set(0.12, 20.05, 0);
    helmet.castShadow = true;
    upper.add(helmet);

    for (const side of [-1, 1]) {
      const ear = new THREE.Mesh(new THREE.CylinderGeometry(1.30, 1.30, 1.05, 12), vestMat);
      ear.rotation.x = Math.PI / 2;
      ear.position.set(-0.15, 19.45, side * 3.85);
      upper.add(ear);
      const rail = new THREE.Mesh(new THREE.BoxGeometry(3.2, 0.55, 0.35), bootMat);
      rail.position.set(0.2, 20.65, side * 4.18);
      upper.add(rail);
    }

    const goggleFrame = new THREE.Mesh(
      new THREE.CylinderGeometry(4.30, 4.34, 1.40, 18, 1, true, Math.PI * 0.5 - 0.62, 1.24),
      vestMat
    );
    goggleFrame.position.set(0.32, 21.65, 0);
    upper.add(goggleFrame);
    const visor = new THREE.Mesh(
      new THREE.CylinderGeometry(4.36, 4.38, 1.00, 18, 1, true, Math.PI * 0.5 - 0.54, 1.08),
      goggleMat
    );
    visor.position.set(0.34, 21.65, 0);
    upper.add(visor);

    const nvgBase = new THREE.Mesh(new THREE.CylinderGeometry(0.80, 1.00, 1.50, 10), bootMat);
    nvgBase.rotation.z = Math.PI / 2;
    nvgBase.position.set(3.75, 23.35, 0);
    upper.add(nvgBase);
    for (const nz of [-0.88, 0.88]) {
      const tube = new THREE.Mesh(new THREE.CylinderGeometry(0.48, 0.52, 2.05, 10), bootMat);
      tube.rotation.z = Math.PI / 2.6;
      tube.position.set(4.45, 23.65, nz);
      upper.add(tube);
    }
  }

  // Helper: smooth organic anatomical LatheGeometry (muscular human contours, zero boxy cylinders!)
  function makeOrganicLathe(profilePts, radialSegs) {
    const vecs = profilePts.map(p => new THREE.Vector2(Math.max(0.05, p[0]), p[1]));
    const geo = new THREE.LatheGeometry(vecs, radialSegs || 16);
    geo.computeVertexNormals();
    return geo;
  }

  // Helper: authentic beveled hexagonal Crye JPC SAPI Ballistic Armor Plate
  function makeBeveledSapiPlate(width, height, depth) {
    const hw = width * 0.5;
    const hh = height * 0.5;
    const cut = width * 0.24;
    const sh = new THREE.Shape();
    sh.moveTo(-hw + cut, hh);
    sh.lineTo(hw - cut, hh);
    sh.lineTo(hw, hh - cut * 1.15);
    sh.lineTo(hw, -hh + 0.6);
    sh.quadraticCurveTo(hw, -hh, hw - 0.6, -hh);
    sh.lineTo(-hw + 0.6, -hh);
    sh.quadraticCurveTo(-hw, -hh, -hw, -hh + 0.6);
    sh.lineTo(-hw, hh - cut * 1.15);
    sh.closePath();
    const geo = new THREE.ExtrudeGeometry(sh, {
      depth: depth,
      bevelEnabled: true,
      bevelThickness: 0.42,
      bevelSize: 0.36,
      bevelSegments: 3
    });
    geo.center();
    geo.rotateY(Math.PI / 2);
    return geo;
  }

  // Helper: smooth rounded-corner beveled tactical pack / pouch
  function makeBeveledPack(width, height, depth, radius, bevel) {
    const hw = width * 0.5;
    const hh = height * 0.5;
    const r = Math.min(radius || 1.1, hw * 0.45, hh * 0.45);
    const sh = new THREE.Shape();
    sh.moveTo(-hw + r, hh);
    sh.lineTo(hw - r, hh);
    sh.quadraticCurveTo(hw, hh, hw, hh - r);
    sh.lineTo(hw, -hh + r);
    sh.quadraticCurveTo(hw, -hh, hw - r, -hh);
    sh.lineTo(-hw + r, -hh);
    sh.quadraticCurveTo(-hw, -hh, -hw, -hh + r);
    sh.lineTo(-hw, hh - r);
    sh.quadraticCurveTo(-hw, hh, -hw + r, hh);
    const geo = new THREE.ExtrudeGeometry(sh, {
      depth: depth,
      bevelEnabled: true,
      bevelThickness: bevel || 0.55,
      bevelSize: bevel || 0.50,
      bevelSegments: 3
    });
    geo.center();
    geo.rotateY(Math.PI / 2);
    return geo;
  }

  const OUTFIT_SKINNED_TINTS = {
    desert_multicam: 0xd8c298,
    black_ops: 0x7c8692,
    olive_ranger: 0x9cb382,
    sand_tan: 0xe6cda0,
    urban_grey: 0xb2bdc8,
    navy_maritime: 0x789ac2
  };

  function buildTacticalRifleAndFlash(gunMat, steelMat, tanAccentMat, soleMat, vestMat) {
    const rifle = new THREE.Group();
    addPart(rifle, new THREE.BoxGeometry(6.6, 1.75, 1.10), tanAccentMat, -4.1, -0.22, 0); // Collapsible Buttstock
    addPart(rifle, new THREE.BoxGeometry(8.2, 2.05, 1.30), gunMat, 2.5, 0.15, 0); // Upper/Lower Receiver
    addPart(rifle, new THREE.BoxGeometry(6.8, 1.55, 1.20), tanAccentMat, 9.2, 0.15, 0); // M-LOK Handguard
    addPart(rifle, new THREE.CylinderGeometry(0.34, 0.40, 8.6, 10), steelMat, 15.6, 0.30, 0, 0, 0, Math.PI / 2); // Barrel
    addPart(rifle, new THREE.CylinderGeometry(0.54, 0.48, 1.6, 8), gunMat, 20.1, 0.30, 0, 0, 0, Math.PI / 2); // Muzzle brake
    addPart(rifle, new THREE.BoxGeometry(1.20, 2.5, 0.90), soleMat, -0.2, -1.62, 0, 0, 0, -0.24); // Pistol grip
    addPart(rifle, new THREE.BoxGeometry(1.50, 4.1, 1.00), vestMat, 4.3, -2.30, 0, 0, 0, 0.22); // Curved Mag
    addPart(rifle, new THREE.CylinderGeometry(0.60, 0.50, 4.8, 10), gunMat, 2.2, 1.72, 0, 0, 0, Math.PI / 2); // Optic Scope

    const flashOuterMat = new THREE.MeshBasicMaterial({
      color: 0xff8c1a, transparent: true, opacity: 0.88,
      blending: THREE.AdditiveBlending, depthWrite: false, side: THREE.DoubleSide
    });
    const flashCoreMat = new THREE.MeshBasicMaterial({
      color: 0xfff6cc, transparent: true, opacity: 0.96,
      blending: THREE.AdditiveBlending, depthWrite: false, side: THREE.DoubleSide
    });
    const muzzleFlash3d = new THREE.Group();
    muzzleFlash3d.position.set(21.4, 0.30, 0);
    for (let r = 0; r < 3; r++) {
      const plane = new THREE.Mesh(new THREE.PlaneGeometry(7.6, 3.2), flashOuterMat);
      plane.position.x = 3.2;
      plane.rotation.x = r * (Math.PI / 3);
      muzzleFlash3d.add(plane);
    }
    const frontStar = new THREE.Mesh(new THREE.CircleGeometry(2.5, 6), flashCoreMat);
    frontStar.rotation.y = Math.PI / 2;
    frontStar.position.x = 1.2;
    muzzleFlash3d.add(frontStar);
    const coreFlash = new THREE.Mesh(new THREE.SphereGeometry(1.2, 8, 6), flashCoreMat);
    muzzleFlash3d.add(coreFlash);
    muzzleFlash3d.visible = false;
    rifle.add(muzzleFlash3d);

    const muzzleTip = new THREE.Object3D();
    muzzleTip.position.set(21.2, 0.30, 0);
    rifle.add(muzzleTip);
    rifle.castShadow = true;
    return { rifle, muzzleFlash3d, muzzleTip };
  }

  // AAA Skinned Tactical Operator (Mixamo Rigged Human Mesh + Sculpted SAPI Vest + Rounded Pack + Headwear + Rifle!)
  function createSkinnedSoldierMesh(colorIndex, name, outfitId, headwearId) {
    ensureTacticalFabricTextures();
    const effOutfit = outfitId || 'desert_multicam';
    const effHeadwear = headwearId || 'red_shemagh';
    const st = getOutfitStyle(effOutfit);
    const squadHex = SQUAD_COLORS[colorIndex % SQUAD_COLORS.length];

    const group = new THREE.Group();
    const bodyRoot = new THREE.Group();
    group.add(bodyRoot);

    const modelWrap = new THREE.Group();
    modelWrap.scale.setScalar(21.3);
    modelWrap.rotation.y = -Math.PI / 2; // Aligns Soldier.glb (-Z forward) cleanly onto game +X forward!
    bodyRoot.add(modelWrap);

    const clonedScene = THREE.SkeletonUtils.clone(baseSoldierGltf.scene);
    modelWrap.add(clonedScene);

    const vestMat = new THREE.MeshStandardMaterial({ map: sharedVestTex, color: st.vestHex, roughness: 0.68, metalness: 0.16 });
    const packMat = new THREE.MeshStandardMaterial({ map: sharedVestTex, color: st.packHex, roughness: 0.78 });
    const bootMat = new THREE.MeshStandardMaterial({ color: st.bootHex, roughness: 0.76 });
    const soleMat = new THREE.MeshStandardMaterial({ color: 0x15181b, roughness: 0.86 });
    const squadMat = new THREE.MeshStandardMaterial({ color: squadHex, emissive: squadHex, emissiveIntensity: 0.16, roughness: 0.50 });
    const goggleMat = new THREE.MeshStandardMaterial({ color: 0xd47a1a, metalness: 0.84, roughness: 0.16 });
    const gunMat = new THREE.MeshStandardMaterial({ color: 0x1b2024, metalness: 0.82, roughness: 0.26 });
    const steelMat = new THREE.MeshStandardMaterial({ color: 0x3d454c, metalness: 0.88, roughness: 0.22 });
    const tanAccentMat = new THREE.MeshStandardMaterial({ color: 0x7e6d4d, roughness: 0.72 });

    const allMaterials = [vestMat, packMat, bootMat, soleMat, squadMat, goggleMat, gunMat, steelMat, tanAccentMat];
    const bodyMaterials = [];
    const outfitTex = getOutfitTexture(effOutfit);
    const bodyCamoTex = outfitTex.clone();
    bodyCamoTex.needsUpdate = true;
    bodyCamoTex.wrapS = THREE.RepeatWrapping;
    bodyCamoTex.wrapT = THREE.RepeatWrapping;
    bodyCamoTex.repeat.set(3, 3);

    clonedScene.traverse(function (obj) {
      if (obj.isMesh || obj.isSkinnedMesh) {
        obj.castShadow = true;
        obj.receiveShadow = true;
        obj.frustumCulled = false;
        if (obj.material) {
          const mat = obj.material.clone();
          const mName = (mat.name || obj.name || '').toLowerCase();
          if (mName.includes('visor')) {
            mat.color.setHex(0x281e12);
            mat.metalness = 0.82;
            mat.roughness = 0.18;
            mat.emissive = new THREE.Color(0x3a2006);
            mat.emissiveIntensity = 0.25;
          } else {
            // Preserve the GLB's sculpted muscular normalMap & roughnessMap while draping authentic military camo!
            mat.map = bodyCamoTex;
            mat.color.setHex(0xf2efe8);
            mat.roughness = 0.78;
            mat.metalness = 0.14;
            mat.emissive = new THREE.Color(0x000000);
            mat.emissiveIntensity = 0;
            mat.needsUpdate = true;
          }
          obj.material = mat;
          allMaterials.push(mat);
          bodyMaterials.push(mat);
        }
      }
    });

    // Gather Mixamo skeletal bones for stance, aiming, hit reactions & death collapse
    const bones = {};
    const wantedBones = [
      'Hips', 'Spine', 'Spine1', 'Spine2', 'Neck', 'Head',
      'LeftShoulder', 'LeftArm', 'LeftForeArm', 'LeftHand',
      'RightShoulder', 'RightArm', 'RightForeArm', 'RightHand',
      'LeftUpLeg', 'LeftLeg', 'LeftFoot', 'RightUpLeg', 'RightLeg', 'RightFoot'
    ];
    clonedScene.traverse(function (obj) {
      if (!obj.isBone) return;
      for (const wb of wantedBones) {
        if (obj.name === 'mixamorig:' + wb || obj.name === 'mixamorig' + wb || obj.name === wb) {
          bones[wb] = obj;
          break;
        }
      }
    });

    // Attach Sculpted Crye JPC SAPI Plate Carrier Vest + Contoured Assault Pack + Rifle onto Spine2!
    let rifle = null;
    let muzzleFlash3d = null;
    let muzzleTip = null;
    let riflePivot = null;
    const spineTarget = bones.Spine2 || bones.Spine1 || bodyRoot;
    const isBoneParent = !!bones.Spine2 || !!bones.Spine1;

    const gearMount = new THREE.Group();
    if (isBoneParent) {
      gearMount.rotation.y = -Math.PI / 2;
      gearMount.scale.setScalar(4.65);
      gearMount.position.set(0, 0, 0);
    } else {
      gearMount.position.set(0, 26.5, 0);
    }
    spineTarget.add(gearMount);

    // Beveled Hexagonal Crye JPC SAPI Front & Back Ballistic Armor Plates
    const sapiGeo = makeBeveledSapiPlate(6.6, 7.6, 1.05);
    const frontPlate = new THREE.Mesh(sapiGeo, vestMat);
    frontPlate.position.set(3.45, -0.8, 0); frontPlate.castShadow = true; gearMount.add(frontPlate);
    const backPlate = new THREE.Mesh(sapiGeo, vestMat);
    backPlate.position.set(-3.25, -0.8, 0); backPlate.castShadow = true; gearMount.add(backPlate);

    for (const side of [-1, 1]) {
      const strap = new THREE.Mesh(makeBeveledPack(1.75, 0.80, 5.0, 0.35, 0.18), vestMat);
      strap.rotation.y = Math.PI / 2;
      strap.position.set(0.10, 3.35, side * 2.85);
      gearMount.add(strap);
    }
    for (let pz = -2.15; pz <= 2.15; pz += 2.15) {
      const pouch = new THREE.Mesh(makeBeveledPack(1.55, 3.1, 0.90, 0.32, 0.18), packMat);
      pouch.position.set(4.55, -2.95, pz);
      gearMount.add(pouch);
    }
    const chestPatch = new THREE.Mesh(new THREE.BoxGeometry(0.28, 1.15, 2.35), squadMat);
    chestPatch.position.set(4.22, 1.35, 0);
    gearMount.add(chestPatch);
    const ptt = new THREE.Mesh(new THREE.BoxGeometry(0.80, 1.25, 0.90), soleMat);
    ptt.position.set(4.25, 1.45, -2.25); gearMount.add(ptt);

    // Sculpted Contoured Tactical Assault Hydration Pack + Straps + PRC-152 Radio + Whip Antenna
    const packMain = new THREE.Mesh(makeBeveledPack(5.4, 7.2, 1.85, 1.35, 0.60), packMat);
    packMain.position.set(-4.85, -1.0, 0); packMain.castShadow = true; gearMount.add(packMain);
    for (const sy of [-2.7, 0.55]) {
      const cStrap = new THREE.Mesh(new THREE.BoxGeometry(2.75, 0.45, 6.10), soleMat);
      cStrap.position.set(-4.90, sy, 0); gearMount.add(cStrap);
      const cBuckle = new THREE.Mesh(new THREE.BoxGeometry(0.40, 0.62, 0.80), steelMat);
      cBuckle.position.set(-6.30, sy, 0); gearMount.add(cBuckle);
    }
    const packPocket = new THREE.Mesh(makeBeveledPack(4.3, 2.35, 0.82, 0.78, 0.34), vestMat);
    packPocket.position.set(-5.68, -3.1, 0); gearMount.add(packPocket);
    const packPatch = new THREE.Mesh(new THREE.BoxGeometry(0.26, 1.0, 2.2), squadMat);
    packPatch.position.set(-6.20, 1.65, 0); gearMount.add(packPatch);
    const radioUnit = new THREE.Mesh(makeBeveledPack(1.10, 2.6, 0.90, 0.24, 0.14), soleMat);
    radioUnit.position.set(-4.35, 0.45, -3.25); gearMount.add(radioUnit);
    const ant = new THREE.Mesh(new THREE.CylinderGeometry(0.13, 0.22, 12.2, 6), soleMat);
    ant.position.set(-4.55, 7.9, -3.25); gearMount.add(ant);

    // Tactical Rifle mounted cleanly at right-shoulder combat ready!
    riflePivot = new THREE.Group();
    riflePivot.position.set(1.2, 1.35, 2.35);
    gearMount.add(riflePivot);
    const builtGun = buildTacticalRifleAndFlash(gunMat, steelMat, tanAccentMat, soleMat, vestMat);
    rifle = builtGun.rifle;
    muzzleFlash3d = builtGun.muzzleFlash3d;
    muzzleTip = builtGun.muzzleTip;
    rifle.position.set(7.2, -0.8, 0.0);
    riflePivot.add(rifle);

    // Mount Selected Headwear (Red/White Shemagh, Cap, Helmet, Boonie, Red Headband) snugly onto Mixamo Head!
    const headBone = bones.Head || spineTarget;
    const hwMount = new THREE.Group();
    if (bones.Head) {
      hwMount.rotation.y = -Math.PI / 2;
      hwMount.scale.setScalar(4.15);
      hwMount.position.set(0, 11.4, 0.6);
    } else {
      hwMount.position.set(0, 35.0, 0);
    }
    headBone.add(hwMount);
    const hwInner = new THREE.Group();
    hwInner.position.set(-0.3, -19.1, 0);
    hwMount.add(hwInner);
    buildSoldierHeadwear(hwInner, effHeadwear, st, vestMat, bootMat, goggleMat, allMaterials);

    // Setup Three.js Skeletal AnimationMixer (Idle / Walk / Run clips)
    const mixer = new THREE.AnimationMixer(clonedScene);
    const actions = {};
    if (baseSoldierGltf && baseSoldierGltf.animations) {
      for (const clip of baseSoldierGltf.animations) {
        const act = mixer.clipAction(clip);
        if (clip.name === 'Idle' || clip.name === 'Walk' || clip.name === 'Run') {
          act.enabled = true;
          act.setEffectiveTimeScale(1.0);
          act.setEffectiveWeight(clip.name === 'Idle' ? 1.0 : 0.0);
          act.play();
          actions[clip.name] = act;
        }
      }
    }

    const labelEl = document.createElement('div');
    labelEl.className = 'enemy-tag';
    labelEl.innerHTML = `<div class="enemy-name"></div><div class="enemy-hp-bg"><div class="enemy-hp-fill"></div></div>`;
    const nameEl = labelEl.querySelector('.enemy-name');
    nameEl.textContent = name;
    if (labelsLayer) labelsLayer.appendChild(labelEl);

    group.userData = {
      isSkinned: true,
      bodyRoot,
      modelWrap,
      mixer,
      actions,
      bones,
      riflePivot,
      rifle,
      muzzleFlash3d,
      muzzleTip,
      labelEl, nameEl,
      outfitId: effOutfit,
      headwearId: effHeadwear,
      hpFill: labelEl.querySelector('.enemy-hp-fill'),
      sx: 0, sy: 0, sz: 0, sYaw: 0, sPitch: 0, initialized: false,
      stride: 0, moveBlend: 0, crouchLerp: 0, proneLerp: 0, sprintLerp: 0,
      hitFlinch: 0, hitSide: 1, hitZone: 'chest', isHeadHit: false, hitFlash: 0,
      knockX: 0, knockZ: 0,
      shotKick: 0, muzzle3dTimer: 0,
      deadCollapse: 0, deadDir: 1, deadDustDone: false, footDustAccum: 0,
      materials: allMaterials,
      bodyMaterials
    };

    scene.add(group);
    return group;
  }

  function createSoldierMesh(colorIndex, name, outfitId, headwearId) {
    if (soldierGltfReady && baseSoldierGltf) {
      try {
        return createSkinnedSoldierMesh(colorIndex, name, outfitId, headwearId);
      } catch (_) {}
    }
    return createProceduralSoldierMesh(colorIndex, name, outfitId, headwearId);
  }

  // Fallback Sculpted Procedural Operator (used only briefly if GLB is still decoding)
  function createProceduralSoldierMesh(colorIndex, name, outfitId, headwearId) {
    ensureTacticalFabricTextures();
    const effOutfit = outfitId || 'desert_multicam';
    const effHeadwear = headwearId || 'red_shemagh';
    const st = getOutfitStyle(effOutfit);
    const outfitTex = getOutfitTexture(effOutfit);

    const group = new THREE.Group();
    const squadHex = SQUAD_COLORS[colorIndex % SQUAD_COLORS.length];

    const camoMat = new THREE.MeshStandardMaterial({ map: outfitTex, roughness: 0.84 });
    const pantsMat = new THREE.MeshStandardMaterial({ map: outfitTex, color: st.pantsTint, roughness: 0.86 });
    const vestMat = new THREE.MeshStandardMaterial({ map: sharedVestTex, color: st.vestHex, roughness: 0.70, metalness: 0.14 });
    const packMat = new THREE.MeshStandardMaterial({ map: sharedVestTex, color: st.packHex, roughness: 0.80 });
    const bootMat = new THREE.MeshStandardMaterial({ color: st.bootHex, roughness: 0.76 });
    const soleMat = new THREE.MeshStandardMaterial({ color: 0x131517, roughness: 0.88 });
    const gloveMat = new THREE.MeshStandardMaterial({ color: 0x1d201e, roughness: 0.78 });
    const squadMat = new THREE.MeshStandardMaterial({ color: squadHex, emissive: squadHex, emissiveIntensity: 0.14, roughness: 0.52 });
    const skinMat = new THREE.MeshStandardMaterial({ color: 0xc69870, roughness: 0.72 });
    const goggleMat = new THREE.MeshStandardMaterial({ color: 0xd47a1a, metalness: 0.84, roughness: 0.16 });
    const maskMat = new THREE.MeshStandardMaterial({ color: 0x171a18, roughness: 0.94 });
    const scleraMat = new THREE.MeshStandardMaterial({ color: 0xf4f0e8, roughness: 0.30 });
    const irisMat = new THREE.MeshStandardMaterial({ color: 0x3a2414, roughness: 0.22 });
    const pupilMat = new THREE.MeshBasicMaterial({ color: 0x060606 });
    const glintMat = new THREE.MeshBasicMaterial({ color: 0xffffff });
    const browMat = new THREE.MeshStandardMaterial({ color: 0x1e1510, roughness: 0.85 });
    const gunMat = new THREE.MeshStandardMaterial({ color: 0x1b2024, metalness: 0.82, roughness: 0.26 });
    const steelMat = new THREE.MeshStandardMaterial({ color: 0x3d454c, metalness: 0.88, roughness: 0.22 });
    const tanAccentMat = new THREE.MeshStandardMaterial({ color: 0x7e6d4d, roughness: 0.72 });
    const flashMat = new THREE.MeshBasicMaterial({ color: 0xffd566, transparent: true, opacity: 0.92 });

    const allMaterials = [
      camoMat, pantsMat, vestMat, packMat, bootMat, soleMat, gloveMat, squadMat,
      skinMat, goggleMat, maskMat, scleraMat, irisMat, pupilMat, glintMat, browMat,
      gunMat, steelMat, tanAccentMat
    ];

    const bodyRoot = new THREE.Group();
    group.add(bodyRoot);

    // Sculpted Organic 2-Segment Athletic Legs (Muscular Quad/Calf Taper + Contoured Boots + Kydex Holster!)
    const thighGeo = makeOrganicLathe([
      [1.76, -7.8], [1.96, -6.2], [2.28, -3.8], [2.52, -1.5], [2.36, 0.0]
    ], 14);
    const calfGeo = makeOrganicLathe([
      [1.42, -5.6], [1.56, -4.2], [1.94, -2.0], [1.80, -0.4], [1.72, 0.0]
    ], 14);

    function makeLeg(zOff, isRight) {
      const leg = new THREE.Group();
      leg.position.set(0, 16.0, zOff);

      const hip = new THREE.Mesh(new THREE.SphereGeometry(2.38, 12, 10), pantsMat);
      hip.scale.set(1.06, 0.95, 0.98);
      hip.position.set(-0.15, -0.5, 0); leg.add(hip);

      const thigh = new THREE.Mesh(thighGeo, pantsMat);
      thigh.scale.set(1.08, 1.0, 0.96);
      thigh.position.set(0.10, 0, 0); thigh.castShadow = true; leg.add(thigh);

      // Right-thigh sleek beveled Kydex drop-leg holster / Left-thigh contoured cargo pouch
      if (isRight) {
        const holster = new THREE.Mesh(makeBeveledPack(1.15, 3.2, 1.65, 0.4, 0.22), vestMat);
        holster.position.set(0.25, -4.1, 2.30);
        holster.rotation.y = Math.PI / 2;
        leg.add(holster);
        const strap = new THREE.Mesh(new THREE.TorusGeometry(2.26, 0.24, 6, 16), soleMat);
        strap.rotation.x = Math.PI / 2;
        strap.position.set(0.10, -4.1, 0);
        leg.add(strap);
      } else {
        const pocket = new THREE.Mesh(makeBeveledPack(0.65, 2.6, 2.2, 0.35, 0.18), packMat);
        pocket.position.set(0.10, -4.2, -2.18);
        pocket.rotation.y = Math.PI / 2;
        leg.add(pocket);
      }

      // Lower-leg knee pivot group (bends naturally when jogging, crouching, crawling, or collapsing!)
      const kneeGroup = new THREE.Group();
      kneeGroup.position.set(0.20, -7.8, 0);
      leg.add(kneeGroup);

      const kneeJoint = new THREE.Mesh(new THREE.SphereGeometry(1.78, 12, 10), pantsMat);
      kneeGroup.add(kneeJoint);
      const kneePad = new THREE.Mesh(new THREE.SphereGeometry(1.38, 12, 10), vestMat);
      kneePad.scale.set(0.62, 1.08, 0.92);
      kneePad.position.set(1.42, -0.05, 0);
      kneeGroup.add(kneePad);
      const padStrap = new THREE.Mesh(new THREE.TorusGeometry(1.76, 0.18, 6, 14), soleMat);
      padStrap.rotation.x = Math.PI / 2;
      kneeGroup.add(padStrap);

      const calf = new THREE.Mesh(calfGeo, pantsMat);
      calf.scale.set(1.06, 1.0, 0.96);
      calf.position.set(-0.08, 0, 0); calf.castShadow = true; kneeGroup.add(calf);

      // Sculpted Laced Tactical Combat Boot (padded cuff + contoured vamp + lugged outsole)
      const bootCuff = new THREE.Mesh(new THREE.CylinderGeometry(1.56, 1.72, 2.6, 14), bootMat);
      bootCuff.position.set(0.05, -6.35, 0); bootCuff.castShadow = true; kneeGroup.add(bootCuff);

      const bootVamp = new THREE.Mesh(new THREE.SphereGeometry(1.78, 14, 10), bootMat);
      bootVamp.scale.set(1.96, 0.62, 0.86);
      bootVamp.position.set(1.55, -7.42, 0); bootVamp.castShadow = true; kneeGroup.add(bootVamp);

      const bootSole = new THREE.Mesh(new THREE.CylinderGeometry(1.48, 1.56, 0.62, 14), soleMat);
      bootSole.scale.set(2.25, 1.0, 0.96);
      bootSole.position.set(1.40, -7.90, 0);
      kneeGroup.add(bootSole);

      return { leg, kneeGroup };
    }

    const leftLegRig = makeLeg(-2.85, false);
    const rightLegRig = makeLeg(2.85, true);
    bodyRoot.add(leftLegRig.leg);
    bodyRoot.add(rightLegRig.leg);

    // Sculpted Athletic Upper Body (LatheGeometry V-Taper Torso + Beveled Crye JPC Plate Carrier + Rounded Pack!)
    const upper = new THREE.Group();
    upper.position.y = 15.8;
    bodyRoot.add(upper);

    // Sculpted pelvis & glutes (natural athletic silhouette from behind in TPP!)
    const pelvis = new THREE.Mesh(new THREE.SphereGeometry(4.15, 16, 12), pantsMat);
    pelvis.scale.set(0.84, 0.62, 1.24);
    pelvis.position.set(-0.15, 0.85, 0); upper.add(pelvis);

    // Contoured Shooter's Battle Belt + Metallic Buckle + Rounded Rear Dump Pouch & IFAK
    const belt = new THREE.Mesh(new THREE.CylinderGeometry(4.25, 4.38, 1.55, 18), soleMat);
    belt.scale.set(0.84, 1.0, 1.22);
    belt.position.set(0, 2.25, 0); upper.add(belt);
    const buckle = new THREE.Mesh(new THREE.BoxGeometry(0.55, 1.32, 1.75), steelMat);
    buckle.position.set(3.65, 2.25, 0); upper.add(buckle);
    const dumpPouch = new THREE.Mesh(makeBeveledPack(2.8, 2.7, 1.15, 0.55, 0.25), packMat);
    dumpPouch.position.set(-3.85, 1.65, -1.65); upper.add(dumpPouch);
    const ifakPouch = new THREE.Mesh(makeBeveledPack(2.3, 2.3, 1.05, 0.50, 0.22), vestMat);
    ifakPouch.position.set(-3.85, 1.80, 1.75); upper.add(ifakPouch);

    // Organic V-Tapered Athletic Torso (trim waist -> muscular lats & pecs -> sloped trapezius into neck!)
    const torsoGeo = makeOrganicLathe([
      [3.70, 1.6], [3.48, 3.8], [4.15, 6.8], [4.98, 10.6], [4.86, 12.6], [3.62, 13.8], [2.25, 14.8]
    ], 18);
    const torso = new THREE.Mesh(torsoGeo, camoMat);
    torso.scale.set(0.76, 1.0, 1.24);
    torso.castShadow = true;
    upper.add(torso);

    // Authentic Beveled Hexagonal Crye JPC SAPI Front & Back Ballistic Plates!
    const sapiGeo = makeBeveledSapiPlate(7.2, 8.4, 1.15);
    const frontPlate = new THREE.Mesh(sapiGeo, vestMat);
    frontPlate.position.set(3.25, 8.75, 0); frontPlate.castShadow = true; upper.add(frontPlate);
    const backPlate = new THREE.Mesh(sapiGeo, vestMat);
    backPlate.position.set(-3.22, 8.80, 0); backPlate.castShadow = true; upper.add(backPlate);

    const cummerbund = new THREE.Mesh(new THREE.CylinderGeometry(4.45, 4.25, 4.1, 18), vestMat);
    cummerbund.scale.set(0.84, 1.0, 1.19);
    cummerbund.position.set(0, 6.2, 0); upper.add(cummerbund);

    // Contoured Padded Shoulder Straps + Rear Drag Handle
    for (const side of [-1, 1]) {
      const strap = new THREE.Mesh(makeBeveledPack(1.85, 0.85, 5.2, 0.35, 0.20), vestMat);
      strap.rotation.y = Math.PI / 2;
      strap.position.set(0.05, 13.45, side * 3.05);
      upper.add(strap);
    }
    const dragHandle = new THREE.Mesh(new THREE.TorusGeometry(1.15, 0.22, 6, 14, Math.PI), soleMat);
    dragHandle.rotation.y = Math.PI / 2;
    dragHandle.position.set(-4.10, 12.15, 0); upper.add(dragHandle);

    // 3 Contoured Front Rifle Mag Pouches + Chest PTT Radio Mic
    for (let pz = -2.35; pz <= 2.35; pz += 2.35) {
      const pouch = new THREE.Mesh(makeBeveledPack(1.65, 3.3, 0.95, 0.35, 0.20), packMat);
      pouch.position.set(4.45, 6.25, pz);
      upper.add(pouch);
    }
    const ptt = new THREE.Mesh(new THREE.BoxGeometry(0.85, 1.35, 0.95), soleMat);
    ptt.position.set(4.15, 11.2, -2.45); upper.add(ptt);

    // Sleek Rounded Contoured Tactical Assault Hydration Pack (smooth silhouette from behind in TPP!)
    const packMain = new THREE.Mesh(makeBeveledPack(5.6, 7.4, 1.85, 1.35, 0.62), packMat);
    packMain.position.set(-4.85, 8.85, 0); packMain.castShadow = true; upper.add(packMain);
    // Horizontal compression straps + metallic buckles on pack
    for (const sy of [7.1, 10.4]) {
      const cStrap = new THREE.Mesh(new THREE.BoxGeometry(2.85, 0.48, 6.35), soleMat);
      cStrap.position.set(-4.90, sy, 0); upper.add(cStrap);
      const cBuckle = new THREE.Mesh(new THREE.BoxGeometry(0.42, 0.65, 0.85), steelMat);
      cBuckle.position.set(-6.35, sy, 0); upper.add(cBuckle);
    }
    const packPocket = new THREE.Mesh(makeBeveledPack(4.5, 2.5, 0.85, 0.8, 0.35), vestMat);
    packPocket.position.set(-5.72, 6.55, 0); upper.add(packPocket);
    // Compact PRC-152 Tactical Radio + Flexible Whip Antenna
    const radioUnit = new THREE.Mesh(makeBeveledPack(1.15, 2.8, 0.95, 0.25, 0.14), soleMat);
    radioUnit.position.set(-4.30, 10.4, -3.45); upper.add(radioUnit);
    const ant = new THREE.Mesh(new THREE.CylinderGeometry(0.14, 0.24, 13.0, 6), soleMat);
    ant.position.set(-4.55, 18.2, -3.45); upper.add(ant);

    // Articulated Arms & Rifle Group (pivoted cleanly at shoulder height (0.2, 12.4, 0) for sprint/recoil/prone!)
    const armsGroup = new THREE.Group();
    armsGroup.position.set(0.2, 12.4, 0);
    upper.add(armsGroup);
    const armsInner = new THREE.Group();
    armsInner.position.set(-0.2, -12.4, 0);
    armsGroup.add(armsInner);

    // Right Trigger Arm
    const rSh = [0.2, 12.5, 5.85];
    const rEl = [2.8, 7.6, 5.55];
    const rWr = [7.4, 8.2, 2.35];
    const rShoulder = new THREE.Mesh(new THREE.SphereGeometry(2.15, 14, 12), camoMat);
    rShoulder.scale.set(1.02, 1.05, 0.96);
    rShoulder.position.set(rSh[0], rSh[1], rSh[2]); rShoulder.castShadow = true; armsInner.add(rShoulder);
    const rPatch = new THREE.Mesh(new THREE.BoxGeometry(1.65, 1.05, 0.30), squadMat);
    rPatch.position.set(1.25, 10.5, 7.35); armsInner.add(rPatch);
    addLimbSegment(armsInner, rSh, rEl, 1.72, 1.40, camoMat, true);
    const rElbow = new THREE.Mesh(new THREE.SphereGeometry(1.42, 10, 8), vestMat);
    rElbow.position.set(rEl[0], rEl[1], rEl[2]); armsInner.add(rElbow);
    addLimbSegment(armsInner, rEl, rWr, 1.40, 1.12, camoMat, true);
    const rHand = new THREE.Mesh(new THREE.SphereGeometry(1.28, 10, 8), gloveMat);
    rHand.scale.set(1.18, 0.88, 0.90);
    rHand.position.set(rWr[0] + 0.5, rWr[1] + 0.1, rWr[2] - 0.1); armsInner.add(rHand);

    // Left Support Arm (reaching cleanly across under rifle handguard!)
    const lSh = [0.2, 12.5, -5.85];
    const lEl = [4.5, 7.5, -4.25];
    const lWr = [12.3, 8.4, 1.35];
    const lShoulder = new THREE.Mesh(new THREE.SphereGeometry(2.15, 14, 12), camoMat);
    lShoulder.scale.set(1.02, 1.05, 0.96);
    lShoulder.position.set(lSh[0], lSh[1], lSh[2]); lShoulder.castShadow = true; armsInner.add(lShoulder);
    const lPatch = new THREE.Mesh(new THREE.BoxGeometry(1.65, 1.05, 0.30), squadMat);
    lPatch.position.set(1.25, 10.5, -7.35); armsInner.add(lPatch);
    addLimbSegment(armsInner, lSh, lEl, 1.72, 1.40, camoMat, true);
    const lElbow = new THREE.Mesh(new THREE.SphereGeometry(1.42, 10, 8), vestMat);
    lElbow.position.set(lEl[0], lEl[1], lEl[2]); armsInner.add(lElbow);
    addLimbSegment(armsInner, lEl, lWr, 1.38, 1.10, camoMat, true);
    const lHand = new THREE.Mesh(new THREE.SphereGeometry(1.26, 10, 8), gloveMat);
    lHand.scale.set(1.20, 0.88, 0.92);
    lHand.position.set(lWr[0] + 0.6, lWr[1] + 0.2, lWr[2] + 0.35); armsInner.add(lHand);

    // Detailed Tactical Rifle Held Naturally Against Right Shoulder (+X forward) + 3D Barrel Muzzle Flash!
    const rifle = new THREE.Group();
    rifle.position.set(8.2, 9.25, 2.10);
    addPart(rifle, new THREE.BoxGeometry(6.6, 1.75, 1.10), tanAccentMat, -4.1, -0.22, 0); // Collapsible Buttstock
    addPart(rifle, new THREE.BoxGeometry(8.2, 2.05, 1.30), gunMat, 2.5, 0.15, 0); // Upper/Lower Receiver
    addPart(rifle, new THREE.BoxGeometry(6.8, 1.55, 1.20), tanAccentMat, 9.2, 0.15, 0); // M-LOK Handguard
    addPart(rifle, new THREE.CylinderGeometry(0.34, 0.40, 8.6, 10), steelMat, 15.6, 0.30, 0, 0, 0, Math.PI / 2); // Barrel
    addPart(rifle, new THREE.CylinderGeometry(0.54, 0.48, 1.6, 8), gunMat, 20.1, 0.30, 0, 0, 0, Math.PI / 2); // Muzzle brake
    addPart(rifle, new THREE.BoxGeometry(1.20, 2.5, 0.90), soleMat, -0.2, -1.62, 0, 0, 0, -0.24); // Pistol grip
    addPart(rifle, new THREE.BoxGeometry(1.50, 4.1, 1.00), vestMat, 4.3, -2.30, 0, 0, 0, 0.22); // Curved Mag
    addPart(rifle, new THREE.CylinderGeometry(0.60, 0.50, 4.8, 10), gunMat, 2.2, 1.72, 0, 0, 0, Math.PI / 2); // Optic Scope

    // 3D Fiery Additive Starburst Muzzle Flash (looks authentic from every angle in TPP & on enemies!)
    const flashOuterMat = new THREE.MeshBasicMaterial({
      color: 0xff8c1a, transparent: true, opacity: 0.85,
      blending: THREE.AdditiveBlending, depthWrite: false, side: THREE.DoubleSide
    });
    const flashCoreMat = new THREE.MeshBasicMaterial({
      color: 0xfff6cc, transparent: true, opacity: 0.95,
      blending: THREE.AdditiveBlending, depthWrite: false, side: THREE.DoubleSide
    });
    const muzzleFlash3d = new THREE.Group();
    muzzleFlash3d.position.set(21.4, 0.30, 0);
    for (let r = 0; r < 3; r++) {
      const plane = new THREE.Mesh(new THREE.PlaneGeometry(7.2, 3.0), flashOuterMat);
      plane.position.x = 3.2;
      plane.rotation.x = r * (Math.PI / 3);
      muzzleFlash3d.add(plane);
    }
    const frontStar = new THREE.Mesh(new THREE.CircleGeometry(2.4, 6), flashCoreMat);
    frontStar.rotation.y = Math.PI / 2;
    frontStar.position.x = 1.2;
    muzzleFlash3d.add(frontStar);
    const coreFlash = new THREE.Mesh(new THREE.SphereGeometry(1.15, 8, 6), flashCoreMat);
    muzzleFlash3d.add(coreFlash);
    muzzleFlash3d.visible = false;
    rifle.add(muzzleFlash3d);

    rifle.castShadow = true;
    armsInner.add(rifle);

    // Articulated Head Group (pivoted at exact neck base (0.2, 14.5, 0) for prone look-ahead & hit-flinch!)
    const headGroup = new THREE.Group();
    headGroup.position.set(0.2, 14.5, 0);
    upper.add(headGroup);
    const headInner = new THREE.Group();
    headInner.position.set(-0.2, -14.5, 0);
    headGroup.add(headInner);

    // Full-Face Charcoal Balaclava Mask Showing Realistic Intense Spec-Ops Eyes Only!
    const neck = new THREE.Mesh(new THREE.CylinderGeometry(1.90, 2.32, 3.6, 12), maskMat);
    neck.position.set(0.2, 15.3, 0); headInner.add(neck);

    const head = new THREE.Mesh(new THREE.SphereGeometry(3.60, 20, 16), maskMat);
    head.scale.set(1.04, 1.15, 0.94);
    head.position.set(0.3, 19.1, 0); head.castShadow = true; headInner.add(head);

    const noseBridge = new THREE.Mesh(new THREE.ConeGeometry(0.66, 1.44, 8), maskMat);
    noseBridge.rotation.z = -Math.PI * 0.42;
    noseBridge.position.set(3.92, 18.62, 0); headInner.add(noseBridge);

    // Narrow curved eye-slit opening revealing warm skin around the eyes
    const eyeSlit = new THREE.Mesh(
      new THREE.CylinderGeometry(3.68, 3.68, 1.54, 20, 1, true, Math.PI * 0.5 - 0.56, 1.12),
      skinMat
    );
    eyeSlit.position.set(0.36, 19.62, 0); headInner.add(eyeSlit);

    const slitTrimTop = new THREE.Mesh(
      new THREE.CylinderGeometry(3.76, 3.76, 0.26, 18, 1, true, Math.PI * 0.5 - 0.58, 1.16),
      maskMat
    );
    slitTrimTop.position.set(0.36, 20.38, 0); headInner.add(slitTrimTop);
    const slitTrimBot = slitTrimTop.clone();
    slitTrimBot.position.y = 18.84; headInner.add(slitTrimBot);

    for (const side of [-1, 1]) {
      const ez = side * 1.10;
      const sclera = new THREE.Mesh(new THREE.SphereGeometry(0.56, 12, 10), scleraMat);
      sclera.scale.set(0.48, 0.54, 1.06);
      sclera.position.set(3.92, 19.56, ez); headInner.add(sclera);

      const iris = new THREE.Mesh(new THREE.SphereGeometry(0.32, 10, 8), irisMat);
      iris.scale.set(0.48, 0.84, 0.88);
      iris.position.set(4.10, 19.56, ez); headInner.add(iris);

      const pupil = new THREE.Mesh(new THREE.SphereGeometry(0.15, 8, 8), pupilMat);
      pupil.position.set(4.21, 19.56, ez); headInner.add(pupil);

      const glint = new THREE.Mesh(new THREE.SphereGeometry(0.055, 6, 6), glintMat);
      glint.position.set(4.27, 19.62, ez - 0.06); headInner.add(glint);

      const lid = new THREE.Mesh(new THREE.BoxGeometry(0.26, 0.16, 1.16), browMat);
      lid.position.set(4.02, 19.86, ez);
      headInner.add(lid);

      const brow = new THREE.Mesh(new THREE.BoxGeometry(0.32, 0.24, 1.24), browMat);
      brow.position.set(4.06, 20.08, ez);
      brow.rotation.x = side * 0.18;
      headInner.add(brow);
    }

    // Build Selected Headwear cleanly inside headInner so it rotates with head pitch!
    buildSoldierHeadwear(headInner, effHeadwear, st, vestMat, soleMat, goggleMat, allMaterials);

    const labelEl = document.createElement('div');
    labelEl.className = 'enemy-tag';
    labelEl.innerHTML = `<div class="enemy-name"></div><div class="enemy-hp-bg"><div class="enemy-hp-fill"></div></div>`;
    const nameEl = labelEl.querySelector('.enemy-name');
    nameEl.textContent = name;
    if (labelsLayer) labelsLayer.appendChild(labelEl);

    group.userData = {
      isSkinned: false,
      bodyRoot,
      leftLeg: leftLegRig.leg,
      rightLeg: rightLegRig.leg,
      leftKnee: leftLegRig.kneeGroup,
      rightKnee: rightLegRig.kneeGroup,
      upper, headGroup, armsGroup, rifle, muzzleFlash3d,
      labelEl, nameEl,
      outfitId: effOutfit,
      headwearId: effHeadwear,
      hpFill: labelEl.querySelector('.enemy-hp-fill'),
      sx: 0, sy: 0, sz: 0, sYaw: 0, sPitch: 0, initialized: false,
      stride: 0, moveBlend: 0, crouchLerp: 0, proneLerp: 0, sprintLerp: 0,
      hitFlinch: 0, hitSide: 1, hitZone: 'chest', isHeadHit: false, hitFlash: 0,
      knockX: 0, knockZ: 0,
      shotKick: 0, muzzle3dTimer: 0,
      deadCollapse: 0, deadDir: 1, deadDustDone: false, footDustAccum: 0,
      materials: allMaterials,
      bodyMaterials: [camoMat, pantsMat, vestMat]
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
      if (rayZ >= gZ + bz - 1.2 && rayZ <= gZ + bz + (o.h3d || 42) + 1.2) {
        return false;
      }
    }
    return true;
  }

  // Shared lightweight particle geometries (zero per-shot allocation lag!)
  const fxSphereGeo = new THREE.SphereGeometry(1.15, 6, 5);
  const fxDustGeo = new THREE.SphereGeometry(2.1, 6, 5);
  const fxCasingGeo = new THREE.CylinderGeometry(0.18, 0.18, 1.05, 6);
  const fxDecalGeo = new THREE.CircleGeometry(7.2, 12);
  fxDecalGeo.rotateX(-Math.PI / 2);

  const ZONE_LABELS_AR = {
    head: 'الرأس — قاتلة!',
    chest: 'الصدر',
    stomach: 'البطن',
    arm: 'الذراع',
    leg: 'الساق'
  };

  function spawnDamagePopup(worldX, worldY, worldZ, damage, hitZone) {
    if (!damagePopupsLayer) return;
    const zn = hitZone || 'chest';
    const el = document.createElement('div');
    el.className = `dmg-pop zone-${zn}`;
    const arZone = ZONE_LABELS_AR[zn] || 'إصابة';
    const dmgTxt = damage != null ? `-${damage}` : '';
    el.textContent = zn === 'head' ? `💀 ${dmgTxt} ${arZone}` : `${dmgTxt} ${arZone}`;
    damagePopupsLayer.appendChild(el);
    floatingPopups.push({
      el,
      wx: worldX + (Math.random() - 0.5) * 4,
      wy: (worldY != null ? worldY : 26) + 5,
      wz: worldZ + (Math.random() - 0.5) * 4,
      age: 0,
      dur: zn === 'head' ? 1.25 : 0.92
    });
  }

  function showKillBanner(targetName, hitZone, points) {
    if (!killBannerEl) return;
    const zn = hitZone || 'chest';
    const isHead = zn === 'head';
    const zoneTxt = isHead ? 'إصابة رأس قاتلة!' : (ZONE_LABELS_AR[zn] || 'إصابة');
    const ptsTxt = points ? ` (+${points})` : '';
    killBannerEl.textContent = isHead
      ? `☠ ${zoneTxt} — ${targetName || 'الخصم'}${ptsTxt}`
      : `✕ تم القضاء على ${targetName || 'الخصم'} — ${zoneTxt}${ptsTxt}`;
    killBannerEl.classList.toggle('headshot', isHead);
    killBannerEl.classList.add('active');
    killBannerTimer = 2.45;
  }

  function spawnBloodDecal(x, z, elevY, scale) {
    if (dynamicEffects.length > 130) return;
    const gy = (elevY != null ? elevY : surfaceHeight(x, z)) + 0.45;
    const s = scale || 1.0;
    const mat = new THREE.MeshBasicMaterial({
      color: 0x5c080e, transparent: true, opacity: 0.72, depthWrite: false
    });
    const m = new THREE.Mesh(fxDecalGeo, mat);
    m.position.set(x, gy, z);
    m.scale.set(s * (0.85 + Math.random() * 0.35), 1, s * (0.85 + Math.random() * 0.35));
    scene.add(m);
    dynamicEffects.push({
      mesh: m, vx: 0, vy: 0, vz: 0, gravity: 0, grow: 0.08, spin: 0,
      age: 0, dur: 7.5, maxOpacity: 0.72
    });
  }

  function spawnImpactBurst(x, z, colorHex, count, elevY, speedScale, sizeScale, gravity, dirAngle) {
    const gy = elevY != null ? elevY : (surfaceHeight(x, z) + 20);
    const mat = new THREE.MeshBasicMaterial({ color: colorHex, transparent: true, opacity: 0.94 });
    const sp = speedScale || 1.0;
    const sc = sizeScale || 1.0;
    const hasDir = typeof dirAngle === 'number';
    const outX = hasDir ? -Math.cos(dirAngle) : 0;
    const outZ = hasDir ? -Math.sin(dirAngle) : 0;
    for (let i = 0; i < count; i++) {
      const m = new THREE.Mesh(fxSphereGeo, mat.clone());
      m.position.set(x, gy, z);
      const rSc = sc * (0.7 + Math.random() * 0.75);
      m.scale.set(rSc, rSc, rSc);
      scene.add(m);
      dynamicEffects.push({
        mesh: m,
        vx: (Math.random() - 0.5) * 95 * sp + outX * (36 + Math.random() * 55) * sp,
        vy: (24 + Math.random() * 76) * sp,
        vz: (Math.random() - 0.5) * 95 * sp + outZ * (36 + Math.random() * 55) * sp,
        gravity: gravity != null ? gravity : 240,
        grow: 0,
        spin: 0,
        age: 0,
        dur: 0.36 + Math.random() * 0.24
      });
    }
  }

  // Visceral unmistakable bullet impact spray: directional crimson mist + blood droplets + armor/helmet sparks!
  function spawnHitReactionFX(x, z, elevY, hitZone, fromAngle) {
    const isHead = hitZone === 'head' || hitZone === true;
    const isChest = hitZone === 'chest' || hitZone === 'stomach';
    const gy = elevY != null ? elevY : (surfaceHeight(x, z) + 24);
    // Expanding blood mist puff right at impact point
    const mistMat = new THREE.MeshBasicMaterial({ color: isHead ? 0xb71c1c : 0x8e0e18, transparent: true, opacity: 0.78 });
    for (let i = 0; i < (isHead ? 5 : 3); i++) {
      const m = new THREE.Mesh(fxDustGeo, mistMat.clone());
      m.position.set(x + (Math.random() - 0.5) * 2.5, gy + (Math.random() - 0.5) * 2.0, z + (Math.random() - 0.5) * 2.5);
      const sc = isHead ? 1.15 : 0.85;
      m.scale.set(sc, sc, sc);
      scene.add(m);
      dynamicEffects.push({
        mesh: m,
        vx: (Math.random() - 0.5) * 35 + (typeof fromAngle === 'number' ? -Math.cos(fromAngle) * 28 : 0),
        vy: 14 + Math.random() * 24,
        vz: (Math.random() - 0.5) * 35 + (typeof fromAngle === 'number' ? -Math.sin(fromAngle) * 28 : 0),
        gravity: 25,
        grow: 3.2,
        spin: 0,
        age: 0,
        dur: 0.44
      });
    }
    // High-velocity crimson spray droplets
    spawnImpactBurst(x, z, 0xb7101e, isHead ? 16 : 11, gy, 1.15, isHead ? 1.45 : 1.25, 290, fromAngle);
    // Bright gold/orange sparks on critical headshot or armored plate impact!
    if (isHead || isChest) {
      spawnImpactBurst(x, z, isHead ? 0xffd54f : 0xff8a3d, isHead ? 10 : 5, gy, 1.55, 0.78, 210, fromAngle);
    }
  }

  // Realistic desert sand/stone dust plume + spark where bullets hit walls or sand!
  function spawnWallDustImpact(x, z, elevY) {
    const gy = elevY != null ? elevY : (surfaceHeight(x, z) + 6);
    const dustMat = new THREE.MeshBasicMaterial({ color: 0xc9b08a, transparent: true, opacity: 0.70 });
    for (let i = 0; i < 6; i++) {
      const m = new THREE.Mesh(fxDustGeo, dustMat.clone());
      m.position.set(x + (Math.random() - 0.5) * 2, gy, z + (Math.random() - 0.5) * 2);
      m.scale.set(0.75, 0.75, 0.75);
      scene.add(m);
      dynamicEffects.push({
        mesh: m,
        vx: (Math.random() - 0.5) * 38,
        vy: 16 + Math.random() * 34,
        vz: (Math.random() - 0.5) * 38,
        gravity: 30,
        grow: 3.4,
        spin: 0,
        age: 0,
        dur: 0.44 + Math.random() * 0.22
      });
    }
    spawnImpactBurst(x, z, 0xffd98a, 4, gy, 1.4, 0.48, 260);
  }

  // Spinning golden brass shell casing ejected to the right of the rifle + subtle gunsmoke wisp!
  function spawnBrassCasing(x, z, elevY, yaw) {
    if (dynamicEffects.length > 120) return;
    const rightX = -Math.sin(yaw);
    const rightZ = Math.cos(yaw);
    const mat = new THREE.MeshStandardMaterial({ color: 0xd9a938, metalness: 0.85, roughness: 0.25, transparent: true, opacity: 0.96 });
    const m = new THREE.Mesh(fxCasingGeo, mat);
    m.position.set(x + rightX * 3.5, elevY, z + rightZ * 3.5);
    scene.add(m);
    dynamicEffects.push({
      mesh: m,
      vx: rightX * (32 + Math.random() * 18) + (Math.random() - 0.5) * 12,
      vy: 34 + Math.random() * 18,
      vz: rightZ * (32 + Math.random() * 18) + (Math.random() - 0.5) * 12,
      gravity: 310,
      grow: 0,
      spin: 18,
      age: 0,
      dur: 0.55
    });
  }

  // Subtle desert sand puff kicked up behind boots while jogging/sprinting or collapsing!
  function spawnFootDust(x, z, elevY, scale) {
    if (dynamicEffects.length > 125) return;
    const gy = (elevY != null ? elevY : surfaceHeight(x, z)) + 1.8;
    const s = scale || 1.0;
    const mat = new THREE.MeshBasicMaterial({ color: 0xcbb38e, transparent: true, opacity: 0.38 });
    const m = new THREE.Mesh(fxDustGeo, mat);
    m.position.set(x + (Math.random() - 0.5) * 4, gy, z + (Math.random() - 0.5) * 4);
    m.scale.set(0.65 * s, 0.45 * s, 0.65 * s);
    scene.add(m);
    dynamicEffects.push({
      mesh: m,
      vx: (Math.random() - 0.5) * 16,
      vy: 8 + Math.random() * 12,
      vz: (Math.random() - 0.5) * 16,
      gravity: 4,
      grow: 2.2 * s,
      spin: 0,
      age: 0,
      dur: 0.42
    });
  }

  function handleEvents(events, listenerX, listenerZ, listenerYaw) {
    if (!events || !events.length) return;
    for (const ev of events) {
      if (ev.t === 'shot') {
        window.DeltaAudio3D.playWeaponShot(ev.w || 'assault', ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        const isLocalShot = (ev.aid && ev.aid === localPlayerId) || ev.an === localPlayerName;
        if (isLocalShot) {
          recoilAmount = ev.w === 'sniper' ? 0.85 : (ev.w === 'shotgun' ? 0.78 : (ev.w === 'assault' ? 0.22 : 0.16));
          muzzleTimer = 0.045;
        }
        // Trigger 3D barrel muzzle flash, TPP arms recoil kick & spinning brass shell casing!
        const shooterMesh = ev.aid ? soldierMap.get(ev.aid) : null;
        if (shooterMesh) {
          const sud = shooterMesh.userData;
          sud.muzzle3dTimer = 0.06;
          sud.shotKick = ev.w === 'sniper' ? 1.0 : (ev.w === 'shotgun' ? 0.92 : 0.56);
          if (ev.w !== 'knife') {
            const casY = ev.z != null ? ev.z : (sud.sy + 24);
            spawnBrassCasing(sud.sx, sud.sz, casY, sud.sYaw);
          }
        }
      } else if (ev.t === 'knife') {
        window.DeltaAudio3D.playKnifeSlash(ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        if ((ev.aid && ev.aid === localPlayerId) || ev.an === localPlayerName) knifeSlashProgress = 1.0;
      } else if (ev.t === 'impact') {
        spawnWallDustImpact(ev.x, ev.y, ev.z);
        if (window.DeltaAudio3D.playBulletRicochet) {
          window.DeltaAudio3D.playBulletRicochet(ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        }
      } else if (ev.t === 'pickup') {
        spawnImpactBurst(ev.x, ev.y, 0xffd54f, 8);
        if (ev.an === localPlayerName) {
          window.DeltaAudio3D.playPickup();
          window.DeltaAudio3D.playRadioBurst('pickup');
        }
      } else if (ev.t === 'hit') {
        const hitZone = ev.zn || (ev.w === 'headshot' ? 'head' : 'chest');
        const isHeadshot = hitZone === 'head' || ev.w === 'headshot';
        spawnHitReactionFX(ev.x, ev.y, ev.z, hitZone, ev.a);
        if (window.DeltaAudio3D.playBulletImpactFlesh) {
          window.DeltaAudio3D.playBulletImpactFlesh(ev.x, ev.y, listenerX, listenerZ, listenerYaw, isHeadshot);
        }

        // Physical 3D zone-specific body stagger, knockback recoil & crimson flash!
        const victimMesh = ev.tid ? soldierMap.get(ev.tid) : null;
        if (victimMesh) {
          const vud = victimMesh.userData;
          vud.hitFlinch = 1.0;
          vud.hitFlash = 1.0;
          vud.hitZone = hitZone;
          vud.isHeadHit = isHeadshot;
          const relA = (typeof ev.a === 'number') ? (ev.a - vud.sYaw) : 0;
          vud.hitSide = Math.sin(relA) >= 0 ? 1 : -1;
          if (typeof ev.a === 'number') {
            const knockMag = isHeadshot ? 5.2 : (hitZone === 'chest' ? 6.0 : (hitZone === 'stomach' ? 4.8 : 3.2));
            vud.knockX = -Math.cos(ev.a) * knockMag;
            vud.knockZ = -Math.sin(ev.a) * knockMag;
          }
        }

        if ((ev.aid && ev.aid === localPlayerId) || ev.an === localPlayerName) {
          hitmarkerTimer = isHeadshot ? 0.42 : 0.28;
          if (hitmarkerEl) hitmarkerEl.classList.toggle('headshot', isHeadshot);
          window.DeltaAudio3D.playHitMarker(isHeadshot);
          spawnDamagePopup(ev.x, ev.z, ev.y, ev.dmg, hitZone);
        }
        if ((ev.tid && ev.tid === localPlayerId) || ev.tn === localPlayerName) {
          damageFlash = Math.min(1.0, damageFlash + 0.92);
          camFlinch = 1.0;
          const sideSign = (typeof ev.a === 'number' && Math.sin(ev.a - localYaw) >= 0) ? 1 : -1;
          camFlinchRoll = sideSign * (isHeadshot ? 0.11 : 0.082);
          camFlinchYaw = -sideSign * 0.032;
          camFlinchPitch = isHeadshot ? 0.085 : 0.055;
          if (typeof ev.a === 'number') {
            hitDirWorldAngle = ev.a;
            hitDirTimer = 1.55;
          }
          window.DeltaAudio3D.playDamageHit();
        }
      } else if (ev.t === 'kill') {
        const hitZone = ev.zn || (ev.w === 'headshot' ? 'head' : 'chest');
        const isHeadshot = hitZone === 'head' || ev.w === 'headshot';
        spawnHitReactionFX(ev.x, ev.y, ev.z, 'head', ev.a);
        const gy = surfaceHeight(ev.x, ev.y);
        spawnBloodDecal(ev.x, ev.y, gy, isHeadshot ? 1.45 : 1.15);
        spawnFootDust(ev.x, ev.y, gy, 2.5);
        const deadMesh = ev.tid ? soldierMap.get(ev.tid) : null;
        if (deadMesh) {
          const dud = deadMesh.userData;
          dud.deadCollapse = 0.02;
          dud.deadDustDone = false;
          // Fall backward when shot from front, pitch forward when shot from behind!
          const relA = (typeof ev.a === 'number') ? (ev.a - dud.sYaw) : 0;
          dud.deadDir = Math.cos(relA) >= -0.15 ? 1 : -1;
          dud.hitFlash = 1.0;
        }
        if ((ev.aid && ev.aid === localPlayerId) || ev.an === localPlayerName) {
          window.DeltaAudio3D.playKillConfirm(isHeadshot);
          showKillBanner(ev.tn, hitZone, ev.pt);
        }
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
        const distM = Math.round(Math.hypot(waypointTarget.x - localP.x, waypointTarget.y - localP.y) * 0.1);
        waypointHud.style.display = 'inline';
        waypointHud.textContent = `★ ${distM}m`;
      } else {
        waypointHud.style.display = 'none';
      }
    }
    if (telemetryHud && settings.showTelemetry && localP && mapData) {
      const distHqM = Math.round(Math.hypot(localP.x - mapData.width * 0.5, localP.y - mapData.height * 0.5) * 0.1);
      telemetryHud.textContent = `${currentFps} FPS | ${distHqM}m HQ`;
    }
  }

  // Player-Centered Circular Local Tactical Radar (shows crisp local 3200-unit radius anywhere in the 20km world!)
  function renderRadar(localP, visibleEnemies) {
    if (!radarCtx || !mapData || !localP) return;
    const w = radarCanvas.width, h = radarCanvas.height;
    const rCenter = w * 0.5;
    const viewRange = 1800; // 1800-unit radius around player
    const scale = rCenter / viewRange;

    radarCtx.clearRect(0, 0, w, h);
    radarCtx.save();
    radarCtx.beginPath();
    radarCtx.arc(rCenter, rCenter, rCenter, 0, Math.PI * 2);
    radarCtx.clip();

    radarCtx.fillStyle = 'rgba(10, 17, 13, 0.84)';
    radarCtx.fillRect(0, 0, w, h);

    // Subtle range rings
    radarCtx.strokeStyle = 'rgba(105, 240, 174, 0.16)';
    radarCtx.lineWidth = 1;
    radarCtx.beginPath();
    radarCtx.arc(rCenter, rCenter, rCenter * 0.5, 0, Math.PI * 2);
    radarCtx.stroke();

    for (const obs of mapData.obstacles) {
      if (obs.t === 'roof' || obs.t === 'signboard') continue;
      const dx = (obs.x - localP.x) * scale;
      const dy = (obs.y - localP.y) * scale;
      const ow = Math.max(1.8, obs.w * scale);
      const oh = Math.max(1.8, obs.h * scale);
      if (dx + ow < -rCenter || dx > rCenter || dy + oh < -rCenter || dy > rCenter) continue;

      if (obs.t === 'bush' || obs.t === 'tree') radarCtx.fillStyle = 'rgba(65,150,65,0.75)';
      else if (obs.t === 'trench') radarCtx.fillStyle = 'rgba(120,90,55,0.7)';
      else if (obs.t === 'platform' || obs.t === 'ramp') radarCtx.fillStyle = 'rgba(125,185,220,0.68)';
      else radarCtx.fillStyle = 'rgba(175,170,155,0.72)';
      radarCtx.fillRect(rCenter + dx, rCenter + dy, ow, oh);
    }

    for (const pk of latestPickups) {
      const px = rCenter + (pk.x - localP.x) * scale;
      const py = rCenter + (pk.y - localP.y) * scale;
      if (Math.hypot(px - rCenter, py - rCenter) > rCenter - 3) continue;
      radarCtx.fillStyle = pk.t === 'medkit' ? '#4caf50' : (pk.t === 'armor' ? '#29b6f6' : '#ffd54f');
      radarCtx.beginPath(); radarCtx.arc(px, py, 2.2, 0, Math.PI * 2); radarCtx.fill();
    }

    if (waypointTarget) {
      const wx = rCenter + (waypointTarget.x - localP.x) * scale;
      const wy = rCenter + (waypointTarget.y - localP.y) * scale;
      const dist = Math.hypot(wx - rCenter, wy - rCenter);
      const clampR = Math.min(dist, rCenter - 5);
      const ang = Math.atan2(wy - rCenter, wx - rCenter);
      radarCtx.strokeStyle = '#ffd54f';
      radarCtx.lineWidth = 1.8;
      radarCtx.beginPath();
      radarCtx.arc(rCenter + Math.cos(ang) * clampR, rCenter + Math.sin(ang) * clampR, 4, 0, Math.PI * 2);
      radarCtx.stroke();
    }

    for (const e of visibleEnemies) {
      const ex = rCenter + (e.x - localP.x) * scale;
      const ey = rCenter + (e.y - localP.y) * scale;
      if (Math.hypot(ex - rCenter, ey - rCenter) > rCenter - 3) continue;
      radarCtx.fillStyle = '#ff5252';
      radarCtx.beginPath(); radarCtx.arc(ex, ey, 3.0, 0, Math.PI * 2); radarCtx.fill();
    }

    // Player FOV cone & center dot
    radarCtx.strokeStyle = 'rgba(105, 240, 174, 0.55)';
    radarCtx.lineWidth = 1.4;
    radarCtx.beginPath();
    radarCtx.moveTo(rCenter, rCenter); radarCtx.lineTo(rCenter + Math.cos(localYaw - 0.5) * 20, rCenter + Math.sin(localYaw - 0.5) * 20);
    radarCtx.moveTo(rCenter, rCenter); radarCtx.lineTo(rCenter + Math.cos(localYaw + 0.5) * 20, rCenter + Math.sin(localYaw + 0.5) * 20);
    radarCtx.stroke();

    radarCtx.fillStyle = '#69f0ae';
    radarCtx.beginPath(); radarCtx.arc(rCenter, rCenter, 3.6, 0, Math.PI * 2); radarCtx.fill();
    radarCtx.restore();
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
    const dt = Math.min(0.05, Math.max(0.001, (now - lastFrameTime) / 1000));
    lastFrameTime = now;

    // Live FPS calculation
    fpsFrames++;
    fpsAccum += dt;
    if (fpsAccum >= 0.5) {
      currentFps = Math.round(fpsFrames / fpsAccum);
      fpsFrames = 0;
      fpsAccum = 0;
    }

    if (!renderer || !scene || !mapData) return;
    const tSec = now * 0.001;

    // Gentle organic wind sway on foliage
    for (const b of bushes) b.rotation.z = Math.sin(tSec * 1.4 + b.userData.phase) * 0.020;
    for (const tr of trees) {
      if (tr.userData.crown) {
        tr.userData.crown.rotation.z = Math.sin(tSec * 1.0 + tr.userData.phase) * 0.018;
      }
    }
    if (dustParticles) {
      const arr = dustParticles.geometry.attributes.position.array;
      const isSnow = mapData && mapData.id === 'snow_fortress';
      for (let i = 0; i < arr.length; i += 3) {
        if (isSnow) {
          arr[i] += dt * (7 + Math.sin(tSec * 1.1 + i) * 3.5);
          arr[i + 1] -= dt * 28;
          arr[i + 2] += dt * 4;
          if (arr[i + 1] < Math.max(4, smoothCamY - 20)) arr[i + 1] = smoothCamY + 240 + (i % 60);
        } else {
          arr[i] += dt * 11;
        }
        if (arr[i] > smoothCamX + 2200) arr[i] = smoothCamX - 2200;
        else if (arr[i] < smoothCamX - 2200) arr[i] = smoothCamX + 2200;
        if (arr[i + 2] > smoothCamZ + 2200) arr[i + 2] = smoothCamZ - 2200;
        else if (arr[i + 2] < smoothCamZ - 2200) arr[i + 2] = smoothCamZ + 2200;
      }
      dustParticles.geometry.attributes.position.needsUpdate = true;
    }

    // Grounded realistic supply pickups (gentle slow spin on ground, zero flashing beams!)
    const seenPickups = new Set();
    for (const pk of latestPickups) {
      seenPickups.add(pk.id);
      let m = pickupMeshes.get(pk.id);
      if (!m) {
        m = createPickupMesh(pk.t);
        pickupMeshes.set(pk.id, m);
      }
      const gy = surfaceHeight(pk.x, pk.y);
      m.position.set(pk.x, gy, pk.y);
      m.rotation.y = tSec * 0.65 + pk.id;
    }
    for (const [id, m] of pickupMeshes.entries()) {
      if (!seenPickups.has(id)) { scene.remove(m); pickupMeshes.delete(id); }
    }
    if (waypointBeacon) waypointBeacon.rotation.y = tSec * 1.2;

    // Cinema-Steady Camera Tracking (Critically damped, ZERO dizzy roll, ZERO wild bob!)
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
      const targetEyeH = localStance === 2 ? 8.5 : (localStance === 1 ? 22.5 : 32.5);
      isSprinting = !!camTarget.sp && localStance === 0;

      if (!camInitialized || Math.hypot(camTarget.x - smoothCamX, camTarget.y - smoothCamZ) > 260) {
        smoothCamX = camTarget.x;
        smoothCamZ = camTarget.y;
        smoothCamY = targetGroundY;
        smoothEyeH = targetEyeH;
        camInitialized = true;
      } else {
        const smoothK = 1 - Math.exp(-13.0 * dt);
        const prevX = smoothCamX, prevZ = smoothCamZ;
        smoothCamX += (camTarget.x - smoothCamX) * smoothK;
        smoothCamZ += (camTarget.y - smoothCamZ) * smoothK;
        smoothCamY += (targetGroundY - smoothCamY) * (1 - Math.exp(-11.0 * dt));
        smoothEyeH += (targetEyeH - smoothEyeH) * (1 - Math.exp(-9.0 * dt));

        if (localP && localP.al) {
          const moved = Math.hypot(smoothCamX - prevX, smoothCamZ - prevZ);
          speedMoved = moved / dt;
          if (moved > 0.08) {
            window.DeltaAudio3D.updateFootsteps(moved, localStance, isSprinting);
            walkBobPhase += moved * (isSprinting ? 0.14 : 0.10);
          }
          if (localP.hp < prevLocalHp) {
            damageFlash = Math.min(1.0, damageFlash + 0.55);
            if (localP.hp <= 35 && prevLocalHp > 35) window.DeltaAudio3D.playRadioBurst('lowhp');
          }
          prevLocalHp = localP.hp;
        }
      }

      // Texel-Snapped Dynamic Sun Shadow Box following the player across all 20,000x20,000 units!
      if (sunLight && sunLight.castShadow) {
        const snapX = Math.round(smoothCamX / 24) * 24;
        const snapZ = Math.round(smoothCamZ / 24) * 24;
        if (snapX !== lastShadowSnapX || snapZ !== lastShadowSnapZ) {
          lastShadowSnapX = snapX;
          lastShadowSnapZ = snapZ;
          sunLight.target.position.set(snapX, smoothCamY, snapZ);
          sunLight.position.set(snapX + 1400, smoothCamY + 1450, snapZ - 1100);
          sunLight.target.updateMatrixWorld();
        }
      }

      // Cinema-steady optional gentle bob (OFF by default for razor-sharp focus!)
      const bobY = (settings.cameraBob && !isScoped && localP && localP.al && speedMoved > 12)
        ? Math.sin(walkBobPhase) * (isSprinting ? 0.45 : 0.22)
        : 0;

      // Zero breath sway when crouched, prone, or holding breath; ultra-tight standing sniper breath only
      const breathMult = (isScoped && currentWeapon === 'sniper' && !steadyBreath && localStance === 0)
        ? 0.00055
        : 0;
      const breathYaw = Math.sin(tSec * 1.65) * breathMult;
      const breathPitch = Math.cos(tSec * 2.15) * breathMult * 0.7;
      const isThirdPerson = (settings.cameraMode === 'tpp' && !isScoped && !isSpectating && !!localP && localP.al);

      // Multi-axis visceral camera hit shake (pitch kick + yaw jolt + damped roll)
      const flinchWave = camFlinch > 0 ? Math.sin(camFlinch * Math.PI) * (0.65 + 0.35 * Math.cos(camFlinch * 26.0)) : 0;
      const camYawKick = flinchWave * camFlinchYaw;
      const camPitchKick = flinchWave * camFlinchPitch;
      const camRollAngle = Math.sin(camFlinch * Math.PI) * camFlinchRoll;

      let activeTppMinT = 1.0;

      if (isSpectating) {
        const yaw = camTarget.a;
        camera.up.set(0, 1, 0);
        camera.position.set(smoothCamX - Math.cos(yaw) * 90, smoothCamY + 78, smoothCamZ - Math.sin(yaw) * 90);
        camera.lookAt(smoothCamX, smoothCamY + 22, smoothCamZ);
        if (weaponRig) weaponRig.visible = false;
      } else if (isThirdPerson) {
        // ZERO-PARALLAX Precision Third-Person Camera:
        // Camera lies STRICTLY along the exact 3D eye-to-bullet ballistic ray (eye - fwd * dist),
        // while the local TPP character is framed over-the-left-of-crosshair -> 100% pinpoint shots at EVERY distance!
        const effYaw = localYaw + breathYaw + camYawKick;
        const pitchR = Math.max(-1.08, Math.min(0.88, localPitch + breathPitch + recoilAmount * 0.022 + camPitchKick));
        const fwdX = Math.cos(effYaw) * Math.cos(pitchR);
        const fwdY = Math.sin(pitchR);
        const fwdZ = Math.sin(effYaw) * Math.cos(pitchR);
        const tppDist = Math.max(55, Math.min(135, Number(settings.tppDistance) || 88));

        const eyeX = smoothCamX;
        const eyeY = smoothCamY + smoothEyeH;
        const eyeZ = smoothCamZ;

        const desX = eyeX - fwdX * tppDist;
        const desY = eyeY - fwdY * tppDist;
        const desZ = eyeZ - fwdZ * tppDist;

        // Prevent TPP camera from clipping behind walls or buildings while staying on the ballistic ray
        let minT = 1.0;
        if (mapData && mapData.obstacles) {
          for (let i = 0; i < mapData.obstacles.length; i++) {
            const o = mapData.obstacles[i];
            if (o.t === 'bush' || o.t === 'trench' || o.t === 'platform' || o.t === 'ramp' || o.t === 'signboard' || o.t === 'tree') continue;
            const hitT = segRectHitFraction(eyeX, eyeZ, desX, desZ, o);
            if (hitT == null || hitT >= minT) continue;
            const hx = eyeX + (desX - eyeX) * hitT;
            const hz = eyeZ + (desZ - eyeZ) * hitT;
            const hy = eyeY + (desY - eyeY) * hitT;
            const gz = terrainHeight(hx, hz);
            const bz = o.bz || 0;
            if (hy >= gz + bz - 3.5 && hy <= gz + bz + (o.h3d || 42) + 3.5) {
              minT = Math.min(minT, Math.max(0.18, hitT - 0.08));
            }
          }
        }
        activeTppMinT = minT;

        const camX = eyeX + (desX - eyeX) * minT;
        const camZ = eyeZ + (desZ - eyeZ) * minT;
        const groundAtCam = surfaceHeight(camX, camZ, smoothCamY);
        const camY = Math.max(groundAtCam + 5.5, eyeY + (desY - eyeY) * minT);

        camera.up.set(Math.sin(camRollAngle), Math.cos(camRollAngle), 0);
        camera.position.set(camX, camY, camZ);
        camera.lookAt(eyeX + fwdX * 1200, eyeY + fwdY * 1200, eyeZ + fwdZ * 1200);
        if (weaponRig) weaponRig.visible = false;
      } else {
        // Classic First-Person Perspective (FPP) or Active Sniper/Red-Dot Scope!
        const scopedScale = isScoped ? 0.35 : 1.0;
        camera.up.set(Math.sin(camRollAngle * scopedScale), Math.cos(camRollAngle * scopedScale), 0);
        camera.position.set(smoothCamX, smoothCamY + smoothEyeH + bobY, smoothCamZ);
        const effYaw = localYaw + breathYaw + camYawKick * scopedScale;
        const pitchR = Math.max(-1.08, Math.min(0.88, localPitch + breathPitch + recoilAmount * 0.028 + camPitchKick * scopedScale));
        camera.lookAt(
          smoothCamX + Math.cos(effYaw) * Math.cos(pitchR) * 100,
          (smoothCamY + smoothEyeH + bobY) + Math.sin(pitchR) * 100,
          smoothCamZ + Math.sin(effYaw) * Math.cos(pitchR) * 100
        );
        if (weaponRig) weaponRig.visible = !isScoped;
      }

      updateCompass(isSpectating ? camTarget.a : localYaw, localP);
      // Persist activeTppMinT for local TPP shoulder framing below
      window._deltaActiveTppMinT = activeTppMinT;
    }

    // Decay camera hit flinch smoothly over ~0.38s
    if (camFlinch > 0) camFlinch = Math.max(0, camFlinch - dt * 2.65);

    // Rock-solid FOV (locked to user's Settings FOV when unscoped; NO dizzy sprint warp!)
    let targetFov = settings.fov;
    if (isScoped) {
      if (currentWeapon === 'sniper') {
        targetFov = sniperZoom >= 20 ? 3.5 : (sniperZoom >= 14 ? 5.2 : (sniperZoom >= 8 ? 9.2 : 17.5));
      } else if (currentWeapon === 'assault') {
        targetFov = 40;
      } else {
        targetFov = 48;
      }
    }
    if (Math.abs(camera.fov - targetFov) > 0.05) {
      camera.fov += (targetFov - camera.fov) * (1 - Math.exp(-16 * dt));
      camera.updateProjectionMatrix();
    }

    // Crisp weapon recoil & stance posture (rendered in dedicated depth-cleared Pass 2!)
    recoilAmount = Math.max(0, recoilAmount - dt * 7.8);
    knifeSlashProgress = Math.max(0, knifeSlashProgress - dt * 5.6);
    muzzleTimer = Math.max(0, muzzleTimer - dt);

    if (weaponRig && weaponRig.visible) {
      const moveSway = (speedMoved > 12) ? 1.0 : 0.0;
      const swayX = Math.sin(walkBobPhase * 0.5) * (isSprinting ? 0.016 : 0.008) * moveSway;
      const swayY = Math.abs(Math.cos(walkBobPhase * 0.5)) * (isSprinting ? -0.012 : -0.005) * moveSway + Math.sin(tSec * 1.8) * 0.002;
      const stanceOffX = isSprinting ? -0.045 : (localStance === 1 ? -0.022 : (localStance === 2 ? -0.032 : 0));
      const stanceOffY = isSprinting ? -0.028 : (localStance === 1 ? 0.010 : (localStance === 2 ? -0.030 : 0));

      weaponRig.position.set(swayX + stanceOffX, swayY + stanceOffY, recoilAmount * 0.11);
      weaponRig.rotation.x = recoilAmount * 0.13 + (isSprinting ? -0.14 : 0);
      weaponRig.rotation.y = isSprinting ? 0.26 : 0;
      weaponRig.rotation.z = localStance === 2 ? 0.14 : (localStance === 1 ? 0.04 : 0);

      const kMesh = weaponMeshes.knife;
      if (kMesh && kMesh.visible) {
        const s = Math.sin(knifeSlashProgress * Math.PI);
        kMesh.position.set(0.28 - s * 0.34, -0.26 + s * 0.06, -0.54 - s * 0.28);
        kMesh.rotation.set(0.15 + s * 0.65, 0.25 + s * 1.15, -0.2 - s * 0.75);
      }

      if (muzzleFlashMesh) {
        muzzleFlashMesh.visible = muzzleTimer > 0 && !isScoped && currentWeapon !== 'knife';
        if (muzzleFlashMesh.visible) {
          const zOff = currentWeapon === 'sniper' ? -2.02 : (currentWeapon === 'pistol' ? -0.88 : -1.48);
          muzzleFlashMesh.position.set(0.28, -0.25, zOff);
          muzzleFlashMesh.rotation.z = Math.random() * Math.PI;
          const sc = (currentWeapon === 'sniper' || currentWeapon === 'shotgun') ? 1.45 : 0.85;
          muzzleFlashMesh.scale.set(sc, sc, sc);
        }
      }
      if (muzzleLight) muzzleLight.intensity = muzzleTimer > 0 ? 3.2 : 0;
    }

    // Exact 3D aim ray matching Dart's ballistic ray (used for live anatomical hit-zone reticle lock!)
    const aimCosP = Math.cos(localPitch);
    const aimDirX = Math.cos(localYaw) * aimCosP;
    const aimDirY = Math.sin(localPitch);
    const aimDirZ = Math.sin(localYaw) * aimCosP;
    const aimOrigX = smoothCamX;
    const aimOrigY = smoothCamY + smoothEyeH;
    const aimOrigZ = smoothCamZ;

    function testAimRayAgainstEnemy(ex, ey, ez, eYaw, eStance) {
      const isP = eStance === 2;
      const isC = eStance === 1;
      const fx = Math.cos(eYaw), fz = Math.sin(eYaw);
      const rx = -fz, rz = fx;
      let bestDist = 9600;
      let bestZone = null;

      // 1. Head sphere (exact match with Dart simulation!)
      const hFwd = isP ? 17.5 : (isC ? 2.2 : 0.0);
      const hcx = ex + fx * hFwd, hcy = ey + (isP ? 9.5 : (isC ? 25.5 : 34.8)), hcz = ez + fz * hFwd;
      const hr = isP ? 5.0 : 4.8;
      const hox = aimOrigX - hcx, hoy = aimOrigY - hcy, hoz = aimOrigZ - hcz;
      const hb = hox * aimDirX + hoy * aimDirY + hoz * aimDirZ;
      const hc = hox * hox + hoy * hoy + hoz * hoz - hr * hr;
      const hDisc = hb * hb - hc;
      if (hDisc >= 0) {
        const t = -hb - Math.sqrt(hDisc);
        if (t > 4 && t < bestDist) { bestDist = t; bestZone = 'head'; }
      }

      // Helper for vertical anatomical cylinder in Three.js Y-up coords
      function checkCyl(cx, cz, r, yMin, yMax, zone) {
        const dx = aimDirX, dz = aimDirZ;
        const a = dx * dx + dz * dz;
        if (a < 1e-6) return;
        const ox = aimOrigX - cx, oz = aimOrigZ - cz;
        const b = 2 * (ox * dx + oz * dz);
        const c = ox * ox + oz * oz - r * r;
        const disc = b * b - 4 * a * c;
        if (disc < 0) return;
        const t = (-b - Math.sqrt(disc)) / (2 * a);
        if (t <= 4 || t >= bestDist) return;
        const hy = aimOrigY + aimDirY * t;
        if (hy >= yMin && hy <= yMax) { bestDist = t; bestZone = zone; }
      }

      const cFwd = isP ? 8.5 : (isC ? 1.2 : 0.0);
      checkCyl(ex + fx * cFwd, ez + fz * cFwd, isP ? 7.4 : 7.6, ey + (isP ? 2.0 : (isC ? 14.5 : 20.5)), ey + (isP ? 11.2 : (isC ? 21.5 : 30.5)), 'chest');
      const sFwd = isP ? -0.5 : 0.0;
      checkCyl(ex + fx * sFwd, ez + fz * sFwd, isP ? 7.0 : 7.2, ey + (isP ? 1.5 : (isC ? 9.2 : 14.0)), ey + (isP ? 10.2 : (isC ? 14.5 : 20.5)), 'stomach');
      const aFwd = isP ? 12.0 : (isC ? 1.5 : 0.0);
      const aLat = isP ? 7.6 : 8.0;
      for (const sd of [-1, 1]) {
        checkCyl(ex + fx * aFwd + rx * aLat * sd, ez + fz * aFwd + rz * aLat * sd, isP ? 3.6 : 3.5, ey + (isP ? 2.0 : (isC ? 12.5 : 17.0)), ey + (isP ? 9.8 : (isC ? 22.0 : 29.5)), 'arm');
      }
      const lFwd = isP ? -11.5 : (isC ? -1.0 : 0.0);
      const lLat = isP ? 3.2 : (isC ? 3.4 : 3.2);
      for (const sd of [-1, 1]) {
        checkCyl(ex + fx * lFwd + rx * lLat * sd, ez + fz * lFwd + rz * lLat * sd, isP ? 4.4 : (isC ? 4.2 : 4.0), ey + (isP ? 0.0 : -0.5), ey + (isP ? 8.2 : (isC ? 9.2 : 14.0)), 'leg');
      }
      return bestZone ? { zone: bestZone, dist: bestDist } : null;
    }

    // Update 3D AAA Skinned Spec-Ops Operators (Realistic Animations, Stances, Zone Hit Reactions & Death Collapse!)
    const seenIds = new Set();
    const visibleEnemies = [];
    const projVec = new THREE.Vector3();
    let crosshairLockedZone = null;
    let scopedTargetRangeM = null;
    const renderLocalInTpp = (settings.cameraMode === 'tpp' && !isScoped && !isSpectating && !!localP && localP.al);
    const tppPullFrac = window._deltaActiveTppMinT != null ? window._deltaActiveTppMinT : 1.0;

    const localEyeZ = localP
      ? (typeof localP.z === 'number' ? localP.z : smoothCamY) + (localP.st === 2 ? 8.5 : (localP.st === 1 ? 22.5 : 32.5))
      : smoothCamY + 32.5;

    for (const p of latestPlayers) {
      seenIds.add(p.id);
      const isLocal = (p.id === localPlayerId);
      if (isLocal && !isSpectating && !renderLocalInTpp) {
        const ex = soldierMap.get(p.id);
        if (ex) { ex.visible = false; ex.userData.labelEl.style.display = 'none'; }
        continue;
      }

      const desiredOutfit = isLocal ? (settings.localOutfit || p.out || 'desert_multicam') : (p.out || 'desert_multicam');
      const desiredHeadwear = isLocal ? (settings.localHeadwear || p.hw || 'red_shemagh') : (p.hw || 'fast_helmet');

      let sMesh = soldierMap.get(p.id);
      const needsUpgradeToSkinned = sMesh && !sMesh.userData.isSkinned && soldierGltfReady;
      if (sMesh && (needsUpgradeToSkinned || sMesh.userData.outfitId !== desiredOutfit || sMesh.userData.headwearId !== desiredHeadwear)) {
        // Hot-swap character model cleanly on GLB load or live outfit/headwear customization!
        const prevUd = sMesh.userData;
        scene.remove(sMesh);
        if (prevUd.labelEl) prevUd.labelEl.remove();
        const rebuilt = createSoldierMesh(p.ci || 0, p.n || 'Soldier', desiredOutfit, desiredHeadwear);
        rebuilt.userData.sx = prevUd.sx;
        rebuilt.userData.sy = prevUd.sy;
        rebuilt.userData.sz = prevUd.sz;
        rebuilt.userData.sYaw = prevUd.sYaw;
        rebuilt.userData.sPitch = prevUd.sPitch || 0;
        rebuilt.userData.initialized = prevUd.initialized;
        rebuilt.userData.stride = prevUd.stride;
        rebuilt.userData.proneLerp = prevUd.proneLerp;
        rebuilt.userData.crouchLerp = prevUd.crouchLerp;
        rebuilt.userData.hitFlinch = prevUd.hitFlinch;
        rebuilt.userData.hitZone = prevUd.hitZone;
        rebuilt.userData.deadCollapse = prevUd.deadCollapse;
        soldierMap.set(p.id, rebuilt);
        sMesh = rebuilt;
      } else if (!sMesh) {
        sMesh = createSoldierMesh(p.ci || 0, p.n || 'Soldier', desiredOutfit, desiredHeadwear);
        soldierMap.set(p.id, sMesh);
      }

      const ud = sMesh.userData;
      if (p.n && ud.nameEl && ud.nameEl.textContent !== p.n) ud.nameEl.textContent = p.n;
      const targetY = typeof p.z === 'number' ? p.z : surfaceHeight(p.x, p.y, ud.sy);

      let frameDist = 0;
      if (isLocal && renderLocalInTpp) {
        ud.sx = smoothCamX;
        ud.sy = smoothCamY;
        ud.sz = smoothCamZ;
        ud.sYaw = localYaw;
        ud.sPitch = localPitch;
        ud.initialized = true;
        frameDist = speedMoved * dt;
      } else if (!ud.initialized || Math.hypot(p.x - ud.sx, p.y - ud.sz) > 240) {
        ud.sx = p.x; ud.sy = targetY; ud.sz = p.y; ud.sYaw = p.a; ud.sPitch = p.p || 0;
        ud.initialized = true;
      } else {
        const lf = 1 - Math.exp(-13.0 * dt);
        const prevX = ud.sx, prevZ = ud.sz;
        ud.sx += (p.x - ud.sx) * lf;
        ud.sy += (targetY - ud.sy) * lf;
        ud.sz += (p.y - ud.sz) * lf;
        let da = p.a - ud.sYaw;
        while (da > Math.PI) da -= Math.PI * 2;
        while (da < -Math.PI) da += Math.PI * 2;
        ud.sYaw += da * lf;
        ud.sPitch += ((p.p || 0) - ud.sPitch) * lf;
        frameDist = Math.hypot(ud.sx - prevX, ud.sz - prevZ);
      }

      // Decay physical knockback recoil smoothly back to authoritative position
      const knockDecay = Math.exp(-9.0 * dt);
      ud.knockX = (ud.knockX || 0) * knockDecay;
      ud.knockZ = (ud.knockZ || 0) * knockDecay;

      // Calibrated realistic human footstep stride (zero frantic cartoon windmilling!)
      const curSpeed = frameDist / Math.max(0.001, dt);
      const targetMoveBlend = (p.al && curSpeed > 8.0) ? Math.min(1.0, curSpeed / 120.0) : 0.0;
      ud.moveBlend += (targetMoveBlend - ud.moveBlend) * (1 - Math.exp(-10.0 * dt));
      if (frameDist > 0.04 && p.al) {
        const strideScale = p.st === 2 ? 0.14 : (p.st === 1 ? 0.13 : 0.112);
        ud.stride += frameDist * strideScale;
        if (p.st === 0 && curSpeed > 85) {
          ud.footDustAccum += frameDist;
          if (ud.footDustAccum >= 38) {
            ud.footDustAccum = 0;
            spawnFootDust(ud.sx, ud.sz, ud.sy, p.sp ? 1.1 : 0.75);
          }
        }
      }

      // Frame local TPP operator visually over the left shoulder so center crosshair is 100% unobstructed & zero-parallax!
      let visX = ud.sx + ud.knockX;
      let visY = ud.sy;
      let visZ = ud.sz + ud.knockZ;
      let visYaw = ud.sYaw;
      if (isLocal && renderLocalInTpp) {
        const rX = -Math.sin(localYaw);
        const rZ = Math.cos(localYaw);
        const sideShift = -11.5 * Math.min(1.0, Math.max(0.25, tppPullFrac));
        visX += rX * sideShift;
        visZ += rZ * sideShift;
        visY -= 2.2 * Math.min(1.0, tppPullFrac);
        // Subtle inward rifle convergence so barrel points cleanly toward crosshair target!
        visYaw = ud.sYaw + 0.045;
      }

      sMesh.position.set(visX, visY, visZ);
      sMesh.rotation.y = -visYaw;

      // Decay hit flinch (~0.45s unmistakable stagger!), crimson hit flash, muzzle flash & recoil
      if (ud.hitFlinch > 0) ud.hitFlinch = Math.max(0, ud.hitFlinch - dt * 2.2);
      if (ud.hitFlash > 0) ud.hitFlash = Math.max(0, ud.hitFlash - dt * 5.5);
      if (ud.shotKick > 0) ud.shotKick = Math.max(0, ud.shotKick - dt * 8.5);
      if (ud.muzzle3dTimer > 0) ud.muzzle3dTimer = Math.max(0, ud.muzzle3dTimer - dt);
      if (ud.muzzleFlash3d) {
        ud.muzzleFlash3d.visible = (ud.muzzle3dTimer > 0 && p.al && p.w !== 'knife');
        if (ud.muzzleFlash3d.visible) {
          ud.muzzleFlash3d.rotation.x = Math.random() * Math.PI * 2;
          const msc = (p.w === 'sniper' || p.w === 'shotgun') ? 1.40 : 0.90;
          ud.muzzleFlash3d.scale.set(msc, msc, msc);
        }
      }

      // Brief unmistakable crimson impact rim pulse on hit soldier's body materials
      if (ud.bodyMaterials) {
        const flashVal = ud.hitFlash > 0 ? ud.hitFlash * 0.72 : 0;
        for (const bm of ud.bodyMaterials) {
          if (bm && bm.emissive) {
            if (flashVal > 0.01) {
              bm.emissive.setRGB(flashVal * 0.75, flashVal * 0.06, flashVal * 0.06);
              bm.emissiveIntensity = 1.0;
            } else if (bm.emissiveIntensity > 0 && !(bm.name || '').toLowerCase().includes('visor')) {
              bm.emissive.setHex(0x000000);
              bm.emissiveIntensity = 0;
            }
          }
        }
      }

      // Multi-stage realistic 2-phase death collapse onto the desert sand!
      if (!p.al) {
        ud.deadCollapse = Math.min(1.0, (ud.deadCollapse || 0) + dt * 2.5);
        const dc = ud.deadCollapse;
        const stage1 = Math.min(1.0, dc / 0.34); // Knees buckle immediately
        const stage2 = Math.max(0.0, (dc - 0.22) / 0.78); // Heavy body collapse onto ground
        const ease2 = stage2 * stage2;
        const fallDir = ud.deadDir || 1;

        if (ud.isSkinned) {
          if (ud.mixer) {
            if (ud.actions.Idle) ud.actions.Idle.setEffectiveWeight(1.0);
            if (ud.actions.Walk) ud.actions.Walk.setEffectiveWeight(0.0);
            if (ud.actions.Run) ud.actions.Run.setEffectiveWeight(0.0);
            ud.mixer.update(dt * 0.15);
          }
          const b = ud.bones;
          ud.bodyRoot.rotation.set(0, 0, fallDir * Math.PI * 0.49 * ease2);
          ud.bodyRoot.position.set(fallDir * -4.0 * ease2, 3.6 + (1.0 - ease2) * (1.0 - stage1 * 0.45) * 2.5, 0);
          if (b.Hips) {
            if (ud.hipsBaseZ == null) ud.hipsBaseZ = b.Hips.position.z;
            b.Hips.position.z = ud.hipsBaseZ - stage1 * 28;
          }
          if (b.Spine1) b.Spine1.rotation.x += fallDir * -0.25 * ease2;
          if (b.Head) b.Head.rotation.x += 0.38 * ease2;
          if (b.LeftUpLeg) b.LeftUpLeg.rotation.x -= 0.55 * stage1;
          if (b.LeftLeg) b.LeftLeg.rotation.x += 1.15 * stage1;
          if (b.RightUpLeg) b.RightUpLeg.rotation.x -= 0.35 * stage1;
          if (b.RightLeg) b.RightLeg.rotation.x += 0.85 * stage1;
          if (b.LeftArm) { b.LeftArm.rotation.x -= 0.5 * ease2; b.LeftArm.rotation.z -= 0.6 * ease2; }
          if (b.RightArm) { b.RightArm.rotation.x -= 0.4 * ease2; b.RightArm.rotation.z += 0.7 * ease2; }
        } else {
          ud.bodyRoot.rotation.z = fallDir * Math.PI * 0.48 * ease2;
          ud.bodyRoot.position.set(0, 3.4 + (1.0 - ease2) * 1.8, 0);
          ud.upper.position.y = 15.8 - stage1 * 3.5;
          ud.upper.rotation.z = fallDir * 0.22 * ease2;
          ud.upper.rotation.y = fallDir * 0.38 * ease2;
          if (ud.headGroup) ud.headGroup.rotation.z = 0.35 * ease2;
          if (ud.armsGroup) ud.armsGroup.rotation.z = -0.45 * ease2;
          ud.leftLeg.rotation.z = 0.45 * stage1;
          ud.rightLeg.rotation.z = -0.22 * stage1;
          if (ud.leftKnee && ud.rightKnee) {
            ud.leftKnee.rotation.z = -1.25 * stage1;
            ud.rightKnee.rotation.z = -0.95 * stage1;
          }
        }

        if (ud.deadCollapse >= 0.82 && !ud.deadDustDone) {
          ud.deadDustDone = true;
          spawnFootDust(ud.sx, ud.sz, ud.sy, 2.4);
        }
        ud.labelEl.style.display = 'none';
        sMesh.visible = true;
        continue;
      } else {
        ud.deadCollapse = 0;
        ud.deadDustDone = false;
      }

      // ALWAYS keep 3D soldier mesh visible so WebGL hardware depth buffer occludes smoothly (ZERO popping!)
      let opacity = 1.0;
      let hasLosForHud = !isLocal;
      const dist = localP ? Math.hypot(p.x - localP.x, p.y - localP.y) : 0;
      if (!isLocal && !isSpectating && localP) {
        const targetEyeZ = targetY + (p.st === 2 ? 9.5 : (p.st === 1 ? 22.5 : 32.0));
        hasLosForHud = hasLineOfSight(localP.x, localP.y, p.x, p.y, localEyeZ, targetEyeZ);
        if (p.hd && !p.rv && dist > 160) {
          opacity = Math.max(0.32, Math.min(1.0, (320 - dist) / 160));
        }
      }

      sMesh.visible = true;
      for (const m of ud.materials) {
        m.transparent = opacity < 0.99;
        m.opacity = opacity;
      }

      // Smooth blends for all 3 tactical stances: Standing (0), Crouching (1), Lying Flat Prone (2)!
      const isProne = p.st === 2;
      const isCrouch = p.st === 1;
      const oppSprint = !!p.sp && !isProne && !isCrouch;
      const kBlend = 1 - Math.exp(-10.5 * dt);
      ud.proneLerp += ((isProne ? 1 : 0) - ud.proneLerp) * kBlend;
      ud.crouchLerp += ((isCrouch ? 1 : 0) - ud.crouchLerp) * kBlend;
      ud.sprintLerp += ((oppSprint && ud.moveBlend > 0.25 ? 1 : 0) - ud.sprintLerp) * kBlend;

      const pl = ud.proneLerp;
      const cl = ud.crouchLerp;
      const sl = ud.sprintLerp;
      const mb = ud.moveBlend;
      const standWeight = Math.max(0, 1 - pl - cl);
      const flinchCurve = ud.hitFlinch > 0 ? Math.sin(ud.hitFlinch * Math.PI) : 0;
      const hitZn = ud.hitZone || 'chest';
      const headFlinchW = (hitZn === 'head') ? flinchCurve : 0;
      const torsoFlinchW = (hitZn === 'chest' || hitZn === 'stomach') ? flinchCurve : flinchCurve * 0.45;
      const armFlinchW = (hitZn === 'arm') ? flinchCurve : 0;
      const legFlinchW = (hitZn === 'leg') ? flinchCurve : 0;
      const clampedPitch = Math.max(-0.75, Math.min(0.65, ud.sPitch || 0));

      if (ud.isSkinned) {
        // --- AAA SKINNED SOLDIER ANIMATION MIXER + PROCEDURAL STANCES, AIMING & ZONE HIT REACTIONS ---
        if (ud.mixer) {
          const idleW = Math.max(0.0, 1.0 - mb * (1.0 - pl * 0.7));
          const walkW = mb * (1.0 - sl) * (1.0 - pl * 0.65);
          const runW = mb * sl * (1.0 - pl);
          const totalW = Math.max(0.001, idleW + walkW + runW);
          if (ud.actions.Idle) ud.actions.Idle.setEffectiveWeight(idleW / totalW);
          if (ud.actions.Walk) ud.actions.Walk.setEffectiveWeight(walkW / totalW);
          if (ud.actions.Run) ud.actions.Run.setEffectiveWeight(runW / totalW);
          const animScale = mb > 0.08 ? Math.max(0.55, Math.min(1.25, curSpeed / 108.0)) : 1.0;
          ud.mixer.update(dt * animScale);
        }

        const b = ud.bones;
        // Root body positioning:
        // - Standing: upright at (0, 0, 0), head center at y ≈ 35.5
        // - Crouching: hips drop -> head center at y ≈ 25.5 (1:1 match with Dart crouch hitbox!)
        // - Prone: pitched completely flat onto the sand at y ≈ 2.6, shifted -15.5 so hips stay centered & head sits at +17.5 fwd, y ≈ 9.5!
        ud.bodyRoot.rotation.set(0, 0, -pl * (Math.PI * 0.50));
        ud.bodyRoot.position.set(
          -pl * 15.5,
          (pl * 2.5) + (-legFlinchW * 3.8),
          0
        );

        if (b.Hips) {
          if (ud.hipsBaseZ == null) ud.hipsBaseZ = b.Hips.position.z;
          b.Hips.position.z = ud.hipsBaseZ - cl * 38.0 - legFlinchW * 16.0;
        }

        // Crouch squat, flat grounded prone legs & leg-hit knee buckle!
        if (b.LeftUpLeg && b.LeftLeg && b.RightUpLeg && b.RightLeg) {
          const crouchThigh = 0.88 * cl;
          const crouchKnee = 1.48 * cl;
          const legBuckleL = legFlinchW * (ud.hitSide < 0 ? 0.65 : 0.25);
          const legBuckleR = legFlinchW * (ud.hitSide >= 0 ? 0.65 : 0.25);
          if (pl > 0.5) {
            // Lie legs flat and straight BEHIND hips along the sand (Mixamo UpLeg rest pose is rotation.x = Math.PI!)
            const crawlL = Math.max(0, Math.sin(ud.stride)) * 0.22 * mb;
            const crawlR = Math.max(0, -Math.sin(ud.stride)) * 0.22 * mb;
            b.LeftUpLeg.rotation.set(Math.PI - 0.06 - crawlL, 0, -0.12);
            b.LeftLeg.rotation.set(0.10 + crawlL * 1.1, 0, 0);
            b.RightUpLeg.rotation.set(Math.PI - 0.06 - crawlR, 0, 0.12);
            b.RightLeg.rotation.set(0.10 + crawlR * 1.1, 0, 0);
          } else {
            b.LeftUpLeg.rotation.x -= (crouchThigh + legBuckleL * 0.55);
            b.LeftLeg.rotation.x += (crouchKnee + legBuckleL * 1.15);
            b.RightUpLeg.rotation.x -= (crouchThigh * 0.72 + legBuckleR * 0.55);
            b.RightLeg.rotation.x += (crouchKnee * 0.85 + legBuckleR * 1.15);
          }
        }

        // Upper spine: crouch forward lean, prone chest prop, aim pitch & unmistakable zone hit stagger!
        const spineCrouchLean = 0.22 * cl;
        const spineProneProp = -0.34 * pl;
        const spineHitSnap = -(torsoFlinchW * 0.48 + headFlinchW * 0.30);
        const spineHitTwist = (torsoFlinchW * 0.52 + armFlinchW * 0.62 + headFlinchW * 0.28) * ud.hitSide;
        if (b.Spine) {
          b.Spine.rotation.x += spineCrouchLean * 0.5 + spineHitSnap * 0.4;
          b.Spine.rotation.y += spineHitTwist * 0.35;
        }
        if (b.Spine1) {
          b.Spine1.rotation.x += spineCrouchLean * 0.5 + spineProneProp * 0.5 + spineHitSnap * 0.6;
          b.Spine1.rotation.y += spineHitTwist * 0.65;
        }
        if (b.Spine2) {
          // Pitch upper torso & attached rifle mount cleanly toward aimPitch!
          b.Spine2.rotation.x += (-clampedPitch * 0.62 * (1 - pl * 0.5)) + spineProneProp * 0.5 + spineHitSnap * 0.4;
        }

        // Head pitch: keeps gaze level in crouch, lifts head up to aim forward in prone, violent snap-back on headshot!
        if (b.Neck) {
          b.Neck.rotation.x += -(spineCrouchLean * 0.45) - (pl * 0.46) - (headFlinchW * 0.38);
        }
        if (b.Head) {
          b.Head.rotation.x += -(spineCrouchLean * 0.45) - (pl * 0.62) - (clampedPitch * 0.30) - (headFlinchW * 0.72 + torsoFlinchW * 0.22);
          b.Head.rotation.y += -spineHitTwist * 0.35 + headFlinchW * ud.hitSide * 0.45;
        }

        // Combat Two-Handed Rifle Aiming Pose on Mixamo Arms (verified world bone axes: Right +X=fwd/+Z=down, Left -X=fwd/+Z=down!)
        const sprintLow = sl * mb;
        const shotClimb = ud.shotKick * 0.16;
        if (b.RightArm && b.RightForeArm) {
          b.RightArm.rotation.set(1.08 - clampedPitch * 0.32 - sprintLow * 0.24 + shotClimb, 0.10, 0.58 + armFlinchW * 0.45);
          b.RightForeArm.rotation.set(0.82, 0.0, 0.25);
        }
        if (b.LeftArm && b.LeftForeArm) {
          b.LeftArm.rotation.set(-1.22 + clampedPitch * 0.32 + sprintLow * 0.20 - shotClimb, -0.15, 0.52 + armFlinchW * 0.45);
          b.LeftForeArm.rotation.set(-0.92, 0.0, 0.15);
        }

        // Align attached Tactical Rifle level straight ahead along exact aim pitch, prone prop & crisp recoil kick!
        if (ud.riflePivot) {
          ud.riflePivot.rotation.z = 0.24 + (pl * 0.78) + (clampedPitch * 0.38) - (sprintLow * 0.26) + shotClimb + (flinchCurve * 0.22);
          ud.riflePivot.rotation.y = 0.12 + (sprintLow * 0.30) + (armFlinchW * ud.hitSide * 0.35);
          ud.riflePivot.position.x = 1.2 - ud.shotKick * 1.15;
        }
      } else {
        // --- PROCEDURAL FALLBACK SOLDIER (aligned 1:1 with stand/crouch/prone hitboxes!) ---
        const breathe = Math.sin(tSec * 2.3 + (p.ci || 0)) * 0.14 * (1 - mb * 0.7);
        const strideBounce = Math.abs(Math.sin(ud.stride)) * (sl * 0.95 + (1 - sl) * 0.45) * mb * standWeight;
        ud.bodyRoot.rotation.z = -pl * (Math.PI * 0.47);
        ud.bodyRoot.position.set(-pl * 15.5, (pl * 5.6) + (-cl * 9.0) + (-legFlinchW * 4.5) + strideBounce, 0);

        ud.upper.position.y = 15.8 + breathe;
        const walkLean = -(0.06 + sl * 0.13) * mb * standWeight;
        const crouchLean = -0.22 * cl;
        const proneChestProp = 0.26 * pl;
        const flinchBack = (torsoFlinchW * 0.52 + headFlinchW * 0.42);
        ud.upper.rotation.z = walkLean + crouchLean + proneChestProp + flinchBack + clampedPitch * 0.35;

        const walkTwist = Math.sin(ud.stride) * (0.07 + sl * 0.05) * mb * (1 - pl);
        const crawlTwist = Math.sin(ud.stride) * 0.18 * mb * pl;
        const flinchTwist = (torsoFlinchW * 0.52 + armFlinchW * 0.60) * ud.hitSide;
        ud.upper.rotation.y = walkTwist + crawlTwist + flinchTwist;

        if (ud.headGroup) {
          const headProneLift = pl * 1.14;
          const headCompensate = -(walkLean + crouchLean) * 0.92;
          const headFlinch = headFlinchW * 0.75 + torsoFlinchW * 0.28;
          ud.headGroup.rotation.z = headProneLift + headCompensate + headFlinch + clampedPitch * 0.30;
          ud.headGroup.rotation.y = -walkTwist * 0.65 - flinchTwist * 0.4;
        }
        if (ud.armsGroup) {
          const sprintDipZ = -sl * 0.22 * mb;
          const sprintCantY = sl * 0.30 * mb;
          const proneArmProp = pl * 1.10;
          const shotClimb = ud.shotKick * 0.18;
          ud.armsGroup.rotation.z = proneArmProp + sprintDipZ + shotClimb + flinchCurve * 0.26 + clampedPitch * 0.45;
          ud.armsGroup.rotation.y = sprintCantY + (Math.sin(ud.stride) * 0.14 * mb * pl);
        }

        const swingAmp = (0.38 + sl * 0.20) * standWeight + 0.26 * cl + 0.18 * pl;
        const lSw = Math.sin(ud.stride) * swingAmp * mb;
        const rSw = -lSw;
        const idleL = 0.08 * standWeight * (1 - mb);
        const idleR = -0.10 * standWeight * (1 - mb);
        ud.leftLeg.rotation.z = lSw * (1 - pl) + idleL + 0.88 * cl + (0.08 + Math.max(0, Math.sin(ud.stride)) * 0.22 * mb) * pl;
        ud.rightLeg.rotation.z = rSw * (1 - pl) + idleR + 0.56 * cl + (0.08 + Math.max(0, -Math.sin(ud.stride)) * 0.22 * mb) * pl;
        ud.leftLeg.rotation.x = -0.13 * pl;
        ud.rightLeg.rotation.x = 0.13 * pl;

        if (ud.leftKnee && ud.rightKnee) {
          const kneeRunAmp = (0.44 + sl * 0.30) * standWeight + 0.25 * cl;
          const lKneeLift = Math.max(0, Math.cos(ud.stride)) * kneeRunAmp * mb;
          const rKneeLift = Math.max(0, -Math.cos(ud.stride)) * kneeRunAmp * mb;
          ud.leftKnee.rotation.z = -(lKneeLift + 0.12 * standWeight + 1.52 * cl + (0.14 + Math.max(0, Math.sin(ud.stride)) * 0.38 * mb) * pl + legFlinchW * 0.85);
          ud.rightKnee.rotation.z = -(rKneeLift + 0.12 * standWeight + 1.32 * cl + (0.14 + Math.max(0, -Math.sin(ud.stride)) * 0.38 * mb) * pl + legFlinchW * 0.65);
        }
      }

      if (ud.rifle) {
        ud.rifle.scale.x = p.w === 'sniper' ? 1.36 : (p.w === 'knife' ? 0.36 : (p.w === 'pistol' ? 0.58 : 1.0));
      }

      if (isLocal) {
        ud.labelEl.style.display = 'none';
        continue;
      }

      if (hasLosForHud) {
        visibleEnemies.push(p);

        // TRUE 3D Ray-vs-Anatomical-Hitbox reticle lock (Gold on Head Kill Point, Red on Body!)
        const rayHit = testAimRayAgainstEnemy(ud.sx, ud.sy, ud.sz, ud.sYaw, p.st || 0);
        if (rayHit) {
          if (rayHit.zone === 'head' || !crosshairLockedZone) {
            crosshairLockedZone = rayHit.zone;
          }
          if (localP) scopedTargetRangeM = Math.round(rayHit.dist * 0.1);
        }

        // Show crisp nameplate only when visible & within realistic spotting range (or scoped!)
        const spotRange = isScoped ? 8500 : 1800;
        if (dist <= spotRange) {
          projVec.set(ud.sx, ud.sy + (isProne ? 18 : (isCrouch ? 34 : 44)), ud.sz);
          projVec.project(camera);
          if (projVec.z < 1.0 && Math.abs(projVec.x) <= 1.04 && Math.abs(projVec.y) <= 1.04) {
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
      } else {
        ud.labelEl.style.display = 'none';
      }
    }

    if (crosshairEl) {
      const isHeadLock = crosshairLockedZone === 'head';
      crosshairEl.classList.toggle('head-lock', isHeadLock);
      crosshairEl.classList.toggle('locked', !!crosshairLockedZone && !isHeadLock);
    }
    if (crosshairZoneHintEl) {
      if (crosshairLockedZone && !isScoped) {
        crosshairZoneHintEl.textContent = crosshairLockedZone === 'head'
          ? '🎯 رأس — إصابة قاتلة'
          : (ZONE_LABELS_AR[crosshairLockedZone] || '');
        crosshairZoneHintEl.style.color = crosshairLockedZone === 'head' ? '#ffd54f' : '#ff6b6b';
        crosshairZoneHintEl.style.opacity = '1';
      } else {
        crosshairZoneHintEl.style.opacity = '0';
      }
    }

    if (isScoped && currentWeapon === 'sniper' && scopeRangeEl) {
      scopeRangeEl.textContent = scopedTargetRangeM != null
        ? (crosshairLockedZone === 'head' ? `HEAD ${scopedTargetRangeM}m` : `TGT ${scopedTargetRangeM}m`)
        : 'RNG ---m';
      scopeRangeEl.style.color = crosshairLockedZone === 'head' ? '#ffd54f' : (scopedTargetRangeM != null ? '#ff5252' : '#ffd54f');
      if (scopeDropEl) {
        if (scopedTargetRangeM != null && scopedTargetRangeM > 70 && settings.trueBallistics) {
          const dropMils = ((scopedTargetRangeM - 70) * 0.012).toFixed(1);
          scopeDropEl.textContent = `DROP +${dropMils} MIL`;
        } else {
          scopeDropEl.textContent = steadyBreath ? 'BREATH STEADY' : 'ZERO 100m';
        }
      }
    }

    for (const [id, mesh] of soldierMap.entries()) {
      if (!seenIds.has(id)) { scene.remove(mesh); mesh.userData.labelEl.remove(); soldierMap.delete(id); }
    }

    // Crisp 3D ballistic tracers
    const seenProj = new Set();
    for (const pr of latestProjectiles) {
      seenProj.add(pr.id);
      let mesh = projectileMeshes.get(pr.id);
      const dx = pr.x - pr.px, dz = pr.y - pr.py;
      const dist = Math.max(12, Math.hypot(dx, dz));
      if (!mesh) {
        const isBig = pr.w === 'sniper' || pr.w === 'shotgun';
        const geo = new THREE.CylinderGeometry(isBig ? 0.45 : 0.28, isBig ? 0.45 : 0.28, 1.0, 6);
        geo.rotateZ(Math.PI / 2);
        const mat = new THREE.MeshBasicMaterial({
          color: pr.w === 'sniper' ? 0xfff8c4 : 0xffcc80,
          transparent: true, opacity: 0.88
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

    // Dynamic physics VFX (blood mist/spray, ground decals, dust plumes, spinning brass casings!)
    for (let i = dynamicEffects.length - 1; i >= 0; i--) {
      const fx = dynamicEffects[i];
      fx.age += dt;
      if (fx.age >= fx.dur) {
        scene.remove(fx.mesh);
        if (fx.mesh.material) fx.mesh.material.dispose();
        dynamicEffects.splice(i, 1);
      } else {
        const gAcc = fx.gravity != null ? fx.gravity : 220;
        fx.vy -= gAcc * dt;
        fx.mesh.position.x += fx.vx * dt;
        fx.mesh.position.y += fx.vy * dt;
        fx.mesh.position.z += fx.vz * dt;
        if (fx.grow) {
          const d = 1 + fx.grow * dt;
          fx.mesh.scale.multiplyScalar(d);
        }
        if (fx.spin) {
          fx.mesh.rotation.x += fx.spin * dt;
          fx.mesh.rotation.z += fx.spin * 0.7 * dt;
        }
        const lifeFrac = 1 - fx.age / fx.dur;
        const maxOp = fx.maxOpacity != null ? fx.maxOpacity : 0.92;
        fx.mesh.material.opacity = Math.max(0, lifeFrac * maxOp);
      }
    }

    // Animate 3D-projected floating Arabic damage & hit-zone popups!
    for (let i = floatingPopups.length - 1; i >= 0; i--) {
      const fp = floatingPopups[i];
      fp.age += dt;
      if (fp.age >= fp.dur) {
        fp.el.remove();
        floatingPopups.splice(i, 1);
        continue;
      }
      const frac = fp.age / fp.dur;
      projVec.set(fp.wx, fp.wy + frac * 16.0, fp.wz);
      projVec.project(camera);
      if (projVec.z < 1.0 && Math.abs(projVec.x) <= 1.05 && Math.abs(projVec.y) <= 1.05) {
        const sx = (projVec.x * 0.5 + 0.5) * window.innerWidth;
        const sy = (-projVec.y * 0.5 + 0.5) * window.innerHeight;
        fp.el.style.display = 'block';
        fp.el.style.transform = `translate(-50%, -50%) translate(${sx.toFixed(1)}px, ${sy.toFixed(1)}px) scale(${(1.12 - frac * 0.16).toFixed(2)})`;
        fp.el.style.opacity = String(Math.max(0, 1.0 - frac * frac));
      } else {
        fp.el.style.display = 'none';
      }
    }

    if (killBannerTimer > 0) {
      killBannerTimer = Math.max(0, killBannerTimer - dt);
      if (killBannerTimer <= 0 && killBannerEl) killBannerEl.classList.remove('active');
    }
    if (hitmarkerTimer > 0) {
      hitmarkerTimer = Math.max(0, hitmarkerTimer - dt);
      if (hitmarkerEl) hitmarkerEl.style.opacity = hitmarkerTimer > 0 ? '1' : '0';
    }
    if (damageFlash > 0) {
      damageFlash = Math.max(0, damageFlash - dt * 1.65);
      if (damageVignette) damageVignette.style.opacity = String(Math.min(0.88, damageFlash * 0.88));
    }
    if (hitDirEl) {
      if (hitDirTimer > 0) {
        hitDirTimer = Math.max(0, hitDirTimer - dt);
        const relDeg = (hitDirWorldAngle - localYaw) * (180 / Math.PI);
        hitDirEl.style.opacity = String(Math.min(1, hitDirTimer * 1.3));
        hitDirEl.style.transform = `rotate(${relDeg.toFixed(1)}deg)`;
      } else {
        hitDirEl.style.opacity = '0';
      }
    }

    renderRadar(localP, visibleEnemies);

    // Lock sky dome cleanly to camera so horizon is infinitely seamless anywhere in the 20km world!
    if (skyDome) {
      skyDome.position.set(camera.position.x, 0, camera.position.z);
    }

    // DUAL-PASS RENDER:
    // Pass 1: World Scene (near=2.5, far=28000 -> crystal-sharp zero-flicker depth!)
    renderer.clear();
    renderer.render(scene, camera);
    // Pass 2: First-Person Weapon Overlay (depth cleared -> NEVER clips into walls/sills!)
    if (weaponRig && weaponRig.visible) {
      renderer.clearDepth();
      renderer.render(weaponScene, weaponCamera);
    }
  }

  window.DeltaEngine3D = {
    initMap(payload) {
      if (!renderer) initRenderer();
      localPlayerId = payload.localPlayerId;
      localPlayerName = payload.localPlayerName || '';
      if (payload.settings) Object.assign(settings, payload.settings);
      camInitialized = false;
      prevLocalHp = 100;
      lastCountdownBeep = -1;
      buildWorld(payload.map);
      applyQualitySettings();
    },

    applySettings(cfg) {
      if (!cfg) return;
      Object.assign(settings, cfg);
      applyQualitySettings();
    },

    setSteadyBreath(active) {
      steadyBreath = !!active;
    },

    setWaypoint(wx, wy) {
      if (waypointBeacon) { scene.remove(waypointBeacon); waypointBeacon = null; }
      if (wx == null || wy == null) { waypointTarget = null; return; }
      waypointTarget = { x: wx, y: wy };
      const gy = surfaceHeight(wx, wy);
      const g = new THREE.Group();
      const beam = new THREE.Mesh(
        new THREE.CylinderGeometry(4, 10, 520, 10, 1, true),
        new THREE.MeshBasicMaterial({ color: 0xffd54f, transparent: true, opacity: 0.28, side: THREE.DoubleSide, depthWrite: false })
      );
      beam.position.y = 260; g.add(beam);
      const diamond = new THREE.Mesh(
        new THREE.OctahedronGeometry(16, 0),
        new THREE.MeshBasicMaterial({ color: 0xffd54f })
      );
      diamond.position.y = 54; g.add(diamond);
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
      handleEvents(snap.events, lp ? lp.x : 10000, lp ? lp.y : 10000, localYaw);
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
      try { if (renderer) renderer.dispose(); } catch (_) {}
    }
  };

  initRenderer();
  rafId = requestAnimationFrame(animate);
})();
