# Crossplay Game — Co-op Puzzle Prototype (Godot 4)

A top-down 2D cooperative puzzle game for **up to 4 players**, built with **Godot 4** (GDScript, no plugins, no external assets). One player hosts a session over LAN; everyone else joins by IP. Five puzzle rooms, each with a different co-op mechanic, played back-to-back. **Touchscreen supported**: on touch devices an on-screen joystick and USE button appear automatically.

## Requirements

- **Godot 4.8** (standard build, not .NET). Newer 4.x versions also work — just open the project and let Godot upgrade it.
- No assets needed: all visuals are drawn in code.

## Run it

1. Open Godot → **Import** → select `project.godot` → **Import & Edit**.
2. Press **F5** to run.
3. In the lobby:
   - **Host:** enter your name → **Host Game**. The status line shows your LAN IP(s) — share one with the other players.
   - **Everyone else:** enter the host's IP → **Join Game**.
   - **Host:** press **Start Game** (solo start is allowed for testing).
4. To test on one machine: host, then run a second instance and join via `127.0.0.1`.
5. Complete all five rooms as a team; after the last room everyone returns to the lobby.

## Controls

| Action | Keyboard | Touchscreen |
|---|---|---|
| Move | WASD / arrow keys | Virtual joystick (bottom-left) |
| Interact (levers) | E | USE button (bottom-right) |
| Push crates | Walk into them | Walk into them with the joystick |
| Lobby UI | Mouse | Tap (touch → mouse emulation is enabled) |

Touch controls appear automatically when `DisplayServer.is_touchscreen_available()` is true (phones, tablets, touch laptops) or on mobile exports. The project is set to landscape orientation for handheld devices.

## The five rooms

| # | Room | Mechanic | Goal |
|---|---|---|---|
| 1 | Plate Room | Pressure plates + pushable crates | Press `min(players, plates)` plates simultaneously (crates can hold plates down) |
| 2 | Lever Room | Timed levers | Pull levers with E/USE so enough are active **at the same time** — each lever resets after 5 s |
| 3 | Color Room | Color-matched plates | Every player must stand on the plate matching **their own color** at the same time |
| 4 | Sequence Room | Ordered plates | Step on plates in order 1→2→3→4; stepping on a wrong plate resets progress |
| 5 | Timed Room | Timed door | Pull a lever to open the door for 5 s — everyone must reach the goal before it shuts |

The door **latches open** once triggered (except room 5, where it closes on the timer). The win condition in every room: **all players inside the green goal zone** while the door is open. After each room the team auto-advances to the next one; after room 5 everyone returns to the lobby.

## Project structure

```
project.godot              Config, autoloads (InputSetup, NetworkManager, TouchInput), touch/landscape settings
scenes/
  main.tscn                Root: swaps between lobby and game screens (rebuilds game per room)
  lobby.tscn               Lobby UI (host/join/start/leave, player list)
  game.tscn                Game world containers (Walls, Plates, Levers, Blocks, Players)
  player.tscn              CharacterBody2D player (top-down, circle collider)
  block.tscn               AnimatableBody2D pushable crate
  plate.tscn               Pressure/color/sequence plate visual
  lever.tscn               Lever visual
  door.tscn                StaticBody2D puzzle door
scripts/
  input_setup.gd           Registers keyboard input actions in code
  network_manager.gd       Autoload: ENet host/join, player registry, room progression, lobby RPCs
  touch_input.gd           Autoload: shared touch state (joystick vector, interact queue)
  touch_controls.gd        On-screen joystick + USE button (auto-visible on touch devices)
  main.gd                  Screen switching on network signals
  lobby.gd                 Lobby UI logic
  game.gd                  Level building, player spawning, all five mechanics,
                           server-authoritative puzzle logic, and gameplay RPCs
  player.gd                Local movement (keyboard + touch), position sync, push/lever requests
  pushable_block.gd        Crate visual/group
  pressure_plate.gd        Plate visual (color tint, sequence pips, dimmed state)
  lever.gd                 Lever visual (active pulse)
  puzzle_door.gd           Door open/closed visual + collider toggle
  level_data.gd            ASCII room definitions (edit rooms here!)
tests/
  network_test.gd/.tscn    Headless two-process integration test (plays through all 5 rooms)
```

## Networking model

- **Star topology over ENet** (UDP, port `7000`, max 4 peers). Clients only talk to the host; the host relays.
- **Host is authoritative** for everything gameplay-related: player registry, crate pushes, lever pulls, plate/sequence/door state, room progression, win condition.
- **Movement is client-authoritative**: each player moves their own character locally and sends its position to the host 20×/sec (unreliable). The host rebroadcasts to the other clients, which interpolate remote players smoothly. The host broadcasts its own position the same way.
- **Reliable RPCs** for events: join/leave, game start, room changes, crate moves, lever pulls, puzzle state, snapshots.
- **Late joiners** are supported: the host sends them the player list + current room, and they request a full puzzle-state snapshot on load.
- Push/lever requests carry the sender's player id and the host verifies it matches the actual sender (spoofing protection); host-originated actions call the same methods locally.

### RPC reference

| Node | RPC | Direction | Purpose |
|---|---|---|---|
| NetworkManager | `register_player` | client → host | Join the session with a name |
| NetworkManager | `receive_players` | host → clients | Full player list update |
| NetworkManager | `start_game_all` | host → all | Start the run at room 0 (also targeted at late joiners, with current room) |
| NetworkManager | `room_changed_all` | host → all | Advance to the next room (game screen rebuilds) |
| NetworkManager | `return_to_lobby_all` | host → all | End the run |
| Game | `relay_position` | client → host | Position update (unreliable, 20 Hz) |
| Game | `apply_position` | host → clients | Position broadcast (unreliable) |
| Game | `request_push` | client → host | Ask to push a crate one tile |
| Game | `block_move` | host → clients | Crate move started (clients tween locally) |
| Game | `request_lever` | client → host | Ask to pull a lever |
| Game | `sync_puzzle` | host → clients | Plates/levers/door/timer/win state |
| Game | `spawn_player` / `despawn_player` | host → clients | Mid-game join/leave |
| Game | `request_snapshot` / `sync_snapshot` | client ↔ host | Full state for late joiners |

## Edit or add rooms

Rooms are ASCII maps in `scripts/level_data.gd` (`ROOMS`). Each room is a dictionary: `name`, `mechanic` (`plates`, `levers`, `color`, `sequence`, `timed`), and `grid`. Each character is one 64×64 tile:

| Char | Meaning |
|---|---|
| `#` | Wall |
| `.` | Floor |
| `P` | Player spawn point (up to 4; reused cyclically) |
| `1`–`4` | Pressure plate (rooms 1) or sequence plate (room 4, order = digit) |
| `r` `b` `g` `y` | Color plate for player color 0/1/2/3 (room 3) |
| `B` | Pushable crate |
| `L` | Lever (rooms 2 and 5) |
| `D` | Puzzle door (solid while closed) |
| `G` | Goal zone (all players must stand here) |

Add a new entry to `ROOMS` and it automatically joins the rotation. Keep every row the same length, enclose the map in walls, and number sequence plates `1..N` contiguously.

## Tests

A headless integration test runs a real host and client over loopback UDP and **plays through all five rooms**, verifying: registration, game start, player spawning, position sync both directions, host and client crate pushes, plate/door logic, lever timing + expiry, color plates, sequence order + wrong-step reset, timed door open/close/reopen, room progression through all 5 rooms, return to lobby, disconnect handling — plus **simulated touchscreen input** (joystick drag moves the player, USE button pulls a lever).

```bash
# Terminal 1 (host)
godot --headless --path . res://tests/network_test.tscn -- --role=host

# Terminal 2 (client, start ~2s later)
godot --headless --path . res://tests/network_test.tscn -- --role=client
```

Each process prints `TEST PASS` / `TEST FAIL` lines and exits non-zero on failure.

## Next steps (ideas)

- More rooms and mechanics: keys and locks, carryable objects, hazards, moving platforms.
- Sprite art, sound effects, and animations (current visuals are code-drawn placeholders).
- Gamepad support (input actions are registered in `input_setup.gd`).
- Internet play via WebRTC or a relay/dedicated server instead of LAN ENet.
- Client-side prediction and server reconciliation for movement.
- Add a `.gitignore` containing `.godot/` (Godot's generated cache folder) before committing locally.
