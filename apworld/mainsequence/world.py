"""Main Sequence APWorld (research-tree randomizer, single player).

Locations: researching a node in the tree (one per non-starting technology),
           (option trade_checks) buying a technology at the trader, and
           (option rank_checks) reaching each player rank.
Items:     the rewards of a technology (its buildables, recipes, blocks, items).
           Filler: Commendations and Rank Experience (also fills the rank checks).
The game mod holds back a node's own rewards when it is researched (or bought);
they only arrive through the matching AP item.

Logic (see docs/dev.md in the repository), option tree_progression:
  strict (default): received techs give only their rewards; a node opens when its
      prerequisite nodes are researched. In logic = can produce the science of the
      node and of all its ancestor nodes.
  open: received techs are granted as techs and open their dependents. In logic =
      prerequisite tech items + the node's own science.
Science production (lab + recipes + crafters for the whole input chain) is
generated from the game by scripts/build_logic.py into generated_data.py.
"""
from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from BaseClasses import Item, ItemClassification, Location, Region, Tutorial
from worlds.AutoWorld import WebWorld, World

from .generated_data import (GAME_BUILD, RANKS, SCIENCE_REQUIRES, TECHNOLOGIES, TRADE_TECHNOLOGIES,
                             TRAVEL_REQUIRES)
from .options import OPTION_GROUPS, MainSequenceOptions

GAME = "Main Sequence"
VICTORY_EVENT = "All Research Complete"
# Filler. "Spare Parts" (v0.1.0) does nothing and is kept only so old names stay valid.
LEGACY_FILLER = "Spare Parts"
FILLER_KIND = {"Commendation": "commendation", "Rank Experience": "experience"}
FILLER_IDS = {LEGACY_FILLER: 100_000, "Commendation": 100_001, "Rank Experience": 100_002}
ALL_TECHS = {**TECHNOLOGIES, **TRADE_TECHNOLOGIES}


def _unique_display_names() -> dict[str, str]:
    """tech id -> display name, disambiguated when two techs share a name."""
    counts: dict[str, int] = {}
    for t in ALL_TECHS.values():
        counts[t["display"]] = counts.get(t["display"], 0) + 1
    return {tid: (t["display"] if counts[t["display"]] == 1 else f"{t['display']} ({tid})")
            for tid, t in ALL_TECHS.items()}


TECH_NAME = _unique_display_names()
ITEM_NAME_TO_ID = {TECH_NAME[tid]: t["ap_id"] for tid, t in ALL_TECHS.items()}
ITEM_NAME_TO_ID.update(FILLER_IDS)
LOCATION_NAME_TO_ID = {f"Research: {TECH_NAME[tid]}": t["ap_id"] for tid, t in TECHNOLOGIES.items()}
LOCATION_NAME_TO_ID.update({f"Trade: {TECH_NAME[tid]}": t["ap_id"] for tid, t in TRADE_TECHNOLOGIES.items()})
RANK_LOCATION = {rid: f"Rank: {r['display']}" for rid, r in RANKS.items()}
LOCATION_NAME_TO_ID.update({RANK_LOCATION[rid]: r["ap_id"] for rid, r in RANKS.items()})
TECH_BY_ITEM_NAME = {n: tid for tid, n in TECH_NAME.items()}

def science_techs(tid: str) -> set[str]:
    """Tech items needed to produce every science type in node `tid`'s cost."""
    req: set[str] = set()
    for science in TECHNOLOGIES[tid]["science"]:
        req.update(SCIENCE_REQUIRES.get(science, ()))
    return req


def ancestors(tid: str) -> set[str]:
    """Every tree node that must be researched before `tid` opens."""
    seen: set[str] = set()
    stack = list(TECHNOLOGIES[tid]["prereqs"])
    while stack:
        p = stack.pop()
        if p in seen or p not in TECHNOLOGIES:
            continue
        seen.add(p)
        stack.extend(TECHNOLOGIES[p]["prereqs"])
    return seen


def required_techs(tid: str, strict: bool = False) -> frozenset[str]:
    """Every tech item needed before research node `tid` is in logic.

    open:   its prerequisite tech items (owning them opens the node) + its science.
    strict: the node opens only after its prerequisite NODES are researched, so it
            needs the science of itself and of every ancestor node, and no
            prerequisite items.
    """
    if strict:
        req: set[str] = set()
        for node in ancestors(tid) | {tid}:
            req |= science_techs(node)
    else:
        req = set(TECHNOLOGIES[tid]["prereqs"]) | science_techs(tid)
    req.discard(tid)
    return frozenset(req)


class MainSequenceItem(Item):
    game = GAME


class MainSequenceLocation(Location):
    game = GAME


class MainSequenceWeb(WebWorld):
    """Website pages: game info (docs/en_Main Sequence.md) and the setup guide."""

    theme = "ocean"
    option_groups = OPTION_GROUPS
    tutorials = [Tutorial(
        "Multiworld Setup Guide",
        "Installing the Main Sequence mod and client, and connecting to a multiworld.",
        "English",
        "setup_en.md",
        "setup/en",
        ["Bread3000"],
    )]


class MainSequenceWorld(World):
    """Main Sequence is a space factory-builder. Research nodes are shuffled into the
    multiworld: researching sends a check, and each technology's rewards arrive as items."""

    game = GAME
    web = MainSequenceWeb()
    options_dataclass = MainSequenceOptions
    options: MainSequenceOptions
    item_name_to_id = ITEM_NAME_TO_ID
    location_name_to_id = LOCATION_NAME_TO_ID
    origin_region_name = "Space"

    def trade_techs(self) -> list[str]:
        return sorted(TRADE_TECHNOLOGIES) if self.options.trade_checks else []

    def rank_ids(self) -> list[str]:
        return sorted(RANKS) if self.options.rank_checks else []

    @property
    def strict(self) -> bool:
        return self.options.tree_progression.value == self.options.tree_progression.option_strict

    def generate_early(self) -> None:
        # Every tech some rule asks for is progression; the rest are only useful.
        self.research_rules = {tid: required_techs(tid, self.strict) for tid in TECHNOLOGIES}
        self.progression_techs = {r for req in self.research_rules.values() for r in req}
        for tid in self.trade_techs():
            self.progression_techs.update(TRADE_TECHNOLOGIES[tid]["requires"])
        if self.rank_ids():
            self.progression_techs.update(TRAVEL_REQUIRES)

    def create_regions(self) -> None:
        space = Region("Space", self.player, self.multiworld)
        names = [f"Research: {TECH_NAME[tid]}" for tid in TECHNOLOGIES]
        names += [f"Trade: {TECH_NAME[tid]}" for tid in self.trade_techs()]
        names += [RANK_LOCATION[rid] for rid in self.rank_ids()]
        for name in names:
            space.locations.append(MainSequenceLocation(self.player, name, LOCATION_NAME_TO_ID[name], space))
        victory = MainSequenceLocation(self.player, VICTORY_EVENT, None, space)
        victory.place_locked_item(MainSequenceItem("Victory", ItemClassification.progression, None, self.player))
        space.locations.append(victory)
        self.multiworld.regions.append(space)

    def set_rules(self) -> None:
        player = self.player
        for tid in TECHNOLOGIES:
            names = [TECH_NAME[r] for r in sorted(self.research_rules[tid])]
            loc = self.get_location(f"Research: {TECH_NAME[tid]}")
            loc.access_rule = lambda state, names=names: state.has_all(names, player)
        for tid in self.trade_techs():
            names = [TECH_NAME[r] for r in TRADE_TECHNOLOGIES[tid]["requires"]]
            loc = self.get_location(f"Trade: {TECH_NAME[tid]}")
            loc.access_rule = lambda state, names=names: state.has_all(names, player)
        # Rank experience comes from missions in other systems (assumed: needs travel).
        travel = [TECH_NAME[r] for r in TRAVEL_REQUIRES]
        for rid in self.rank_ids():
            self.get_location(RANK_LOCATION[rid]).access_rule = (
                lambda state, names=travel: state.has_all(names, player))
        all_items = sorted({TECH_NAME[r] for req in self.research_rules.values() for r in req})
        self.get_location(VICTORY_EVENT).access_rule = (
            lambda state: state.has_all(all_items, player))
        self.multiworld.completion_condition[player] = lambda state: state.has("Victory", player)

    def create_item(self, name: str) -> MainSequenceItem:
        if name in FILLER_IDS:
            return MainSequenceItem(name, ItemClassification.filler, FILLER_IDS[name], self.player)
        tid = TECH_BY_ITEM_NAME[name]
        if not hasattr(self, "progression_techs"):
            self.generate_early()
        cls = ItemClassification.progression if tid in self.progression_techs else ItemClassification.useful
        return MainSequenceItem(name, cls, ITEM_NAME_TO_ID[name], self.player)

    def create_items(self) -> None:
        for tid in list(TECHNOLOGIES) + self.trade_techs():
            self.multiworld.itempool.append(self.create_item(TECH_NAME[tid]))
        for _ in self.rank_ids():  # rank checks add locations, not items: fill with filler
            self.multiworld.itempool.append(self.create_item(self.get_filler_item_name()))

    def get_filler_item_name(self) -> str:
        return self.random.choice(sorted(FILLER_KIND))

    def fill_slot_data(self) -> Mapping[str, Any]:
        # The client maps AP ids back to in-game technology ids (RSC_*).
        return {
            "game_build": GAME_BUILD,
            "goal": self.options.goal.current_key,
            "tree_mode": "strict" if self.strict else "open",
            "tech_by_id": {str(t["ap_id"]): tid for tid, t in TECHNOLOGIES.items()},
            "trade_by_id": {str(TRADE_TECHNOLOGIES[tid]["ap_id"]): tid for tid in self.trade_techs()},
            "show_item_names": bool(self.options.show_item_names),
            "rank_by_id": {str(RANKS[rid]["ap_id"]): RANKS[rid]["index"] for rid in self.rank_ids()},
            "filler_by_id": {str(FILLER_IDS[n]): kind for n, kind in FILLER_KIND.items()},
            "filler_amounts": {"commendation": self.options.commendation_amount.value,
                               "experience": self.options.experience_amount.value},
        }
