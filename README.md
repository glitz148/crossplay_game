# Echoes // Two

A browser-based, two-player online 3D puzzle-platformer prototype. Two travelers share an authoritative game world, solve a synchronization puzzle, unlock a double-jump phase crystal, and escape across a broken skyway together.

## Features

- Online browser cross-play with five-character private room codes and invite links
- Server-authoritative physics and shared puzzle progression
- Three.js 3D rendering with a responsive follow camera
- Pointer Lock mouse look: click the scene to capture the mouse, move to look, and press **Esc** to release; no drag controls
- Keyboard, standard gamepad, and mobile touch controls
- Cooperative pressure plates, a persistent gate, checkpoints, a shared ability unlock, and a two-player exit
- Responsive HUD with objectives, player status, connection state, and restart support

## Run locally

Requirements: Node.js 20 or newer.

```bash
npm install
npm start
```

Open `http://127.0.0.1:3000`. Create a room in one browser and join with the room code in a second browser.

The server binds to `127.0.0.1` by default. `HOST` and `PORT` can be set to match a hosting provider.

## Play

1. Create a room and copy the invite link, or enter an existing room code.
2. Both players stand on the two glowing floor plates simultaneously.
3. Pass through the opened gate and collect the phase crystal.
4. Use the unlocked double jump to cross the skyway. Press jump again while airborne.
5. Bring both players into the exit portal to complete the round.

### Controls

| Action | Keyboard | Gamepad | Touch |
| --- | --- | --- | --- |
| Move | A / D or left / right arrows | Left stick or D-pad | On-screen arrows |
| Jump / double jump | W, up arrow, or Space | South face button | JUMP |
| Mouse look | Click scene, then move mouse; Esc releases | Automatic follow camera | Automatic follow camera |

## Cross-device deployment

Deploy the Node.js process to a host reachable by both players. The same process serves the HTML client and WebSocket endpoint, so no separate static host is required.

- Use HTTPS in production; the browser automatically switches from `ws://` to `wss://`.
- Forward WebSocket upgrades on `/ws` if using a reverse proxy.
- Set `HOST` and `PORT` according to the hosting provider.
- Install with `npm ci` and start with `npm start`; there is no client build step.

### Publish with Render

The included `render.yaml` defines a free Render Node.js web service with HTTPS, WebSocket support, and a `/health` check. Render supplies the `PORT` value automatically.

1. Open the Render Dashboard and choose **New > Blueprint**.
2. Connect `glitz148/crossplay_game` and select the branch containing `render.yaml`—this pull request branch for testing, or `main` after merging.
3. Review the free-instance plan and choose **Deploy Blueprint**.
4. When the deploy finishes, open the `onrender.com` URL shown in the Render Dashboard. That is the playable game link to share with player two.

Free instances can sleep between visits, so the first request after inactivity may take longer. See the [Render Blueprint guide](https://render.com/docs/infrastructure-as-code) for dashboard details.

## Verification

```bash
npm run check
npm test
```

The tests cover round lifecycle, cooperative plates, door collision, ability gating, double jump, checkpoints, the two-player exit, public state, static hosting, and a real loopback WebSocket session with two clients.

## Project layout

- `public/` — HTML, CSS, input, networking, UI, and Three.js renderer
- `server/` — static HTTP hosting, room lifecycle, and simulation loop
- `shared/` — protocol validation and authoritative world simulation
- `test/` — world unit tests and HTTP/WebSocket integration tests

## Prototype limits

Rooms and progression are stored in memory on one Node.js process. There are no accounts, matchmaking, persistent saves, or multi-server room coordination. A disconnect resets the current round, and rooms disappear when empty. The included level is a compact vertical slice rather than a full Metroidvania map.
