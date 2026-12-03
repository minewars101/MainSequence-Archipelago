I Wanted to see if I could create an Archipelago mod for this game but have made anything like this in the past so I am using this as a learning opportunity for me to both create archipellago mods and get a better understanding on how AI can be used for future development. Having a fun time so far!

# Main Sequence for Archipelago

An [Archipelago](https://archipelago.gg) multiworld randomizer for
[Main Sequence](https://store.steampowered.com/search/?term=Main%20Sequence)
(Steam, Windows), a space factory-builder in Early Access. The research tree
is shuffled into the multiworld: researching a node sends a check, and each
technology's rewards (buildings, recipes, ship blocks) arrive only when its
item is found, by you or another player.

It has two parts:

- **The world and client** (`apworld/mainsequence/`, released as
  `mainsequence.apworld`): generation, logic, and the **Main Sequence
  Client** in the Archipelago Launcher.
- **The game mod** (`src/ue4ss/MainSequenceAP/`): a UE4SS Lua mod that
  holds back and grants rewards in game and reports research. It talks to
  the client through files in the game's Saved folder.

**AI usage:** this project was built with heavy use of an AI coding
assistant. See [DISCLOSURE.md](DISCLOSURE.md) for a full listed disclosure.

**Status:** version 0.2.0, in playtesting. Every feature was tested in game in
single player; a full multiworld playthrough is still to come.

## Early Access warning

Main Sequence is still in Early Access and is actively changing. Game updates
are expected to break compatibility with this mod; a game update may make it
stop working until the mod is updated. Check for a compatible release before updating the game, and back
up your saves before installing or updating the mod.

## What it does

- Locations: every research node (84), and optionally every trader
  technology (6) and each rank-up (Lieutenant, Commander, Captain).
- Items: one per technology (its rewards), plus Commendation and Rank
  Experience filler.
- Goal: research the whole tree.
- `tree_progression`: `strict` (default; nodes still open in the game's
  order, and received technologies give rewards only) or `open` (received
  technologies also open the nodes after them).
- While connected, the tree and the trader show the Archipelago logo and
  *AP Item ###* names (or the real item names with `show_item_names`).
- A save guard stops the client from sending checks from the wrong save.

## Requirements

- Main Sequence on Steam (Windows), build 27062169. Early Access updates can
  break the mod until a new release supports them.
- Archipelago 0.6.8 or newer.
- Single player only (no co-op).

## Install and play

Download the latest release from the [Releases](../../releases) page. It
contains `mainsequence.apworld`, the mod zip (UE4SS included),
`Main Sequence.yaml` and `SETUP.md`. The full guide is
[apworld/mainsequence/docs/setup_en.md](apworld/mainsequence/docs/setup_en.md):

1. Install the `.apworld` (double-click it, or copy it into
   `Archipelago\custom_worlds\`).
2. Extract the mod zip into
   `<Main Sequence>\Windows\MainSequence\Binaries\Win64\`.
3. Edit `Main Sequence.yaml` or modify the options in the Archipelago
   Launcher, generate locally, and host (custom worlds
   cannot be generated on archipelago.gg, but the result can be uploaded
   there).
4. Start the **Main Sequence Client** from the Launcher, connect, and start
   a new save.

## For developers

See [docs/dev.md](docs/dev.md): setup, tests, how the pieces talk, updating
for a new game build, and releasing. Verified game hooks are in
[docs/game-hooks.md](docs/game-hooks.md).

## Licence

[MIT](LICENSE). Release builds include RE-UE4SS (MIT, its own licence is
inside the mod zip).
