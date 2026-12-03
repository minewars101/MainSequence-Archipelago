"""End-to-end test of the client without the game: real AP server + real client,
with this script playing the role of the UE4SS mod (writing ap_checks.txt).

Run with the Archipelago venv from the checkout directory (scripts/test-apworld.ps1 -E2E does this).
Checks: connect, checks -> items received, ap_state.txt contents, save guard (auto
approval, blocking a different save, /confirm_save), trade checks, AP names for the
tree, goal on all research.
"""
from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

AP = Path.cwd()
sys.path.insert(0, str(AP))  # script lives outside the checkout; make `worlds` importable
PY = sys.executable
PORT = "38999"


def wait_for(pred, timeout, what):
    end = time.time() + timeout
    while time.time() < end:
        v = pred()
        if v:
            return v
        time.sleep(0.5)
    raise SystemExit(f"FAIL: timed out waiting for {what}")


def read_state(ipc: Path) -> dict:
    try:
        lines = (ipc / "ap_state.txt").read_text(encoding="utf-8").splitlines()
    except OSError:
        return {}
    st = {"received": [], "trade": [], "name": [], "filler": []}
    for line in lines:
        k, _, v = line.partition(" ")
        if k in st and isinstance(st[k], list):
            st[k].append(v)
        else:
            st[k] = v
    return st


def items(st: dict) -> int:
    """Items received: techs plus filler (rank checks add filler to the pool)."""
    return len(st["received"]) + len(st["filler"])


def write_checks(ipc: Path, session: str, techs, load: str = "", purchased=(), rank=None) -> None:
    tmp = ipc / "ap_checks.txt.tmp"
    tmp.write_text(f"heartbeat {int(time.time())}\nsession {session}\nmod_version test\n"
                   + (f"load {load}\nacting 0\n" if load else "")
                   + "".join(f"researched {t}\n" for t in sorted(techs))
                   + "".join(f"purchased {t}\n" for t in sorted(purchased))
                   + (f"rank {rank}\n" if rank is not None else ""), encoding="utf-8")
    os.replace(tmp, ipc / "ap_checks.txt")


def main() -> None:
    import socket
    with socket.socket() as s:
        if s.connect_ex(("127.0.0.1", int(PORT))) == 0:
            raise SystemExit(f"FAIL: port {PORT} is already in use (leftover server?)")
    env = dict(os.environ, SKIP_REQUIREMENTS_UPDATE="1")
    work = Path(tempfile.mkdtemp(prefix="ms_e2e_"))
    (work / "players").mkdir()
    (work / "players" / "ms.yaml").write_text("name: MSPlayer\ngame: Main Sequence\nMain Sequence:\n  goal: research_all\n")
    subprocess.run([PY, "Generate.py", "--player_files_path", str(work / "players"), "--outputpath", str(work),
                    "--seed", "777"], env=env, check=True, capture_output=True)
    seed_zip = next(work.glob("AP_*.zip"))
    print("generated", seed_zip.name)

    ipc = work / "ipc"
    env_client = dict(env, MAINSEQUENCE_AP_IPC=str(ipc))
    # --disable_save: a fixed seed would otherwise resume progress saved by an earlier run.
    server = subprocess.Popen([PY, "MultiServer.py", "--port", PORT, "--host", "127.0.0.1", "--disable_save",
                               str(seed_zip)],
                              env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.PIPE)
    log_path = work / "client.log"
    client = None
    try:
        time.sleep(3)
        with open(log_path, "w", encoding="utf-8") as log:
            client = subprocess.Popen(
                [PY, "-c", "import sys; from worlds.mainsequence.client import launch; launch(*sys.argv[1:])",
                 "--connect", f"127.0.0.1:{PORT}", "--name", "MSPlayer", "--nogui"],
                env=env_client, stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.PIPE)
            st = wait_for(lambda: (s := read_state(ipc)).get("connected") == "1" and s, 40, "client connect")
            session = st["session"]
            print("connected, session", session, "received at start:", len(st["received"]))
            if st["received"]:
                raise SystemExit("FAIL: server resumed old progress; items should start at 0")
            assert abs(int(st["heartbeat"]) - time.time()) < 10, "stale heartbeat"

            from worlds.mainsequence.generated_data import TECHNOLOGIES, TRADE_TECHNOLOGIES
            techs = sorted(TECHNOLOGIES)
            trades = sorted(TRADE_TECHNOLOGIES)
            known = set(techs) | set(trades)
            st = wait_for(lambda: (s := read_state(ipc))["name"] and s, 30, "AP names for the tree")
            assert sorted(st["trade"]) == trades, f"trade lines {st['trade']}"
            print(f"{len(st['name'])} tree/trader names scouted, e.g. {st['name'][0]!r}")
            # Default show_item_names: false -> numbered placeholders, nothing revealed.
            assert all(n.split(" ", 1)[1].startswith("AP Item ") for n in st["name"]), st["name"][:3]

            # Save guard 1: a fresh save with 5 nodes researched is approved automatically.
            first = techs[:5]
            write_checks(ipc, session, first, load="L1")
            wait_for(lambda: read_state(ipc).get("approved_load") == "L1", 15, "auto approval of L1")
            # Solo seed: every location holds one of our own items, so 5 checks -> 5 items.
            wait_for(lambda: items(read_state(ipc)) >= 5, 30, "5 received items")
            got = read_state(ipc)["received"]
            print("after 5 checks, received:", got)
            assert all(r in known for r in got), "unknown tech in received list"

            # Save guard 2: another save (lacks the 5 checks, has many others) is not approved
            # and sends nothing.
            other = techs[5:30]
            write_checks(ipc, session, other, load="L2")
            time.sleep(4)
            st = read_state(ipc)
            assert st.get("approved_load") == "L1", f"L2 must not be approved: {st.get('approved_load')}"
            assert items(st) == 5, f"L2 sent checks: {items(st)} items"
            print("different save L2 blocked")

            # Save guard 3: the player confirms it; then its checks and a trader purchase go out.
            client.stdin.write(b"/confirm_save\n")
            client.stdin.flush()
            wait_for(lambda: read_state(ipc).get("approved_load") == "L2", 15, "/confirm_save approval")
            write_checks(ipc, session, first + other, load="L2", purchased=trades[:1])
            wait_for(lambda: items(read_state(ipc)) >= 31, 30, "items for L2 + trade")
            print("after /confirm_save and 1 purchase:", items(read_state(ipc)), "items")

            # Rank 1 reached -> the Lieutenant check.
            write_checks(ipc, session, first + other, load="L2", purchased=trades[:1], rank=1)
            wait_for(lambda: items(read_state(ipc)) >= 32, 30, "item for rank 1")
            print("rank 1 reported: rank check sent")

            from worlds.mainsequence.generated_data import RANKS
            write_checks(ipc, session, techs, load="L2", purchased=trades, rank=len(RANKS))
            total = len(techs) + len(trades) + len(RANKS)
            wait_for(lambda: items(read_state(ipc)) >= total, 60, "all items")
            wait_for(lambda: read_state(ipc).get("goal") == "1", 30, "goal sent to server")
            st = read_state(ipc)
            assert len(st["filler"]) == len(RANKS), f"expected {len(RANKS)} filler, got {st['filler']}"
            print(f"all {total} checks sent, {items(st)} items received ({len(st['filler'])} filler), goal reported")
        print("E2E PASS")
    finally:
        # A venv python.exe on Windows is a launcher that starts the real interpreter as a
        # child; Popen.kill() would leave that child (and its open port) running.
        for p in (client, server):
            if p and p.poll() is None:
                subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)
        print("client log:", log_path)


if __name__ == "__main__":
    main()
