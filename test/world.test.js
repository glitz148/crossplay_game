import test from 'node:test';
import assert from 'node:assert/strict';
import {
  addPlayer,
  createWorld,
  getPublicState,
  removePlayer,
  stepWorld
} from '../shared/world.js';

function createPair() {
  const world = createWorld();
  addPlayer(world, { id: 'player-a-0001', name: 'Nova' });
  addPlayer(world, { id: 'player-b-0001', name: 'Sol' });
  return world;
}

function stepFrames(world, frames = 1) {
  for (let frame = 0; frame < frames; frame += 1) {
    stepWorld(world, 1 / 60);
  }
}

test('a round starts with two players and resets when one leaves', () => {
  const world = createWorld();
  addPlayer(world, { id: 'player-a-0001', name: 'Nova' });
  assert.equal(world.phase, 'waiting');

  addPlayer(world, { id: 'player-b-0001', name: 'Sol' });
  assert.equal(world.phase, 'playing');
  assert.equal(world.players.length, 2);

  removePlayer(world, 'player-b-0001');
  assert.equal(world.phase, 'waiting');
  assert.equal(world.players.length, 1);
  assert.equal(world.players[0].index, 0);
  assert.equal(world.players[0].x, 4);
});

test('both plates must be pressed together and the gate stays solved', () => {
  const world = createPair();
  const [first, second] = world.players;
  first.x = 16;
  second.x = 4;
  stepFrames(world);

  assert.equal(world.plates[0].pressed, true);
  assert.equal(world.plates[1].pressed, false);
  assert.equal(world.puzzleSolved, false);

  second.x = 24;
  stepFrames(world);
  assert.equal(world.puzzleSolved, true);

  first.x = 8;
  second.x = 10;
  stepFrames(world);
  assert.equal(world.puzzleSolved, true);
});

test('the locked door blocks movement until the puzzle is solved', () => {
  const world = createPair();
  const [first] = world.players;
  first.x = 30;
  first.input.right = true;
  stepFrames(world, 30);

  assert.ok(Math.abs(first.x - 30.8) < 0.001, `expected door stop at 30.8, got ${first.x}`);

  world.puzzleSolved = true;
  stepFrames(world, 30);
  assert.ok(first.x > 32, `expected player to cross the open door, got ${first.x}`);
});

test('the crystal sets a checkpoint and enables a second jump', () => {
  const world = createPair();
  const [first, second] = world.players;
  world.puzzleSolved = true;
  first.x = 38;
  stepFrames(world);

  assert.equal(world.abilityUnlocked, true);
  assert.deepEqual(world.checkpoint, { x: 40, y: 2.5 });

  second.input.jump = true;
  stepFrames(world);
  assert.equal(second.jumpsUsed, 1);
  second.input.jump = false;
  stepFrames(world);
  second.input.jump = true;
  stepFrames(world);

  assert.equal(second.jumpsUsed, 2);
  assert.ok(second.vy > 0);
});

test('a second jump is rejected before the crystal is collected', () => {
  const world = createPair();
  const [first] = world.players;
  first.input.jump = true;
  stepFrames(world);
  first.input.jump = false;
  stepFrames(world);
  first.input.jump = true;
  stepFrames(world);

  assert.equal(world.abilityUnlocked, false);
  assert.equal(first.jumpsUsed, 1);
});

test('the exit completes only when both players arrive', () => {
  const world = createPair();
  const [first, second] = world.players;
  world.abilityUnlocked = true;
  first.x = 74;
  first.y = 11;
  first.grounded = true;
  stepFrames(world);
  assert.equal(world.phase, 'playing');

  second.x = 74;
  second.y = 11;
  second.grounded = true;
  stepFrames(world);
  assert.equal(world.phase, 'complete');
  assert.equal(getPublicState(world).objective, 'complete');
});

test('falling into the skyway respawns at the latest checkpoint', () => {
  const world = createPair();
  const [first] = world.players;
  world.checkpoint = { x: 40, y: 2.5 };
  first.x = 60;
  first.y = -7;
  stepFrames(world);

  assert.equal(first.x, 40);
  assert.equal(first.y, 2.5);
  assert.equal(first.vx, 0);
  assert.equal(first.vy, 0);
});

test('public state contains rendering data but not private input state', () => {
  const world = createPair();
  const state = getPublicState(world);
  assert.equal(state.objective, 'plates');
  assert.equal(state.players.length, 2);
  assert.equal('input' in state.players[0], false);
  assert.equal('jumpHeld' in state.players[0], false);
});
