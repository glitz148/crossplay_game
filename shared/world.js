import { normalizeInput } from './protocol.js';

export const WORLD = Object.freeze({
  width: 84,
  gravity: 32,
  moveSpeed: 8,
  jumpSpeed: 13,
  doubleJumpSpeed: 12,
  maxFallSpeed: 28,
  playerWidth: 1.2,
  playerHeight: 2.4
});

export const PLATFORMS = Object.freeze([
  Object.freeze({ id: 'floor', x: 25, y: 0, width: 50, thickness: 1 }),
  Object.freeze({ id: 'approach', x: 45, y: 2.5, width: 10, thickness: 0.6 }),
  Object.freeze({ id: 'ascent', x: 58, y: 7, width: 8, thickness: 0.6 }),
  Object.freeze({ id: 'summit', x: 72, y: 11, width: 12, thickness: 0.6 })
]);

export const DOOR = Object.freeze({ x: 32, y: 0, width: 1.2, height: 7 });
export const PLATE_DEFINITIONS = Object.freeze([
  Object.freeze({ id: 'plate-a', x: 16, y: 0, width: 3 }),
  Object.freeze({ id: 'plate-b', x: 24, y: 0, width: 3 })
]);
export const CRYSTAL = Object.freeze({ x: 38, y: 1.5, radius: 2 });
export const EXIT = Object.freeze({ x: 74, y: 11, width: 6, height: 4 });

function createPlayer(id, name, index) {
  return {
    id,
    name,
    index,
    x: 4 + index * 2,
    y: 0,
    vx: 0,
    vy: 0,
    grounded: true,
    jumpsUsed: 0,
    jumpHeld: false,
    facing: 1,
    input: { left: false, right: false, jump: false }
  };
}

export function createWorld() {
  return {
    phase: 'waiting',
    time: 0,
    players: [],
    plates: PLATE_DEFINITIONS.map((plate) => ({ ...plate, pressed: false })),
    puzzleSolved: false,
    abilityUnlocked: false,
    checkpoint: { x: 4, y: 0 }
  };
}

export function resetRound(world) {
  world.phase = world.players.length === 2 ? 'playing' : 'waiting';
  world.time = 0;
  world.puzzleSolved = false;
  world.abilityUnlocked = false;
  world.checkpoint = { x: 4, y: 0 };
  world.plates = PLATE_DEFINITIONS.map((plate) => ({ ...plate, pressed: false }));
  world.players.forEach((player, index) => {
    Object.assign(player, createPlayer(player.id, player.name, index));
  });
}

export function addPlayer(world, identity) {
  const existing = world.players.find((player) => player.id === identity.id);
  if (existing) {
    existing.name = identity.name;
    return existing;
  }
  if (world.players.length >= 2) {
    throw new Error('This room already has two players.');
  }

  world.players.push(createPlayer(identity.id, identity.name, world.players.length));
  if (world.players.length === 2) {
    resetRound(world);
  }
  return world.players.at(-1);
}

export function removePlayer(world, playerId) {
  world.players = world.players.filter((player) => player.id !== playerId);
  resetRound(world);
}

export function setPlayerInput(world, playerId, value) {
  const player = world.players.find((candidate) => candidate.id === playerId);
  if (player) {
    player.input = normalizeInput(value);
  }
}

function resolveDoor(player, previousX) {
  const halfWidth = WORLD.playerWidth / 2;
  const doorLeft = DOOR.x - DOOR.width / 2;
  const doorRight = DOOR.x + DOOR.width / 2;
  const overlapsVertically = player.y < DOOR.y + DOOR.height
    && player.y + WORLD.playerHeight > DOOR.y;

  if (!overlapsVertically) {
    return;
  }
  if (player.x + halfWidth <= doorLeft || player.x - halfWidth >= doorRight) {
    return;
  }

  if (previousX <= doorLeft) {
    player.x = doorLeft - halfWidth;
  } else if (previousX >= doorRight) {
    player.x = doorRight + halfWidth;
  } else {
    player.x = previousX;
  }
  player.vx = 0;
}

function respawn(player, world) {
  player.x = world.checkpoint.x + player.index * 1.5;
  player.y = world.checkpoint.y;
  player.vx = 0;
  player.vy = 0;
  player.grounded = false;
  player.jumpsUsed = 0;
  player.jumpHeld = false;
}

function stepPlayer(world, player, dt) {
  const direction = Number(player.input.right) - Number(player.input.left);
  player.vx = direction * WORLD.moveSpeed;
  if (direction !== 0) {
    player.facing = direction;
  }

  const jumpPressed = player.input.jump && !player.jumpHeld;
  if (jumpPressed && player.grounded) {
    player.vy = WORLD.jumpSpeed;
    player.grounded = false;
    player.jumpsUsed = 1;
  } else if (jumpPressed && world.abilityUnlocked && player.jumpsUsed < 2) {
    player.vy = WORLD.doubleJumpSpeed;
    player.jumpsUsed = 2;
  }
  player.jumpHeld = player.input.jump;

  player.vy = Math.max(player.vy - WORLD.gravity * dt, -WORLD.maxFallSpeed);

  const previousX = player.x;
  player.x += player.vx * dt;
  player.x = Math.max(1, Math.min(WORLD.width - 1, player.x));
  if (!world.puzzleSolved) {
    resolveDoor(player, previousX);
  }

  const previousY = player.y;
  player.y += player.vy * dt;
  player.grounded = false;

  if (player.vy <= 0) {
    let landingY = Infinity;
    const halfWidth = WORLD.playerWidth / 2;
    for (const platform of PLATFORMS) {
      const withinHorizontal = player.x + halfWidth > platform.x - platform.width / 2
        && player.x - halfWidth < platform.x + platform.width / 2;
      const crossedTop = previousY >= platform.y - 0.001 && player.y <= platform.y;
      if (withinHorizontal && crossedTop && platform.y < landingY) {
        landingY = platform.y;
      }
    }

    if (landingY < Infinity) {
      player.y = landingY;
      player.vy = 0;
      player.grounded = true;
      player.jumpsUsed = 0;
    }
  }

  if (player.y < -6) {
    respawn(player, world);
  }
}

function updatePlates(world) {
  for (const plate of world.plates) {
    plate.pressed = world.players.some((player) => (
      player.grounded
      && Math.abs(player.x - plate.x) <= plate.width / 2
      && Math.abs(player.y - plate.y) < 0.2
    ));
  }

  if (!world.puzzleSolved && world.plates.every((plate) => plate.pressed)) {
    world.puzzleSolved = true;
  }
}

function updateCrystal(world) {
  if (!world.puzzleSolved || world.abilityUnlocked) {
    return;
  }

  const collected = world.players.some((player) => {
    const dx = player.x - CRYSTAL.x;
    const dy = player.y + WORLD.playerHeight / 2 - CRYSTAL.y;
    return Math.hypot(dx, dy) <= CRYSTAL.radius;
  });

  if (collected) {
    world.abilityUnlocked = true;
    world.checkpoint = { x: 40, y: 2.5 };
  }
}

function updateExit(world) {
  if (!world.abilityUnlocked || world.players.length !== 2) {
    return;
  }

  const everyoneAtExit = world.players.every((player) => (
    player.grounded
    && Math.abs(player.x - EXIT.x) <= EXIT.width / 2
    && Math.abs(player.y - EXIT.y) < 0.75
  ));

  if (everyoneAtExit) {
    world.phase = 'complete';
  }
}

export function stepWorld(world, deltaSeconds) {
  if (world.phase !== 'playing' || world.players.length !== 2) {
    return;
  }

  const dt = Math.max(0, Math.min(deltaSeconds, 0.05));
  world.time += dt;
  for (const player of world.players) {
    stepPlayer(world, player, dt);
  }
  updatePlates(world);
  updateCrystal(world);
  updateExit(world);
}

export function getObjective(world) {
  if (world.players.length < 2) {
    return 'waiting';
  }
  if (world.phase === 'complete') {
    return 'complete';
  }
  if (!world.puzzleSolved) {
    return 'plates';
  }
  if (!world.abilityUnlocked) {
    return 'crystal';
  }
  return 'exit';
}

export function getPublicState(world) {
  return {
    phase: world.phase,
    objective: getObjective(world),
    time: world.time,
    puzzleSolved: world.puzzleSolved,
    abilityUnlocked: world.abilityUnlocked,
    checkpoint: { ...world.checkpoint },
    plates: world.plates.map((plate) => ({ ...plate })),
    players: world.players.map((player) => ({
      id: player.id,
      name: player.name,
      index: player.index,
      x: player.x,
      y: player.y,
      vx: player.vx,
      vy: player.vy,
      grounded: player.grounded,
      jumpsUsed: player.jumpsUsed,
      facing: player.facing
    }))
  };
}
