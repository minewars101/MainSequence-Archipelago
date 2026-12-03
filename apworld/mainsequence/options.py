from dataclasses import dataclass

from Options import Choice, DefaultOnToggle, OptionGroup, PerGameCommonOptions, Range, Toggle


class Goal(Choice):
    """What you must do to finish.

    research_all: complete every research node in the tree.
    (Clearing alien star systems is planned for a later version.)
    """

    display_name = "Goal"
    option_research_all = 0
    default = 0


class TreeProgression(Choice):
    """How the research tree opens up.

    strict: a node opens only when you have RESEARCHED its prerequisite nodes yourself.
            Receiving a technology gives its rewards (buildings, recipes, blocks)
            but does not open the nodes after it.
    open:   receiving a technology also opens the nodes that need it (v0.1.0 behaviour).
    """

    display_name = "Tree Progression"
    option_strict = 0
    option_open = 1
    default = 0


class TradeChecks(DefaultOnToggle):
    """Buying a technology at the trader is a check, and the trader's technologies
    are shuffled into the multiworld as items (their rewards arrive only when found).
    Off: the trader works as in the normal game."""

    display_name = "Trade Checks"


class ShowItemNames(Toggle):
    """What the research tree and the trader show as each technology's name.

    false: a numbered placeholder, for example "AP Item 042"; you find out what it
           was when you research or buy it.
    true:  the Archipelago item it holds, for example "Hookshot (Bob)"."""

    display_name = "Show Item Names"


class CommendationAmount(Range):
    """Commendations granted by each "Commendation" filler item."""

    display_name = "Commendation Amount"
    range_start = 1
    range_end = 10
    default = 1


class RankChecks(DefaultOnToggle):
    """Reaching each player rank (Lieutenant, Commander, Captain) is a check.
    Rank experience comes from missions (and from Rank Experience filler)."""

    display_name = "Rank Checks"


class ExperienceAmount(Range):
    """Rank experience granted by each "Rank Experience" filler item.
    For scale: the ranks need 40, 64 and 160 experience (264 in total to Captain),
    and missions also give experience."""

    display_name = "Rank Experience Amount"
    range_start = 1
    range_end = 200
    default = 10


@dataclass
class MainSequenceOptions(PerGameCommonOptions):
    goal: Goal
    tree_progression: TreeProgression
    trade_checks: TradeChecks
    rank_checks: RankChecks
    show_item_names: ShowItemNames
    commendation_amount: CommendationAmount
    experience_amount: ExperienceAmount


# Website options page sections (options not listed land in "Game Options").
OPTION_GROUPS = [
    OptionGroup("Checks", [TradeChecks, RankChecks]),
    OptionGroup("Research Tree", [TreeProgression, ShowItemNames]),
    OptionGroup("Filler", [CommendationAmount, ExperienceAmount]),
]
