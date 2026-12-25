import { InputController } from './input.js';
import { GameNetwork } from './network.js';
import { GameScene } from './scene.js';
import { ROOM_CODE_LENGTH, normalizeRoomCode } from '../shared/protocol.js';

const byId = (id) => document.getElementById(id);
const ui = {
  canvas: byId('game-canvas'),
  menu: byId('menu'),
  name: byId('player-name'),
  roomInput: byId('room-code'),
  create: byId('create-room'),
  join: byId('join-room'),
  menuStatus: byId('menu-status'),
  menuError: byId('menu-error'),
  hud: byId('hud'),
  connection: byId('connection-status'),
  connectionLabel: byId('connection-label'),
  currentRoom: byId('current-room'),
  share: byId('share-room'),
  shareWait: byId('share-wait'),
  leave: byId('leave-room'),
  objectiveTitle: byId('objective-title'),
  objectiveDetail: byId('objective-detail'),
  ability: byId('ability-badge'),
  playerList: byId('player-list'),
  waitBanner: byId('wait-banner'),
  toast: byId('toast'),
  mouseHint: byId('mouse-hint'),
  complete: byId('complete-panel'),
  restart: byId('restart-room'),
  fatal: byId('fatal-error')
};

const OBJECTIVES = {
  waiting: ['Waiting for a second traveler', 'Share the invite link to begin.'],
  plates: ['Synchronize the plates', 'Both players must stand on the glowing floor plates at the same time.'],
  crystal: ['Claim the phase crystal', 'The gate is open. Pass through together and collect the crystal.'],
  exit: ['Ascend together', 'Double jump is unlocked. Press jump again in mid-air and reach the portal together.'],
  complete: ['Timeline restored', 'Both travelers reached the exit.']
};

let scene;
try {
  scene = new GameScene(ui.canvas, {
    onPointerLockChange: (locked) => {
      ui.mouseHint.textContent = locked
        ? 'Mouse locked · Move to look · Esc to release'
        : 'Click the scene to lock the mouse · Esc to release';
      ui.mouseHint.classList.toggle('is-locked', locked);
    }
  });
} catch {
  ui.menu.classList.add('hidden');
  ui.fatal.classList.remove('hidden');
}

if (scene) {
  startGame(scene);
}

function startGame(gameScene) {
  const input = new InputController();
  let latestState = null;
  let joined = false;
  let lastObjective = '';
  let lastFrame = performance.now();
  let lastInputSent = 0;
  let toastTimer = null;

  const network = new GameNetwork({
    onStatus: updateConnection,
    onJoined: handleJoined,
    onState: handleState,
    onError: showError,
    onClose: handleClose
  });

  function updateConnection(status) {
    const labels = {
      idle: 'Offline',
      connecting: 'Connecting',
      connected: 'Online',
      disconnected: 'Disconnected',
      error: 'Connection error'
    };
    ui.connection.dataset.status = status;
    ui.connectionLabel.textContent = labels[status] ?? status;
    if (!joined) {
      ui.menuStatus.textContent = status === 'connecting' ? 'Opening a secure room connection…' : '';
    }
  }

  function handleJoined(message) {
    joined = true;
    latestState = null;
    lastObjective = '';
    ui.menu.classList.add('hidden');
    ui.hud.classList.remove('hidden');
    ui.complete.classList.add('hidden');
    ui.menuError.textContent = '';
    ui.currentRoom.textContent = message.roomCode;
    gameScene.setInteractive(true);
    updateConnection('connected');

    const url = new URL(location.href);
    url.searchParams.set('room', message.roomCode);
    history.replaceState({}, '', url);
  }

  function handleState(state) {
    latestState = state;
    ui.currentRoom.textContent = state.roomCode;
    ui.waitBanner.classList.toggle('hidden', state.players.length === 2);
    ui.complete.classList.toggle('hidden', state.phase !== 'complete');
    gameScene.setInteractive(state.phase !== 'complete');
    updateObjective(state);
    updatePlayers(state);
  }

  function updateObjective(state) {
    const [title, detail] = OBJECTIVES[state.objective] ?? OBJECTIVES.waiting;
    ui.objectiveTitle.textContent = title;
    ui.objectiveDetail.textContent = detail;
    ui.ability.textContent = state.abilityUnlocked ? 'Double jump unlocked' : 'Double jump locked';
    ui.ability.classList.toggle('is-unlocked', state.abilityUnlocked);
    if (lastObjective && lastObjective !== state.objective) {
      showToast(title);
    }
    lastObjective = state.objective;
  }

  function updatePlayers(state) {
    const rows = [];
    for (let index = 0; index < 2; index += 1) {
      const player = state.players.find((candidate) => candidate.index === index);
      const row = document.createElement('div');
      row.className = 'player-row';
      const swatch = document.createElement('span');
      swatch.className = 'player-swatch';
      swatch.style.setProperty('--player-color', index === 0 ? '#45d7ff' : '#ffa84d');
      const name = document.createElement('span');
      name.className = 'player-name';
      row.append(swatch, name);

      if (player) {
        name.textContent = player.name;
        if (player.id === network.playerId) {
          const you = document.createElement('span');
          you.className = 'player-you';
          you.textContent = 'You';
          row.append(you);
        }
      } else {
        name.textContent = 'Open slot';
        name.classList.add('player-empty');
      }
      rows.push(row);
    }
    ui.playerList.replaceChildren(...rows);
  }

  function showToast(message) {
    clearTimeout(toastTimer);
    ui.toast.textContent = message;
    ui.toast.classList.add('is-visible');
    toastTimer = setTimeout(() => ui.toast.classList.remove('is-visible'), 2400);
  }

  function showError(message) {
    ui.menuError.textContent = message;
    if (joined) {
      showToast(message);
    }
  }

  function handleClose(wasJoined) {
    joined = false;
    latestState = null;
    gameScene.setInteractive(false);
    input.reset();
    ui.hud.classList.add('hidden');
    ui.menu.classList.remove('hidden');
    setMenuDisabled(false);
    if (wasJoined && !ui.menuError.textContent) {
      ui.menuStatus.textContent = 'Connection closed. Join the room again to reconnect.';
    }
  }

  function setMenuDisabled(disabled) {
    ui.create.disabled = disabled;
    ui.join.disabled = disabled;
    ui.name.disabled = disabled;
    ui.roomInput.disabled = disabled;
  }

  function connect(mode) {
    const name = ui.name.value.trim() || 'Traveler';
    const roomCode = normalizeRoomCode(ui.roomInput.value);
    ui.menuError.textContent = '';
    if (mode === 'join' && roomCode.length !== ROOM_CODE_LENGTH) {
      showError(`Enter the ${ROOM_CODE_LENGTH}-character room code.`);
      return;
    }
    setMenuDisabled(true);
    network.connect(mode, roomCode, name);
  }

  async function shareRoom() {
    const url = new URL(location.href);
    url.searchParams.set('room', ui.currentRoom.textContent);
    try {
      await navigator.clipboard.writeText(url.toString());
      showToast('Invite link copied');
    } catch {
      const field = document.createElement('textarea');
      field.value = url.toString();
      field.style.position = 'fixed';
      field.style.opacity = '0';
      document.body.appendChild(field);
      field.select();
      document.execCommand('copy');
      field.remove();
      showToast('Invite link copied');
    }
  }

  function leaveRoom() {
    network.disconnect();
    handleClose(false);
    const url = new URL(location.href);
    url.searchParams.delete('room');
    history.replaceState({}, '', url);
  }

  ui.create.addEventListener('click', () => connect('create'));
  ui.join.addEventListener('click', () => connect('join'));
  ui.roomInput.addEventListener('input', () => {
    ui.roomInput.value = normalizeRoomCode(ui.roomInput.value);
  });
  ui.name.addEventListener('keydown', (event) => {
    if (event.key === 'Enter') {
      connect('create');
    }
  });
  ui.roomInput.addEventListener('keydown', (event) => {
    if (event.key === 'Enter') {
      connect('join');
    }
  });
  ui.share.addEventListener('click', shareRoom);
  ui.shareWait.addEventListener('click', shareRoom);
  ui.leave.addEventListener('click', leaveRoom);
  ui.restart.addEventListener('click', () => network.restart());
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      input.reset();
    }
  });

  ui.roomInput.value = normalizeRoomCode(new URLSearchParams(location.search).get('room'));

  function frame(now) {
    const dt = Math.min((now - lastFrame) / 1000, 0.05);
    lastFrame = now;
    if (joined && now - lastInputSent >= 1000 / 30) {
      network.sendInput(input.sample());
      lastInputSent = now;
    }
    gameScene.update(latestState, dt);
    requestAnimationFrame(frame);
  }

  requestAnimationFrame(frame);
}
