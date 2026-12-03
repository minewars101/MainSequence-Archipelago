# Developer guide

Everything needed to build, test, maintain and release Main Sequence AP.
Run all commands from the repository root in PowerShell. Scripts are run
with a per-process execution-policy bypass (do not change the system policy):
`powershell -ExecutionPolicy Bypass -File .\scripts\<name>.ps1`.

## Setup

Needs Windows, PowerShell 5.1+ and [uv](https://docs.astral.sh/uv/).

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup-dev.ps1
```

This downloads into the git-ignored `tools\` folder:

- the Archipelago 0.6.8 source, with a `.venv` (Python 3.12) holding the
  headless and WebHost requirements and pytest. There is no kivy, so run
  the client with `--nogui`;
- RE-UE4SS v4.0.0, which `install-mod.ps1` and `package.ps1` use.

It is safe to rerun.

## Tests

| Command | What it runs |
| --- | --- |
| `scripts\test-apworld.ps1` | The world's tests plus Archipelago's generic world tests and website tests (docs, presets, descriptions). |
| `scripts\test-apworld.ps1 -E2E` | The same, plus an end-to-end run: a real MultiServer and the client, with a script standing in for the game mod. |
| `scripts\test-apworld.ps1 -PytestArgs "-k test_ids_unique"` | A single test. |
| `uv run --no-project --python 3.12 --with lupa python -I scripts\mod_mock\run_mock.py scripts\mod_mock\mock_test.lua src\ue4ss\MainSequenceAP\Scripts\main.lua` | The bridge mod against mocked UE objects (prints `MOCK PASS`). |

`test-apworld.ps1` copies `apworld/mainsequence` into
`tools\...\Archipelago\worlds\` before running. Extend `mock_test.lua` when
the mod's behaviour changes.

## Repository layout

| Path | What it is |
| --- | --- |
| `apworld/mainsequence/` | The world: `world.py` (items, locations, rules, WebWorld), `options.py`, `client.py` (Main Sequence Client), `generated_data.py` (do not edit by hand), `docs/` (website game page and setup guide), `test/`. |
| `src/ue4ss/MainSequenceAP/` | The bridge mod (`Scripts/main.lua`, `Scripts/ap_icon.png`). |
| `src/ue4ss/APSpike/` | Research and export probe mod. Not shipped to players; used to export game data after a game update. |
| `data/` | Exports from the game, per build, and `id_registry.json`. |
| `scripts/` | Setup, logic generation, tests, install, local playtest, packaging. |
| `config/MainSequence.yaml` | Player options for `play-local.ps1`. |
| `docs/game-hooks.md` | Game classes, properties and functions the mod uses, and what has been verified in game. |

## How it works

```text
Archipelago server  <-->  Main Sequence Client  <-- files -->  MainSequenceAP mod (UE4SS, in game)
                          (CommonClient sidecar)
```

The client and the mod talk through two text files in
`%LOCALAPPDATA%\MainSequence\Saved\Archipelago\` (override with the env var
`MAINSEQUENCE_AP_IPC`; `/ipc` in the client prints the path). Each side
rewrites its file whole (write to `.tmp`, then rename):

- `ap_state.txt` (client → mod): heartbeat, session, connected, goal,
  `approved_load`, `received RSC_*`, `trade RSC_*`,
  `filler <n> <kind> <amount>`, `name RSC_* <text>`, `msg <seq> <text>`.
- `ap_checks.txt` (mod → client): mod version and heartbeat, `load <id>`,
  `researched RSC_*`, `purchased RSC_*`, `rank <n>`.

The mod:

- only acts while the client heartbeat is under 15 s old and the client has
  approved the current load (the save guard);
- skips all work for a settle period (10 s) after a map load or a new
  `ResearchState`, because touching objects while the world loads can crash
  the game;
- every second, reports research, trader purchases and rank;
- reconciles the game's `Unlocked*` lists: it removes the rewards of
  researched or bought technologies that have not been received yet, and
  adds received ones. The game rebuilds these lists on every load, so this
  runs continuously.

The client approves a load automatically unless the save is missing checks
the server already has, or would send more than 5 new checks at once. Then
the player must type `/confirm_save`.

## Design decisions

- **Research nodes are locations, rewards are items** (as in Factorio and
  Satisfactory AP). Completing research must not grant its own rewards.
- **`tree_progression: strict` (default):** received tree technologies are
  never granted as technologies. Only their rewards are added, so nodes open
  only when their prerequisite nodes are researched. Logic: a node needs the
  science for itself and all its ancestor nodes. **`open`:** received
  technologies are granted (`UnlockMissionTechnology`) and open their
  dependents. Logic: prerequisite items plus the node's own science.
- **Received trader technologies are delivered as rewards, not as
  technologies,** so the trader keeps selling them and buying stays a check.
- **Trader and rank checks need travel** (the Slipstream Drive, Shipyard and
  warp fuel chain). The trader requirement was confirmed in game. The rank
  requirement is an assumption (missions seem to need travel).
- **Names and icons:** while connected, every technology shows the
  Archipelago logo and *AP Item ###* (the location id), or the scouted item
  name with `show_item_names`. Originals are restored when the client
  disconnects.
- **Single player only.** Co-op would need grants through the game's input
  command path (see `docs/game-hooks.md`).
- **Goal:** research all. Clearing star systems is a planned goal, deferred
  until clearing can be detected reliably.

## Updating for a new game build

1. Install the mod plus the probe (game closed):
   `scripts\install-mod.ps1 -Mods MainSequenceAP,APSpike`.
2. Start the game and load a save. In game, press **Ctrl+F5** to export the
   game data to `Win64\ue4ss\Mods\APSpike\out\`: `research_tree.json`,
   `game_data.json`, `vendors.json` and `progression.json`. Ctrl+F10 writes
   `.usmap`/`.jmap` dumps of the game's classes, which is the fastest way to
   find a renamed property.
3. Copy the exports into `data\` as `<name>.build<BUILD>.json`, where
   `<BUILD>` is the Steam build id.
4. `python scripts\build_logic.py <BUILD>` regenerates
   `apworld/mainsequence/generated_data.py`.
   - `data/id_registry.json` is **append-only**: never change or reuse an
     id, or existing seeds break.
   - Hand-written assumptions (raw materials that are free to gather, trader
     access) are in the OVERRIDES section of `build_logic.py`.
5. Check the hooks in `docs/game-hooks.md` against `UE4SS.log`, then run
   all tests.
6. Remove the probe with `scripts\uninstall-mod.ps1`. It also copies the
   logs and probe output to `backups\`.

## Local playtest

`scripts\play-local.ps1` generates a solo seed from `config\MainSequence.yaml`
(with a spoiler log) into `tools\local-seeds\`. It then opens a server on
127.0.0.1:38281 and a client in console windows.

`scripts\install-mod.ps1` installs UE4SS and the bridge into the game. It
finds the game through Steam. If that fails, pass `-GameWin64` or set
`MAINSEQUENCE_WIN64`. The mod logs to `Win64\ue4ss\UE4SS.log`, with lines
prefixed `[MainSequenceAP]`.

## Releasing

1. Bump `world_version` in `apworld/mainsequence/archipelago.json` **and**
   `MOD_VERSION` in `src/ue4ss/MainSequenceAP/Scripts/main.lua`. The package
   script refuses a mismatch. A mod only acts with a client of the same
   version.
2. Run `scripts\package.ps1`. It runs all tests first, then builds
   `dist\MainSequenceAP-<version>\` and a zip containing:
   - `mainsequence.apworld`, built by Archipelago's own Build APWorlds
     component;
   - `Main Sequence.yaml`, Archipelago's options template;
   - `MainSequenceAP-mod-<version>.zip`, UE4SS plus the bridge, to extract
     into `Win64`;
   - `SETUP.md`, `DISCLOSURE.md` and `LICENSE.txt`.
3. Create a GitHub draft release targeting the branch commit you want to
   release. Use a `v<version>` tag, mark it as a pre-release while it is in
   playtesting, and attach the combined `MainSequenceAP-<version>.zip` plus
   the standalone `.apworld`, mod zip and YAML. Keep it as a draft until the
   release description and downloads are reviewed; publishing creates the
   tag and makes the downloads public.

## Pitfalls

- Polling UObjects while the world loads crashes the game (a native crash
  that `pcall` cannot catch). Respect the settle period, and prefer class
  default objects over spawned actors.
- `ForEachUObject` with a `pcall` per object overflows the Lua stack on a
  loaded save. Use `FindAllOf(<class>)`.
- UI widgets copy icons when they are built, so changing an asset's `Icon`
  does not update the "Available Technology" panel. The mod patches the
  tile widgets directly.
- On Windows, renaming the IPC file can fail while the other side is
  reading it. Both sides retry or leave it to the next sync.
- Archipelago's `Generate.py` and `WebHost` try to pip-install requirements.
  Set `SKIP_REQUIREMENTS_UPDATE=1` (the scripts do this).
- Do not leave `mainsequence.apworld` in the checkout's `custom_worlds`
  while `worlds/mainsequence` exists, or the game registers twice.
- A client left running reconnects to a new server on the same port and
  replays its checks. Kill the whole process tree (`taskkill /T /F`).
- `uv` without `--python 3.12` may pick a Python with no `lupa` wheel.
