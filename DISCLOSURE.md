# Main Sequence Archipelago: AI disclosure and credits

**Short version:** this world was built with heavy use of AI. Most of the
code was written by an AI coding assistant. The author directed it, made the
design decisions, and tested it in game.

## Which tools?

- **Claude (Anthropic), used through Claude Code** in VS Code, an AI coding
  assistant that reads and edits the project files and runs commands.

## What was it used for?

- **Code.** The AI wrote nearly all of the code:
  - the APWorld (`world.py`, `options.py`, the client in `client.py`);
  - the logic generator (`scripts/build_logic.py`) and the generated logic
    data;
  - the UE4SS Lua bridge mod (`src/ue4ss/MainSequenceAP`) and the research
    probe mod;
  - the tests (unit tests, a mock of the game for the Lua mod, an
    end-to-end test with a real server and client);
  - the install and packaging scripts.
- The AI read the game's UE4SS object dumps
  (`.jmap`) to find the functions and properties the mod uses, wrote probe
  mods to test them, and read the game logs and crash reports.
- The AI wrote the setup guide and the developer notes.

## How much human review was done?

- "I have  reviewed the code line by line for a better understanding of what was written and to learn how to do this on my own in the future. I understand all of the code and concepts."
- Testing: the automated tests pass (37 tests, including Archipelago's own
  generic world and website tests, a mock test of the Lua mod, and an
  end-to-end test with a real Archipelago server). The author
  tested all v0.2.0 features in game in single-player. A full multiworld
  playthrough has been done.

## Art

- No AI art. 

## Known limits

- The game is in Early Access. A game update can break the mod.
- Single player only currently (no co-op).
- Some logic is based on assumptions that are marked in the code, for
  example that rank experience needs travel to other systems.

## Third-party credits

- **[Archipelago](https://github.com/ArchipelagoMW/Archipelago)** (MIT): the
  world and client are built on its `World`, `Options` and `CommonClient`
  APIs. The tech icon (`ap_icon.png`) is the Archipelago logo, used with
  credit to the Archipelago project.
- **[RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS)** (MIT): the release's
  mod zip bundles UE4SS 4.0.0 with its licence. It is not stored in this
  repository; `scripts/setup-dev.ps1` downloads it.
- **Main Sequence** is a game by its developers; this project is an
  unofficial fan mod and is not affiliated with them. The files in `data/`
  are names and numbers exported from the game to build the logic; no game
  assets are included.
- Prior Archipelago integrations used as reference for the approach (no
  code copied): Factorio, Oblivion Remastered and Pseudoregalia AP.
