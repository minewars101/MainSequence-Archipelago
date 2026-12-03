from ..generated_data import (RANKS, SCIENCE_REQUIRES, START_TECHNOLOGIES, TECHNOLOGIES, TRADE_TECHNOLOGIES,
                              TRAVEL_REQUIRES)
from ..world import FILLER_IDS, ITEM_NAME_TO_ID, LOCATION_NAME_TO_ID, TECH_NAME, required_techs
from . import MainSequenceTestBase


class TestDefaultGeneration(MainSequenceTestBase):
    """WorldTestBase also runs the generic fill / accessibility / completion tests."""

    def test_pool_matches_locations(self) -> None:
        own_items = [i for i in self.multiworld.itempool if i.player == self.player]
        own_locs = [loc for loc in self.multiworld.get_locations(self.player) if loc.address is not None]
        self.assertEqual(len(own_items), len(own_locs))
        self.assertEqual(len(own_locs), len(TECHNOLOGIES) + len(TRADE_TECHNOLOGIES) + len(RANKS))

    def test_rank_checks(self) -> None:
        self.assertEqual(len(RANKS), 3)
        names = [f"Rank: {r['display']}" for r in RANKS.values()]
        for name in names:
            self.assertFalse(self.can_reach_location(name))
        self.collect_by_name([TECH_NAME[t] for t in TRAVEL_REQUIRES])
        for name in names:
            self.assertTrue(self.can_reach_location(name))
        slot = self.world.fill_slot_data()
        self.assertEqual(sorted(slot["rank_by_id"].values()), [1, 2, 3])
        self.assertEqual(slot["filler_amounts"]["experience"], 10)
        self.assertIs(slot["show_item_names"], False)

    def test_trade_locations_and_items(self) -> None:
        self.assertTrue(TRADE_TECHNOLOGIES, "expected trader techs in the generated data")
        names = {loc.name for loc in self.multiworld.get_locations(self.player)}
        pool = {i.name for i in self.multiworld.itempool if i.player == self.player}
        for tid in TRADE_TECHNOLOGIES:
            self.assertIn(f"Trade: {TECH_NAME[tid]}", names)
            self.assertIn(TECH_NAME[tid], pool)
        slot = self.world.fill_slot_data()
        self.assertEqual(sorted(slot["trade_by_id"].values()), sorted(TRADE_TECHNOLOGIES))

    def test_trade_needs_cost_chain(self) -> None:
        for tid, t in TRADE_TECHNOLOGIES.items():
            if t["requires"]:
                name = f"Trade: {TECH_NAME[tid]}"
                self.assertFalse(self.can_reach_location(name))
                self.collect_by_name([TECH_NAME[r] for r in t["requires"]])
                self.assertTrue(self.can_reach_location(name))
                return
        self.fail("expected a trader tech with requirements")

    def test_trader_needs_slipstream_drive(self) -> None:
        # The trader is only reachable by ship with the Slipstream Drive.
        for tid, t in TRADE_TECHNOLOGIES.items():
            self.assertIn("RSC_WarpDrive", t["requires"], tid)
        name = f"Trade: {TECH_NAME['RSC_Plants1']}"
        self.assertFalse(self.can_reach_location(name))
        self.collect_by_name([TECH_NAME[r] for r in TRADE_TECHNOLOGIES["RSC_Plants1"]["requires"]])
        self.assertTrue(self.can_reach_location(name))

    def test_filler_items(self) -> None:
        for name in ("Commendation", "Rank Experience"):
            item = self.world.create_item(name)
            self.assertEqual(item.code, FILLER_IDS[name])
            self.assertFalse(item.advancement)
        self.assertIn(self.world.get_filler_item_name(), ("Commendation", "Rank Experience"))
        slot = self.world.fill_slot_data()
        self.assertEqual(set(slot["filler_by_id"].values()), {"commendation", "experience"})
        self.assertEqual(slot["filler_amounts"]["commendation"], 1)

    def test_item_ids_unique(self) -> None:
        self.assertEqual(len(set(ITEM_NAME_TO_ID.values())), len(ITEM_NAME_TO_ID))

    def test_starting_techs_are_not_locations(self) -> None:
        for tid in START_TECHNOLOGIES:
            self.assertNotIn(tid, TECHNOLOGIES)

    def test_material_science_nodes_open_at_start(self) -> None:
        # Nodes with no prerequisites that only cost Material Science need nothing.
        free = [tid for tid, t in TECHNOLOGIES.items()
                if not t["prereqs"] and set(t["science"]) <= {"DAT_MaterialScience"}]
        self.assertTrue(free, "expected at least one sphere-0 research node")
        for tid in free:
            self.assertTrue(self.can_reach_location(f"Research: {TECH_NAME[tid]}"))

    def test_quantum_node_needs_quantum_chain(self) -> None:
        tid = "RSC_QuantumScience"
        self.assertIn(tid, TECHNOLOGIES)
        quantum_nodes = [t for t, d in TECHNOLOGIES.items() if "DAT_QuantumScience" in d["science"]]
        self.assertTrue(quantum_nodes)
        node = quantum_nodes[0]
        name = f"Research: {TECH_NAME[node]}"
        self.assertFalse(self.can_reach_location(name))
        self.collect_by_name([TECH_NAME[r] for r in required_techs(node, strict=True)])
        self.assertTrue(self.can_reach_location(name))

    def test_strict_is_default_and_needs_no_prereq_items(self) -> None:
        self.assertEqual(self.world.fill_slot_data()["tree_mode"], "strict")
        # A node whose prerequisite is not part of any science chain: strict logic must
        # not ask for that prerequisite's item (it opens by researching the prerequisite).
        for tid, t in TECHNOLOGIES.items():
            for p in t["prereqs"]:
                if p not in required_techs(tid, strict=True):
                    self.assertNotIn(p, self.world.research_rules[tid])
                    return
        self.fail("expected a node with a non-science prerequisite")

    def test_no_node_requires_itself(self) -> None:
        for tid in TECHNOLOGIES:
            self.assertNotIn(tid, required_techs(tid))

    def test_ids_unique(self) -> None:
        self.assertEqual(len(set(LOCATION_NAME_TO_ID.values())), len(LOCATION_NAME_TO_ID))
        _ = SCIENCE_REQUIRES


class TestOpenTree(MainSequenceTestBase):
    options = {"tree_progression": "open"}

    def test_open_rules_use_prereq_items(self) -> None:
        self.assertEqual(self.world.fill_slot_data()["tree_mode"], "open")
        for tid, t in TECHNOLOGIES.items():
            for p in t["prereqs"]:
                self.assertIn(p, self.world.research_rules[tid])


class TestRankChecksOff(MainSequenceTestBase):
    options = {"rank_checks": False}

    def test_no_rank_locations(self) -> None:
        names = [loc.name for loc in self.multiworld.get_locations(self.player)]
        self.assertFalse([n for n in names if n.startswith("Rank: ")])
        self.assertEqual(self.world.fill_slot_data()["rank_by_id"], {})


class TestTradeChecksOff(MainSequenceTestBase):
    options = {"trade_checks": False}

    def test_no_trade_locations(self) -> None:
        names = [loc.name for loc in self.multiworld.get_locations(self.player)]
        self.assertFalse([n for n in names if n.startswith("Trade: ")])
        own_items = [i for i in self.multiworld.itempool if i.player == self.player]
        self.assertEqual(len(own_items), len(TECHNOLOGIES) + len(RANKS))
        self.assertEqual(self.world.fill_slot_data()["trade_by_id"], {})
