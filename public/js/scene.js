import * as THREE from 'three';
import {
  CRYSTAL,
  DOOR,
  EXIT,
  PLATFORMS,
  PLATE_DEFINITIONS,
  WORLD
} from '../shared/world.js';

const PLAYER_COLORS = [0x45d7ff, 0xffa84d];

function damp(current, target, smoothing, dt) {
  return THREE.MathUtils.lerp(current, target, 1 - Math.exp(-smoothing * dt));
}

function makeLabel(text, color) {
  const canvas = document.createElement('canvas');
  canvas.width = 512;
  canvas.height = 128;
  const context = canvas.getContext('2d');
  context.fillStyle = 'rgba(5, 8, 22, 0.82)';
  context.fillRect(32, 20, 448, 88);
  context.strokeStyle = color;
  context.lineWidth = 4;
  context.strokeRect(32, 20, 448, 88);
  context.font = '600 40px system-ui, sans-serif';
  context.textAlign = 'center';
  context.textBaseline = 'middle';
  context.fillStyle = '#f4f7ff';
  context.fillText(text.slice(0, 16), 256, 64);
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  const sprite = new THREE.Sprite(new THREE.SpriteMaterial({
    map: texture,
    transparent: true,
    depthTest: false
  }));
  sprite.scale.set(3.6, 0.9, 1);
  return sprite;
}

export class GameScene {
  constructor(container, { onPointerLockChange } = {}) {
    this.container = container;
    this.onPointerLockChange = onPointerLockChange;
    this.interactive = false;
    this.orbitYaw = 0;
    this.orbitPitch = 0;
    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(0x050816);
    this.scene.fog = new THREE.Fog(0x050816, 32, 72);
    this.camera = new THREE.PerspectiveCamera(45, 1, 0.1, 160);
    this.camera.position.set(18, 9, 30);
    this.cameraTarget = new THREE.Vector3(18, 4, 0);
    this.renderer = new THREE.WebGLRenderer({ antialias: true, powerPreference: 'high-performance' });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.15;
    container.appendChild(this.renderer.domElement);

    this.playerMeshes = new Map();
    this.plateMeshes = new Map();
    this.elapsed = 0;

    const canvas = this.renderer.domElement;
    canvas.addEventListener('click', () => {
      if (!this.interactive || document.pointerLockElement === canvas || !canvas.requestPointerLock) {
        return;
      }
      const request = canvas.requestPointerLock();
      request?.catch?.(() => this.onPointerLockChange?.(false));
    });
    document.addEventListener('mousemove', (event) => {
      if (document.pointerLockElement !== canvas) {
        return;
      }
      this.orbitYaw = THREE.MathUtils.clamp(this.orbitYaw - event.movementX * 0.0025, -0.75, 0.75);
      this.orbitPitch = THREE.MathUtils.clamp(this.orbitPitch + event.movementY * 0.002, -0.3, 0.8);
    });
    document.addEventListener('pointerlockchange', () => {
      const locked = document.pointerLockElement === canvas;
      canvas.classList.toggle('is-locked', locked);
      this.onPointerLockChange?.(locked);
    });

    this.addLights();
    this.buildEnvironment();
    this.resize();
    window.addEventListener('resize', () => this.resize());
  }

  setInteractive(enabled) {
    this.interactive = enabled;
    if (!enabled && document.pointerLockElement === this.renderer.domElement) {
      document.exitPointerLock();
    }
  }

  addLights() {
    const hemisphere = new THREE.HemisphereLight(0x91a7ff, 0x11152a, 2.1);
    this.scene.add(hemisphere);

    const key = new THREE.DirectionalLight(0xd9e6ff, 3.2);
    key.position.set(18, 28, 20);
    key.castShadow = true;
    key.shadow.mapSize.set(1024, 1024);
    key.shadow.camera.left = -35;
    key.shadow.camera.right = 35;
    key.shadow.camera.top = 30;
    key.shadow.camera.bottom = -15;
    this.scene.add(key);

    const cyan = new THREE.PointLight(0x25cfff, 35, 28);
    cyan.position.set(16, 6, 8);
    this.scene.add(cyan);

    const orange = new THREE.PointLight(0xff7b45, 28, 26);
    orange.position.set(62, 12, 7);
    this.scene.add(orange);
  }

  buildEnvironment() {
    const platformMaterial = new THREE.MeshStandardMaterial({
      color: 0x1a2745,
      metalness: 0.55,
      roughness: 0.38
    });
    const edgeMaterial = new THREE.LineBasicMaterial({ color: 0x3b5683 });

    for (const platform of PLATFORMS) {
      const geometry = new THREE.BoxGeometry(platform.width, platform.thickness, 5);
      const mesh = new THREE.Mesh(geometry, platformMaterial);
      mesh.position.set(platform.x, platform.y - platform.thickness / 2, 0);
      mesh.receiveShadow = true;
      mesh.castShadow = true;
      mesh.add(new THREE.LineSegments(new THREE.EdgesGeometry(geometry), edgeMaterial));
      this.scene.add(mesh);
    }

    const grid = new THREE.GridHelper(120, 60, 0x334477, 0x182340);
    grid.rotation.x = Math.PI / 2;
    grid.position.set(42, 10, -8);
    grid.material.transparent = true;
    grid.material.opacity = 0.32;
    this.scene.add(grid);

    let seed = 19;
    const random = () => {
      seed = seed * 16807 % 2147483647;
      return (seed - 1) / 2147483646;
    };
    const starPositions = [];
    for (let index = 0; index < 240; index += 1) {
      starPositions.push(random() * WORLD.width, random() * 26, -12 + random() * 5);
    }
    const starGeometry = new THREE.BufferGeometry();
    starGeometry.setAttribute('position', new THREE.Float32BufferAttribute(starPositions, 3));
    this.stars = new THREE.Points(starGeometry, new THREE.PointsMaterial({
      color: 0x8fa8ff,
      size: 0.09,
      transparent: true,
      opacity: 0.75
    }));
    this.scene.add(this.stars);

    const pillarMaterial = new THREE.MeshStandardMaterial({ color: 0x101a31, metalness: 0.7 });
    for (let x = 6; x < WORLD.width; x += 12) {
      const pillar = new THREE.Mesh(new THREE.BoxGeometry(0.35, 18, 0.35), pillarMaterial);
      pillar.position.set(x, 8, -5);
      this.scene.add(pillar);
      const beacon = new THREE.Mesh(
        new THREE.BoxGeometry(0.8, 0.12, 0.8),
        new THREE.MeshBasicMaterial({ color: 0x354f80 })
      );
      beacon.position.set(x, 15, -5);
      this.scene.add(beacon);
    }

    for (const plate of PLATE_DEFINITIONS) {
      const material = new THREE.MeshStandardMaterial({
        color: 0x173c52,
        emissive: 0x20b8d8,
        emissiveIntensity: 0.8,
        metalness: 0.5,
        roughness: 0.25
      });
      const mesh = new THREE.Mesh(new THREE.BoxGeometry(plate.width, 0.18, 3.4), material);
      mesh.position.set(plate.x, plate.y + 0.09, 0);
      this.plateMeshes.set(plate.id, mesh);
      this.scene.add(mesh);
    }

    const pillarGeometry = new THREE.BoxGeometry(0.7, DOOR.height + 1, 3);
    const doorPillarMaterial = new THREE.MeshStandardMaterial({ color: 0x27334d, metalness: 0.75 });
    for (const offset of [-1.25, 1.25]) {
      const pillar = new THREE.Mesh(pillarGeometry, doorPillarMaterial);
      pillar.position.set(DOOR.x + offset, (DOOR.height + 1) / 2, 0);
      pillar.castShadow = true;
      this.scene.add(pillar);
    }

    this.doorMaterial = new THREE.MeshStandardMaterial({
      color: 0x5e2145,
      emissive: 0xff3b81,
      emissiveIntensity: 1.2,
      metalness: 0.55,
      roughness: 0.3
    });
    this.door = new THREE.Mesh(
      new THREE.BoxGeometry(DOOR.width, DOOR.height, 2.5),
      this.doorMaterial
    );
    this.door.position.set(DOOR.x, DOOR.height / 2, 0);
    this.door.castShadow = true;
    this.scene.add(this.door);

    this.crystal = new THREE.Mesh(
      new THREE.OctahedronGeometry(0.85, 0),
      new THREE.MeshStandardMaterial({
        color: 0x8df3ff,
        emissive: 0x27d9ff,
        emissiveIntensity: 2.4,
        metalness: 0.25,
        roughness: 0.15
      })
    );
    this.crystal.position.set(CRYSTAL.x, CRYSTAL.y, 0);
    this.crystal.add(new THREE.PointLight(0x45d7ff, 18, 9));
    this.scene.add(this.crystal);

    this.exitGroup = new THREE.Group();
    this.exitGroup.position.set(EXIT.x, EXIT.y + 2, 0);
    this.exitMaterial = new THREE.MeshStandardMaterial({
      color: 0x8d78ff,
      emissive: 0x6c4dff,
      emissiveIntensity: 0.7,
      metalness: 0.4,
      roughness: 0.25
    });
    const ring = new THREE.Mesh(new THREE.TorusGeometry(1.8, 0.14, 12, 48), this.exitMaterial);
    this.exitGroup.add(ring);
    this.portalMaterial = new THREE.MeshBasicMaterial({
      color: 0x7766ff,
      transparent: true,
      opacity: 0.12,
      side: THREE.DoubleSide,
      depthWrite: false
    });
    this.exitGroup.add(new THREE.Mesh(new THREE.CircleGeometry(1.64, 48), this.portalMaterial));
    this.scene.add(this.exitGroup);
  }

  createPlayerMesh(player) {
    const color = PLAYER_COLORS[player.index % PLAYER_COLORS.length];
    const group = new THREE.Group();
    const bodyMaterial = new THREE.MeshStandardMaterial({
      color,
      emissive: color,
      emissiveIntensity: 0.18,
      metalness: 0.45,
      roughness: 0.3
    });
    const darkMaterial = new THREE.MeshStandardMaterial({ color: 0x111a2d, metalness: 0.7 });

    const body = new THREE.Mesh(new THREE.BoxGeometry(1.05, 1.25, 0.8), bodyMaterial);
    body.position.y = 0.85;
    body.castShadow = true;
    group.add(body);

    const head = new THREE.Mesh(new THREE.SphereGeometry(0.48, 20, 14), darkMaterial);
    head.position.y = 1.85;
    head.castShadow = true;
    group.add(head);

    const visor = new THREE.Mesh(
      new THREE.BoxGeometry(0.58, 0.16, 0.08),
      new THREE.MeshStandardMaterial({ color: 0xffffff, emissive: color, emissiveIntensity: 2 })
    );
    visor.position.set(0, 0.03, 0.43);
    head.add(visor);

    const antenna = new THREE.Mesh(new THREE.CylinderGeometry(0.035, 0.035, 0.35, 8), darkMaterial);
    antenna.position.y = 0.52;
    head.add(antenna);
    const antennaTip = new THREE.Mesh(
      new THREE.SphereGeometry(0.09, 10, 8),
      new THREE.MeshBasicMaterial({ color })
    );
    antennaTip.position.y = 0.73;
    antenna.add(antennaTip);

    const ringMaterial = new THREE.MeshBasicMaterial({
      color,
      transparent: true,
      opacity: 0.5,
      side: THREE.DoubleSide
    });
    const ring = new THREE.Mesh(new THREE.RingGeometry(0.65, 0.82, 32), ringMaterial);
    ring.rotation.x = -Math.PI / 2;
    ring.position.y = 0.04;
    group.add(ring);

    const label = makeLabel(player.name, `#${color.toString(16).padStart(6, '0')}`);
    label.position.y = 3;
    group.add(label);

    group.userData = { body, head, ring };
    this.scene.add(group);
    return group;
  }

  removePlayerMesh(playerId) {
    const mesh = this.playerMeshes.get(playerId);
    if (!mesh) {
      return;
    }
    this.scene.remove(mesh);
    mesh.traverse((child) => {
      child.geometry?.dispose();
      if (child.material) {
        const materials = Array.isArray(child.material) ? child.material : [child.material];
        for (const material of materials) {
          material.map?.dispose();
          material.dispose();
        }
      }
    });
    this.playerMeshes.delete(playerId);
  }

  update(state, dt) {
    this.elapsed += dt;
    const smoothing = 1 - Math.exp(-14 * dt);
    const seen = new Set();

    for (const player of state?.players ?? []) {
      seen.add(player.id);
      let mesh = this.playerMeshes.get(player.id);
      if (!mesh) {
        mesh = this.createPlayerMesh(player);
        mesh.position.set(player.x, player.y, 0);
        this.playerMeshes.set(player.id, mesh);
      }
      mesh.position.x = THREE.MathUtils.lerp(mesh.position.x, player.x, smoothing);
      mesh.position.y = THREE.MathUtils.lerp(mesh.position.y, player.y, smoothing);
      mesh.userData.body.rotation.z = damp(mesh.userData.body.rotation.z, -player.vx * 0.025, 10, dt);
      mesh.userData.head.position.y = 1.85 + (
        player.grounded && Math.abs(player.vx) > 0.1 ? Math.sin(this.elapsed * 12 + player.index) * 0.06 : 0
      );
      mesh.userData.ring.material.opacity = player.grounded ? 0.5 : 0.18;
      mesh.userData.ring.scale.setScalar(player.grounded ? 1 : 0.72);
    }

    for (const playerId of this.playerMeshes.keys()) {
      if (!seen.has(playerId)) {
        this.removePlayerMesh(playerId);
      }
    }

    for (const plate of state?.plates ?? PLATE_DEFINITIONS) {
      const mesh = this.plateMeshes.get(plate.id);
      if (!mesh) {
        continue;
      }
      const active = plate.pressed || state?.puzzleSolved;
      mesh.position.y = damp(mesh.position.y, active ? 0.035 : 0.09, 12, dt);
      mesh.material.emissive.setHex(active ? 0x55ffc0 : 0x20b8d8);
      mesh.material.emissiveIntensity = active ? 2.2 : 0.8 + Math.sin(this.elapsed * 3) * 0.2;
    }

    const doorTarget = state?.puzzleSolved ? DOOR.height * 1.55 : DOOR.height / 2;
    this.door.position.y = damp(this.door.position.y, doorTarget, 5, dt);
    this.doorMaterial.emissiveIntensity = state?.puzzleSolved ? 0.15 : 1.1 + Math.sin(this.elapsed * 4) * 0.3;

    this.crystal.visible = !state?.abilityUnlocked;
    this.crystal.rotation.y += dt * 1.8;
    this.crystal.rotation.x = Math.sin(this.elapsed * 1.4) * 0.25;
    this.crystal.position.y = CRYSTAL.y + Math.sin(this.elapsed * 2.2) * 0.25;

    this.exitGroup.rotation.z += dt * (state?.abilityUnlocked ? 0.8 : 0.18);
    this.exitMaterial.emissiveIntensity = state?.abilityUnlocked ? 2.4 : 0.7;
    this.exitMaterial.emissive.setHex(state?.abilityUnlocked ? 0x42ffc0 : 0x6c4dff);
    this.portalMaterial.opacity = state?.abilityUnlocked ? 0.32 : 0.1;
    this.stars.rotation.z = this.elapsed * 0.002;

    this.updateCamera(state, dt);
    this.renderer.render(this.scene, this.camera);
  }

  updateCamera(state, dt) {
    const players = state?.players ?? [];
    let targetX = 20 + Math.sin(this.elapsed * 0.18) * 3;
    let targetY = 4;
    if (players.length > 0) {
      targetX = players.reduce((sum, player) => sum + player.x, 0) / players.length;
      targetY = players.reduce((sum, player) => sum + player.y, 0) / players.length + 2.5;
    }
    const distance = players.length === 2 ? 27 : 30;
    const halfViewWidth = Math.tan(THREE.MathUtils.degToRad(this.camera.fov / 2)) * distance * this.camera.aspect;
    const horizontalMargin = Math.min(14, halfViewWidth * 0.7);
    targetX = THREE.MathUtils.clamp(targetX, horizontalMargin, WORLD.width - horizontalMargin);
    targetY = THREE.MathUtils.clamp(targetY, 3, 15);

    const desiredX = targetX + Math.sin(this.orbitYaw) * distance;
    const desiredY = targetY + 5.5 + this.orbitPitch * 10;
    const desiredZ = Math.cos(this.orbitYaw) * distance;
    this.cameraTarget.x = damp(this.cameraTarget.x, targetX, 3.5, dt);
    this.cameraTarget.y = damp(this.cameraTarget.y, targetY, 3.5, dt);
    this.camera.position.x = damp(this.camera.position.x, desiredX, 3.5, dt);
    this.camera.position.y = damp(this.camera.position.y, desiredY, 3.5, dt);
    this.camera.position.z = damp(this.camera.position.z, desiredZ, 3.5, dt);
    this.camera.lookAt(this.cameraTarget);
  }

  resize() {
    const width = this.container.clientWidth || window.innerWidth;
    const height = this.container.clientHeight || window.innerHeight;
    this.camera.aspect = width / height;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(width, height, false);
  }
}
