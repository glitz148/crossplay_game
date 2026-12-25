export const ROOM_CODE_LENGTH = 5;
export const ROOM_CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

export const MESSAGE = Object.freeze({
  CREATE: 'room:create',
  JOIN: 'room:join',
  JOINED: 'room:joined',
  INPUT: 'input',
  STATE: 'state',
  ERROR: 'room:error',
  RESTART: 'room:restart'
});

export function normalizeRoomCode(value) {
  return String(value ?? '')
    .toUpperCase()
    .split('')
    .filter((character) => ROOM_CODE_ALPHABET.includes(character))
    .join('')
    .slice(0, ROOM_CODE_LENGTH);
}

export function validatePlayer(value) {
  const id = String(value?.id ?? '');
  if (!/^[A-Za-z0-9-]{8,64}$/.test(id)) {
    throw new Error('Invalid player identity.');
  }

  const name = String(value?.name ?? 'Traveler').trim().slice(0, 16) || 'Traveler';
  return { id, name };
}

export function normalizeInput(value) {
  return {
    left: Boolean(value?.left),
    right: Boolean(value?.right),
    jump: Boolean(value?.jump)
  };
}
