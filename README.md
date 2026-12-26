# Crossplay Game — World's Hardest Game style Co-op Dodge (Godot 4)

A top-down 2D cooperative dodging game for **up to 4 players**, inspired by *World's Hardest Game*. Built with **Godot 4** (GDScript, no plugins, no external assets — all visuals are drawn in code).

Dodge patrolling enemies, spinning bars, purple chasers, and turret projectiles, collect every coin, and get the **whole team** into the green goal zone. One touch from a hazard and you **respawn at the start** (with a short invulnerability window) — the team death counter keeps score and **all collected coins respawn for everyone**. Every room is a **32-pillar maze** with two cyan speed pads and four animated visual themes; selected rooms add green conveyor floors, and odd-numbered rooms add linked purple portals. Lava rooms add deadly animated tiles, spinning bars and chasers add moving hazards, turrets fire telegraphed shots, cracked floors collapse, conveyor floors redirect movement, and multiplayer rooms add team switches or timed buttons with synchronized gates. 20 levels of escalating difficulty, played back-to-back. Later levels add mirrored layouts, extra phase-offset patrollers on the same lines, more coins placed directly on patrol routes, and enemies faster than the player (up to 400 px/s vs your 260). One player hosts over LAN or an internet room-code relay; everyone else joins by IP or a six-character code. **Touchscreen supported** (on-screen joystick).

## Requirements

- **Godot 4.7+** (standard build, not .NET). Verified on **4.7.1** and **4.8**.
- No assets, plugins, or WebRTC extension needed.
- LAN play needs no server. Internet room codes need a separately deployed relay; a public relay is not started by the game.

## Run it

1. Open Godot → **Import** → select `project.godot` → **Import & Edit**.
2. Press **F5**.
3. In the lobby:
   - **Host:** enter your name → **Host Game**. The status line shows your LAN IP(s) — share one with the other players.
   - **Everyone else:** enter the host's IP → **Join Game**.
   - **Host:** press **Start Game** (solo start is allowed for practice).
4. Survive all 20 rooms; after the last one everyone returns to the lobby.
5. Same-machine test: host, then run a second instance and join via `127.0.0.1`.

## Internet room codes

### Play with a code

The shared project must already contain the relay address from `scripts/online_config.gd`, and the relay must be running.

1. Both players open the same project version and press **F5**.
2. The host enters a name and clicks **Host Online**.
3. The host sends the displayed **6-character room code** to the other players by chat.
4. Each other player enters that code and clicks **Join with Code**.
5. The host clicks **Start Game** once everyone appears in the player list.

Players do not enter IP addresses, open ports, install extensions, or edit code. Up to 4 players can share a room.

### Run a relay locally

```bash
godot --headless --path . res://relay/relay_server.tscn -- --bind=127.0.0.1 --port=9080
```

The default `DEFAULT_RELAY_URL` is `ws://127.0.0.1:9080`. Room game ports are allocated from `9100` upward. The bind address defaults to loopback for safe local use.

### Deploy a relay for internet play

- Deploy `relay/relay_server.tscn` on a server you control with Godot 4.7+.
- Set its `--bind`, `--port`, `--room-port-start`, `--public-host`, and `--public-scheme` arguments for that server. The control port and every allocated room port must be reachable by players; the default room range is `9100`–`9199`.
- Set `DEFAULT_RELAY_URL` in `scripts/online_config.gd` to the control WebSocket URL **before sharing the project**.
- Use `wss://` through a TLS-capable WebSocket reverse proxy for internet play. The relay does not terminate TLS itself, so the proxy must cover both the control port and room ports. Restrict the port range and add connection/rate limits at the proxy.
- Room codes are capabilities, not user accounts. Share them only with intended players. The relay limits rooms to 4 players, allocates at most 100 rooms, and caps control packets at 16 KiB.

## Controls

| Action | Keyboard | Touchscreen |
|---|---|---|
| Move | WASD / arrow keys | Virtual joystick (bottom-left) |
| Lobby UI | Mouse | Tap (touch → mouse emulation enabled) |

Touch controls appear automatically on touch devices / mobile exports. Landscape orientation is set for handhelds.

## The 20 levels

Every room has **32 internal pillars** and **2 boost pads**; odd-numbered rooms also have **1 linked portal pair**. Themes cycle through Harbor, Sunset, Toxic, and Arcade. Rooms 3, 8, 12, and 17 are navigation-focused mazes, while every other mechanic is layered on top of the same pillar-layout rules.

- **Pillar mazes:** all 20 rooms, with 32 internal pillars each
- **Lava:** rooms 5, 10, 15, and 20
- **Chasers:** rooms 2, 6, 10, 15, and 20 (seven total)
- **Conveyors:** rooms 2, 6, 9, 13, 16, and 19 (12 tiles total)
- **Turrets:** rooms 3, 8, 12, and 17 (five total, with pillars blocking shots)
- **Crumbling floors:** rooms 3, 8, 12, and 17 (eight tiles total)
- **Spinning bars:** rooms 6, 9, 13, 16, and 19 (seven bars total; later rooms add faster and paired bars)
- **Team switches:** rooms 4, 11, and 18
- **Timed buttons:** rooms 7 and 14

| # | Room | Enemies | Coins | Max speed |
|---|---|---|---|---|
| 1 | Warm Up | 6 | 0 | 144 |
| 2 | Crossfire | 9 | 2 | 156 |
| 3 | Pillars Maze | 9 | 3 | 192 |
| 4 | Orbit Switches | 12 | 4 | 204 |
| 5 | Hardest Lava | 18 | 5 | 264 |
| 6 | Reverse Spin (mirrored) | 9 | 1 | 168 |
| 7 | Crossfire II Buttons (mirrored) | 12 | 3 | 182 |
| 8 | Slalom Maze (mirrored) | 12 | 5 | 224 |
| 9 | Ring of Fire (mirrored) | 15 | 6 | 238 |
| 10 | Gauntlet Lava (mirrored) | 24 | 7 | 308 |
| 11 | Crossfire III Switches | 15 | 4 | 218 |
| 12 | Pillar Hell Maze | 15 | 5 | 256 |
| 13 | Orbit II Spin | 18 | 7 | 272 |
| 14 | Onslaught Buttons | 27 | 8 | 352 |
| 15 | Bullet Hell Lava (mirrored) | 15 | 3 | 227 |
| 16 | Crossfire IV Spin (mirrored) | 18 | 5 | 246 |
| 17 | Pillar Storm Maze (mirrored) | 18 | 7 | 302 |
| 18 | Final Orbit Switches (mirrored) | 21 | 8 | 306 |
| 19 | Impossible Spin (mirrored) | 30 | 9 | 400 |
| 20 | The End Lava | 33 | 10 | 400 |

## Rules

- **Enemies** patrol back and forth along waypoint paths (some loop around a circuit). Touching one costs you a respawn at your spawn point and +1 to the team death counter.
- **Chasers:** purple diamonds pursue the nearest player outside safe zones using host-side grid pathfinding around pillars and gates. They move slower than players, repath four times per second, return home beyond their leash radius, and cannot enter spawn or goal safe zones. Contact causes the usual respawn and team coin reset.
- **Turrets:** orange hubs lock their aim during a **0.65 s telegraph**, then fire host-synchronized projectiles. Pillars and gates block shots, and projectiles despawn at spawn/goal safe zones, so walls provide real cover. Touching a hub or projectile causes the usual respawn and coin reset.
- **Death resets coins:** every collected coin in the room respawns for the whole team whenever any player dies. A 0.75 s pickup lockout makes the reset visible and prevents instant re-collection. Switches stay active and button timers continue.
- **Lava:** orange animated tiles kill on contact just like enemies, including the respawn and team coin reset. Spawn protection also protects against lava.
- **Crumbling floors:** cracked tiles flash a warning shortly after being stepped on, collapse into a deadly pit, and later rearm. Players must leave a tile before it can trigger again. Anyone standing in the pit when it collapses gets the usual respawn and team coin reset.
- **Spinning bars:** red-orange lines rotate around a glowing hub. Contact causes a respawn and the usual team coin reset. Their angles are host-synchronized, and their sweeps are placed clear of walls, spawns, goals, portals, and boost pads so those areas remain safe.
- **Pillar mazes:** every room has 32 internal pillars creating alternate routes and chokepoints. Every spawn, coin, goal, switch, button, boost, portal, conveyor, and chaser hub is validated as reachable; objective routes are also checked with gates closed.
- **Team switches:** cyan lever switches stay active once touched. Activate every switch in the room to open its orange `D` gates permanently and satisfy the goal requirement.
- **Timed buttons:** purple buttons open their orange `E` gates for **6 seconds**. Leave and re-enter a button to trigger it again. The goal counts only while a button timer is active, so one player can trigger it while teammates regroup.
- **Spawn protection:** 2 s at room start and 1.5 s after each respawn, so you can't be spawn-camped.
- **Coins** must ALL be collected before the goal counts — split up and grab them while dodging, and protect your progress by staying alive.
- **Boost pads:** cyan pads multiply your movement speed by **1.5×** while you stand on them. Their chevrons show a suggested direction.
- **Conveyors:** green animated floor tiles add directional push to keyboard and touch movement. Their strength scales by room and overlapping forces are capped at **150 px/s**, so players can always counter them.
- **Portals:** purple ring pairs teleport you to the linked exit. Teleports are host-synchronized and have a 1.25 s cooldown to prevent immediate bounce-back.
- **Themes and decor:** four color themes, animated ambient motes, lamps, plants, crates, and floor decals make each room distinct. Decor is cosmetic and has no collision.
- **Win a room:** every player standing inside the green goal zone at the same time (with all coins collected). Rooms auto-advance; after room 20 you return to the lobby.

## Project structure

```
project.godot              Config, autoloads (InputSetup, NetworkManager, TouchInput), touch/landscape settings
scenes/
  main.tscn                Root: swaps between lobby and game screens (rebuilds game per room)
  lobby.tscn               Lobby UI (host/join/start/leave, player list)
  game.tscn                Game world containers (Features, Walls, Enemies, Coins, Players)
  player.tscn              CharacterBody2D player (top-down, circle collider)
  enemy.tscn               Patrolling enemy visual (red circle)
  coin.tscn                Collectible coin visual (gold, pulsing, respawns on death)
scripts/
  input_setup.gd           Registers keyboard input actions in code
  network_manager.gd       Autoload: ENet/relay host/join, player registry, room progression, lobby RPCs
  online_config.gd         Default relay URL and command-line override
  signaling_client.gd      Room-code control WebSocket client
  touch_input.gd           Autoload: shared touch state (joystick vector)
  touch_controls.gd        On-screen joystick (auto-visible on touch devices)
  main.gd                  Screen switching on network signals (with retire grace period)
  lobby.gd                 Lobby UI logic
  game.gd                  Level building, hazard AI/pathfinding, turret projectiles,
                           crumbling floors, objectives, wins, and gameplay RPCs
  room_features.gd         Animated themes, decor, conveyors, chasers, spinners, turrets, and pits
  player.gd                Keyboard/touch movement, boosts, conveyors, position sync, death flash
  enemy.gd                 Enemy visual
  coin.gd                  Coin visual + collect/reset animations
  level_data.gd            Pillar rooms + enemies, chasers, conveyors, spinners, turrets, and crumbles
relay/
  relay_server.gd/.tscn    Room-code control server and raw WebSocket game router
tests/
  network_test.gd/.tscn    Headless two-process LAN integration test (plays through all 20 rooms)
  online_test.gd/.tscn     Headless four-player room-code test through all 20 rooms
  run_online_test.sh       Loopback relay + four-player online test runner
```

## Networking model

- **LAN:** star topology over ENet (UDP, port `7000`, max 4 peers).
- **Internet room codes:** players make outbound WebSocket connections to a room on the relay. The relay assigns peer IDs and forwards packets but does not run game logic. The player-host keeps authority through a dynamic host peer ID; relay broadcasts exclude the relay itself.
- **Host is authoritative** for enemies, chasers, spinning bars, turrets, projectiles, crumbling floors, deaths, coins, portals, switches, buttons, gates, and the win condition in both transports.
- **Hazards** are computed on the host from deterministic patrol, grid-pathfinding, rotation, turret, projectile, and collapse-cycle logic, then broadcast at **20 Hz** (unreliable); clients interpolate smoothly.
- **Movement is client-authoritative**: each player moves locally and sends positions to the host 20×/sec; the host rebroadcasts to the other clients, which interpolate. Deaths are judged on the host using the latest synced positions.
- **Deaths:** the host detects enemy, chaser, turret, projectile, lava, spinning-bar, or collapsed-floor contact, tells the victim to respawn (targeted reliable RPC), resets every collected coin, reliably syncs the coin states, and broadcasts the death for the counter + red flash effect.
- **Portals:** the host detects portal contact for local and remote players, then reliably broadcasts the linked exit position so every client teleports the same player.
- **Late joiners** get the player list + current room, then request a state snapshot (coins, switches, button timers, spinner angles, chaser positions, turret charges/aims, projectiles, crumble states/timers, deaths, solved).

### RPC reference

| Node | RPC | Direction | Purpose |
|---|---|---|---|
| NetworkManager | `register_player` / `receive_players` | client ↔ host | Join session, player list updates |
| NetworkManager | `start_game_all` / `room_changed_all` / `return_to_lobby_all` | host → all | Run flow and room progression |
| Game | `relay_position` / `apply_position` | client → host → clients | Position sync (unreliable, 20 Hz) |
| Game | `sync_enemies` | host → clients | Enemy positions (unreliable, 20 Hz) |
| Game | `sync_spinners` | host → clients | Spinning-bar angles (unreliable, 20 Hz) |
| Game | `sync_chasers` | host → clients | Chaser positions (unreliable, 20 Hz) |
| Game | `sync_turrets` | host → clients | Turret charges/aims and projectile positions (20 Hz) |
| Game | `sync_crumbles` | host → clients | Crumbling-tile states and timers (20 Hz) |
| Game | `respawn_me` | host → victim | Respawn at spawn point |
| Game | `sync_teleport` | host → all | Linked portal exit for one player |
| Game | `player_died` | host → all | Death event + counter + flash |
| Game | `sync_coins` | host → clients | Coin collected/reset states |
| Game | `sync_switches` | host → clients | Permanent team switch states |
| Game | `sync_buttons` | host → clients | Timed button remaining seconds (10 Hz) |
| Game | `sync_solved` | host → clients | Room completed |
| Game | `spawn_player` / `despawn_player` | host → clients | Mid-game join/leave |
| Game | `request_snapshot` / `sync_snapshot` | client ↔ host | State for late joiners |

## Edit or add rooms

Rooms live in `scripts/level_data.gd` (`ROOMS`). Each room has a `name`, a `grid` (ASCII), an `enemies` array, a `boosts` array, a `portals` array, and optional `spinners`, `chasers`, `conveyors`, `turrets`, and `crumbles` arrays. Visual themes cycle automatically by room index; cosmetic decor is generated deterministically from the floor layout.

ASCII legend (each character = one 64×64 tile):

| Char | Meaning |
|---|---|
| `#` | Wall |
| `.` | Floor |
| `P` | Player spawn point (up to 4 used; reused cyclically) |
| `C` | Coin |
| `G` | Goal zone |
| `L` | Deadly animated lava |
| `S` | Permanent team switch |
| `B` | Six-second timed button |
| `D` | Switch-controlled gate |
| `E` | Button-controlled timed gate |

Enemy definition format:

```gdscript
{"path": [[5, 5], [15, 5]], "speed": 100.0, "phase": 150.0, "loop": false}
```

- `path`: waypoint list in **tile coordinates**; the enemy ping-pongs along the polyline.
- `speed`: pixels per second.
- `phase`: starting offset along the path in pixels (desyncs identical patrols).
- `loop`: if `true`, the path closes back to the first waypoint and repeats (orbits) instead of ping-ponging.

Room feature format:

```gdscript
"boosts": [
	{"cell": [18, 1], "dir": [-1, 0]},
],
"portals": [
	{"a": [18, 3], "b": [1, 8]},
],
"spinners": [
	{"cell": [10, 5], "radius": 2.0, "speed": 1.35, "phase": 0.4},
],
"chasers": [
	{"cell": [10, 3], "speed": 75.0},
],
"conveyors": [
	{"cell": [6, 3], "dir": [1, 0], "strength": 80.0},
],
"turrets": [
	{"cell": [13, 3], "interval": 2.8, "speed": 150.0, "phase": 0.8},
],
"crumbles": [
	{"cell": [6, 5], "delay": 1.1, "respawn": 4.0},
],
```

- `boosts`: `cell` is the pad's tile coordinate; `dir` is a unit vector controlling the animated chevrons. Standing anywhere on the pad grants the speed multiplier.
- `portals`: `a` and `b` are linked tile coordinates. Stepping into either ring teleports the player to the other.
- `spinners`: `cell` is the hub's tile coordinate and `radius` is the bar's half-length in tiles, so the bar extends in both directions. `speed` is radians per second (negative reverses direction), and `phase` is the starting angle in radians.
- `chasers`: `cell` is the starting hub in tile coordinates and `speed` is pursuit speed in pixels per second. Chasers pathfind around pillars and gates, so keep their starting cell and neighboring cells open.
- `conveyors`: `cell` is the floor tile, `dir` is the push direction, and `strength` is pixels per second added to player movement. Keep the tile and its neighbors open so players cannot be pinned against a pillar.
- `turrets`: `cell` is the hub, `interval` is seconds between shots, `speed` is projectile speed in pixels per second, and `phase` is the initial delay. Every shot has a 0.65 s telegraph; pillars and safe zones block projectiles.
- `crumbles`: `cell` is the floor tile, `delay` is the warning time before collapse, and `respawn` is the seconds until the tile rearms. Players must leave before it can trigger again.

Keep every row the same length, enclose the map in walls, and maintain **32 internal pillars per room**. Keep enemy paths out of walls and away from spawn points. Place boost pads, portals, spinner hubs, chaser hubs, conveyors, turret hubs, and crumbling tiles on plain floor and keep them clear of spawns, goals, and other features. Keep each spinner's full sweep clear of walls, spawns, goals, portals, and boost pads; coins and enemy patrols may cross the sweep to create timing challenges. After every layout change, validate that all spawns, coins, goals, objectives, and features remain reachable, that objective routes work with gates closed, and that chaser paths, projectile cover, and spinner sweeps remain clear. Add a room to `ROOMS` and it joins the rotation automatically.

## Tests

A headless integration test runs a real host and client over loopback UDP and **plays through all 20 rooms**, verifying: registration, spawning, position sync both directions, enemy patrol + position sync, client and host deaths, respawn at spawn, respawn invulnerability, coin collection + sync, **death-triggered coin resets on both peers**, boost-pad movement state, **host/client portal teleports + synchronization**, lava deaths, spinning-bar rotation/hit geometry/deaths + coin resets, **32-pillar layouts in every room**, conveyor force on both peers, chaser grid pathfinding + safe zones + movement sync, turret telegraphs + projectile movement + cover, crumbling-tile warning + collapse + rearm cycles, **client-activated team switches**, timed-button expiration/reactivation, synchronized gates, goal-requires-objectives, team goal wins, room progression through all 20 rooms, return to lobby, disconnects, and **simulated touchscreen joystick input**.

```bash
# Terminal 1 (host)
godot --headless --path . res://tests/network_test.tscn -- --role=host

# Terminal 2 (client, start ~2s later)
godot --headless --path . res://tests/network_test.tscn -- --role=client
```

Each process prints `TEST PASS` / `TEST FAIL` lines and exits non-zero on failure.

The room-code suite starts a loopback-only relay, one host, and three clients, then **plays through all 20 rooms with four players**. It verifies registration, dynamic authority, movement forwarding from every client, synchronized room layouts, **32-pillar route validation in every room** and physical navigation in the navigation-focused mazes, conveyor force on every peer, chaser pathfinding + safe zones + a remote chaser death and coin reset, turret telegraph/projectile sync + a remote projectile death, remote crumble warning + collapse death + rearm, spinning-bar rotation and hit synchronization on every peer, a remote spinner death and coin reset, two remote clients activating permanent switches, a remote lava death that resets coins collected by all four players, and timed-button activation, expiration, leave/re-enter reactivation, and gate synchronization on every peer. Lobby broadcasts and graceful disconnects are checked at the end.

```bash
GODOT=/path/to/godot tests/run_online_test.sh
```

Set `KEEP_LOGS=1` to preserve the relay, host, and client logs and print their directory.

## Next steps (ideas)

- More levels: moving walls and additional hazard combinations.
- Sprite art, sound effects, particles (current visuals are code-drawn).
- Gamepad support (input actions are registered in `input_setup.gd`).
- Per-player lives / score attack mode with a timer.
- Add a `.gitignore` containing `.godot/` (Godot's generated cache) before committing locally.
