"""Build APWorld logic data from the in-game exports.

Inputs  (exported in game by the APSpike mod with Ctrl+F5, see docs/dev.md):
    data/research_tree.build<BUILD>.json
    data/game_data.build<BUILD>.json
    data/vendors.build<BUILD>.json      (trader techs; optional)
Output:
    apworld/mainsequence/generated_data.py

Run from the project root:  python scripts/build_logic.py [BUILD]

Hand-maintained assumptions live in the OVERRIDES section below. Every
assumption that is not read from game data should be listed there.
"""
from __future__ import annotations

import json
import pprint
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = sys.argv[1] if len(sys.argv) > 1 else "27062169"

# ---------------------------------------------------------------- OVERRIDES
# Raw materials (no recipe) and what is needed to obtain them.
# Empty set = freely gatherable from the start (mined/collected by hand).
RAW_REQUIRES: dict[str, set[str]] = {
    "ITEM_NitrogenGas": {"DAT_GasExtractor"},  # buildable, resolved to its tech
    # Assumed free (mined by hand / starter miner / sample collector):
    "ITEM_TitaniumOre": set(), "ITEM_NickelOre": set(), "ITEM_CobaltOre": set(),
    "ITEM_IridiumOre": set(), "ITEM_Silica": set(), "ITEM_Graphite": set(),
    "ITEM_WaterIce": set(), "ITEM_Lonsdaleite": set(),  # Lonsdaleite: UNVERIFIED
    "ITEM_Xenoeukarya": set(), "ITEM_Xenoarchaea": set(), "ITEM_Xenobacteria": set(),
    # First source cannot be a recipe: the Observatory recipe costs Astronomic science
    # itself. Early survey data comes from the Astronomic Scanner ship module, unlocked by
    # RSC_AstronomicScanning (confirmed by the user, 2026-12-02).
    "ITEM_StellarSurveyData": {"BPO_AstronomicScanner_C"},
    # Relic Synthesis costs Relic science, so the first shards are found in the world.
    "ITEM_RelicShard": set(),
}
# Recipes never used for logic (alternatives / synthesis / recycling loops).
EXCLUDED_RECIPE_MARKERS = ("Synthesis", "Alt", "Recycling")
# Crafter data asset -> buildable that provides it, when the names differ.
CRAFTER_BUILDABLE = {"CRAFT_Enrichment": "DAT_EnrichmentChamber"}
# Buildables/recipes whose unlocking tech is not in the tree data.
EXTRA_UNLOCK_TECH: dict[str, str] = {}
# Trader prosperity tier -> techs needed to reach it. UNVERIFIED: how prosperity
# tiers are earned is not mapped yet, so tiers only need the item costs below.
PROSPERITY_TIER_REQUIRES: dict[int, set[str]] = {}
# Reaching the trader needs a ship with the Slipstream Drive (user, 2026-12-02),
# plus whatever makes the drive's fuel (recipes listed here).
TRADER_ACCESS_TECHS = {"RSC_WarpDrive", "RSC_Shipyard1"}
TRADER_ACCESS_RECIPES = ["REC_WarpFuel"]
# ------------------------------------------------------------------------


def load(name: str, optional: bool = False):
    path = ROOT / "data" / f"{name}.build{BUILD}.json"
    if optional and not path.exists():
        return None
    return json.loads(path.read_text(encoding="utf-8"))


def humanize(tech_id: str) -> str:
    """Fallback display name until the in-game export provides one: RSC_ShipArmour -> Ship Armour."""
    import re
    s = tech_id.removeprefix("RSC_")
    s = re.sub(r"(?<=[a-z])(?=[A-Z0-9])", " ", s)
    return s


def main() -> None:
    techs = load("research_tree")["technologies"]
    game = load("game_data")
    start = {t["id"] for t in techs if t["start_unlocked"]}
    tech_by_id = {t["id"]: t for t in techs}

    unlocked_by: dict[str, set[str]] = {}
    for t in techs:
        for u in t["unlocks"]:
            unlocked_by.setdefault(u["target"], set()).add(t["id"])
    for target, tech in EXTRA_UNLOCK_TECH.items():
        unlocked_by.setdefault(target, set()).add(tech)

    recipes = {r["id"]: r for r in game["recipes"]}
    producers: dict[str, list[str]] = {}
    for r in recipes.values():
        for o in r["output"] + r["extra_outputs"]:
            producers.setdefault(o["item"], []).append(r["id"])

    warnings: list[str] = []

    def tech_for(target: str) -> set[str]:
        """Techs needed to have `target` unlocked (empty if a start tech gives it)."""
        src = unlocked_by.get(target)
        if not src:
            warnings.append(f"{target}: no unlocking tech found, assumed available")
            return set()
        if src & start:
            return set()
        if len(src) > 1:
            warnings.append(f"{target}: unlocked by several techs {sorted(src)}, using all")
        return set(src)

    cache: dict[str, set[str]] = {}

    def item_req(item: str, stack: tuple[str, ...] = ()) -> set[str]:
        if item in cache:
            return cache[item]
        if item in stack:
            raise RuntimeError(f"recipe cycle: {' -> '.join(stack + (item,))}")
        options = [] if item in RAW_REQUIRES else [
            r for r in producers.get(item, []) if not any(m in r for m in EXCLUDED_RECIPE_MARKERS)]
        if not options:
            if item not in RAW_REQUIRES:
                warnings.append(f"{item}: raw material not in RAW_REQUIRES, assumed free")
            req: set[str] = set()
            for b in RAW_REQUIRES.get(item, set()):
                req |= tech_for(b)
            cache[item] = req
            return req
        best: set[str] | None = None
        for rid in options:  # cheapest path wins
            r = recipes[rid]
            req = tech_for(rid) | tech_for(CRAFTER_BUILDABLE.get(r["crafter"], r["crafter"].replace("CRAFT_", "DAT_")))
            for i in r["inputs"]:
                req |= item_req(i["item"], stack + (item,))
            if best is None or len(req) < len(best):
                best = req
        cache[item] = best or set()
        return cache[item]

    science: dict[str, list[str]] = {}
    science_display: dict[str, str] = {}
    for rt in game["research_types"]:
        lab = next(b["id"] for b in game["buildables"] if b["lab_research_type"] == rt["id"])
        req = tech_for(lab)
        for it in rt["items"]:
            req |= item_req(it)
        science[rt["id"]] = sorted(req)
        science_display[rt["id"]] = rt["display"]

    technologies = {}
    for t in techs:
        if t["id"] in start:
            continue
        prereqs = set(t["prereqs"]) | ({t["primary_prereq"]} if t["primary_prereq"] else set())
        technologies[t["id"]] = {
            "display": t["display"],
            "prereqs": sorted(p for p in prereqs if p not in start),
            "science": sorted({c["type"] for c in t["cost"]}),
            "unlocks": [u["target"] for u in t["unlocks"]],
        }
        if t["id"] in {x for s in t["cost"] for x in science.get(s["type"], [])}:
            warnings.append(f"{t['id']}: its own science requires it (would be unreachable)")

    # Trader techs: bought at the trade console with items, gated by prosperity tier.
    trade: dict[str, dict] = {}
    access: set[str] = {t for t in TRADER_ACCESS_TECHS if t not in start}
    for t in TRADER_ACCESS_TECHS:
        if t not in tech_by_id:
            warnings.append(f"trader access tech {t} not in the tree data")
    for rid in TRADER_ACCESS_RECIPES:
        r = recipes.get(rid)
        if not r:
            warnings.append(f"trader access recipe {rid} not in the game data")
            continue
        # This recipe specifically (item_req would pick the cheapest producer,
        # e.g. the late-game Strange Warp Fuel).
        access |= tech_for(rid) | tech_for(CRAFTER_BUILDABLE.get(r["crafter"], r["crafter"].replace("CRAFT_", "DAT_")))
        for i in r["inputs"]:
            access |= item_req(i["item"])
    vendors = load("vendors", optional=True)
    for v in (vendors or {}).get("vendor_technologies", []):
        tid = v["id"]
        if tid in technologies or tid in start:
            warnings.append(f"{tid}: sold by the trader but also a tree node; not a trade location")
            continue
        req: set[str] = set()
        for c in v["cost"]:
            req |= item_req(c["item"])
        req |= PROSPERITY_TIER_REQUIRES.get(v["tier"], set())
        req |= access
        prereqs = set(v.get("prereqs") or []) | ({v["primary_prereq"]} if v.get("primary_prereq") else set())
        req |= {p for p in prereqs if p not in start}
        if not v.get("display"):
            warnings.append(f"{tid}: no display name in vendors data (hand-made file?), using '{humanize(tid)}'")
        trade[tid] = {
            "display": v.get("display") or humanize(tid),
            "tier": v["tier"],
            "cost": [f"{c['item']} x{c['amount']}" for c in v["cost"]],
            "requires": sorted(req),
            "unlocks": [u["target"] for u in v.get("unlocks", [])],
        }

    # Player ranks (index 0 is the starting rank; every later rank is a check).
    ranks: dict[str, dict] = {}
    progression = load("progression", optional=True)
    for r in (progression or {}).get("ranks", []):
        if r["index"] > 0:
            ranks[f"RANK_{r['index']}"] = {"display": r["display"], "index": r["index"]}

    # Stable AP ids: append-only registry so ids never change across game updates.
    reg_path = ROOT / "data" / "id_registry.json"
    registry = json.loads(reg_path.read_text(encoding="utf-8")) if reg_path.exists() else {"next": 1, "ids": {}}
    for tid in sorted(technologies) + sorted(trade) + sorted(ranks):
        if tid not in registry["ids"]:
            registry["ids"][tid] = registry["next"]
            registry["next"] += 1
    reg_path.write_text(json.dumps(registry, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    for tid, t in list(technologies.items()) + list(trade.items()) + list(ranks.items()):
        t["ap_id"] = registry["ids"][tid]
    displays = [t["display"] for t in list(technologies.values()) + list(trade.values())]
    for d in {d for d in displays if displays.count(d) > 1}:
        warnings.append(f"display name '{d}' is used by several techs; AP names will add the tech id")

    out = ROOT / "apworld" / "mainsequence" / "generated_data.py"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(
        f'"""GENERATED by scripts/build_logic.py from game build {BUILD}. Do not edit."""\n\n'
        f"GAME_BUILD = {BUILD}\n\n"
        f"START_TECHNOLOGIES = {pprint.pformat(sorted(start), width=100)}\n\n"
        f"SCIENCE_DISPLAY = {pprint.pformat(science_display, width=100)}\n\n"
        "# Science type -> technologies needed to produce it (lab, recipes, crafters, inputs).\n"
        f"SCIENCE_REQUIRES = {pprint.pformat(science, width=100)}\n\n"
        f"TECHNOLOGIES = {pprint.pformat(technologies, width=100, sort_dicts=True)}\n\n"
        "# Trader techs (bought at the trade console). requires = techs to make the item cost.\n"
        f"TRADE_TECHNOLOGIES = {pprint.pformat(trade, width=100, sort_dicts=True)}\n\n"
        "# Techs needed to fly to other systems (trader, missions): a ship with the Slipstream Drive and fuel.\n"
        f"TRAVEL_REQUIRES = {pprint.pformat(sorted(access), width=100)}\n\n"
        "# Player ranks reached by experience (missions, Rank Experience filler). index = in-game rank.\n"
        f"RANKS = {pprint.pformat(ranks, width=100, sort_dicts=True)}\n",
        encoding="utf-8",
    )
    print(f"wrote {out.relative_to(ROOT)}: {len(technologies)} technologies, {len(trade)} trader techs")
    for tid, t in sorted(trade.items()):
        print(f"  trade {tid:<24} tier {t['tier']} needs {len(t['requires'])}: {', '.join(t['requires'])}")
    for s, req in science.items():
        print(f"  {science_display[s]:<24} needs {len(req)}: {', '.join(req)}")
    for w in sorted(set(warnings)):
        print("WARN", w)
    _ = tech_by_id


if __name__ == "__main__":
    main()
