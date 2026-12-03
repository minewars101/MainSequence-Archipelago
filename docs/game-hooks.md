# Main Sequence: verified game hooks (UE4SS Lua)

Verified on Steam build `27062169` (UE 5.7.4, `5.7-CL-51494982`) with UE4SS
v4.0.0, 2026-12-02. Every member below is reflected and reachable from Lua.
Re-verify after a game patch: Early Access updates can rename anything.
The evidence is the APSpike output and `UE4SS.log` from those sessions
(kept locally, not in the repository).

## Research

- **`ResearchState`** (instance class `BP_ResearchState_C`, find it with
  `FindAllOf`). Use the instance whose `Research` array is non-empty and that
  is not a `Default__` object.
  - `Technologies[]`: `ResearchTechnology` DataAssets (91 in this build).
  - `Research[]`: structs `{Technology, ProgressByType, bUnlocked,
    bAvailable, bPending, UnlockedTechnologies}`. `bUnlocked` is true only
    when the node was **researched**, and the tree UI draws from it.
  - `MissionTechnologies[]`: techs granted outside research (story missions
    and our grants).
  - `UnlockedBuildables`, `UnlockedRecipes`, `UnlockedItems`,
    `UnlockedBlocks` (UClass): these **gate the build and craft menus** and are
    **rebuilt by the game on every load** from researched and mission techs.
    They are also a union of sources: some entries come from mission techs.
  - `IsTechnologyUnlocked(tech)`: true if the tech was researched **or**
    granted. Tree availability of dependent nodes follows this.
  - `UnlockMissionTechnology(tech)`: grants the tech's rewards and adds it to
    `MissionTechnologies`. This persists through save, reload and restart, and
    does **not** set `bUnlocked`.
  - `OnResearchCompleted(CompletedTechnology)`: a delegate (not used yet;
    polling `bUnlocked` works).
- **`ResearchTechnology`** DataAsset: `Name`, `DisplayName`, `Tier` (always 0,
  unused), `ResearchSeconds`, `bStartUnlocked`, `PrimaryPrerequisite`,
  `Prerequisites[]`, `RequiredResearch[{ResearchType, Amount}]`,
  `Unlocks[{UnlockType, bHidden, Buildable, Recipe, Item, bLock}]`.
  `EUnlockType`: 0 BUILDABLE, 1 RECIPE, 2 SHIP, 3 BLOCK, 4 ITEM.
- **`ResearchType`**: `ResearchItems[]` (one science item each). Labs are
  buildables whose `Class` CDO has a `ResearchType`.
- Game data: `Item` (`Recipe` is often empty), `Recipe` (`Inputs`, `Output`,
  `ExtraOutputs`, `Crafter`, `CraftingTime`), `Buildable` (`Class`,
  `ItemCost`).

## Commands (co-op sync)

The game sends player actions as `InputCommand` subclasses through
`DMSPlayerController:AddInputCommand(ReceiverID, cmd)`.
`UnlockTechnologyInput.CreateInputUnlockTechnology(tech)` exists. Only C++
calls it, so the correct `ReceiverID` is unknown. Co-op grants should use
this path. Direct calls (as in v1) may desync co-op clients.

## Missions and world

- `Mission` (native): `bComplete`, `Objectives`, events
  `OnMissionCompleted`/`OnObjectiveCompleted`.
  `BPO_*Mission_C` Blueprints each have `OnMissionCompleted`.
- `SolarSystem` (50 in a world): `DisplayName`, `FactionControl`
  (-1/0/1, meaning unverified), `ClearProgress {ClearedSectors,
  EnemySectors}` (0/0 everywhere in testing), `bGenerated`.
- `DMSPlayerController:SetCreativeUnlockAllResearch` exists.

## Trader, faction, rank (from the 2026-12-02 .jmap, partly verified)

Used by mod v0.2.0 and probed by APSpike v4 (Ctrl+F9, Ctrl+F2, faction log).

Verified in game on 2026-12-02 (APSpike v4):
- `fm:AddMissionCommendation(1)` → Commendations 0 → 1.
- `fm:AddExperience(50)` from rank 0 (0/40) → rank 1 with progress 10/64:
  the overflow carries over into the next rank.
- `tech.DisplayName = FText("...")` renames tree and trader techs in the UI,
  and the rename can be undone.
- Ranks (`DAT_PlayerRanks`): Ensign, Lieutenant, Commander, Captain, with
  `NextRankExperience` 40 / 64 / 160 / 160.
- Trader export: Small Plants, Armour Wings, Armour Slopes (tier 0), Small
  Bridge (1), Short-Range Teleporter (2), Medium Bridge (3).
- The trader is only reachable with the Slipstream Drive (user).

Not yet verified: buying at the trader.

**Runtime icons (mod v0.2.0, unverified in game):** `ResearchTechnology.Icon`
is a hard `ObjectProperty` to `/Script/Engine.Texture2D`. The engine
function `KismetRenderingLibrary:ImportFileAsTexture2D(WorldContextObject,
Filename) -> Texture2D` exists in this build, called on
`/Script/Engine.Default__KismetRenderingLibrary`. It loads a PNG from disk
at runtime, so icons need no cooked pak.

- **Trader:** `VendorObject` (native) → `BPO_TradeConsole_01_C`.
  `VendorTechnologies[]` structs `{bUseItemCost, Cost, ItemCost[{Item,
  Amount}], RequiredProsperityTier, Technology}`; the list sits on the class
  default object `/Game/Blueprints/Machines/BPO_TradeConsole_01.Default__BPO_TradeConsole_01_C`
  (`DisableEditOnInstance`, so every console has the same list). Build
  27062169 sells 6 techs: `RSC_Plants1`, `RSC_ShipArmour`,
  `RSC_ShipArmourSlopes1` (tier 0), `RSC_SmallBridge` (1), `RSC_Teleporter`
  (2), `RSC_MediumBridge` (3). They are `ResearchTechnology` assets but
  **not** in `ResearchState.Technologies`. Buying goes through an input
  command (`SetConfigInput:CreateInputSetConfig2` +
  `AddInputCommand`); assumed (unverified) to end in
  `UnlockMissionTechnology`, so `IsTechnologyUnlocked(tech)` = bought.
- **FactionManager** (`DMSWorld:GetFactionManager()`): `Factions[]` of
  struct `Faction {Players[], MissionCredits, Commendations (int, SaveGame),
  Prosperity: GlobalProsperity}`; functions `AddMissionCommendation(InAmount)`,
  `AddExperience(Amount)`, `GetPlayerFaction()` (returns the struct).
  `PlayerRanks` = `/Game/Data/Prosperity/DAT_PlayerRanks` (`Ranks[]` of
  `{DisplayName, SubRank, Icon, NextRankExperience}`).
- **GlobalProsperity:** `Level`, `AvailablePoints`, `Bonuses` (map),
  `SolarBonus`, `ShipyardBonus`, `SynthesisBonus`, `Rank`, `RankProgress`,
  `RankMaxProgress` (all SaveGame).
- **DMSWorld:PrintGameMessage(Message: FString)**: VERIFIED from Lua
  (2026-12-02): `world:PrintGameMessage("text")` shows the text on screen.
  Used for in-game AP messages.
- **DMSWorldSubsystem:** `LoadExistingGame(SaveName, ...)`,
  `SaveGame(SlotName)`, `StartNewGame(WorldGenParameters)`; hooks could
  give the save name (APSpike v4 logs them).
- `LootComputer:SetUnlockedTechnology` / `OnUnlocked`: loot computers hand
  out technologies (another possible check source, and a tech source
  outside AP).

## Lua notes

- UE4SS bundles Lua 5.4.7 with `io` and `os` (`getenv`, `time`, `rename`).
- `ForEachUObject` with a `pcall` per object overflows the stack once a
  save is loaded. Use `FindAllOf`.
- TArray: `#arr`, `arr[i]` (1-based), `arr:Empty()`, and `arr[#arr+1] = x`
  to append.
