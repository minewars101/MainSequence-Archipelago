-- APSpike v4: Phase 0/1/2 probes for MainSequenceAP (game build 27062169, UE 5.7.4).
--   v4 (trade / rank / commendation / tree names), see the "v4" section at the end:
--   Ctrl+F5 also writes out/vendors.json and out/progression.json
--   always: log faction changes (commendations, credits, prosperity level/points,
--       rank, rank progress) and trader techs that become owned ("TRADE OWNED")
--   always: log save names from LoadExistingGame / SaveGame / StartNewGame hooks
--   Ctrl+F9: reward test. +1 commendation, +50 rank experience, one in-game message
--   Ctrl+F2: name test. Renames one research node and one trader tech (press again to undo)
--   Ctrl+F3: lock test (strict tree). Gives one unresearched node's REWARDS only (unlock
--       lists, re-added every 2 s like the bridge does) without granting the tech, and
--       logs whether its dependent nodes stay locked. Press again to stop.
--   Ctrl+F5 (no automatic export: it crashed during loads): export the research tree
--       to out/research_tree.json and logic data to out/game_data.json
--   always: log "+UnlockedRecipes X" / "-..." whenever ResearchState's unlock
--       lists change (where do research and grants land; does a reload rebuild them?)
--   Ctrl+F7: revoke test. Removes the unlocks of the last tech you researched
--       this session from ResearchState's unlock lists.
--   always: poll ResearchState every 2 s and log "COMPLETED <tech>" when a
--       technology flips to unlocked  (go criterion a: detect completion)
--   Ctrl+F6: grant test. Unlocks the first still-locked technology with
--       ResearchState:UnlockMissionTechnology and logs before/after
--       (go criterion b: grant a specific node)
--   Ctrl+F10: re-dump .usmap/.jmap
-- Output: ue4ss/Mods/APSpike/out/ ; log lines are prefixed [APSpike] in ue4ss/UE4SS.log

local MOD = "[APSpike] "
local OUT_DIR = "ue4ss/Mods/APSpike/out/"

local function log(msg) print(MOD .. tostring(msg) .. "\n") end

local function str(v)
    if v == nil then return "" end
    local ok, s = pcall(function() return v:ToString() end)
    return ok and s or tostring(v)
end

local function objName(o)
    if o == nil or not o:IsValid() then return nil end
    local ok, s = pcall(function() return o:GetFName():ToString() end)
    return ok and s or nil
end

local function jsonStr(s)
    s = tostring(s or "")
    s = s:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', ''):gsub('\t', ' ')
    return '"' .. s .. '"'
end

-- Returns the live ResearchState with a populated Research array, or nil.
local function getResearchState()
    for _, cls in ipairs({ "BP_ResearchState_C", "ResearchState" }) do
        local all = FindAllOf(cls)
        if all then
            for _, rs in ipairs(all) do
                if rs:IsValid() and not string.find(rs:GetFullName(), "Default__", 1, true) then
                    local ok, n = pcall(function() return #rs.Research end)
                    if ok and n > 0 then return rs end
                end
            end
        end
    end
    return nil
end

-- name -> bUnlocked, plus ordered list of {tech, unlocked, available}
local function snapshot(rs)
    local map, list = {}, {}
    local research = rs.Research
    for i = 1, #research do
        local r = research[i]
        local tech = r.Technology
        local name = objName(tech)
        if name then
            map[name] = r.bUnlocked
            table.insert(list, { tech = tech, name = name, unlocked = r.bUnlocked, available = r.bAvailable })
        end
    end
    return map, list
end

local function exportTree()
    local rs = getResearchState()
    if not rs then log("export: no ResearchState yet (load a save first)"); return end
    local _, list = snapshot(rs)
    local parts = {}
    for _, e in ipairs(list) do
        local t = e.tech
        local prereqs, costs, unlocks = {}, {}, {}
        local p = t.Prerequisites
        for i = 1, #p do table.insert(prereqs, jsonStr(objName(p[i]))) end
        local rr = t.RequiredResearch
        for i = 1, #rr do
            table.insert(costs, string.format('{"type":%s,"amount":%d}', jsonStr(objName(rr[i].ResearchType)), rr[i].Amount))
        end
        local u = t.Unlocks
        for i = 1, #u do
            local x = u[i]
            local target = objName(x.Buildable) or objName(x.Recipe) or objName(x.Item) or objName(x.bLock)
            table.insert(unlocks, string.format('{"kind":%d,"target":%s,"hidden":%s}',
                tonumber(x.UnlockType) or -1, jsonStr(target), tostring(x.bHidden)))
        end
        table.insert(parts, string.format(
            '{"id":%s,"display":%s,"tier":%d,"seconds":%d,"start_unlocked":%s,"primary_prereq":%s,' ..
            '"prereqs":[%s],"cost":[%s],"unlocks":[%s],"save_unlocked":%s}',
            jsonStr(e.name), jsonStr(str(t.DisplayName)), t.Tier, t.ResearchSeconds, tostring(t.bStartUnlocked),
            jsonStr(objName(t.PrimaryPrerequisite)), table.concat(prereqs, ","), table.concat(costs, ","),
            table.concat(unlocks, ","), tostring(e.unlocked)))
    end
    local f = io.open(OUT_DIR .. "research_tree.json", "w")
    if not f then log("export: cannot write file"); return end
    f:write('{"game_build":27062169,"technologies":[\n', table.concat(parts, ",\n"), '\n]}\n')
    f:close()
    log(string.format("export: %d technologies -> %sresearch_tree.json", #parts, OUT_DIR))
end

-- ---------------------------------------------------------------- v3 additions
-- Game data needed for AP logic: research types, items, recipes, buildables.
local function jsonList(t) return "[" .. table.concat(t, ",") .. "]" end

local function stacks(arr)
    local out = {}
    if arr == nil then return out end
    for i = 1, #arr do
        table.insert(out, string.format('{"item":%s,"amount":%d}', jsonStr(objName(arr[i].Item)), arr[i].Amount))
    end
    return out
end

local function collect(cls, fn)
    local out = {}
    local all = FindAllOf(cls) or {}
    for _, o in ipairs(all) do
        if o:IsValid() and not string.find(o:GetFullName(), "Default__", 1, true) then
            local ok, line = pcall(fn, o)
            if ok and line then table.insert(out, line) else log("export " .. cls .. " skip: " .. tostring(line)) end
        end
    end
    return out
end

local function exportGameData()
    local types = collect("ResearchType", function(o)
        local items = {}
        local ri = o.ResearchItems
        for i = 1, #ri do table.insert(items, jsonStr(objName(ri[i]))) end
        return string.format('{"id":%s,"display":%s,"items":%s}', jsonStr(objName(o)), jsonStr(str(o.DisplayName)), jsonList(items))
    end)
    local items = collect("Item", function(o)
        return string.format('{"id":%s,"display":%s,"research_type":%s,"research_value":%d,"recipe":%s}',
            jsonStr(objName(o)), jsonStr(str(o.DisplayName)), jsonStr(objName(o.ResearchType)),
            o.ResearchValue, jsonStr(objName(o.Recipe)))
    end)
    local recipes = collect("Recipe", function(o)
        return string.format('{"id":%s,"crafter":%s,"time":%d,"output":%s,"extra_outputs":%s,"inputs":%s}',
            jsonStr(objName(o)), jsonStr(objName(o.Crafter)), o.CraftingTime,
            jsonList(stacks({ o.Output })), jsonList(stacks(o.ExtraOutputs)), jsonList(stacks(o.Inputs)))
    end)
    local buildables = collect("Buildable", function(o)
        local cls = o.Class
        local clsName = objName(cls)
        local labType = nil
        pcall(function()
            local cdo = cls:GetCDO()
            labType = objName(cdo.ResearchType)
        end)
        return string.format('{"id":%s,"display":%s,"class":%s,"lab_research_type":%s,"cost":%s}',
            jsonStr(objName(o)), jsonStr(str(o.DisplayName)), jsonStr(clsName), jsonStr(labType), jsonList(stacks(o.ItemCost)))
    end)
    local f = io.open(OUT_DIR .. "game_data.json", "w")
    if not f then log("game_data: cannot write"); return end
    f:write('{"game_build":27062169,\n"research_types":', jsonList(types), ',\n"items":', jsonList(items),
        ',\n"recipes":', jsonList(recipes), ',\n"buildables":', jsonList(buildables), '}\n')
    f:close()
    log(string.format("game_data: %d types, %d items, %d recipes, %d buildables", #types, #items, #recipes, #buildables))
end

-- Unlock lists on ResearchState: log every addition/removal so we learn where
-- natural research and grants land, and whether a reload rebuilds them.
local UNLOCK_LISTS = { "UnlockedBuildables", "UnlockedRecipes", "UnlockedItems", "UnlockedBlocks", "MissionTechnologies" }

local function listNames(arr)
    local set = {}
    for i = 1, #arr do local n = objName(arr[i]); if n then set[n] = true end end
    return set
end

local lastLists = nil
local function diffLists(rs)
    local now = {}
    for _, key in ipairs(UNLOCK_LISTS) do now[key] = listNames(rs[key]) end
    if lastLists then
        for _, key in ipairs(UNLOCK_LISTS) do
            for n in pairs(now[key]) do if not lastLists[key][n] then log("+" .. key .. " " .. n) end end
            for n in pairs(lastLists[key]) do if not now[key][n] then log("-" .. key .. " " .. n) end end
        end
    else
        local parts = {}
        for _, key in ipairs(UNLOCK_LISTS) do
            local c = 0; for _ in pairs(now[key]) do c = c + 1 end
            table.insert(parts, key .. "=" .. c)
        end
        log("unlock lists: " .. table.concat(parts, " "))
    end
    lastLists = now
end

-- Revoke test: remove the unlocks of the most recently researched tech from the lists.
local lastCompleted = nil

local function removeFrom(arr, names)
    local keep, removed = {}, 0
    for i = 1, #arr do
        local o = arr[i]
        if names[objName(o) or ""] then removed = removed + 1 else table.insert(keep, o) end
    end
    if removed > 0 then
        arr:Empty()
        for i, o in ipairs(keep) do arr[i] = o end
    end
    return removed
end

local function revokeTest()
    local rs = getResearchState()
    if not rs then log("revoke: no ResearchState"); return end
    if not lastCompleted then log("revoke: research something first (no COMPLETED seen this session)"); return end
    local tech = nil
    local research = rs.Research
    for i = 1, #research do
        if objName(research[i].Technology) == lastCompleted then tech = research[i].Technology end
    end
    if not tech then log("revoke: tech not found " .. lastCompleted); return end
    local names = {}
    local u = tech.Unlocks
    for i = 1, #u do
        local x = u[i]
        local n = objName(x.Buildable) or objName(x.Recipe) or objName(x.Item) or objName(x.bLock)
        if n then names[n] = true end
    end
    local total = 0
    for _, key in ipairs({ "UnlockedBuildables", "UnlockedRecipes", "UnlockedItems", "UnlockedBlocks" }) do
        local ok, r = pcall(removeFrom, rs[key], names)
        if ok then total = total + r; log(string.format("revoke: %s removed %d", key, r))
        else log("revoke: " .. key .. " failed: " .. tostring(r)) end
    end
    log(string.format("revoke: %s total removed %d (check the build menu now)", lastCompleted, total))
end

-- Settle period: no polling while a map loads / a new game builds its world
-- (polling then crashed the game inside UE4SS on 2026-12-02).
local SETTLE_SECONDS = 20
local settleUntil = 0
local function settle() settleUntil = os.time() + SETTLE_SECONDS end
local function settling() return os.time() < settleUntil end
pcall(function() RegisterLoadMapPostHook(settle) end)

-- Completion detection by polling.
local last, lastCurrent = nil, nil
LoopAsync(2000, function()
    ExecuteInGameThread(function()
        if settling() then last = nil; lastLists = nil; return end
        local ok, err = pcall(function()
            local rs = getResearchState()
            if not rs then last = nil; lastLists = nil; return end
            local map = snapshot(rs)
            diffLists(rs)
            -- Current research / queue (what the HUD at the top shows).
            pcall(function()
                local idx = rs.CurrentResearchIndex
                local q = {}
                local qi = rs.ResearchQueueIndices
                for i = 1, #qi do table.insert(q, tostring(qi[i])) end
                local r = rs.Research[idx + 1]
                local line = string.format("current research: index=%d tech=%s queue=[%s]", idx,
                    tostring(r and objName(r.Technology)), table.concat(q, ","))
                if line ~= lastCurrent then log(line); lastCurrent = line end
            end)
            if last then
                for name, unlocked in pairs(map) do
                    if unlocked and last[name] == false then log("COMPLETED " .. name); lastCompleted = name end
                end
            else
                local n, u = 0, 0
                for _, v in pairs(map) do n = n + 1; if v then u = u + 1 end end
                log(string.format("tracking ResearchState: %d technologies, %d unlocked", n, u))
            end
            last = map
        end)
        if not ok then log("poll error: " .. tostring(err)) end
    end)
    return false -- keep looping
end)

local function grantTest()
    local rs = getResearchState()
    if not rs then log("grant: no ResearchState"); return end
    local _, list = snapshot(rs)
    -- Skip techs that are researched (bUnlocked) OR already granted (IsTechnologyUnlocked),
    -- otherwise the same granted tech is picked on every press.
    local function owned(e) return e.unlocked or rs:IsTechnologyUnlocked(e.tech) end
    local target = nil
    for _, e in ipairs(list) do if not owned(e) and e.available then target = e; break end end
    if not target then for _, e in ipairs(list) do if not owned(e) then target = e; break end end end
    if not target then log("grant: every technology is already unlocked; use a fresh save"); return end
    log(string.format("grant: target=%s before IsTechnologyUnlocked=%s", target.name, tostring(rs:IsTechnologyUnlocked(target.tech))))
    rs:UnlockMissionTechnology(target.tech)
    log(string.format("grant: after call IsTechnologyUnlocked=%s", tostring(rs:IsTechnologyUnlocked(target.tech))))
    ExecuteWithDelay(3000, function()
        ExecuteInGameThread(function()
            local rs2 = getResearchState()
            if rs2 then
                local map = snapshot(rs2)
                log(string.format("grant: +3 s IsTechnologyUnlocked=%s Research.bUnlocked=%s",
                    tostring(rs2:IsTechnologyUnlocked(target.tech)), tostring(map[target.name])))
            end
        end)
    end)
end

local function guarded(name, fn)
    return function()
        ExecuteInGameThread(function()
            local ok, err = pcall(fn)
            if not ok then log(name .. " failed: " .. tostring(err)) end
        end)
    end
end

local function dumpMappings()
    pcall(DumpUSMAP); pcall(DumpJMAP); log("dumped .usmap/.jmap")
end

log("v4 loaded")

-- Goal probe: star-system clear state. Logs every system on export / Ctrl+F8,
-- and logs whenever a system's ClearProgress changes.
local function systemsState()
    local out = {}
    for _, s in ipairs(FindAllOf("SolarSystem") or {}) do
        if s:IsValid() and not string.find(s:GetFullName(), "Default__", 1, true) then
            local ok, line = pcall(function()
                local cp = s.ClearProgress
                return string.format("%s cleared=%d/%d factionControl=%d generated=%s",
                    str(s.DisplayName), cp.ClearedSectors, cp.EnemySectors, s.FactionControl, tostring(s.bGenerated))
            end)
            out[objName(s) or "?"] = ok and line or ("error " .. tostring(line))
        end
    end
    return out
end

local function logSystems()
    local n = 0
    for _, line in pairs(systemsState()) do log("system: " .. line); n = n + 1 end
    log("systems: " .. n)
end

-- The periodic star-system poll was removed (goal 2 is deferred, and it read
-- systems while a new game was generating them). Use Ctrl+F8 to log them.

-- ---------------------------------------------------------------- v4 additions
local TRADE_CONSOLE_CDO = "/Game/Blueprints/Machines/BPO_TradeConsole_01.Default__BPO_TradeConsole_01_C"

local function findObj(path)
    local ok, o = pcall(StaticFindObject, path)
    if ok and o and o:IsValid() then return o end
    return nil
end

local function getWorld(rs)
    local w = nil
    pcall(function() w = rs:GetDMSWorld() end)
    if w and w:IsValid() then return w end
    for _, o in ipairs(FindAllOf("DMSWorld") or {}) do
        if o:IsValid() and not string.find(o:GetFullName(), "Default__", 1, true) then return o end
    end
    return nil
end

local function getFactionManager(rs)
    local w = getWorld(rs)
    if not w then return nil end
    local ok, fm = pcall(function() return w:GetFactionManager() end)
    if ok and fm and fm:IsValid() then return fm end
    return nil
end

-- The player's faction is the one with players in it (single player).
local function playerFaction(fm)
    local fs = fm.Factions
    for i = 1, #fs do
        local ok, n = pcall(function() return #fs[i].Players end)
        if ok and n > 0 then return fs[i], i end
    end
    return nil
end

local function factionLine(rs)
    local fm = getFactionManager(rs)
    if not fm then return "no FactionManager" end
    local f, idx = playerFaction(fm)
    if not f then return "no player faction (" .. #fm.Factions .. " factions)" end
    local p = f.Prosperity
    return string.format("faction#%d commendations=%d credits=%d prosperityLevel=%d points=%d rank=%d rankProgress=%d/%d",
        idx, f.Commendations, f.MissionCredits, p.Level, p.AvailablePoints, p.Rank, p.RankProgress, p.RankMaxProgress)
end

-- Vendor techs: from the trade console's class default object (same list as every instance).
local function vendorTechs()
    local out = {}
    local sources = {}
    local cdo = findObj(TRADE_CONSOLE_CDO)
    if cdo then table.insert(sources, cdo) end
    -- Spawned console instances are not read: they carry the same list, and new
    -- ones appear while a game is being generated.
    local seen = {}
    for _, src in ipairs(sources) do
        local ok, vts = pcall(function() return src.VendorTechnologies end)
        if ok and vts then
            for i = 1, #vts do
                local vt = vts[i]
                local tech = vt.Technology
                local name = objName(tech)
                if name and not seen[name] then
                    seen[name] = true
                    table.insert(out, { name = name, tech = tech, vt = vt, vendor = objName(src) })
                end
            end
        end
    end
    return out
end

local function exportVendors()
    local parts = {}
    for _, e in ipairs(vendorTechs()) do
        local t, vt = e.tech, e.vt
        local prereqs, unlocks = {}, {}
        local p = t.Prerequisites
        for i = 1, #p do table.insert(prereqs, jsonStr(objName(p[i]))) end
        local u = t.Unlocks
        for i = 1, #u do
            local x = u[i]
            local target = objName(x.Buildable) or objName(x.Recipe) or objName(x.Item) or objName(x.bLock)
            table.insert(unlocks, string.format('{"kind":%d,"target":%s,"hidden":%s}',
                tonumber(x.UnlockType) or -1, jsonStr(target), tostring(x.bHidden)))
        end
        table.insert(parts, string.format(
            '{"id":%s,"display":%s,"tier":%d,"cost":%s,"credit_cost":%d,"use_item_cost":%s,' ..
            '"primary_prereq":%s,"prereqs":[%s],"unlocks":[%s],"vendor":%s}',
            jsonStr(e.name), jsonStr(str(t.DisplayName)), vt.RequiredProsperityTier,
            jsonList(stacks(vt.ItemCost)), vt.Cost, tostring(vt.bUseItemCost),
            jsonStr(objName(t.PrimaryPrerequisite)), table.concat(prereqs, ","), table.concat(unlocks, ","),
            jsonStr(e.vendor)))
    end
    local f = io.open(OUT_DIR .. "vendors.json", "w")
    if not f then log("vendors: cannot write"); return end
    f:write('{"game_build":27062169,"source":"APSpike v4 export","vendor_technologies":[\n',
        table.concat(parts, ",\n"), '\n]}\n')
    f:close()
    log(string.format("vendors: %d trader techs -> %svendors.json", #parts, OUT_DIR))
end

local function exportProgression()
    local ranks = {}
    local pr = findObj("/Game/Data/Prosperity/DAT_PlayerRanks.DAT_PlayerRanks")
    if not pr then
        for _, o in ipairs(FindAllOf("PlayerRanks") or {}) do
            if o:IsValid() and not string.find(o:GetFullName(), "Default__", 1, true) then pr = o end
        end
    end
    if pr then
        local r = pr.Ranks
        for i = 1, #r do
            table.insert(ranks, string.format('{"index":%d,"display":%s,"sub_rank":%d,"next_rank_experience":%d}',
                i - 1, jsonStr(str(r[i].DisplayName)), r[i].SubRank, r[i].NextRankExperience))
        end
    else
        log("progression: DAT_PlayerRanks not found")
    end
    local rs = getResearchState()
    local faction = rs and factionLine(rs) or "no save loaded"
    local f = io.open(OUT_DIR .. "progression.json", "w")
    if not f then log("progression: cannot write"); return end
    f:write('{"game_build":27062169,"ranks":', jsonList(ranks), ',\n"faction_at_export":', jsonStr(faction), '}\n')
    f:close()
    log(string.format("progression: %d ranks; %s", #ranks, faction))
end

-- Faction / trader polling: log every change.
local lastFaction, lastTradeOwned = nil, nil
LoopAsync(2000, function()
    ExecuteInGameThread(function()
        if settling() then lastFaction = nil; lastTradeOwned = nil; return end
        local ok, err = pcall(function()
            local rs = getResearchState()
            if not rs then lastFaction = nil; lastTradeOwned = nil; return end
            local line = factionLine(rs)
            if line ~= lastFaction then log("faction: " .. line); lastFaction = line end
            local owned = {}
            local mt = listNames(rs.MissionTechnologies)
            for _, e in ipairs(vendorTechs()) do
                local u = false
                pcall(function() u = rs:IsTechnologyUnlocked(e.tech) end)
                owned[e.name] = string.format("IsTechnologyUnlocked=%s inMissionTechnologies=%s",
                    tostring(u), tostring(mt[e.name] == true))
            end
            if lastTradeOwned then
                for n, s in pairs(owned) do
                    if lastTradeOwned[n] ~= s then log("TRADE " .. n .. " " .. s) end
                end
            else
                for n, s in pairs(owned) do log("trade at start: " .. n .. " " .. s) end
            end
            lastTradeOwned = owned
        end)
        if not ok then log("faction poll error: " .. tostring(err)) end
    end)
    return false
end)

-- Save-name hooks (a save guard could bind the AP session to the save name).
for _, fn in ipairs({ "LoadExistingGame", "SaveGame", "StartNewGame" }) do
    local ok, err = pcall(function()
        RegisterHook("/Script/MainSequence.DMSWorldSubsystem:" .. fn, function(self, a)
            if fn ~= "SaveGame" then settle() end
            local s = ""
            pcall(function() s = a:get():ToString() end)
            log("HOOK " .. fn .. " " .. s)
        end)
    end)
    if not ok then log("hook " .. fn .. " failed: " .. tostring(err)) end
end

local function rewardTest()
    local rs = getResearchState()
    if not rs then log("reward: no save loaded"); return end
    local fm = getFactionManager(rs)
    if not fm then log("reward: no FactionManager"); return end
    log("reward: before " .. factionLine(rs))
    local ok1, e1 = pcall(function() fm:AddMissionCommendation(1) end)
    log("reward: AddMissionCommendation(1) ok=" .. tostring(ok1) .. " " .. tostring(e1 or ""))
    local ok2, e2 = pcall(function() fm:AddExperience(50) end)
    log("reward: AddExperience(50) ok=" .. tostring(ok2) .. " " .. tostring(e2 or ""))
    local w = getWorld(rs)
    local ok3, e3 = pcall(function() w:PrintGameMessage("[AP] test message: received 1 Commendation") end)
    log("reward: PrintGameMessage ok=" .. tostring(ok3) .. " " .. tostring(e3 or ""))
    log("reward: after " .. factionLine(rs))
    ExecuteWithDelay(2000, function()
        ExecuteInGameThread(function()
            local rs2 = getResearchState()
            if rs2 then log("reward: +2 s " .. factionLine(rs2)) end
        end)
    end)
end

local renamed = nil -- { {tech=, orig=} }
local function nameTest()
    local rs = getResearchState()
    if not rs then log("names: no save loaded"); return end
    if renamed then
        for _, e in ipairs(renamed) do
            local ok, err = pcall(function() e.tech.DisplayName = FText(e.orig) end)
            log("names: restored " .. e.orig .. " ok=" .. tostring(ok) .. " " .. tostring(err or ""))
        end
        renamed = nil
        return
    end
    local targets = {}
    local _, list = snapshot(rs)
    for _, e in ipairs(list) do
        if not e.unlocked and e.available then table.insert(targets, e.tech); break end
    end
    local vts = vendorTechs()
    if vts[1] then table.insert(targets, vts[1].tech) end
    renamed = {}
    for _, tech in ipairs(targets) do
        local orig = str(tech.DisplayName)
        local ok, err = pcall(function() tech.DisplayName = FText("AP Test: Bob's Hookshot") end)
        log(string.format("names: %s '%s' -> '%s' ok=%s %s", objName(tech), orig, str(tech.DisplayName),
            tostring(ok), tostring(err or "")))
        table.insert(renamed, { tech = tech, orig = orig })
    end
    log("names: open the research tree and the trader. Does 'AP Test: Bob's Hookshot' show? Press Ctrl+F2 again to undo.")
end

-- Lock test: rewards without the tech. Strict-tree mode relies on this keeping dependents locked.
local LIST_FOR_KIND = { [0] = "UnlockedBuildables", [1] = "UnlockedRecipes", [3] = "UnlockedBlocks", [4] = "UnlockedItems" }
local lockTest = nil -- { name, tech, dependents = {names} }

local function unlockObj(x)
    local kind = tonumber(x.UnlockType) or -1
    if kind == 0 then return kind, x.Buildable elseif kind == 1 then return kind, x.Recipe
    elseif kind == 3 then return kind, x.bLock elseif kind == 4 then return kind, x.Item end
    return kind, nil
end

local function giveRewards(rs, tech)
    local added = 0
    local u = tech.Unlocks
    for i = 1, #u do
        local kind, obj = unlockObj(u[i])
        local list = LIST_FOR_KIND[kind]
        if list and objName(obj) then
            local arr = rs[list]
            if not listNames(arr)[objName(obj)] then arr[#arr + 1] = obj; added = added + 1 end
        end
    end
    return added
end

local function lockState(rs)
    local _, list = snapshot(rs)
    local parts = {}
    for _, e in ipairs(list) do
        for _, d in ipairs(lockTest.dependents) do
            if e.name == d then table.insert(parts, string.format("%s available=%s", d, tostring(e.available))) end
        end
    end
    return string.format("%s researched=%s IsTechnologyUnlocked=%s | dependents: %s", lockTest.name,
        tostring(snapshot(rs)[lockTest.name]), tostring(rs:IsTechnologyUnlocked(lockTest.tech)),
        table.concat(parts, ", "))
end

local function lockTestToggle()
    local rs = getResearchState()
    if not rs then log("lock: no save loaded"); return end
    if lockTest then
        log("lock: stopped. Final: " .. lockState(rs)); lockTest = nil
        pcall(function() getWorld(rs):PrintGameMessage("[AP lock test] stopped") end)
        return
    end
    local _, list = snapshot(rs)
    local deps = {}
    for _, e in ipairs(list) do
        local function addDep(p) local n = objName(p); if n then deps[n] = deps[n] or {}; table.insert(deps[n], e.name) end end
        addDep(e.tech.PrimaryPrerequisite)
        local p = e.tech.Prerequisites
        for i = 1, #p do addDep(p[i]) end
    end
    -- Prefer a node with a dependent whose OTHER prerequisites are all owned: that
    -- dependent would open from this node alone, so it is a real test of the lock.
    local byName, owned = {}, {}
    for _, e in ipairs(list) do
        byName[e.name] = e
        owned[e.name] = e.unlocked or rs:IsTechnologyUnlocked(e.tech)
    end
    local function onlyNeeds(depName, node)
        local d = byName[depName]
        if not d or d.unlocked then return false end
        local ps = {}
        local pp = objName(d.tech.PrimaryPrerequisite)
        if pp then table.insert(ps, pp) end
        local p = d.tech.Prerequisites
        for i = 1, #p do local n = objName(p[i]); if n then table.insert(ps, n) end end
        for _, n in ipairs(ps) do if n ~= node and not owned[n] then return false end end
        return true
    end
    -- The research currently selected in the tree (T) wins, so the player can choose the node.
    pcall(function()
        local r = rs.Research[rs.CurrentResearchIndex + 1]
        local e = r and byName[objName(r.Technology) or ""]
        if e and not owned[e.name] and deps[e.name] then
            local clean = {}
            for _, d in ipairs(deps[e.name]) do if onlyNeeds(d, e.name) then table.insert(clean, d) end end
            lockTest = { name = e.name, tech = e.tech, dependents = #clean > 0 and clean or deps[e.name] }
        end
    end)
    local fallback = nil
    for _, e in ipairs(lockTest and {} or list) do
        if not e.unlocked and e.available and deps[e.name] and not owned[e.name] then
            local clean = {}
            for _, d in ipairs(deps[e.name]) do if onlyNeeds(d, e.name) then table.insert(clean, d) end end
            if #clean > 0 then lockTest = { name = e.name, tech = e.tech, dependents = clean }; break end
            fallback = fallback or { name = e.name, tech = e.tech, dependents = deps[e.name] }
        end
    end
    lockTest = lockTest or fallback
    if not lockTest then log("lock: no available, unresearched node with dependents found"); return end
    log("lock: START " .. lockTest.name .. ", rewards added: " .. giveRewards(rs, lockTest.tech))
    -- Say on screen what to look at (also tests PrintGameMessage).
    local deps = {}
    for _, d in ipairs(lockTest.dependents) do table.insert(deps, (d:gsub("^RSC_", ""))) end
    pcall(function()
        getWorld(rs):PrintGameMessage(string.format("[AP lock test] %s: rewards given, tech NOT researched. Should stay locked: %s",
            lockTest.name:gsub("^RSC_", ""), table.concat(deps, ", ")))
    end)
    log("lock: " .. lockState(rs))
    log("lock: check the build menu has its rewards and the tree keeps its dependents locked; then save, reload, check again")
end

LoopAsync(2000, function()
    ExecuteInGameThread(function()
        if not lockTest or settling() then return end
        pcall(function()
            local rs = getResearchState()
            if not rs then return end
            local added = giveRewards(rs, lockTest.tech)
            local line = lockState(rs)
            if added > 0 or line ~= lockTest.last then log("lock: re-added " .. added .. "; " .. line) end
            lockTest.last = line
        end)
    end)
    return false
end)

local function exportAll() exportTree(); exportGameData(); exportVendors(); exportProgression(); logSystems() end

-- No automatic export on load any more: the game crashed twice inside UE4SS
-- shortly after automatic exports/polls during a new game (2026-12-02). The
-- data is exported already; Ctrl+F5 exports by hand when needed.

RegisterKeyBind(Key.F5, { ModifierKey.CONTROL }, guarded("export", exportAll))
RegisterKeyBind(Key.F6, { ModifierKey.CONTROL }, guarded("grant", grantTest))
RegisterKeyBind(Key.F7, { ModifierKey.CONTROL }, guarded("revoke", revokeTest))
RegisterKeyBind(Key.F8, { ModifierKey.CONTROL }, guarded("systems", logSystems))
RegisterKeyBind(Key.F10, { ModifierKey.CONTROL }, guarded("dump", dumpMappings))
RegisterKeyBind(Key.F9, { ModifierKey.CONTROL }, guarded("reward", rewardTest))
RegisterKeyBind(Key.F2, { ModifierKey.CONTROL }, guarded("names", nameTest))
RegisterKeyBind(Key.F3, { ModifierKey.CONTROL }, guarded("lock", lockTestToggle))
