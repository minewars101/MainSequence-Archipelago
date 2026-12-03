import sys, os, tempfile, lupa
base = tempfile.mkdtemp(prefix="ms_mock_")
ipc = os.path.join(base, "MainSequence", "Saved", "Archipelago") + "\\"
os.makedirs(ipc)
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.MOCK_IPC, g.MOCK_BASE, g.MOD_PATH = ipc, base, sys.argv[2]
try:
    print(lua.execute(open(sys.argv[1], encoding="utf-8").read()))
except lupa.LuaError as e:
    print("MOCK FAIL:", e); sys.exit(1)
