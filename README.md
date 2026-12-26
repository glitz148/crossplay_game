# Crossplay Game — Co-op Puzzle Prototype (Godot 4)

A top-down 2D cooperative puzzle game for **up to 4 players**, built with **Godot 4** (GDScript, no plugins, no external assets). One player hosts a session over LAN; everyone else joins by IP. Players solve rooms together: stand on pressure plates simultaneously, push crates onto plates, open the door, and reach the goal zone as a team.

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
4. To test on one machine: host, then run a second instance (or a second PC) and join via `127.0.0.1`.

## How to play

- **Move:** WASD or arrow keys.
- **Push crates:** walk into a crate to push it one tile (server validated).
- **Pressure plates:** the door needs `min(player count, plate count)` plates pressed **at the same time**. The HUD shows `Plates: X/Y`. The door **latches open** once triggered.
- **Crates hold plates down**, so fewer players can solve bigger rooms.
- **Win:** once the door is open, get **every player** into the green goal zone. The round ends and everyone returns to the lobby after 8 seconds.
- The first room is solvable solo (1 plate) and scales up to 4 players (4 plates: e.g. 2 crates + 2 players).

## Project structure

```
project.godot              Project config, autoloads (InputSetup, NetworkManager)
scenes/
  main.tscn                Root: swaps between lobby and game screens
  lobby.tscn               Lobby UI (host/join/start/leave, player list)
  game.tscn                Game world containers (Walls, Plates, Blocks, Players)
  player.tscn              CharacterBody2D player (top-down, circle collider)
  block.tscn               AnimatableBody2D pushable crate
  plate.tscn               Pressure plate visual
  door.tscn                StaticBody2D puzzle door
scripts/
  input_setup.gd           Registers WASD/arrow input actions in code
  network_manager.gd       Autoload: ENet host/join, player registry, lobby RPCs
  main.gd                  Screen switching on network signals
  lobby.gd                 Lobby UI logic
  game.gd                  Level building, player spawning, server-authoritative
                           puzzle logic, and all gameplay RPCs
  player.gd                Local movement + position sync + push requests
  pushable_block.gd        Crate visual/group
  pressure_plate.gd        Plate visual state
  puzzle_door.gd           Door open/closed visual + collider toggle
  level_data.gd            ASCII level definition (edit levels here!)
tests/
  network_test.gd/.tscn    Headless two-process integration test
```

## Networking model

- **Star topology over ENet** (UDP, port `7000`, max 4 peers). Clients only talk to the host; the host relays.
- **Host is authoritative** for everything gameplay-related: player registry, crate pushes, plate/door state, win condition.
- **Movement is client-authoritative**: each player moves their own character locally and sends its position to the host 20×/sec (unreliable). The host rebroadcasts to the other clients, which interpolate remote players smoothly.
- **Reliable RPCs** for events: join/leave, game start, crate moves, puzzle state, snapshots.
- **Late joiners** are supported: the host sends them the player list + game start, and they request a full puzzle-state snapshot on load.

### RPC reference

| Node | RPC | Direction | Purpose |
|---|---|---|---|
| NetworkManager | `register_player` | client → host | Join the session with a name |
| NetworkManager | `receive_players` | host → clients | Full player list update |
| NetworkManager | `start_game_all` | host → all | Start the round (also targeted at late joiners) |
| NetworkManager | `return_to_lobby_all` | host → all | End the round |
| Game | `relay_position` | client → host | Position update (unreliable, 20 Hz) |
| Game | `apply_position` | host → clients | Relayed position (unreliable) |
| Game | `request_push` | client → host | Ask to push a crate one tile |
| Game | `block_move` | host → clients | Crate move started (clients tween locally) |
| Game | `sync_puzzle` | host → clients | Plates/door/win state |
| Game | `spawn_player` / `despawn_player` | host → clients | Mid-game join/leave |
| Game | `request_snapshot` / `sync_snapshot` | client ↔ host | Full state for late joiners |

## Edit or add levels

Levels are ASCII maps in `scripts/level_data.gd` (`LEVEL_1`). Each character is one 64×64 tile:

| Char | Meaning |
|---|---|
| `#` | Wall |
| `.` | Floor |
| `P` | Player spawn point (up to 4; reused cyclically) |
| `1`–`4` | Pressure plate |
| `B` | Pushable crate |
| `D` | Puzzle door (solid while closed) |
| `G` | Goal zone (all players must stand here) |

Add a new const (e.g. `LEVEL_2`) and switch `grid = LevelDataScript.LEVEL_1` in `game.gd` `_ready()` to load it. Keep every row the same length and enclose the map in walls. The required plate count automatically scales with the number of connected players.

## Tests

A headless integration test runs a real host and client over loopback UDP and verifies: registration, game start, player spawning, position sync, crate push validation + replication, plate/door logic, win detection, and disconnect handling.

```bash
# Terminal 1 (host)
godot --headless --path . res://tests/network_test.tscn -- --role=host

# Terminal 2 (client, start ~2s later)
godot --headless --path . res://tests/network_test.tscn -- --role=client
```

Each process prints `TEST PASS` / `TEST FAIL` lines and exits non-zero on failure.

## Next steps (ideas)

- More rooms and puzzle elements: keys, switches, timed doors, hazards, moving platforms.
- Sprite art, sound effects, and animations (current visuals are code-drawn placeholders).
- Gamepad support (input actions are registered in `input_setup.gd`).
- Internet play via WebRTC or a relay/dedicated server instead of LAN ENet.
- Client-side prediction and server reconciliation for movement.
- Add a `.gitignore` containing `.godot/` (Godot's generated cache folder) before committing locally.
