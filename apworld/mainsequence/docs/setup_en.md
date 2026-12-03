# Main Sequence Archipelago: setup guide

Main Sequence AP turns the research tree (and the trader) into Archipelago
checks. Researching a node, or buying a technology at the trader, sends an
item into the multiworld. Each technology's rewards (buildings, recipes, ship
blocks) only arrive when its item is found, by you or another player. The
goal is to research every node.

**Version 0.2.0.** Built for Main Sequence Steam build 27062169 (Early Access,
November 2026) and Archipelago 0.6.8 or newer. Single-player only: do not use
it in co-op.

## Early Access warning

Main Sequence is still in Early Access and development is ongoing. Game
updates are expected to break compatibility with this mod; after an update,
it may stop working until a compatible mod release is available. This release
targets Steam build 27062169. Check for a compatible release before updating
the game, and back up your saves before installing or updating the mod.

## What is in the release

| File | For | What it is |
| --- | --- | --- |
| `mainsequence.apworld` | Everyone generating or playing | The Main Sequence world plus the Main Sequence Client |
| `Main Sequence.yaml` | The Main Sequence player | Your options file. Edit it and give it to whoever generates. |
| `MainSequenceAP-mod-0.2.0.zip` | The Main Sequence player | The game mod: UE4SS 4.0.0 and the MainSequenceAP bridge |

Updating from 0.1.0: replace the `.apworld` and extract the new mod zip over
the old one. Use the client and mod from the same version: a 0.2.0 mod waits
for a 0.2.0 client before it does anything. Rooms generated with 0.1.0 keep
working, without the trader checks and filler.

## 1. Install Archipelago and the world

1. Install [Archipelago](https://github.com/ArchipelagoMW/Archipelago/releases)
   0.6.8 or newer.
2. Double-click `mainsequence.apworld`, or copy it into
   `Archipelago\custom_worlds\`. Restart the Archipelago Launcher.
   **Main Sequence Client** now appears in the Launcher.

Everyone who **generates** the multiworld needs the `.apworld`. Other
players do not.

## 2. Install the game mod

1. Close Main Sequence. Back up your saves:
   `%LOCALAPPDATA%\MainSequence\Saved\SaveGames`.
2. Open the game folder. In Steam, right-click Main Sequence and choose
   *Manage → Browse local files*. Then go to
   `Windows\MainSequence\Binaries\Win64\` (the folder with
   `MainSequence-Win64-Shipping.exe`).
3. Extract `MainSequenceAP-mod-0.2.0.zip` there. The folder should then
   contain `dwmapi.dll` and a `ue4ss` folder next to the exe.

To uninstall, delete `dwmapi.dll` and the `ue4ss` folder from that
directory. Your saves are not affected.

## 3. Options (YAML)

Edit `Main Sequence.yaml`: set `name:` to your slot name. Game options:

| Option | Default | Meaning |
| --- | --- | --- |
| `goal` | `research_all` | Research every node in the tree. |
| `tree_progression` | `strict` | `strict`: a node opens only when you have researched the nodes before it; a received technology gives its rewards but does not open later nodes. `open`: a received technology also opens the nodes after it. |
| `trade_checks` | `true` | Buying a technology at the trader is a check, and the trader's technologies become items. `false`: the trader works as in the normal game. |
| `commendation_amount` | `1` | Commendations given by each **Commendation** filler item. |
| `rank_checks` | `true` | Reaching each rank (Lieutenant, Commander, Captain) is a check. |
| `show_item_names` | `false` | `false`: the tree and trader show a numbered placeholder such as *AP Item 042*. `true`: they show the item each check holds, such as *Hookshot (Bob)*. |
| `experience_amount` | `10` | Rank experience given by each **Rank Experience** filler item. For scale: the ranks need 40, 64 and 160 experience, and missions give experience too. |

The other entries are standard Archipelago options (progression balancing,
accessibility, and so on). With `rank_checks`, the three rank checks add
Commendation and Rank Experience filler to the item pool; otherwise filler
only appears when the multiworld needs it (for example with item links).

## 4. Generate and host

Custom worlds cannot be generated on the archipelago.gg website. Generate
locally and then host the result on the website (or on your own PC).

1. Put every player's YAML into `Archipelago\Players\`.
2. In the Launcher, click **Generate**, or run `ArchipelagoGenerate.exe`.
   The result is a `.zip` in `Archipelago\output\`.
3. Host it:
   - **On the website:** go to <https://archipelago.gg/uploads>, upload
     that `.zip`, and create a room. The room page shows the address and
     port, for example `archipelago.gg:38281`. The server does not need the
     `.apworld`: the uploaded game contains everything it needs.
   - **Locally:** in the Launcher, click **Host** and choose the `.zip`.

## 5. Play

1. Start the **Main Sequence Client** from the Launcher. Enter the server
   address (for example `archipelago.gg:38281`) and your slot name. You can
   also click the room's connect link.
2. Start Main Sequence and **start a new save** for this multiworld. Once
   the save loads, the client shows *Game mod detected*.
3. Research as usual. Every completed node sends a check. Its own rewards
   stay locked until its item arrives, and received technologies unlock
   immediately (the client window lists them). With `trade_checks`, buying
   at the trader works the same way: the purchase is the check, and the
   technology's rewards arrive with its item. A received trader technology
   still shows as for sale; you can buy it for its check. With
   `rank_checks`, reaching Lieutenant, Commander and Captain each sends a
   check.
4. While the client is connected, the research tree and the trader name
   each check *AP Item 042* and so on. With `show_item_names: true` they
   show what each check holds instead, for example *Hookshot (Bob)*
   (another player's item) or *Logistics II* (your own). Every node and
   trader technology shows the Archipelago logo, and so does every reward
   you have not received yet. A reward gets its real icon back when its
   item arrives. The game's own names and icons come back when the client
   disconnects. Items you send and receive are also
   shown as in-game messages.

Keep the client open while you play. If you research while the client is
closed, the checks are sent the next time you connect, because research
progress is stored in your save. When you come back another day, open the
room page first (an idle room goes to sleep and its port can change), then
connect and load the same save.

### Save guard

Each time a save is loaded, the client compares it with the server. If the
save is missing research the server already has, or would send more than 5
new checks at once, the client treats it as a different save: it sends
nothing and grants nothing, and asks you to confirm. If it really is your
save (for example you reloaded an older autosave), type `/confirm_save` in
the client. Otherwise load the right save, or close the client before
playing other saves.

## Rules and limitations (v0.2.0)

- **Use one save per multiworld.** The save guard catches most mix-ups, but
  it cannot tell two saves apart when both match the server (for example
  two brand-new saves).
- Filler that was applied is remembered outside the save (in the
  Archipelago folder). If you reload a save from before a Commendation or
  Rank Experience arrived, that filler is not given again.
- A node's own rewards can show up for about a second after research or
  loading, until the mod removes them.
- The research tree does not show which received techs you own: their
  rewards are in the build and craft menus. With `tree_progression: open`,
  their dependent nodes become researchable, possibly only after a reload.
- A trader check is in logic once you can reach the trader (a ship with the
  Slipstream Drive and its fuel) and make its price. The trader's
  prosperity tiers are not in logic yet, so you may need to raise
  prosperity first.
- Rank checks are in logic once you can travel to other systems (Slipstream
  Drive and fuel), because rank experience comes from missions.
- A Main Sequence update can break the mod (Early Access). If the client
  says the game mod is not responding after a game update, check for a new
  release.

## Troubleshooting

- **Nothing happens and the client says the save does not look like this
  multiworld's save:** see *Save guard* above (`/confirm_save`).
- **"Game mod not responding":** check that `dwmapi.dll` and `ue4ss\` are
  next to the game exe, that a save is loaded, and look in
  `Win64\ue4ss\UE4SS.log` for lines starting with `[MainSequenceAP]`.
- **The game does not start after installing:** remove `dwmapi.dll` and
  `ue4ss\` and report the problem with `UE4SS.log`.
- **The mod talks to the client through** `%LOCALAPPDATA%\MainSequence\Saved\Archipelago\`.
  Type `/ipc` in the client to see the exact path.
- **Linux / Steam Deck (untested):** the game runs under Proton, so its
  folder is inside the Proton prefix, for example
  `~/.steam/steam/steamapps/compatdata/<app id>/pfx/drive_c/users/steamuser/AppData/Local/MainSequence/Saved/Archipelago`.
  Set the environment variable `MAINSEQUENCE_AP_IPC` to that folder before
  starting the client. UE4SS under Proton also needs the launch option
  `WINEDLLOVERRIDES="dwmapi=n,b" %command%`.
