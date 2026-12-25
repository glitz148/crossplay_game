import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import WebSocket from 'ws';
import { createGameServer } from '../server/app.js';
import { MESSAGE } from '../shared/protocol.js';

function createClient(url) {
  const socket = new WebSocket(url);
  const opened = once(socket, 'open');
  const backlog = [];
  const waiters = new Set();

  socket.on('message', (raw) => {
    const message = JSON.parse(String(raw));
    for (const waiter of [...waiters]) {
      if (waiter.predicate(message)) {
        clearTimeout(waiter.timer);
        waiters.delete(waiter);
        waiter.resolve(message);
        return;
      }
    }
    backlog.push(message);
  });

  return {
    socket,
    opened,
    send(message) {
      socket.send(JSON.stringify(message));
    },
    waitFor(predicate, timeout = 3000) {
      const index = backlog.findIndex(predicate);
      if (index >= 0) {
        return Promise.resolve(backlog.splice(index, 1)[0]);
      }
      return new Promise((resolve, reject) => {
        const waiter = { predicate, resolve, timer: null };
        waiter.timer = setTimeout(() => {
          waiters.delete(waiter);
          reject(new Error('Timed out waiting for a WebSocket message.'));
        }, timeout);
        waiters.add(waiter);
      });
    }
  };
}

const isType = (type) => (message) => message.type === type;

test('HTTP hosting and two-player WebSocket rooms work end to end', async () => {
  const app = createGameServer();
  const address = await app.listen(0, '127.0.0.1');
  const base = `http://127.0.0.1:${address.port}`;
  const socketUrl = `ws://127.0.0.1:${address.port}/ws`;
  const clients = [];

  try {
    const page = await fetch(`${base}/`);
    assert.equal(page.status, 200);
    assert.match(await page.text(), /ECHOES/);

    const clientModule = await fetch(`${base}/js/game.js`);
    assert.equal(clientModule.status, 200);
    assert.match(clientModule.headers.get('content-type'), /text\/javascript/);

    const three = await fetch(`${base}/vendor/three/three.module.js`);
    assert.equal(three.status, 200);
    assert.ok((await three.text()).length > 1000);

    for (const modulePath of [
      '/js/scene.js',
      '/js/network.js',
      '/js/input.js',
      '/shared/protocol.js',
      '/shared/world.js',
      '/vendor/three/three.core.js'
    ]) {
      const moduleResponse = await fetch(`${base}${modulePath}`);
      assert.equal(moduleResponse.status, 200, `${modulePath} should be served`);
      assert.match(moduleResponse.headers.get('content-type'), /text\/javascript/);
    }

    const health = await fetch(`${base}/health`);
    assert.deepEqual(await health.json(), { ok: true, rooms: 0 });

    const first = createClient(socketUrl);
    clients.push(first);
    await first.opened;
    first.send({
      type: MESSAGE.CREATE,
      player: { id: 'player-a-0001', name: 'Nova' }
    });
    const joinedFirst = await first.waitFor(isType(MESSAGE.JOINED));
    const roomCode = joinedFirst.roomCode;
    assert.equal(roomCode.length, 5);

    const second = createClient(socketUrl);
    clients.push(second);
    await second.opened;
    second.send({
      type: MESSAGE.JOIN,
      roomCode,
      player: { id: 'player-b-0001', name: 'Sol' }
    });
    await second.waitFor(isType(MESSAGE.JOINED));

    const paired = await first.waitFor((message) => (
      message.type === MESSAGE.STATE && message.state.players.length === 2
    ));
    assert.equal(paired.state.roomCode, roomCode);
    assert.equal(paired.state.objective, 'plates');
    assert.deepEqual(paired.state.players.map((player) => player.name), ['Nova', 'Sol']);

    first.send({ type: MESSAGE.INPUT, input: { right: true } });
    const moved = await first.waitFor((message) => {
      if (message.type !== MESSAGE.STATE) {
        return false;
      }
      const player = message.state.players.find((candidate) => candidate.id === 'player-a-0001');
      return player?.x > 4;
    });
    assert.ok(moved.state.players[0].x > 4);

    const third = createClient(socketUrl);
    clients.push(third);
    await third.opened;
    third.send({
      type: MESSAGE.JOIN,
      roomCode,
      player: { id: 'player-c-0001', name: 'Echo' }
    });
    const rejection = await third.waitFor(isType(MESSAGE.ERROR));
    assert.match(rejection.message, /two players/);

    app.rooms.get(roomCode).world.phase = 'complete';
    first.send({ type: MESSAGE.RESTART });
    const restarted = await second.waitFor((message) => (
      message.type === MESSAGE.STATE && message.state.phase === 'playing' && message.state.time === 0
    ));
    assert.equal(restarted.state.abilityUnlocked, false);

    second.socket.close();
    const alone = await first.waitFor((message) => (
      message.type === MESSAGE.STATE && message.state.players.length === 1
    ));
    assert.equal(alone.state.objective, 'waiting');
    assert.equal(alone.state.players[0].name, 'Nova');
  } finally {
    for (const client of clients) {
      client.socket.terminate();
    }
    await app.close();
  }
});
