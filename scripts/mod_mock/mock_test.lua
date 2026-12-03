-- Mock UE4SS environment to run the MainSequenceAP bridge mod's step() outside the game.
local IPC = MOCK_IPC -- set by the Python driver (ends with \MainSequence\Saved\Archipelago\)
local BASE = MOCK_BASE

local function arr(t)
    t = t or {}
    t.Empty = function(self) for i = #self, 1, -1 do self[i] = nil end end
    return t
end
local function text(s) return { ToString = function() return s end } end
local function obj(name, fields)
    local o = fields or {}
    o.__name = name
    o.IsValid = function() return true end
    o.GetFName = function() return text(name) end
    o.GetFullName = function() return "Mock " .. name end
    return o
end

local function unlock(kind, target)
    local u = { UnlockType = kind }
    if kind == 0 then u.Buildable = target elseif kind == 1 then u.Recipe = target
    elseif kind == 3 then u.bLock = target elseif kind == 4 then u.Item = target end
    return u
end
local function tech(name, start, unlocks)
    local t = obj(name, { bStartUnlocked = start, Unlocks = arr(unlocks or {}) })
    t.DisplayName = text(name .. " display")
    t.Icon = obj(name .. "_icon")
    return t
end

local B_A, B_B, R_T, B_Tr = obj("DAT_A"), obj("DAT_B"), obj("RCP_T"), obj("DAT_Trade")
local T_start = tech("RSC_Start", true, { unlock(0, obj("DAT_S")) })
local T_a = tech("RSC_A", false, { unlock(0, B_A) })
local T_b = tech("RSC_B", false, { unlock(0, B_B), unlock(1, R_T) })
local T_trade = tech("RSC_Teleporter", false, { unlock(0, B_Tr) })
local B_C = obj("DAT_C")
for _, b in ipairs({ B_A, B_B, B_Tr, B_C }) do b.Icon = obj(b.__name .. "_icon") end
R_T.OverrideIcon = obj("RCP_T_icon")
local T_c = tech("RSC_C", false, { unlock(0, B_C) })

messages, commendations, experience = {}, 0, 0
local fm = obj("FM", {
    Factions = arr({ { Players = arr({ 1 }), Prosperity = { Rank = 3 } } }),
    AddMissionCommendation = function(self, n) commendations = commendations + n end,
    AddExperience = function(self, n) experience = experience + n end,
})
local world = obj("World", {
    GetFactionManager = function() return fm end,
    PrintGameMessage = function(self, m) table.insert(messages, m) end,
})
rs = obj("RS", {
    Research = arr({ { Technology = T_start, bUnlocked = true }, { Technology = T_a, bUnlocked = true },
        { Technology = T_b, bUnlocked = false }, { Technology = T_c, bUnlocked = false } }),
    MissionTechnologies = arr(),
    -- As after a load: the game rebuilt the lists from researched techs (A researched).
    UnlockedBuildables = arr({ obj("DAT_S"), B_A }), UnlockedRecipes = arr(), UnlockedBlocks = arr(),
    UnlockedItems = arr(),
    GetDMSWorld = function() return world end,
    GetAddress = function() return 12345 end,
})
rs.UnlockMissionTechnology = function(self, t)
    self.MissionTechnologies[#self.MissionTechnologies + 1] = t
    for i = 1, #t.Unlocks do local u = t.Unlocks[i]; local o = u.Buildable or u.Recipe
        if u.Buildable then self.UnlockedBuildables[#self.UnlockedBuildables + 1] = o
        else self.UnlockedRecipes[#self.UnlockedRecipes + 1] = o end end
end
tradeBought = false
rs.IsTechnologyUnlocked = function(self, t)
    if t == T_trade then return tradeBought end
    for i = 1, #self.MissionTechnologies do if self.MissionTechnologies[i] == t then return true end end
    return t == T_a or t == T_start
end
local cdo = obj("Default__BPO_TradeConsole_01_C", { VendorTechnologies = arr({ { Technology = T_trade } }) })

-- A research-panel tile built at load: it holds its own copy of the tech icon.
local tileImage = { brush = nil }
tileImage.SetBrushFromTexture = function(self, tex, match) self.brush = tex end
local tile = obj("WBP_ResearchTechnology_C_1", { Technology = T_a, Image_0 = tileImage })
tile.GetAddress = function() return 777 end

-- UE4SS globals
FindAllOf = function(cls)
    if cls == "BP_ResearchState_C" then return { rs } end
    if cls == "WBP_ResearchTechnology_C" then return { tile } end
    return nil
end
iconLoads = 0
local renderLib = obj("Default__KismetRenderingLibrary", {
    ImportFileAsTexture2D = function(self, w, path)
        assert(w == world, "icon: wrong world context")
        local f = assert(io.open(path, "rb"), "icon file missing: " .. path); f:close()
        iconLoads = iconLoads + 1
        return obj("T_APIcon")
    end,
})
StaticFindObject = function(path)
    if path:find("TradeConsole") then return cdo end
    if path:find("KismetRenderingLibrary") then return renderLib end
    return nil
end
local loop = nil
LoopAsync = function(ms, fn) loop = fn end
ExecuteInGameThread = function(fn) fn() end
RegisterLoadMapPostHook = function(fn) end
FText = function(s) return text(s) end
local realGetenv = os.getenv
os.getenv = function(k) if k == "LOCALAPPDATA" then return BASE end return realGetenv(k) end
local logs = {}
print = function(s) table.insert(logs, s) end
local realTime, skew = os.time, 0
os.time = function(t) if t then return realTime(t) end return realTime() + skew end

dofile(MOD_PATH)
assert(loop, "mod did not start its loop")

local function writeState(lines)
    local f = assert(io.open(IPC .. "ap_state.txt", "w"))
    f:write("heartbeat " .. os.time() .. "\nsession 99-1\nconnected 1\n" .. table.concat(lines, "\n") .. "\n")
    f:close()
end
local function readChecks()
    local f = assert(io.open(IPC .. "ap_checks.txt", "r")); local s = f:read("*a"); f:close(); return s
end
local function has(list, o) for i = 1, #list do if list[i] == o then return true end end return false end
local function step() loop() end

-- 0. a newly seen save settles first: nothing is read or written for a few seconds
writeState({ "approved_load ", "received RSC_B", "trade RSC_Teleporter" })
os.remove(IPC .. "ap_checks.txt")
step()
assert(io.open(IPC .. "ap_checks.txt", "r") == nil, "acted while the save was settling")
skew = skew + 11

-- 1. not approved yet: report only, nothing granted or held back
writeState({ "approved_load ", "received RSC_B", "trade RSC_Teleporter" })
step()
local c = readChecks()
local loadId = c:match("load (%S+)")
assert(loadId, "no load id in report:\n" .. c)
assert(c:find("researched RSC_A"), "RSC_A should be reported")
assert(not c:find("researched RSC_Start"), "start tech must not be reported")
assert(c:find("acting 0") and c:find("rank 3"), c)
assert(#rs.MissionTechnologies == 0, "granted before approval")
assert(has(rs.UnlockedBuildables, B_A), "held back before approval")

-- 2. approved: grant B, hold back A's reward (A researched, not received), names, filler, messages
writeState({ "approved_load " .. loadId, "received RSC_B", "trade RSC_Teleporter",
    "filler 1 commendation 2", "filler 2 experience 100",
    "name RSC_A Hookshot (Bob)", "name RSC_Teleporter Progressive Sword (Alice)", "msg 1 old message" })
step()
assert(readChecks():find("acting 1"), "should act after approval")
assert(has(rs.MissionTechnologies, T_b), "RSC_B not granted")
assert(not has(rs.UnlockedBuildables, B_A), "RSC_A reward not held back")
assert(has(rs.UnlockedBuildables, B_B) and has(rs.UnlockedRecipes, R_T), "RSC_B rewards missing")
assert(not has(rs.UnlockedBuildables, B_Tr), "trade reward present without purchase/receipt")
assert(commendations == 2 and experience == 100, "filler " .. commendations .. " " .. experience)
assert(T_a.DisplayName:ToString() == "Hookshot (Bob)", "tree name not applied")
assert(T_trade.DisplayName:ToString() == "Progressive Sword (Alice)", "trade name not applied")
assert(#messages == 0, "message history must not be replayed")
assert(T_a.Icon.__name == "T_APIcon" and T_c.Icon.__name == "T_APIcon", "AP icon not on tree techs")
assert(T_trade.Icon.__name == "T_APIcon", "AP icon not on trader tech")
assert(iconLoads == 1, "icon loaded " .. iconLoads .. " times")
assert(tileImage.brush and tileImage.brush.__name == "T_APIcon", "panel tile not patched")
-- held-back rewards show the AP icon, received ones keep their own
assert(B_A.Icon.__name == "T_APIcon" and B_Tr.Icon.__name == "T_APIcon", "held-back reward icons not replaced")
assert(B_B.Icon.__name == "DAT_B_icon" and R_T.OverrideIcon.__name == "RCP_T_icon", "received reward icon changed")

-- 3. filler is not applied twice; new message shown; trade bought -> purchased, reward held back
tradeBought = true
writeState({ "approved_load " .. loadId, "received RSC_B", "trade RSC_Teleporter",
    "filler 1 commendation 2", "filler 2 experience 100", "name RSC_A Hookshot (Bob)",
    "msg 1 old message", "msg 2 You received Teleporter" })
step()
assert(commendations == 2 and experience == 100, "filler applied twice")
assert(messages[1] == "You received Teleporter", "message not shown")
assert(readChecks():find("purchased RSC_Teleporter"), "purchase not reported")
assert(not has(rs.UnlockedBuildables, B_Tr), "trade reward should be held back until received")

-- 4. trade tech received: its reward is added directly, it is NOT granted as a tech
writeState({ "approved_load " .. loadId, "received RSC_B", "received RSC_Teleporter", "trade RSC_Teleporter",
    "filler 1 commendation 2", "filler 2 experience 100" })
step()
assert(has(rs.UnlockedBuildables, B_Tr), "received trade reward missing")
assert(not has(rs.MissionTechnologies, T_trade), "trade tech must not be granted as a tech")
assert(B_Tr.Icon.__name == "DAT_Trade_icon", "received reward did not get its icon back")

-- 5. filler survives a mod restart through the per-session file
local f = assert(io.open(IPC .. "ap_filler_99-1.txt", "r")); local s = f:read("*a"); f:close()
assert(s:find("applied 2"), "filler file: " .. s)

-- 6. client gone: names restored
local fs = assert(io.open(IPC .. "ap_state.txt", "w")); fs:write("heartbeat 1\nsession 99-1\nconnected 0\n"); fs:close()
step()
assert(T_a.DisplayName:ToString() == "RSC_A display", "name not restored: " .. T_a.DisplayName:ToString())
assert(T_a.Icon.__name == "RSC_A_icon" and T_trade.Icon.__name == "RSC_Teleporter_icon", "icon not restored")
assert(B_A.Icon.__name == "DAT_A_icon", "reward icon not restored")
assert(tileImage.brush.__name == "RSC_A_icon", "panel tile not restored")

-- 7. strict tree: a received tree tech gives its rewards only, never the tech itself
writeState({ "approved_load " .. loadId, "tree_mode strict", "received RSC_B", "received RSC_C" })
step()
assert(has(rs.UnlockedBuildables, B_C), "strict: RSC_C reward missing")
assert(not has(rs.MissionTechnologies, T_c), "strict: RSC_C must not be granted as a tech")

for _, l in ipairs(logs) do if l:find("error") then error("mod logged an error: " .. l) end end
return "MOCK PASS (" .. #logs .. " log lines)"
