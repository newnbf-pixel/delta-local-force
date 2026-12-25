// Delta Local Force — 3D Open-World Realistic First-Person WebGL Engine (Three.js, 100% Offline)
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

  // Player meshes, labels, weapon viewmodels, projectiles, VFX
  const soldierMap = new Map();
  const projectileMeshes = new Map();
  const dynamicEffects = [];
  const bushes = [];
  let dustParticles = null;

  // First-person weapon rig attached to camera
  let weaponRig = null;
  let sniperMesh = null;
  let pistolMesh = null;
  let knifeMesh = null;
  let muzzleFlashMesh = null;
  let muzzleLight = null;
  let currentWeapon = 'pistol';
  let recoilAmount = 0;
  let knifeSlashProgress = 0;
  let muzzleTimer = 0;
  let walkBobPhase = 0;

  // Latest authoritative state
  let latestPlayers = [];
  let latestProjectiles = [];
  let prevLocalPos = null;
  let prevLocalHp = 100;
  let lastCountdownBeep = -1;

  // HUD DOM refs
  const labelsLayer = document.getElementById('labels-layer');
  const scopeOverlay = document.getElementById('scope-overlay');
  const crosshairEl = document.getElementById('crosshair');
  const hitmarkerEl = document.getElementById('hitmarker');
  const damageVignette = document.getElementById('damage-vignette');
  const compassStrip = document.getElementById('compass-text');
  const radarCanvas = document.getElementById('radar');
  const radarCtx = radarCanvas ? radarCanvas.getContext('2d') : null;

  let hitmarkerTimer = 0;
  let damageFlash = 0;

  // Deterministic terrain height matching Dart's GameMap.terrainHeight(x, y)!
  function terrainHeight(x, y) {
    if (!mapData) return 0;
    const w = mapData.width;
    const h = mapData.height;
    if (mapData.id === 'old_depot') {
      const nx = (x - w * 0.5) / (w * 0.5);
      const ny = (y - h * 0.5) / (h * 0.5);
      const edge = Math.max(0.0, (nx * nx + ny * ny) - 0.55);
      return edge * 18.0 + Math.sin(x * 0.008) * Math.cos(y * 0.009) * 3.5;
    }
    const h1 = Math.sin(x * 0.0065) * Math.cos(y * 0.0075) * 14.0;
    const h2 = Math.sin((x + y) * 0.0042) * 8.0;
    const h3 = Math.cos(x * 0.015 - y * 0.012) * 3.0;
    const dx = (x - w * 0.5) / 260.0;
    const dy = (y - h * 0.5) / 200.0;
    const centerFlat = Math.max(0.15, Math.min(1.0, dx * dx + dy * dy));
    return (h1 + h2 + h3) * centerFlat;
  }

  // Deterministic pseudo-random helper for crisp procedural textures
  function hash2(x, y) {
    const s = Math.sin(x * 127.1 + y * 311.7) * 43758.5453;
    return s - Math.floor(s);
  }

  function makeCanvasTexture(size, drawFn, repeatX, repeatY) {
    const c = document.createElement('canvas');
    c.width = size;
    c.height = size;
    const g = c.getContext('2d');
    drawFn(g, size);
    const tex = new THREE.CanvasTexture(c);
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
    if (repeatX && repeatY) tex.repeat.set(repeatX, repeatY);
    tex.anisotropy = 4;
    return tex;
  }

  function buildTextures(isDepot) {
    const groundTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = isDepot ? '#4d534f' : '#c5a46d';
      g.fillRect(0, 0, s, s);
      // Wind-swept sand ripples or concrete grit
      for (let y = 0; y < s; y += 2) {
        const wave = Math.sin(y * 0.14) * 10;
        g.fillStyle = isDepot
          ? `rgba(255,255,255,${0.02 + (hash2(y, 3) * 0.04)})`
          : `rgba(145,108,58,${0.06 + (Math.sin(y * 0.18) * 0.05)})`;
        g.fillRect(0, y, s, 2 + (wave > 0 ? 1 : 0));
      }
      // Fine pebbles & soil grain
      for (let i = 0; i < 1600; i++) {
        const x = hash2(i, 1) * s;
        const y = hash2(i, 2) * s;
        const r = 1 + hash2(i, 3) * 2.4;
        g.fillStyle = hash2(i, 4) > 0.5
          ? (isDepot ? 'rgba(30,34,32,0.3)' : 'rgba(110,80,40,0.28)')
          : (isDepot ? 'rgba(130,138,132,0.22)' : 'rgba(240,218,175,0.28)');
        g.fillRect(x, y, r, r);
      }
      if (isDepot) {
        g.strokeStyle = 'rgba(30,35,33,0.35)';
        g.lineWidth = 2;
        g.strokeRect(1, 1, s - 2, s - 2);
      }
    }, 18, 12);

    const wallTex = makeCanvasTexture(256, (g, s) => {
      g.fillStyle = isDepot ? '#5c6360' : '#b79e79';
      g.fillRect(0, 0, s, s);
      const rows = 8;
      const rh = s / rows;
      g.strokeStyle = isDepot ? 'rgba(30,34,33,0.45)' : 'rgba(95,75,48,0.42)';
      g.lineWidth = 2;
      for (let r = 0; r < rows; r++) {
        const y = r * rh;
        g.beginPath(); g.moveTo(0, y); g.lineTo(s, y); g.stroke();
        const offset = (r % 2) * 32;
        for (let x = offset; x < s; x += 64) {
          g.beginPath(); g.moveTo(x, y); g.lineTo(x, y + rh); g.stroke();
        }
      }
      // Grime gradient at base
      const grad = g.createLinearGradient(0, s * 0.65, 0, s);
      grad.addColorStop(0, 'rgba(20,18,14,0)');
      grad.addColorStop(1, 'rgba(20,18,14,0.45)');
      g.fillStyle = grad;
      g.fillRect(0, s * 0.65, s, s * 0.35);
      // Surface speckles
      for (let i = 0; i < 700; i++) {
        g.fillStyle = 'rgba(0,0,0,0.08)';
        g.fillRect(hash2(i, 9) * s, hash2(i, 10) * s, 2, 2);
      }
    }, 2, 1);

    const crateTex = makeCanvasTexture(256, (g, s) => {
      if (isDepot) {
        // Corrugated steel shipping container
        g.fillStyle = '#3a574b';
        g.fillRect(0, 0, s, s);
        for (let x = 0; x < s; x += 16) {
          g.fillStyle = 'rgba(0,0,0,0.22)';
          g.fillRect(x, 0, 5, s);
          g.fillStyle = 'rgba(255,255,255,0.12)';
          g.fillRect(x + 5, 0, 3, s);
        }
        g.strokeStyle = '#24362f';
        g.lineWidth = 12;
        g.strokeRect(6, 6, s - 12, s - 12);
      } else {
        // Military wooden supply crate
        g.fillStyle = '#8b6239';
        g.fillRect(0, 0, s, s);
        for (let y = 0; y < s; y += 32) {
          g.fillStyle = y % 64 === 0 ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.07)';
          g.fillRect(0, y, s, 32);
          g.fillStyle = 'rgba(40,22,8,0.45)';
          g.fillRect(0, y, s, 2);
        }
        g.strokeStyle = '#4e3319';
        g.lineWidth = 14;
        g.strokeRect(7, 7, s - 14, s - 14);
        g.lineWidth = 10;
        g.beginPath();
        g.moveTo(14, 14); g.lineTo(s - 14, s - 14);
        g.moveTo(s - 14, 14); g.lineTo(14, s - 14);
        g.stroke();
      }
    }, 1, 1);

    const rockTex = makeCanvasTexture(128, (g, s) => {
      g.fillStyle = isDepot ? '#626562' : '#9c8668';
      g.fillRect(0, 0, s, s);
      for (let i = 0; i < 600; i++) {
        g.fillStyle = hash2(i, 7) > 0.5 ? 'rgba(40,35,28,0.25)' : 'rgba(225,210,185,0.2)';
        g.fillRect(hash2(i, 5) * s, hash2(i, 6) * s, 4, 3);
      }
    }, 2, 2);

    return { groundTex, wallTex, crateTex, rockTex };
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
    camera = new THREE.PerspectiveCamera(72, window.innerWidth / window.innerHeight, 1.5, 2800);
    scene.add(camera);

    buildWeaponViewmodels();

    window.addEventListener('resize', () => {
      if (!renderer || !camera) return;
      camera.aspect = window.innerWidth / window.innerHeight;
      camera.updateProjectionMatrix();
      renderer.setSize(window.innerWidth, window.innerHeight);
    });
  }

  function buildWeaponViewmodels() {
    weaponRig = new THREE.Group();
    camera.add(weaponRig);

    const gunMetal = new THREE.MeshStandardMaterial({ color: 0x262b2c, metalness: 0.78, roughness: 0.32 });
    const darkPolymer = new THREE.MeshStandardMaterial({ color: 0x1c201e, metalness: 0.25, roughness: 0.72 });
    const desertStock = new THREE.MeshStandardMaterial({ color: 0x7c6e4e, metalness: 0.12, roughness: 0.75 });
    const steelBlade = new THREE.MeshStandardMaterial({ color: 0xd9e4eb, metalness: 0.92, roughness: 0.18 });
    const lensMat = new THREE.MeshStandardMaterial({ color: 0x1e5a9c, metalness: 0.95, roughness: 0.08 });
    const sightGlow = new THREE.MeshBasicMaterial({ color: 0x69f0ae });

    // 1. M24 Tactical Sniper Rifle
    sniperMesh = new THREE.Group();
    const sStock = new THREE.Mesh(new THREE.BoxGeometry(0.11, 0.14, 0.95), desertStock);
    sStock.position.set(0, -0.04, 0.12);
    sniperMesh.add(sStock);
    const sReceiver = new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.11, 0.45), gunMetal);
    sReceiver.position.set(0, 0.03, -0.05);
    sniperMesh.add(sReceiver);
    const sBarrel = new THREE.Mesh(new THREE.CylinderGeometry(0.022, 0.028, 1.15, 10), gunMetal);
    sBarrel.rotation.x = Math.PI / 2;
    sBarrel.position.set(0, 0.04, -0.78);
    sniperMesh.add(sBarrel);
    const sSuppressor = new THREE.Mesh(new THREE.CylinderGeometry(0.035, 0.035, 0.28, 10), darkPolymer);
    sSuppressor.rotation.x = Math.PI / 2;
    sSuppressor.position.set(0, 0.04, -1.42);
    sniperMesh.add(sSuppressor);
    const sScope = new THREE.Mesh(new THREE.CylinderGeometry(0.042, 0.036, 0.48, 12), gunMetal);
    sScope.rotation.x = Math.PI / 2;
    sScope.position.set(0, 0.135, -0.08);
    sniperMesh.add(sScope);
    const sLens = new THREE.Mesh(new THREE.CircleGeometry(0.034, 12), lensMat);
    sLens.position.set(0, 0.135, 0.165);
    sniperMesh.add(sLens);
    const sBolt = new THREE.Mesh(new THREE.CylinderGeometry(0.01, 0.01, 0.1, 8), steelBlade);
    sBolt.rotation.z = Math.PI / 2.3;
    sBolt.position.set(0.08, 0.04, 0.05);
    sniperMesh.add(sBolt);
    sniperMesh.position.set(0.32, -0.34, -0.68);
    weaponRig.add(sniperMesh);

    // 2. M9 Tactical Pistol
    pistolMesh = new THREE.Group();
    const pSlide = new THREE.Mesh(new THREE.BoxGeometry(0.075, 0.085, 0.42), gunMetal);
    pSlide.position.set(0, 0.04, -0.08);
    pistolMesh.add(pSlide);
    const pGrip = new THREE.Mesh(new THREE.BoxGeometry(0.068, 0.19, 0.11), darkPolymer);
    pGrip.position.set(0, -0.08, 0.06);
    pGrip.rotation.x = 0.22;
    pistolMesh.add(pGrip);
    const pSightL = new THREE.Mesh(new THREE.BoxGeometry(0.012, 0.014, 0.012), sightGlow);
    pSightL.position.set(-0.02, 0.09, 0.11);
    pistolMesh.add(pSightL);
    const pSightR = pSightL.clone();
    pSightR.position.x = 0.02;
    pistolMesh.add(pSightR);
    pistolMesh.position.set(0.28, -0.30, -0.62);
    weaponRig.add(pistolMesh);

    // 3. Combat Knife
    knifeMesh = new THREE.Group();
    const kHandle = new THREE.Mesh(new THREE.CylinderGeometry(0.025, 0.028, 0.22, 8), darkPolymer);
    kHandle.rotation.x = Math.PI / 2.2;
    kHandle.position.set(0, -0.04, 0.12);
    knifeMesh.add(kHandle);
    const kGuard = new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.025, 0.025), gunMetal);
    kGuard.position.set(0, 0.0, 0.01);
    knifeMesh.add(kGuard);
    const kBlade = new THREE.Mesh(new THREE.BoxGeometry(0.012, 0.055, 0.36), steelBlade);
    kBlade.position.set(0, 0.01, -0.18);
    knifeMesh.add(kBlade);
    knifeMesh.position.set(0.32, -0.28, -0.58);
    knifeMesh.rotation.set(0.15, 0.25, -0.2);
    weaponRig.add(knifeMesh);

    // Muzzle flash star + point light
    const flashMat = new THREE.MeshBasicMaterial({
      color: 0xffe082,
      transparent: true,
      opacity: 0.95,
      blending: THREE.AdditiveBlending,
      depthWrite: false
    });
    muzzleFlashMesh = new THREE.Mesh(new THREE.OctahedronGeometry(0.14, 0), flashMat);
    muzzleFlashMesh.visible = false;
    weaponRig.add(muzzleFlashMesh);

    muzzleLight = new THREE.PointLight(0xffb74d, 0, 120);
    muzzleLight.position.set(0.28, -0.15, -1.2);
    camera.add(muzzleLight);

    setActiveWeaponMesh('pistol');
  }

  function setActiveWeaponMesh(w) {
    currentWeapon = w;
    if (!sniperMesh) return;
    sniperMesh.visible = !isScoped && w === 'sniper';
    pistolMesh.visible = !isScoped && w === 'pistol';
    knifeMesh.visible = !isScoped && w === 'knife';
    if (w !== 'sniper' && isScoped) {
      setScoped(false);
    }
  }

  function buildWorld(map) {
    mapData = map;
    const isDepot = map.id === 'old_depot';

    // Clear previous world objects (keep camera)
    for (let i = scene.children.length - 1; i >= 0; i--) {
      const obj = scene.children[i];
      if (obj !== camera) scene.remove(obj);
    }
    soldierMap.clear();
    projectileMeshes.clear();
    dynamicEffects.length = 0;
    bushes.length = 0;
    labelsLayer.innerHTML = '';

    // Atmospheric fog & background
    const fogColor = isDepot ? 0x6f7e88 : 0xdcb985;
    scene.background = new THREE.Color(fogColor);
    scene.fog = new THREE.FogExp2(fogColor, isDepot ? 0.00105 : 0.00088);

    // Gradient Sky Dome (realistic sunlit golden desert or overcast depot)
    const skyGeo = new THREE.SphereGeometry(2300, 24, 16);
    const skyMat = new THREE.ShaderMaterial({
      side: THREE.BackSide,
      depthWrite: false,
      uniforms: {
        topColor: { value: new THREE.Color(isDepot ? 0x3b4d5e : 0x2a66a8) },
        midColor: { value: new THREE.Color(isDepot ? 0x6f7e88 : 0xb8c6cf) },
        bottomColor: { value: new THREE.Color(isDepot ? 0x8b959a : 0xe8c48e) }
      },
      vertexShader: `
        varying vec3 vWorldPos;
        void main() {
          vec4 wp = modelMatrix * vec4(position, 1.0);
          vWorldPos = wp.xyz;
          gl_Position = projectionMatrix * viewMatrix * wp;
        }
      `,
      fragmentShader: `
        uniform vec3 topColor;
        uniform vec3 midColor;
        uniform vec3 bottomColor;
        varying vec3 vWorldPos;
        void main() {
          float h = normalize(vWorldPos).y;
          vec3 col = mix(bottomColor, midColor, smoothstep(-0.05, 0.22, h));
          col = mix(col, topColor, smoothstep(0.18, 0.72, h));
          gl_FragColor = vec4(col, 1.0);
        }
      `
    });
    scene.add(new THREE.Mesh(skyGeo, skyMat));

    // Sun Disc & Lights
    const hemi = new THREE.HemisphereLight(
      isDepot ? 0xaec4d4 : 0xfff0d4,
      isDepot ? 0x3a3e3c : 0x8c6d46,
      isDepot ? 0.85 : 0.92
    );
    scene.add(hemi);

    sunLight = new THREE.DirectionalLight(isDepot ? 0xdbe6f0 : 0xfff1cc, isDepot ? 1.15 : 1.45);
    sunLight.position.set(map.width * 0.5 + 520, 620, map.height * 0.5 - 380);
    sunLight.target.position.set(map.width * 0.5, 0, map.height * 0.5);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.width = 1024;
    sunLight.shadow.mapSize.height = 1024;
    sunLight.shadow.camera.near = 100;
    sunLight.shadow.camera.far = 1800;
    const d = 720;
    sunLight.shadow.camera.left = -d;
    sunLight.shadow.camera.right = d;
    sunLight.shadow.camera.top = d;
    sunLight.shadow.camera.bottom = -d;
    sunLight.shadow.bias = -0.0008;
    scene.add(sunLight);
    scene.add(sunLight.target);

    if (!isDepot) {
      const sunDisc = new THREE.Mesh(
        new THREE.SphereGeometry(55, 16, 16),
        new THREE.MeshBasicMaterial({ color: 0xfff8d6, fog: false })
      );
      sunDisc.position.set(map.width * 0.5 + 1100, 920, map.height * 0.5 - 820);
      scene.add(sunDisc);
    }

    const tex = buildTextures(isDepot);

    // Playable Open Terrain Mesh with real 3D heightfield & vertex shading
    const terrainGeo = new THREE.PlaneGeometry(map.width + 600, map.height + 600, 96, 72);
    terrainGeo.rotateX(-Math.PI / 2);
    const pos = terrainGeo.attributes.position;
    const colors = new Float32Array(pos.count * 3);
    const colLow = new THREE.Color(isDepot ? 0x4b514e : 0xcfb07b);
    const colMid = new THREE.Color(isDepot ? 0x5c625d : 0xbe955c);
    const colHigh = new THREE.Color(isDepot ? 0x6f7268 : 0xa37a49);
    const tmpCol = new THREE.Color();

    for (let i = 0; i < pos.count; i++) {
      const wx = pos.getX(i) + map.width * 0.5;
      const wz = pos.getZ(i) + map.height * 0.5;
      pos.setX(i, wx);
      pos.setZ(i, wz);

      // Inside playable map uses exact shared terrainHeight; outside rises into open desert hills!
      let wy = terrainHeight(
        Math.max(0, Math.min(map.width, wx)),
        Math.max(0, Math.min(map.height, wz))
      );
      const outX = Math.max(0, -wx, wx - map.width);
      const outZ = Math.max(0, -wz, wz - map.height);
      const outDist = Math.hypot(outX, outZ);
      if (outDist > 0) {
        wy += (outDist * 0.16) + Math.sin(wx * 0.012) * Math.cos(wz * 0.012) * (15 + outDist * 0.08);
      }
      pos.setY(i, wy);

      const hNorm = Math.max(0, Math.min(1, (wy + 16) / 48));
      tmpCol.copy(colLow).lerp(colMid, Math.min(1, hNorm * 1.4));
      if (hNorm > 0.55) tmpCol.lerp(colHigh, (hNorm - 0.55) * 2.0);
      colors[i * 3] = tmpCol.r;
      colors[i * 3 + 1] = tmpCol.g;
      colors[i * 3 + 2] = tmpCol.b;
    }
    terrainGeo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
    terrainGeo.computeVertexNormals();

    const terrainMat = new THREE.MeshStandardMaterial({
      map: tex.groundTex,
      vertexColors: true,
      roughness: 0.94,
      metalness: 0.02
    });
    const terrainMesh = new THREE.Mesh(terrainGeo, terrainMat);
    terrainMesh.receiveShadow = true;
    scene.add(terrainMesh);

    // 360° Distant Mountain Range Ring (open-world horizon depth!)
    const mtnMat = new THREE.MeshStandardMaterial({
      color: isDepot ? 0x525d64 : 0xa58156,
      roughness: 0.96,
      flatShading: true
    });
    const cx = map.width * 0.5;
    const cz = map.height * 0.5;
    for (let i = 0; i < 36; i++) {
      const a = (i / 36) * Math.PI * 2;
      const dist = 1050 + hash2(i, 21) * 450;
      const r = 180 + hash2(i, 22) * 220;
      const mh = 180 + hash2(i, 23) * 260;
      const peak = new THREE.Mesh(new THREE.ConeGeometry(r, mh, 6), mtnMat);
      peak.position.set(cx + Math.cos(a) * dist, mh * 0.36 - 20, cz + Math.sin(a) * dist);
      peak.rotation.y = hash2(i, 24) * Math.PI;
      scene.add(peak);
    }

    // Build all tactical 3D map obstacles matching exact server hitboxes
    const wallMat = new THREE.MeshStandardMaterial({ map: tex.wallTex, roughness: 0.88, metalness: 0.06 });
    const capMat = new THREE.MeshStandardMaterial({ color: isDepot ? 0x3b403e : 0x99805b, roughness: 0.92 });
    const crateMat = new THREE.MeshStandardMaterial({ map: tex.crateTex, roughness: 0.78, metalness: isDepot ? 0.35 : 0.08 });
    const rockMat = new THREE.MeshStandardMaterial({ map: tex.rockTex, roughness: 0.94, flatShading: true });
    const bushMatDark = new THREE.MeshStandardMaterial({ color: isDepot ? 0x274725 : 0x365c29, roughness: 0.9, transparent: true, opacity: 0.92 });
    const bushMatLight = new THREE.MeshStandardMaterial({ color: isDepot ? 0x3c6936 : 0x537c3b, roughness: 0.88, transparent: true, opacity: 0.9 });

    for (let idx = 0; idx < map.obstacles.length; idx++) {
      const obs = map.obstacles[idx];
      const ox = obs.x + obs.w * 0.5;
      const oz = obs.y + obs.h * 0.5;
      const gy = terrainHeight(ox, oz);
      const h3d = obs.h3d || 42;

      if (obs.t === 'wall') {
        const mesh = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d + 16, obs.h), wallMat);
        mesh.position.set(ox, gy + (h3d - 16) * 0.5, oz);
        mesh.castShadow = true;
        mesh.receiveShadow = true;
        scene.add(mesh);

        // Tactical parapet ledge on top of walls
        const cap = new THREE.Mesh(new THREE.BoxGeometry(obs.w + 3, 4.5, obs.h + 3), capMat);
        cap.position.set(ox, gy + h3d + 1.5, oz);
        cap.castShadow = true;
        cap.receiveShadow = true;
        scene.add(cap);
      } else if (obs.t === 'crate') {
        const mesh = new THREE.Mesh(new THREE.BoxGeometry(obs.w, h3d + 10, obs.h), crateMat);
        mesh.position.set(ox, gy + (h3d - 10) * 0.5, oz);
        mesh.castShadow = true;
        mesh.receiveShadow = true;
        scene.add(mesh);
      } else if (obs.t === 'rock') {
        const group = new THREE.Group();
        const rx = obs.w * 0.54;
        const rz = obs.h * 0.54;
        const mainRock = new THREE.Mesh(new THREE.DodecahedronGeometry(Math.max(rx, rz), 1), rockMat);
        mainRock.scale.set(obs.w / (2 * Math.max(rx, rz)), h3d / (1.5 * Math.max(rx, rz)), obs.h / (2 * Math.max(rx, rz)));
        mainRock.rotation.set(hash2(idx, 1), hash2(idx, 2) * 3, hash2(idx, 3));
        mainRock.castShadow = true;
        mainRock.receiveShadow = true;
        group.add(mainRock);
        group.position.set(ox, gy + h3d * 0.35, oz);
        scene.add(group);
      } else if (obs.t === 'bush') {
        const bGroup = new THREE.Group();
        const count = 7;
        for (let k = 0; k < count; k++) {
          const r = 13 + hash2(idx * 10 + k, 1) * 11;
          const bx = (hash2(idx * 10 + k, 2) - 0.5) * (obs.w * 0.72);
          const bz = (hash2(idx * 10 + k, 3) - 0.5) * (obs.h * 0.72);
          const by = r * 0.65;
          const tuft = new THREE.Mesh(
            new THREE.DodecahedronGeometry(r, 1),
            k % 2 === 0 ? bushMatDark : bushMatLight
          );
          tuft.position.set(bx, by, bz);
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
    const pCount = 240;
    const pPos = new Float32Array(pCount * 3);
    for (let i = 0; i < pCount; i++) {
      pPos[i * 3] = Math.random() * map.width;
      pPos[i * 3 + 1] = 10 + Math.random() * 110;
      pPos[i * 3 + 2] = Math.random() * map.height;
    }
    const pGeo = new THREE.BufferGeometry();
    pGeo.setAttribute('position', new THREE.BufferAttribute(pPos, 3));
    const pMat = new THREE.PointsMaterial({
      color: isDepot ? 0xcfd8dc : 0xffe4b5,
      size: 2.2,
      transparent: true,
      opacity: 0.45
    });
    dustParticles = new THREE.Points(pGeo, pMat);
    scene.add(dustParticles);
  }

  // Create articulated 3D soldier character mesh
  function createSoldierMesh(colorIndex, name) {
    const group = new THREE.Group();
    const squadHex = SQUAD_COLORS[colorIndex % SQUAD_COLORS.length];

    const uniformMat = new THREE.MeshStandardMaterial({ color: 0x4a5240, roughness: 0.88 });
    const vestMat = new THREE.MeshStandardMaterial({ color: 0x2d332a, roughness: 0.75 });
    const squadMat = new THREE.MeshStandardMaterial({ color: squadHex, roughness: 0.6 });
    const skinMat = new THREE.MeshStandardMaterial({ color: 0xc99c72, roughness: 0.8 });
    const helmetMat = new THREE.MeshStandardMaterial({ color: 0x353c31, roughness: 0.65 });
    const visorMat = new THREE.MeshStandardMaterial({ color: 0x111518, metalness: 0.85, roughness: 0.15 });
    const gunMat = new THREE.MeshStandardMaterial({ color: 0x1e2224, metalness: 0.7, roughness: 0.35 });

    // Legs (pivoted at hip)
    const legGeo = new THREE.BoxGeometry(5.5, 14, 5.5);
    const leftLeg = new THREE.Mesh(legGeo, uniformMat);
    leftLeg.position.set(0, 7, -4.2);
    leftLeg.castShadow = true;
    group.add(leftLeg);

    const rightLeg = new THREE.Mesh(legGeo, uniformMat);
    rightLeg.position.set(0, 7, 4.2);
    rightLeg.castShadow = true;
    group.add(rightLeg);

    // Upper body group (lowers smoothly when crouching)
    const upper = new THREE.Group();
    upper.position.y = 14;
    group.add(upper);

    const torso = new THREE.Mesh(new THREE.BoxGeometry(10, 14, 14), vestMat);
    torso.position.y = 7;
    torso.castShadow = true;
    upper.add(torso);

    // Squad color shoulder tabs for quick target identification
    const padL = new THREE.Mesh(new THREE.BoxGeometry(7, 4, 3.5), squadMat);
    padL.position.set(0, 12, -8.2);
    upper.add(padL);
    const padR = padL.clone();
    padR.position.z = 8.2;
    upper.add(padR);

    // Head & tactical helmet with dark visor (facing +X!)
    const head = new THREE.Mesh(new THREE.BoxGeometry(7.2, 7.2, 7.2), skinMat);
    head.position.y = 18.2;
    head.castShadow = true;
    upper.add(head);

    const helmet = new THREE.Mesh(new THREE.SphereGeometry(4.9, 10, 8, 0, Math.PI * 2, 0, Math.PI * 0.58), helmetMat);
    helmet.position.y = 19.3;
    helmet.castShadow = true;
    upper.add(helmet);

    const visor = new THREE.Mesh(new THREE.BoxGeometry(2.0, 2.4, 6.2), visorMat);
    visor.position.set(3.4, 18.6, 0);
    upper.add(visor);

    // Equipped weapon barrel pointing along +X
    const rifle = new THREE.Mesh(new THREE.BoxGeometry(22, 2.2, 2.2), gunMat);
    rifle.position.set(12, 9.5, 5.5);
    rifle.castShadow = true;
    upper.add(rifle);

    // Floating tactical callsign + HP bar DOM element
    const labelEl = document.createElement('div');
    labelEl.className = 'enemy-tag';
    labelEl.innerHTML = `<div class="enemy-name"></div><div class="enemy-hp-bg"><div class="enemy-hp-fill"></div></div>`;
    labelEl.querySelector('.enemy-name').textContent = name;
    labelsLayer.appendChild(labelEl);

    group.userData = {
      leftLeg,
      rightLeg,
      upper,
      rifle,
      labelEl,
      hpFill: labelEl.querySelector('.enemy-hp-fill'),
      prevX: 0,
      prevZ: 0,
      stride: 0,
      deadTilt: 0,
      materials: [uniformMat, vestMat, squadMat, skinMat, helmetMat, visorMat, gunMat]
    };

    scene.add(group);
    return group;
  }

  // Line of sight check matching Dart's solid obstacles
  function hasLineOfSight(x1, y1, x2, y2) {
    if (!mapData) return true;
    for (let i = 0; i < mapData.obstacles.length; i++) {
      const o = mapData.obstacles[i];
      if (o.t === 'bush') continue;
      if (segIntersectsRect(x1, y1, x2, y2, o)) return false;
    }
    return true;
  }

  function segIntersectsRect(x1, y1, x2, y2, r) {
    const dx = x2 - x1;
    const dy = y2 - y1;
    let tMin = 0, tMax = 1;
    if (Math.abs(dx) < 1e-6) {
      if (x1 < r.x || x1 > r.x + r.w) return false;
    } else {
      let t1 = (r.x - x1) / dx;
      let t2 = (r.x + r.w - x1) / dx;
      if (t1 > t2) { const tmp = t1; t1 = t2; t2 = tmp; }
      tMin = Math.max(tMin, t1);
      tMax = Math.min(tMax, t2);
      if (tMin > tMax) return false;
    }
    if (Math.abs(dy) < 1e-6) {
      if (y1 < r.y || y1 > r.y + r.h) return false;
    } else {
      let t1 = (r.y - y1) / dy;
      let t2 = (r.y + r.h - y1) / dy;
      if (t1 > t2) { const tmp = t1; t1 = t2; t2 = tmp; }
      tMin = Math.max(tMin, t1);
      tMax = Math.min(tMax, t2);
      if (tMin > tMax) return false;
    }
    return tMin <= 1 && tMax >= 0;
  }

  function spawnImpactBurst(x, z, colorHex, count) {
    const gy = terrainHeight(x, z) + 18;
    const mat = new THREE.MeshBasicMaterial({ color: colorHex, transparent: true, opacity: 0.9 });
    const geo = new THREE.BoxGeometry(2.6, 2.6, 2.6);
    for (let i = 0; i < count; i++) {
      const m = new THREE.Mesh(geo, mat.clone());
      m.position.set(x, gy, z);
      scene.add(m);
      dynamicEffects.push({
        mesh: m,
        vx: (Math.random() - 0.5) * 90,
        vy: 30 + Math.random() * 70,
        vz: (Math.random() - 0.5) * 90,
        age: 0,
        dur: 0.35 + Math.random() * 0.2
      });
    }
  }

  function handleEvents(events, listenerX, listenerZ, listenerYaw) {
    if (!events || !events.length) return;
    for (const ev of events) {
      if (ev.t === 'shot') {
        if (ev.w === 'sniper') {
          window.DeltaAudio3D.playSniperShot(ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        } else {
          window.DeltaAudio3D.playPistolShot(ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        }
        if (ev.an === localPlayerName) {
          recoilAmount = ev.w === 'sniper' ? 1.0 : 0.45;
          muzzleTimer = 0.065;
        }
      } else if (ev.t === 'knife') {
        window.DeltaAudio3D.playKnifeSlash(ev.x, ev.y, listenerX, listenerZ, listenerYaw);
        if (ev.an === localPlayerName) {
          knifeSlashProgress = 1.0;
        }
      } else if (ev.t === 'hit') {
        spawnImpactBurst(ev.x, ev.y, 0xff5252, 7);
        if (ev.an === localPlayerName) {
          hitmarkerTimer = 0.22;
          window.DeltaAudio3D.playHitMarker();
        }
        if (ev.tn === localPlayerName) {
          damageFlash = 0.85;
          window.DeltaAudio3D.playDamageHit();
        }
      } else if (ev.t === 'kill') {
        spawnImpactBurst(ev.x, ev.y, 0xffb74d, 14);
        if (ev.an === localPlayerName) {
          window.DeltaAudio3D.playKillConfirm();
        }
      }
    }
  }

  function setScoped(scoped) {
    isScoped = !!scoped && currentWeapon === 'sniper';
    if (scopeOverlay) scopeOverlay.style.display = isScoped ? 'block' : 'none';
    if (crosshairEl) crosshairEl.style.display = isScoped ? 'none' : 'block';
    setActiveWeaponMesh(currentWeapon);
  }

  // Update Compass Strip (classic Delta Force tactical bearing indicator)
  function updateCompass(yawRad) {
    if (!compassStrip) return;
    // Convert yaw (0=+X East, PI/2=+Z South) to compass degrees (0=N, 90=E, 180=S, 270=W)
    let deg = Math.round(((yawRad * 180 / Math.PI) + 90) % 360);
    if (deg < 0) deg += 360;
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    const label = dirs[Math.round(deg / 45) % 8];
    compassStrip.textContent = `${label}  ${String(deg).padStart(3, '0')}°`;
  }

  function renderRadar(localP, visibleEnemies) {
    if (!radarCtx || !mapData) return;
    const w = radarCanvas.width;
    const h = radarCanvas.height;
    const sx = w / mapData.width;
    const sy = h / mapData.height;

    radarCtx.clearRect(0, 0, w, h);
    radarCtx.fillStyle = 'rgba(10, 18, 13, 0.78)';
    radarCtx.fillRect(0, 0, w, h);

    for (const obs of mapData.obstacles) {
      radarCtx.fillStyle = obs.t === 'bush' ? 'rgba(65,135,55,0.65)' : 'rgba(155,165,155,0.75)';
      radarCtx.fillRect(obs.x * sx, obs.y * sy, Math.max(1.5, obs.w * sx), Math.max(1.5, obs.h * sy));
    }

    for (const e of visibleEnemies) {
      radarCtx.fillStyle = '#ff5252';
      radarCtx.beginPath();
      radarCtx.arc(e.x * sx, e.y * sy, 3.2, 0, Math.PI * 2);
      radarCtx.fill();
    }

    if (localP && localP.al) {
      const px = localP.x * sx;
      const py = localP.y * sy;
      // View cone
      radarCtx.strokeStyle = 'rgba(105, 240, 174, 0.5)';
      radarCtx.lineWidth = 1.3;
      radarCtx.beginPath();
      radarCtx.moveTo(px, py);
      radarCtx.lineTo(px + Math.cos(localYaw - 0.5) * 18, py + Math.sin(localYaw - 0.5) * 18);
      radarCtx.moveTo(px, py);
      radarCtx.lineTo(px + Math.cos(localYaw + 0.5) * 18, py + Math.sin(localYaw + 0.5) * 18);
      radarCtx.stroke();

      radarCtx.fillStyle = '#69f0ae';
      radarCtx.beginPath();
      radarCtx.arc(px, py, 3.8, 0, Math.PI * 2);
      radarCtx.fill();
    }
  }

  let lastFrameTime = performance.now();
  function animate(now) {
    requestAnimationFrame(animate);
    const dt = Math.min(0.05, (now - lastFrameTime) / 1000);
    lastFrameTime = now;

    if (!renderer || !scene || !mapData) return;

    // Gentle wind sway on bushes & drifting dust motes
    const tSec = now * 0.001;
    for (const b of bushes) {
      b.rotation.z = Math.sin(tSec * 1.7 + b.userData.phase) * 0.035;
    }
    if (dustParticles) {
      const arr = dustParticles.geometry.attributes.position.array;
      for (let i = 0; i < arr.length; i += 3) {
        arr[i] += dt * 11;
        if (arr[i] > mapData.width) arr[i] = 0;
      }
      dustParticles.geometry.attributes.position.needsUpdate = true;
    }

    // Locate local player (or spectate first alive player)
    let localP = latestPlayers.find(p => p.id === localPlayerId);
    const isSpectating = !localP || !localP.al;
    let camTarget = (localP && localP.al) ? localP : latestPlayers.find(p => p.al && p.cn) || localP;

    let speedMoved = 0;
    if (camTarget) {
      const groundY = terrainHeight(camTarget.x, camTarget.y);
      const eyeH = camTarget.cr ? 20.5 : 31.5;

      if (localP && localP.al) {
        if (prevLocalPos) {
          const moved = Math.hypot(localP.x - prevLocalPos.x, localP.y - prevLocalPos.y);
          speedMoved = moved / Math.max(dt, 0.008);
          if (moved > 0.2) {
            window.DeltaAudio3D.updateFootsteps(moved, localP.cr);
            walkBobPhase += moved * 0.14;
          }
        }
        prevLocalPos = { x: localP.x, y: localP.y };

        if (localP.hp < prevLocalHp) {
          damageFlash = Math.min(1.0, damageFlash + 0.6);
        }
        prevLocalHp = localP.hp;
      }

      const bobY = (localP && localP.al && speedMoved > 8) ? Math.sin(walkBobPhase) * (localP.cr ? 0.45 : 0.95) : 0;

      if (isSpectating) {
        // Third-person elevated tactical spectator camera
        const yaw = camTarget.a;
        camera.position.set(
          camTarget.x - Math.cos(yaw) * 85,
          groundY + 75,
          camTarget.y - Math.sin(yaw) * 85
        );
        camera.lookAt(camTarget.x, groundY + 22, camTarget.y);
        if (weaponRig) weaponRig.visible = false;
      } else {
        camera.position.set(camTarget.x, groundY + eyeH + bobY, camTarget.y);
        const pitchWithRecoil = Math.max(-0.62, Math.min(0.62, localPitch + recoilAmount * 0.07));
        const lx = camTarget.x + Math.cos(localYaw) * Math.cos(pitchWithRecoil) * 100;
        const ly = (groundY + eyeH + bobY) + Math.sin(pitchWithRecoil) * 100;
        const lz = camTarget.y + Math.sin(localYaw) * Math.cos(pitchWithRecoil) * 100;
        camera.lookAt(lx, ly, lz);
        if (weaponRig) weaponRig.visible = true;
      }

      updateCompass(isSpectating ? camTarget.a : localYaw);
    }

    // Smooth FOV transition for Sniper 4x Scope
    const targetFov = isScoped ? 20 : 72;
    if (Math.abs(camera.fov - targetFov) > 0.1) {
      camera.fov += (targetFov - camera.fov) * Math.min(1, dt * 14);
      camera.updateProjectionMatrix();
    }

    // Animate first-person weapon sway, recoil & knife slash
    recoilAmount = Math.max(0, recoilAmount - dt * 5.2);
    knifeSlashProgress = Math.max(0, knifeSlashProgress - dt * 4.8);
    muzzleTimer = Math.max(0, muzzleTimer - dt);

    if (weaponRig && weaponRig.visible) {
      const swayX = Math.sin(walkBobPhase * 0.5) * 0.015;
      const swayY = Math.abs(Math.cos(walkBobPhase * 0.5)) * -0.015 + Math.sin(tSec * 2.2) * 0.004;
      weaponRig.position.set(swayX, swayY, recoilAmount * 0.14);
      weaponRig.rotation.x = recoilAmount * 0.18;

      if (knifeMesh && knifeMesh.visible) {
        const s = Math.sin(knifeSlashProgress * Math.PI);
        knifeMesh.position.set(0.32 - s * 0.34, -0.28 + s * 0.06, -0.58 - s * 0.28);
        knifeMesh.rotation.set(0.15 + s * 0.6, 0.25 + s * 1.1, -0.2 - s * 0.7);
      }

      if (muzzleFlashMesh) {
        muzzleFlashMesh.visible = muzzleTimer > 0 && !isScoped && currentWeapon !== 'knife';
        if (muzzleFlashMesh.visible) {
          muzzleFlashMesh.position.set(
            currentWeapon === 'sniper' ? 0.32 : 0.28,
            currentWeapon === 'sniper' ? -0.30 : -0.26,
            currentWeapon === 'sniper' ? -2.25 : -0.95
          );
          muzzleFlashMesh.rotation.z = Math.random() * Math.PI;
          const sc = currentWeapon === 'sniper' ? 1.5 : 0.9;
          muzzleFlashMesh.scale.set(sc, sc, sc);
        }
      }
      if (muzzleLight) {
        muzzleLight.intensity = muzzleTimer > 0 ? (currentWeapon === 'sniper' ? 4.5 : 2.5) : 0;
      }
    }

    // Update 3D soldiers & projected enemy HUD tags
    const seenIds = new Set();
    const visibleEnemies = [];
    const projVec = new THREE.Vector3();

    for (const p of latestPlayers) {
      seenIds.add(p.id);
      if (p.id === localPlayerId && !isSpectating) {
        const existing = soldierMap.get(p.id);
        if (existing) {
          existing.visible = false;
          existing.userData.labelEl.style.display = 'none';
        }
        continue;
      }

      let sMesh = soldierMap.get(p.id);
      if (!sMesh) {
        sMesh = createSoldierMesh(p.ci || 0, p.n || 'Soldier');
        sMesh.userData.prevX = p.x;
        sMesh.userData.prevZ = p.y;
        soldierMap.set(p.id, sMesh);
      }

      const gy = terrainHeight(p.x, p.y);
      sMesh.position.set(p.x, gy, p.y);
      // In Three.js: rotating Y by -angle aligns local +X with (cos(angle), 0, sin(angle))!
      sMesh.rotation.y = -p.a;

      const ud = sMesh.userData;
      if (!p.al) {
        // Dramatic topple collapse when eliminated
        ud.deadTilt = Math.min(Math.PI * 0.48, ud.deadTilt + dt * 4.5);
        sMesh.rotation.z = ud.deadTilt;
        sMesh.position.y = gy + 3;
        ud.labelEl.style.display = 'none';
        sMesh.visible = true;
        continue;
      } else {
        ud.deadTilt = 0;
        sMesh.rotation.z = 0;
      }

      // Line of Sight & Stealth bush concealment check
      let visible = true;
      let opacity = 1.0;
      if (!isSpectating && localP) {
        if (!hasLineOfSight(localP.x, localP.y, p.x, p.y)) {
          visible = false;
        } else if (p.hd && !p.rv) {
          const dist = Math.hypot(p.x - localP.x, p.y - localP.y);
          if (dist > 115) {
            visible = false;
          } else {
            opacity = Math.max(0.2, Math.min(0.8, (115 - dist) / 55));
          }
        }
      }

      sMesh.visible = visible;
      for (const m of ud.materials) {
        m.transparent = opacity < 0.99;
        m.opacity = opacity;
      }

      if (visible) {
        visibleEnemies.push(p);
        // Stride leg animation
        const moved = Math.hypot(p.x - ud.prevX, p.y - ud.prevZ);
        if (moved > 0.15) {
          ud.stride += moved * 0.22;
        }
        ud.prevX = p.x;
        ud.prevZ = p.y;
        const swing = moved > 0.1 ? Math.sin(ud.stride) * 0.55 : 0;
        ud.leftLeg.rotation.z = swing;
        ud.rightLeg.rotation.z = -swing;

        // Crouch posture
        ud.upper.position.y += ((p.cr ? 8.5 : 14.0) - ud.upper.position.y) * Math.min(1, dt * 12);
        ud.rifle.scale.x = p.w === 'sniper' ? 1.45 : (p.w === 'knife' ? 0.45 : 0.72);

        // Project 3D head position to 2D screen for callsign + HP bar
        projVec.set(p.x, gy + (p.cr ? 33 : 41), p.y);
        projVec.project(camera);
        if (projVec.z < 1.0 && projVec.x >= -1.1 && projVec.x <= 1.1 && projVec.y >= -1.1 && projVec.y <= 1.1) {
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

    // Remove stale soldiers
    for (const [id, mesh] of soldierMap.entries()) {
      if (!seenIds.has(id)) {
        scene.remove(mesh);
        mesh.userData.labelEl.remove();
        soldierMap.delete(id);
      }
    }

    // Update 3D glowing bullet tracers
    const seenProj = new Set();
    for (const pr of latestProjectiles) {
      seenProj.add(pr.id);
      let mesh = projectileMeshes.get(pr.id);
      if (!mesh) {
        const isSniper = pr.w === 'sniper';
        const geo = new THREE.CylinderGeometry(isSniper ? 0.9 : 0.65, isSniper ? 0.9 : 0.65, isSniper ? 32 : 18, 6);
        geo.rotateZ(Math.PI / 2);
        const mat = new THREE.MeshBasicMaterial({ color: isSniper ? 0xfff59d : 0xffb74d });
        mesh = new THREE.Mesh(geo, mat);
        scene.add(mesh);
        projectileMeshes.set(pr.id, mesh);
      }
      const gy = terrainHeight(pr.x, pr.y) + 23;
      mesh.position.set(pr.x, gy, pr.y);
      const ang = Math.atan2(pr.y - pr.py, pr.x - pr.px);
      mesh.rotation.y = -ang;
    }
    for (const [id, mesh] of projectileMeshes.entries()) {
      if (!seenProj.has(id)) {
        scene.remove(mesh);
        projectileMeshes.delete(id);
      }
    }

    // Update impact spark particles
    for (let i = dynamicEffects.length - 1; i >= 0; i--) {
      const fx = dynamicEffects[i];
      fx.age += dt;
      if (fx.age >= fx.dur) {
        scene.remove(fx.mesh);
        dynamicEffects.splice(i, 1);
      } else {
        fx.vy -= 220 * dt;
        fx.mesh.position.x += fx.vx * dt;
        fx.mesh.position.y += fx.vy * dt;
        fx.mesh.position.z += fx.vz * dt;
        fx.mesh.material.opacity = 1 - fx.age / fx.dur;
      }
    }

    // Hitmarker & damage vignette decay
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

  // Public JS bridge called from Flutter GameScreen
  window.DeltaEngine3D = {
    initMap(payload) {
      if (!renderer) initRenderer();
      localPlayerId = payload.localPlayerId;
      localPlayerName = payload.localPlayerName || '';
      prevLocalPos = null;
      prevLocalHp = 100;
      lastCountdownBeep = -1;
      buildWorld(payload.map);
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
      const lx = lp ? lp.x : 600;
      const lz = lp ? lp.y : 400;
      handleEvents(snap.events, lx, lz, localYaw);
    },

    unlockAudio() {
      window.DeltaAudio3D.unlock();
    },

    setMuted(muted) {
      window.DeltaAudio3D.setMuted(muted);
    }
  };

  initRenderer();
  requestAnimationFrame(animate);
})();
