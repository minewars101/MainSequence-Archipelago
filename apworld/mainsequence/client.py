"""Main Sequence client: bridges the AP server and the in-game UE4SS mod.

The UE4SS Lua mod cannot open network connections, so this client does the
networking and talks to the mod through two small text files in the game's
Saved folder (same machine):

  ap_state.txt   client -> mod   heartbeat, session, approved save load, tree mode,
                                 received techs, filler, AP names for the tree, messages
  ap_checks.txt  mod -> client   save load id, researched and purchased techs, rank

Both files are rewritten whole (temp file + rename), so a reader never needs
to merge partial updates. The mod only acts while the heartbeat is fresh.

Save guard: the mod reports a new load id every time a save is loaded. The
client compares that save's research with the server. If the save looks like a
different save (it lacks checks the server has, or would send many new ones at
once), nothing is sent or granted until the player types /confirm_save.
"""
from __future__ import annotations

import asyncio
import copy
import os
import time
from pathlib import Path

from CommonClient import ClientCommandProcessor, CommonContext, get_base_parser, gui_enabled, handle_url_arg, \
    logger, server_loop
from NetUtils import ClientStatus
from Utils import async_start

GAME = "Main Sequence"
POLL_SECONDS = 1.0
MOD_TIMEOUT_SECONDS = 15
# A save that would send more new checks than this at once must be confirmed.
NEW_CHECK_LIMIT = 5
MAX_MESSAGES = 30
NAME_MAX = 60


def ipc_dir() -> Path:
    # The mod writes to the game's %LOCALAPPDATA%\MainSequence\Saved\Archipelago. When the
    # client cannot see that folder under the same name (tests, or the game running under
    # Proton/Wine while the client runs natively), point MAINSEQUENCE_AP_IPC at it.
    override = os.environ.get("MAINSEQUENCE_AP_IPC")
    if override:
        path = Path(override)
        path.mkdir(parents=True, exist_ok=True)
        return path
    base = os.environ.get("LOCALAPPDATA") or str(Path.home() / "AppData" / "Local")
    path = Path(base) / "MainSequence" / "Saved" / "Archipelago"
    path.mkdir(parents=True, exist_ok=True)
    return path


def write_atomic(path: Path, text: str) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    # Windows refuses the replace while the game mod has the file open for reading
    # (a few ms every second). Retry briefly; if it still fails, the next sync rewrites it.
    for attempt in range(5):
        try:
            os.replace(tmp, path)
            return
        except PermissionError:
            if attempt == 4:
                return
            time.sleep(0.02)


def game_text(text: str, limit: int = 200) -> str:
    """One line of plain ASCII for the Lua mod and the game's text widgets."""
    text = " ".join(str(text).split())
    text = text.encode("ascii", "replace").decode("ascii")
    return text if len(text) <= limit else text[:limit - 3] + "..."


class ModReport:
    """Parsed ap_checks.txt."""

    def __init__(self) -> None:
        self.heartbeat = 0
        self.session: str | None = None
        self.mod_version = ""
        self.load = ""          # empty: a v0.1.0 mod without the save guard
        self.acting = False     # the mod applied grants for the approved load
        self.researched: set[str] = set()
        self.purchased: set[str] = set()
        self.rank: int | None = None
        self.notes: list[str] = []

    @property
    def alive(self) -> bool:
        return time.time() - self.heartbeat <= MOD_TIMEOUT_SECONDS


def read_mod_report(path: Path) -> ModReport:
    """Parse ap_checks.txt. A missing or half-written file gives an empty report."""
    report = ModReport()
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return report
    for line in lines:
        key, _, value = line.strip().partition(" ")
        if key == "heartbeat":
            report.heartbeat = int(value) if value.isdigit() else 0
        elif key == "session":
            report.session = value
        elif key == "mod_version":
            report.mod_version = value
        elif key == "load":
            report.load = value
        elif key == "acting":
            report.acting = value == "1"
        elif key == "researched" and value:
            report.researched.add(value)
        elif key == "purchased" and value:
            report.purchased.add(value)
        elif key == "rank" and value.lstrip("-").isdigit():
            report.rank = int(value)
        elif key == "note" and value:
            report.notes.append(value)
    return report


class MainSequenceCommandProcessor(ClientCommandProcessor):
    ctx: "MainSequenceContext"

    def _cmd_ipc(self) -> bool:
        """Show the folder used to talk to the game mod."""
        self.output(str(ipc_dir()))
        return True

    def _cmd_confirm_save(self) -> bool:
        """Confirm that the save loaded in the game is this multiworld's save."""
        ctx = self.ctx
        if not ctx.pending_load:
            self.output("No save is waiting for confirmation.")
            return False
        ctx.approved_load = ctx.pending_load
        ctx.pending_load = ""
        self.output("Save confirmed. Checks and items are synced with this save now.")
        return True


class MainSequenceContext(CommonContext):
    game = GAME
    items_handling = 0b111  # all items, including our own and starting inventory
    command_processor = MainSequenceCommandProcessor

    def __init__(self, server_address: str | None, password: str | None) -> None:
        super().__init__(server_address, password)
        self.tech_by_id: dict[int, str] = {}     # research nodes
        self.trade_by_id: dict[int, str] = {}    # trader techs (option trade_checks)
        self.id_by_tech: dict[str, int] = {}
        self.rank_by_id: dict[int, int] = {}     # rank location -> in-game rank index (option rank_checks)
        self.filler_by_id: dict[int, str] = {}
        self.filler_amounts: dict[str, int] = {}
        self.tree_mode = "open"  # v0.1.0 seeds have no tree_mode: techs open their dependents
        self.ipc = ipc_dir()
        self.mod_alive = False
        self.mod_acting = False
        self.approved_load = ""
        self.pending_load = ""
        self.evaluated_load = ""
        self.tree_names: dict[str, str] = {}
        self.show_item_names = False       # slot option; hidden -> "AP Item 042"
        self.messages: list[tuple[int, str]] = []
        self.message_seq = 0
        self.scouted = False

    @property
    def session(self) -> str:
        seed = self.server_seed_name  # seed_name is only set when given on the command line
        return f"{seed}-{self.slot}" if seed and self.slot is not None else ""

    async def server_auth(self, password_requested: bool = False) -> None:
        if password_requested and not self.password:
            await super().server_auth(password_requested)
        await self.get_username()
        await self.send_connect()

    def on_package(self, cmd: str, args: dict) -> None:
        if cmd == "Connected":
            slot_data = args.get("slot_data") or {}
            self.tech_by_id = {int(k): v for k, v in slot_data.get("tech_by_id", {}).items()}
            self.trade_by_id = {int(k): v for k, v in slot_data.get("trade_by_id", {}).items()}
            self.id_by_tech = {v: k for k, v in {**self.tech_by_id, **self.trade_by_id}.items()}
            self.rank_by_id = {int(k): int(v) for k, v in slot_data.get("rank_by_id", {}).items()}
            self.filler_by_id = {int(k): v for k, v in slot_data.get("filler_by_id", {}).items()}
            self.filler_amounts = dict(slot_data.get("filler_amounts", {}))
            self.tree_mode = slot_data.get("tree_mode", "open")
            self.show_item_names = bool(slot_data.get("show_item_names", False))
            self.scouted = False
            extra = f", {len(self.trade_by_id)} trader techs" if self.trade_by_id else ""
            logger.info(f"Main Sequence: {len(self.tech_by_id)} research nodes{extra} in this slot. "
                        f"Mod folder: {self.ipc}")
            locations = sorted(set(self.id_by_tech.values()))
            if not self.show_item_names:
                # Hidden names: a numbered placeholder per check; no scouting needed.
                self.tree_names = {tech: f"AP Item {loc:03d}" for tech, loc in self.id_by_tech.items()}
                self.scouted = bool(self.tree_names)
            elif locations:
                async_start(self.send_msgs([{"cmd": "LocationScouts", "locations": locations,
                                             "create_as_hint": 0}]))
        elif cmd == "LocationInfo" and self.show_item_names:
            self.update_tree_names()

    def update_tree_names(self) -> None:
        """AP names shown in the research tree / trader: what each check holds."""
        names = {}
        for loc, tech in ((i, t) for t, i in self.id_by_tech.items()):
            info = self.locations_info.get(loc)
            if info is None:
                continue
            try:
                item = self.item_names.lookup_in_slot(info.item, info.player)
            except Exception:  # unknown game data; keep the game's name
                continue
            if info.player != self.slot:
                item = f"{item} ({self.player_names.get(info.player, info.player)})"
            names[tech] = game_text(item, NAME_MAX)
        self.tree_names = names
        self.scouted = bool(names)

    def on_print_json(self, args: dict) -> None:
        super().on_print_json(args)
        if args.get("type") != "ItemSend" or self.slot is None:
            return
        item = args.get("item")
        sender = getattr(item, "player", None)
        if args.get("receiving") != self.slot and sender != self.slot:
            return
        try:
            text = self.rawjsontotextparser(copy.deepcopy(args["data"]))
        except Exception:
            return
        self.message_seq += 1
        self.messages.append((self.message_seq, game_text(text)))
        del self.messages[:-MAX_MESSAGES]

    def received_techs(self) -> list[str]:
        out = []
        for i in self.items_received:
            tech = self.tech_by_id.get(i.item) or self.trade_by_id.get(i.item)
            if tech:
                out.append(tech)
        return out

    def filler_lines(self) -> list[str]:
        lines, n = [], 0
        for i in self.items_received:
            kind = self.filler_by_id.get(i.item)
            if kind:
                n += 1
                lines.append(f"filler {n} {kind} {int(self.filler_amounts.get(kind, 1))}")
        return lines

    def state_text(self) -> str:
        lines = [f"heartbeat {int(time.time())}", f"session {self.session}",
                 f"connected {1 if self.slot is not None else 0}",
                 f"goal {1 if self.finished_game else 0}",
                 f"approved_load {self.approved_load}",
                 f"tree_mode {self.tree_mode}"]
        lines += [f"received {t}" for t in self.received_techs()]
        lines += [f"trade {t}" for t in sorted(self.trade_by_id.values())]
        lines += self.filler_lines()
        lines += [f"name {t} {n}" for t, n in sorted(self.tree_names.items())]
        lines += [f"msg {seq} {text}" for seq, text in self.messages]
        return "\n".join(lines) + "\n"

    def report_locations(self, report: ModReport) -> set[int]:
        """Locations the save has done: researched nodes, trader purchases, ranks reached."""
        locs = {self.id_by_tech[t] for t in report.researched | report.purchased if t in self.id_by_tech}
        if report.rank is not None:
            locs |= {loc for loc, idx in self.rank_by_id.items() if report.rank >= idx}
        return locs

    def evaluate_load(self, report: ModReport) -> None:
        """Approve a newly loaded save automatically, unless it looks like another save."""
        self.evaluated_load = report.load
        ours = set(self.id_by_tech.values()) | set(self.rank_by_id)
        in_save = self.report_locations(report)
        on_server = self.checked_locations & ours
        missing = on_server - in_save
        new = in_save - on_server
        if not missing and len(new) <= NEW_CHECK_LIMIT:
            self.approved_load = report.load
            self.pending_load = ""
            return
        self.pending_load = report.load
        reasons = []
        if missing:
            reasons.append(f"it lacks {len(missing)} research/trades/ranks that the server already has")
        if len(new) > NEW_CHECK_LIMIT:
            reasons.append(f"it would send {len(new)} new checks at once")
        logger.warning("The save loaded in Main Sequence does not look like this multiworld's save ("
                       + " and ".join(reasons) + "). Nothing is sent or granted for it. "
                       "If it IS your save (for example an older autosave), type /confirm_save. "
                       "Otherwise load the right save, or close this client before playing other saves.")

    async def sync_once(self) -> None:
        write_atomic(self.ipc / "ap_state.txt", self.state_text())
        if self.slot is None or not self.id_by_tech:
            return
        report = read_mod_report(self.ipc / "ap_checks.txt")
        if report.alive != self.mod_alive:
            self.mod_alive = report.alive
            if report.alive:
                logger.info(f"Game mod detected (v{report.mod_version or '?'}). Research checks are being tracked.")
            else:
                logger.warning("Game mod not responding. Start Main Sequence with the mod installed "
                               "and load your Archipelago save.")
        if report.session and report.session != self.session:
            return  # stale file from another seed/slot; wait for the mod to rewrite it
        if not report.alive:
            return
        if report.load:
            if report.load != self.evaluated_load:
                self.evaluate_load(report)
            if report.load != self.approved_load:
                return
            if report.acting != self.mod_acting:
                self.mod_acting = report.acting
                if report.acting:
                    logger.info("Save linked: research and trades are now sent as checks.")
        locs = self.report_locations(report)
        if locs - self.checked_locations:
            await self.check_locations(locs)
        research = set(self.tech_by_id)
        if not self.finished_game and research and research <= self.checked_locations:
            await self.send_msgs([{"cmd": "StatusUpdate", "status": ClientStatus.CLIENT_GOAL}])
            self.finished_game = True
            logger.info("Goal complete: every research node is done.")

    async def disconnect(self, allow_autoreconnect: bool = False) -> None:
        self.evaluated_load = ""
        await super().disconnect(allow_autoreconnect)

    def make_gui(self):
        ui = super().make_gui()
        ui.base_title = "Main Sequence Client"
        return ui


async def game_sync_loop(ctx: MainSequenceContext) -> None:
    while not ctx.exit_event.is_set():
        try:
            await ctx.sync_once()
        except Exception as e:  # keep the bridge alive; report and retry
            logger.exception(f"Main Sequence sync error: {e}")
        try:
            await asyncio.wait_for(ctx.exit_event.wait(), POLL_SECONDS)
        except asyncio.TimeoutError:
            pass


async def main(args) -> None:
    ctx = MainSequenceContext(args.connect, args.password)
    ctx.auth = args.name
    ctx.server_task = asyncio.create_task(server_loop(ctx), name="server loop")
    sync_task = asyncio.create_task(game_sync_loop(ctx), name="game sync")
    if gui_enabled:
        ctx.run_gui()
    ctx.run_cli()
    await ctx.exit_event.wait()
    await ctx.shutdown()
    await sync_task


def launch(*args: str) -> None:
    import colorama

    import Utils
    Utils.init_logging("MainSequenceClient", exception_logger="Client")
    parser = get_base_parser(description="Main Sequence Archipelago client.")
    parser.add_argument("--name", default=None, help="Slot name to connect as.")
    parser.add_argument("url", nargs="?", help="Archipelago connection url")
    parsed = handle_url_arg(parser.parse_args(args), parser=parser)
    colorama.just_fix_windows_console()
    asyncio.run(main(parsed))
    colorama.deinit()
