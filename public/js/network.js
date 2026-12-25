import { MESSAGE, normalizeRoomCode } from '../shared/protocol.js';

function createPlayerId() {
  if (globalThis.crypto?.randomUUID) {
    return globalThis.crypto.randomUUID();
  }
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 12)}`;
}

function storedPlayerId() {
  try {
    const key = 'echoes-two-player-id';
    const existing = sessionStorage.getItem(key);
    if (existing) {
      return existing;
    }
    const created = createPlayerId();
    sessionStorage.setItem(key, created);
    return created;
  } catch {
    return createPlayerId();
  }
}

export class GameNetwork {
  constructor(callbacks = {}) {
    this.callbacks = callbacks;
    this.playerId = storedPlayerId();
    this.socket = null;
    this.joined = false;
    this.roomCode = '';
    this.name = 'Traveler';
    this.mode = 'join';
  }

  connect(mode, roomCode, name) {
    this.disconnect();
    this.mode = mode;
    this.roomCode = normalizeRoomCode(roomCode);
    this.name = String(name).trim().slice(0, 16) || 'Traveler';
    this.joined = false;

    const protocol = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const socket = new WebSocket(`${protocol}//${location.host}/ws`);
    this.socket = socket;
    this.callbacks.onStatus?.('connecting');

    socket.addEventListener('open', () => {
      const type = mode === 'create' ? MESSAGE.CREATE : MESSAGE.JOIN;
      socket.send(JSON.stringify({
        type,
        roomCode: this.roomCode,
        player: { id: this.playerId, name: this.name }
      }));
    });

    socket.addEventListener('message', (event) => {
      let message;
      try {
        message = JSON.parse(event.data);
      } catch {
        this.callbacks.onError?.('The server sent an invalid response.');
        return;
      }

      if (message.type === MESSAGE.JOINED) {
        this.joined = true;
        this.roomCode = message.roomCode;
        this.callbacks.onJoined?.(message);
      } else if (message.type === MESSAGE.STATE) {
        this.callbacks.onState?.(message.state);
      } else if (message.type === MESSAGE.ERROR) {
        this.callbacks.onError?.(message.message);
        socket.close();
      }
    });

    socket.addEventListener('error', () => {
      if (this.socket === socket) {
        this.callbacks.onStatus?.('error');
      }
    });

    socket.addEventListener('close', () => {
      if (this.socket !== socket) {
        return;
      }
      const wasJoined = this.joined;
      this.joined = false;
      this.socket = null;
      this.callbacks.onStatus?.('disconnected');
      this.callbacks.onClose?.(wasJoined);
    });
  }

  sendInput(input) {
    if (this.joined && this.socket?.readyState === WebSocket.OPEN) {
      this.socket.send(JSON.stringify({ type: MESSAGE.INPUT, input }));
    }
  }

  restart() {
    if (this.joined && this.socket?.readyState === WebSocket.OPEN) {
      this.socket.send(JSON.stringify({ type: MESSAGE.RESTART }));
    }
  }

  disconnect() {
    const socket = this.socket;
    this.socket = null;
    this.joined = false;
    if (socket) {
      socket.close();
    }
    this.callbacks.onStatus?.('idle');
  }
}
