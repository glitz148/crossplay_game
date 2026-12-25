import { randomInt } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { dirname, extname, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import WebSocket, { WebSocketServer } from 'ws';
import {
  MESSAGE,
  ROOM_CODE_ALPHABET,
  ROOM_CODE_LENGTH,
  normalizeInput,
  normalizeRoomCode,
  validatePlayer
} from '../shared/protocol.js';
import {
  addPlayer,
  createWorld,
  getPublicState,
  removePlayer,
  resetRound,
  setPlayerInput,
  stepWorld
} from '../shared/world.js';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const PUBLIC_DIR = resolve(ROOT, 'public');
const SHARED_DIR = resolve(ROOT, 'shared');
const THREE_DIR = resolve(ROOT, 'node_modules/three/build');
const MIME_TYPES = {
  '.css': 'text/css; charset=utf-8',
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.svg': 'image/svg+xml'
};

function resolveStaticFile(pathname) {
  let decoded;
  try {
    decoded = decodeURIComponent(pathname);
  } catch {
    return null;
  }

  if (decoded === '/') {
    return resolve(PUBLIC_DIR, 'index.html');
  }

  let base = PUBLIC_DIR;
  let relative = decoded.slice(1);
  if (decoded.startsWith('/vendor/three/')) {
    base = THREE_DIR;
    relative = decoded.slice('/vendor/three/'.length);
  } else if (decoded.startsWith('/shared/')) {
    base = SHARED_DIR;
    relative = decoded.slice('/shared/'.length);
  }

  if (!relative || relative.includes('\0')) {
    return null;
  }

  const filePath = resolve(base, relative);
  if (filePath !== base && !filePath.startsWith(`${base}${sep}`)) {
    return null;
  }
  return filePath;
}

export function createGameServer() {
  const rooms = new Map();
  const contexts = new Map();
  let simulationTimer = null;
  let tick = 0;

  function send(socket, type, payload = {}) {
    if (socket.readyState === WebSocket.OPEN) {
      socket.send(JSON.stringify({ type, ...payload }));
    }
  }

  function sendError(socket, message) {
    send(socket, MESSAGE.ERROR, { message });
  }

  function broadcast(room) {
    const state = { ...getPublicState(room.world), roomCode: room.code };
    for (const socket of room.clients.values()) {
      send(socket, MESSAGE.STATE, { state });
    }
  }

  function makeRoomCode() {
    let code = '';
    do {
      code = Array.from(
        { length: ROOM_CODE_LENGTH },
        () => ROOM_CODE_ALPHABET[randomInt(ROOM_CODE_ALPHABET.length)]
      ).join('');
    } while (rooms.has(code));
    return code;
  }

  function leaveCurrentRoom(socket) {
    const context = contexts.get(socket);
    contexts.delete(socket);
    if (!context) {
      return;
    }

    const room = rooms.get(context.roomCode);
    if (!room || room.clients.get(context.playerId) !== socket) {
      return;
    }

    room.clients.delete(context.playerId);
    removePlayer(room.world, context.playerId);
    if (room.clients.size === 0) {
      rooms.delete(room.code);
    } else {
      broadcast(room);
    }
  }

  function joinRoom(socket, room, identity) {
    if (room.clients.size >= 2 && !room.clients.has(identity.id)) {
      sendError(socket, 'This room already has two players.');
      return;
    }

    const player = addPlayer(room.world, identity);
    room.clients.set(identity.id, socket);
    contexts.set(socket, { roomCode: room.code, playerId: identity.id });
    send(socket, MESSAGE.JOINED, {
      roomCode: room.code,
      playerId: identity.id,
      playerIndex: player.index
    });
    broadcast(room);
  }

  function handleMessage(socket, rawMessage) {
    let message;
    try {
      message = JSON.parse(String(rawMessage));
    } catch {
      sendError(socket, 'Invalid message.');
      return;
    }

    if (message.type === MESSAGE.CREATE || message.type === MESSAGE.JOIN) {
      if (contexts.has(socket)) {
        sendError(socket, 'Leave the current room before joining another.');
        return;
      }

      let identity;
      try {
        identity = validatePlayer(message.player);
      } catch (error) {
        sendError(socket, error.message);
        return;
      }

      if (message.type === MESSAGE.CREATE) {
        const code = makeRoomCode();
        const room = { code, world: createWorld(), clients: new Map() };
        rooms.set(code, room);
        joinRoom(socket, room, identity);
        return;
      }

      const code = normalizeRoomCode(message.roomCode);
      const room = rooms.get(code);
      if (!room) {
        sendError(socket, 'Room not found. Check the code and try again.');
        return;
      }
      joinRoom(socket, room, identity);
      return;
    }

    const context = contexts.get(socket);
    const room = context ? rooms.get(context.roomCode) : null;
    if (!context || !room) {
      sendError(socket, 'Join a room first.');
      return;
    }

    if (message.type === MESSAGE.INPUT) {
      setPlayerInput(room.world, context.playerId, normalizeInput(message.input));
    } else if (message.type === MESSAGE.RESTART && room.world.phase === 'complete') {
      resetRound(room.world);
      broadcast(room);
    }
  }

  const httpServer = createServer(async (request, response) => {
    response.setHeader('X-Content-Type-Options', 'nosniff');
    response.setHeader('Referrer-Policy', 'no-referrer');

    const pathname = new URL(request.url, 'http://localhost').pathname;
    if (pathname === '/health') {
      const body = JSON.stringify({ ok: true, rooms: rooms.size });
      response.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      response.end(request.method === 'HEAD' ? undefined : body);
      return;
    }

    if (request.method !== 'GET' && request.method !== 'HEAD') {
      response.writeHead(405, { Allow: 'GET, HEAD' });
      response.end('Method not allowed');
      return;
    }

    const filePath = resolveStaticFile(pathname);
    if (!filePath) {
      response.writeHead(400);
      response.end('Bad request');
      return;
    }

    try {
      const body = await readFile(filePath);
      response.writeHead(200, {
        'Content-Type': MIME_TYPES[extname(filePath)] ?? 'application/octet-stream',
        'Content-Length': body.length,
        'Cache-Control': pathname.startsWith('/vendor/') ? 'public, max-age=3600' : 'no-cache'
      });
      response.end(request.method === 'HEAD' ? undefined : body);
    } catch (error) {
      response.writeHead(error.code === 'ENOENT' || error.code === 'EISDIR' ? 404 : 500);
      response.end(error.code === 'ENOENT' || error.code === 'EISDIR' ? 'Not found' : 'Server error');
    }
  });

  const webSocketServer = new WebSocketServer({ server: httpServer, path: '/ws', maxPayload: 16 * 1024 });
  webSocketServer.on('connection', (socket) => {
    socket.on('message', (rawMessage) => handleMessage(socket, rawMessage));
    socket.on('close', () => leaveCurrentRoom(socket));
    socket.on('error', () => leaveCurrentRoom(socket));
  });

  function startSimulation() {
    if (simulationTimer) {
      return;
    }
    simulationTimer = setInterval(() => {
      tick = (tick + 1) % 3;
      for (const room of rooms.values()) {
        stepWorld(room.world, 1 / 60);
        if (tick === 0) {
          broadcast(room);
        }
      }
    }, 1000 / 60);
  }

  function listen(port = 3000, host = '127.0.0.1') {
    return new Promise((resolveListen, rejectListen) => {
      httpServer.once('error', rejectListen);
      httpServer.listen(port, host, () => {
        httpServer.off('error', rejectListen);
        startSimulation();
        resolveListen(httpServer.address());
      });
    });
  }

  async function close() {
    if (simulationTimer) {
      clearInterval(simulationTimer);
      simulationTimer = null;
    }
    for (const socket of webSocketServer.clients) {
      socket.terminate();
    }
    contexts.clear();
    rooms.clear();
    await new Promise((resolveClose) => webSocketServer.close(resolveClose));
    if (httpServer.listening) {
      await new Promise((resolveClose, rejectClose) => {
        httpServer.close((error) => error ? rejectClose(error) : resolveClose());
      });
    }
  }

  return { httpServer, webSocketServer, rooms, listen, close };
}
