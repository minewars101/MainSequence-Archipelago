-- MainSequenceAP bridge mod (UE4SS Lua). Game build 27062169, UE 5.7.4.
--
-- Talks to the Main Sequence AP client through two text files in
--   %LOCALAPPDATA%\MainSequence\Saved\Archipelago\
--     ap_state.txt   (client -> mod) heartbeat, session, approved_load, "received RSC_x",
--                    "trade RSC_x" (trader techs that are checks), "filler <n> <kind> <amount>",
--                    "name RSC_x <text>" (AP item names for the tree), "msg <seq> <text>"
--     ap_checks.txt  (mod -> client) session, load id, "researched RSC_x", "purchased RSC_x", rank
--
-- Only does anything while the client heartbeat is fresh, so normal saves played
-- without the client are never touched. Reports are always written then; grants,
-- hold-back, filler, names and messages only run when the client approved the
-- currently loaded save ("approved_load" = this mod's load id: the save guard).
-- Every second, while approved:
--   1. grants received tree technologies (UnlockMissionTechnology), only when the
--      seed's tree_mode is "open"; in "strict" mode rewards arrive through step 2 only
--   2. reconciles ResearchState's unlock lists so a researched node's (or bought
--      trader tech's) own rewards are only present if its item was received.
--      The game rebuilds these lists on load, so this runs continuously.
--      Received trader techs are NOT granted as techs (the trader would stop
--      selling them, and buying is a check); their rewards are added directly.
--   3. applies new filler (commendations, rank experience); the count applied is
--      kept per AP session in ap_filler_<session>.txt
--   4. shows AP item names and the AP logo (ap_icon.png) in the research tree / trader,
--      and AP messages in game

local MOD = "[MainSequenceAP] "
local MOD_VERSION = "0.2.0"
local HEARTBEAT_MAX_AGE = 15 -- seconds
local TRADE_CONSOLE_CDO = "/Game/Blueprints/Machines/BPO_TradeConsole_01.Default__BPO_TradeConsole_01_C"

local function log(msg) print(MOD .. tostring(msg) .. "\n") end

local IPC_DIR = nil
do
    local ok, base = pcall(os.getenv, "LOCALAPPDATA")
    if ok and base then IPC_DIR = base .. "\\MainSequence\\Saved\\Archipelago\\" end
end
if not IPC_DIR then log("ERROR: LOCALAPPDATA not available; bridge disabled") end

local function objName(o)
    if o == nil then return nil end
    local ok, valid = pcall(function() return o:IsValid() end)
    if not ok or not valid then return nil end
    local ok2, s = pcall(function() return o:GetFName():ToString() end)
    return ok2 and s or nil
end

local function textOf(v)
    local ok, s = pcall(function() return v:ToString() end)
    return ok and s or nil
end

-- ------------------------------------------------------------------ IPC
local function readState()
    local f = io.open(IPC_DIR .. "ap_state.txt", "r")
    if not f then return nil end
    local state = { heartbeat = 0, session = "", connected = false, approved = "", treeMode = "open", received = {},
        trade = {}, filler = {}, names = {}, msgs = {} }
    for line in f:lines() do
        local key, value = line:match("^(%S+)%s*(.-)%s*$")
        if key == "heartbeat" then state.heartbeat = tonumber(value) or 0
        elseif key == "session" then state.session = value
        elseif key == "connected" then state.connected = (value == "1")
        elseif key == "approved_load" then state.approved = value
        elseif key == "tree_mode" then state.treeMode = value
        elseif key == "received" and value ~= "" then state.received[value] = true
        elseif key == "trade" and value ~= "" then state.trade[value] = true
        elseif key == "filler" then
            local idx, kind, amount = value:match("^(%d+)%s+(%S+)%s+(%d+)$")
            if idx then table.insert(state.filler, { idx = tonumber(idx), kind = kind, amount = tonumber(amount) }) end
        elseif key == "name" then
            local tech, text = value:match("^(%S+)%s+(.+)$")
            if tech then state.names[tech] = text end
        elseif key == "msg" then
            local seq, text = value:match("^(%d+)%s+(.+)$")
            if seq then table.insert(state.msgs, { seq = tonumber(seq), text = text }) end
        end
    end
    f:close()
    return state
end

local function writeFile(path, text)
    local f = io.open(path .. ".tmp", "w")
    if not f then log("cannot write " .. path); return false end
    f:write(text)
    f:close()
    os.remove(path)
    local ok, err = os.rename(path .. ".tmp", path)
    if not ok then log("rename failed: " .. tostring(err)); return false end
    return true
end

local lastChecksText, lastWrite = nil, 0
local function writeChecks(report)
    table.sort(report.researched)
    table.sort(report.purchased)
    local parts = { "session " .. report.session, "mod_version " .. MOD_VERSION, "load " .. report.load,
        "acting " .. (report.acting and "1" or "0") }
    if report.rank then table.insert(parts, "rank " .. report.rank) end
    for _, id in ipairs(report.researched) do table.insert(parts, "researched " .. id) end
    for _, id in ipairs(report.purchased) do table.insert(parts, "purchased " .. id) end
    local text = table.concat(parts, "\n") .. "\n"
    -- Rewrite when something changed, and every 5 s as a heartbeat for the client.
    local now = os.time()
    if text == lastChecksText and now - lastWrite < 5 then return end
    if writeFile(IPC_DIR .. "ap_checks.txt", "heartbeat " .. now .. "\n" .. text) then
        lastWrite = now
        lastChecksText = text
    end
end

-- ------------------------------------------------------------------ game state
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

local function getWorld(rs)
    local w = nil
    pcall(function() w = rs:GetDMSWorld() end)
    if w and objName(w) then return w end
    for _, o in ipairs(FindAllOf("DMSWorld") or {}) do
        if o:IsValid() and not string.find(o:GetFullName(), "Default__", 1, true) then return o end
    end
    return nil
end

local function getFactionManager(rs)
    local w = getWorld(rs)
    if not w then return nil end
    local ok, fm = pcall(function() return w:GetFactionManager() end)
    if ok and fm and objName(fm) then return fm end
    return nil
end

local function playerRank(rs)
    local rank = nil
    pcall(function()
        local fm = getFactionManager(rs)
        local fs = fm.Factions
        for i = 1, #fs do
            if #fs[i].Players > 0 then rank = fs[i].Prosperity.Rank; return end
        end
    end)
    return rank
end

-- Trader techs (from the trade console's class default object): name -> tech object.
local vendorCache = nil
local function vendorTechs()
    if vendorCache then return vendorCache end
    local found = {}
    local ok, cdo = pcall(StaticFindObject, TRADE_CONSOLE_CDO)
    if ok and cdo and objName(cdo) then
        pcall(function()
            local vts = cdo.VendorTechnologies
            for i = 1, #vts do
                local tech = vts[i].Technology
                local n = objName(tech)
                if n then found[n] = tech end
            end
        end)
    end
    if next(found) then vendorCache = found end
    return found
end

-- EUnlockType: 0 BUILDABLE, 1 RECIPE, 2 SHIP, 3 BLOCK, 4 ITEM
local LIST_FOR_KIND = { [0] = "UnlockedBuildables", [1] = "UnlockedRecipes", [3] = "UnlockedBlocks", [4] = "UnlockedItems" }

local function unlockTarget(u)
    local kind = tonumber(u.UnlockType) or -1
    local obj = nil
    if kind == 0 then obj = u.Buildable
    elseif kind == 1 then obj = u.Recipe
    elseif kind == 3 then obj = u.bLock
    elseif kind == 4 then obj = u.Item end
    return kind, obj, objName(obj)
end

local function removeNames(arr, names)
    local keep, removed = {}, {}
    for i = 1, #arr do
        local o = arr[i]
        local n = objName(o)
        if n and names[n] then table.insert(removed, n) else table.insert(keep, o) end
    end
    if #removed > 0 then
        arr:Empty()
        for i, o in ipairs(keep) do arr[i] = o end
    end
    return removed
end

local function listHas(arr)
    local set = {}
    for i = 1, #arr do local n = objName(arr[i]); if n then set[n] = true end end
    return set
end

-- ------------------------------------------------------------------ save guard: load ids
local START = tostring(os.time())
local loadCounter, lastRsKey = 0, nil
-- After a map load or a new ResearchState the game is still building the world
-- (a new game generates star systems, consoles, ...). Touching UObjects then has
-- crashed the game inside UE4SS (2026-12-02), so nothing runs until it settles.
local SETTLE_SECONDS = 10
local settleUntil = 0
local function rsKey(rs)
    local ok, addr = pcall(function() return rs:GetAddress() end)
    return ok and tostring(addr) or rs:GetFullName()
end
pcall(function()
    RegisterLoadMapPostHook(function()
        loadCounter = loadCounter + 1
        settleUntil = os.time() + SETTLE_SECONDS
    end)
end)
-- Returns the load id, or nil while a newly seen ResearchState is still settling.
local function currentLoad(rs)
    local key = rsKey(rs)
    if key ~= lastRsKey then
        lastRsKey = key
        loadCounter = loadCounter + 1
        settleUntil = os.time() + SETTLE_SECONDS
        vendorCache = nil
    end
    if os.time() < settleUntil then return nil end
    return START .. "." .. loadCounter
end

-- ------------------------------------------------------------------ filler
local fillerSession, fillerApplied, fillerFailedIdx = nil, 0, nil
local function fillerPath(session) return IPC_DIR .. "ap_filler_" .. session:gsub("[^%w%-]", "_") .. ".txt" end

local function loadFiller(session)
    fillerSession, fillerApplied, fillerFailedIdx = session, 0, nil
    local f = io.open(fillerPath(session), "r")
    if f then
        local s = f:read("*a") or ""
        f:close()
        fillerApplied = tonumber(s:match("applied%s+(%d+)")) or 0
    end
end

local function applyFiller(rs, state)
    if fillerSession ~= state.session then loadFiller(state.session) end
    local pending = {}
    for _, e in ipairs(state.filler) do if e.idx > fillerApplied then table.insert(pending, e) end end
    if #pending == 0 then return end
    table.sort(pending, function(a, b) return a.idx < b.idx end)
    local fm = getFactionManager(rs)
    if not fm then return end
    for _, e in ipairs(pending) do
        if e.idx ~= fillerApplied + 1 then return end -- wait for a complete list
        local ok, err = pcall(function()
            if e.kind == "commendation" then fm:AddMissionCommendation(e.amount)
            elseif e.kind == "experience" then fm:AddExperience(e.amount)
            else error("unknown filler kind " .. e.kind) end
        end)
        if not ok then
            if fillerFailedIdx ~= e.idx then log("filler " .. e.idx .. " failed: " .. tostring(err)) end
            fillerFailedIdx = e.idx
            return
        end
        fillerApplied = e.idx
        writeFile(fillerPath(state.session), "applied " .. fillerApplied .. "\n")
        log(string.format("filler %d: +%d %s", e.idx, e.amount, e.kind))
    end
end

-- ------------------------------------------------------------------ AP names in the tree
local namesOk = true
local origNames, shownNames = {}, {} -- tech name -> {tech, text}; tech name -> text shown

local function setName(tech, text)
    local ok, err = pcall(function() tech.DisplayName = FText(text) end)
    if not ok and namesOk then
        namesOk = false
        log("names disabled: cannot set DisplayName (" .. tostring(err) .. ")")
    end
    return ok
end

local function applyNames(techs, names)
    if not namesOk then return end
    for tid, text in pairs(names) do
        local tech = techs[tid]
        if tech and shownNames[tid] ~= text then
            if not origNames[tid] then
                local orig = textOf(tech.DisplayName)
                if not orig then return end
                origNames[tid] = { tech = tech, text = orig }
            end
            if not setName(tech, text) then return end
            shownNames[tid] = text
        end
    end
end

local function restoreNames()
    if next(shownNames) == nil then return end
    for tid, e in pairs(origNames) do
        if objName(e.tech) then setName(e.tech, e.text) end
    end
    shownNames = {}
    log("restored original research names")
end

-- ------------------------------------------------------------------ AP icon on every tech
-- The Archipelago logo (ap_icon.png next to this script) replaces every research and
-- trader tech icon while the client is connected. The PNG is loaded at runtime with the
-- engine's ImportFileAsTexture2D, so no cooked asset is needed. ResearchTechnology.Icon
-- is a hard Texture2D reference, which also keeps the texture alive.
local RENDER_LIB = "/Script/Engine.Default__KismetRenderingLibrary"
local ICON_PATH = nil
do
    local ok, src = pcall(function() return debug.getinfo(1, "S").source end)
    if ok and type(src) == "string" then
        local dir = src:gsub("^@", ""):match("^(.*[/\\])")
        if dir then ICON_PATH = dir .. "ap_icon.png" end
    end
end
local iconsOk = ICON_PATH ~= nil
local iconTex = nil
local origIcons, iconShown = {}, {} -- tech name -> {tech, icon}; tech name -> true

local function loadIcon(rs)
    if iconTex and objName(iconTex) then return iconTex end
    iconTex, iconShown, rewardShown = nil, {}, {}
    local f = io.open(ICON_PATH, "rb")
    if not f then iconsOk = false; log("icons disabled: " .. ICON_PATH .. " not found"); return nil end
    f:close()
    local ok, tex = pcall(function()
        local lib = StaticFindObject(RENDER_LIB)
        return lib:ImportFileAsTexture2D(getWorld(rs), ICON_PATH)
    end)
    if not ok or not objName(tex) then
        iconsOk = false
        log("icons disabled: cannot load " .. ICON_PATH .. " (" .. tostring(ok and "no texture" or tex) .. ")")
        return nil
    end
    iconTex = tex
    log("loaded AP icon " .. ICON_PATH)
    return tex
end

local function applyIcons(rs, techs)
    if not iconsOk then return end
    local tex = loadIcon(rs)
    if not tex then return end
    for tid, tech in pairs(techs) do
        if not iconShown[tid] then
            if not origIcons[tid] then origIcons[tid] = { tech = tech, icon = tech.Icon } end
            local ok, err = pcall(function() tech.Icon = tex end)
            if not ok then iconsOk = false; log("icons disabled: cannot set Icon (" .. tostring(err) .. ")"); return end
            iconShown[tid] = true
        end
    end
end

-- Rewards (buildables, recipes, blocks, items) that are held back also show the AP icon:
-- the "Available Technology" panel and a node's "Unlocks" box show reward icons. A
-- reward gets its real icon back as soon as its item is received, so the build menu
-- always shows real icons for what you own.
local rewardOrig, rewardShown = {}, {} -- reward name -> {holder, prop, icon}; name -> true

local function rewardHolder(kind, obj)
    if kind == 0 or kind == 4 then return obj, "Icon"           -- Buildable / Item data asset
    elseif kind == 1 then return obj, "OverrideIcon"             -- Recipe (null = output item's icon)
    elseif kind == 3 then return obj:GetCDO(), "Icon" end        -- block class: icon on its default object
    return nil, nil
end

local function setRewardIcon(n, kind, obj, tex)
    local ok, err = pcall(function()
        local holder, prop = rewardHolder(kind, obj)
        if not holder then return end
        if not rewardOrig[n] then rewardOrig[n] = { holder = holder, prop = prop, icon = holder[prop] } end
        holder[prop] = tex
    end)
    if not ok then iconsOk = false; log("icons disabled: cannot set reward icon " .. n .. " (" .. tostring(err) .. ")") end
    return ok
end

local function restoreRewardIcon(n)
    local e = rewardOrig[n]
    if e then
        local ok, err = pcall(function() e.holder[e.prop] = e.icon end)
        if not ok then log("cannot restore icon of " .. n .. ": " .. tostring(err)) end
    end
    rewardShown[n] = nil
end

-- Tech tiles (the "Available Technology" panel, and tree nodes) copy their tech's Icon
-- into their own Image_0 when they are built, which for the panel happens at load,
-- before the mod swaps icons. So the existing tiles are patched directly.
local TILE_CLASSES = { "WBP_ResearchTechnology_C", "WBP_ResearchTechnologyWide_C" }
local tileState = {} -- widget address -> "ap" / "orig"
local tilesOk = true

local function patchTiles(wantAp)
    if not tilesOk then return end
    for _, cls in ipairs(TILE_CLASSES) do
        for _, w in ipairs(FindAllOf(cls) or {}) do
            local ok, err = pcall(function()
                if not w:IsValid() or string.find(w:GetFullName(), "Default__", 1, true) then return end
                local n = objName(w.Technology)
                local e = n and origIcons[n]
                if not e then return end
                local want = (wantAp and iconShown[n]) and "ap" or "orig"
                local key = tostring(w:GetAddress()) .. (objName(w) or "")
                if tileState[key] == want then return end
                local tex = want == "ap" and iconTex or e.icon
                if not objName(tex) then return end
                w.Image_0:SetBrushFromTexture(tex, false)
                tileState[key] = want
            end)
            if not ok then tilesOk = false; log("tile icons disabled: " .. tostring(err)); return end
        end
    end
end

local function applyRewardIcons(rs, managed, allowed, objects, kinds)
    if not iconsOk then return end
    local tex = loadIcon(rs)
    if not tex then return end
    local set, back = {}, {}
    for n in pairs(managed) do
        if not allowed[n] and not rewardShown[n] and objects[n] then
            if not setRewardIcon(n, kinds[n], objects[n], tex) then return end
            rewardShown[n] = true
            table.insert(set, n)
        elseif allowed[n] and rewardShown[n] then
            restoreRewardIcon(n)
            table.insert(back, n)
        end
    end
    if #set > 0 or #back > 0 then
        table.sort(set); table.sort(back)
        if #set > 0 then
            log(string.format("AP icon on %d held-back rewards (e.g. %s)", #set,
                table.concat({ table.unpack(set, 1, math.min(6, #set)) }, ", ")))
        end
        if #back > 0 then log("real icon back on " .. table.concat(back, ", ")) end
    end
end

local function restoreIcons()
    if next(iconShown) == nil and next(rewardShown) == nil then return end
    for _, e in pairs(origIcons) do
        if objName(e.tech) then pcall(function() e.tech.Icon = e.icon end) end
    end
    patchTiles(false)
    iconShown = {}
    for n in pairs(rewardShown) do restoreRewardIcon(n) end
    log("restored original research icons")
end

-- ------------------------------------------------------------------ in-game messages
local lastMsgSeq = nil
local function showMessages(rs, msgs)
    local maxSeq = 0
    for _, m in ipairs(msgs) do if m.seq > maxSeq then maxSeq = m.seq end end
    if lastMsgSeq == nil or maxSeq < lastMsgSeq then lastMsgSeq = maxSeq; return end -- skip history / client restart
    table.sort(msgs, function(a, b) return a.seq < b.seq end)
    local w = nil
    for _, m in ipairs(msgs) do
        if m.seq > lastMsgSeq then
            w = w or getWorld(rs)
            if w then pcall(function() w:PrintGameMessage(m.text) end) end
            lastMsgSeq = m.seq
        end
    end
end

-- ------------------------------------------------------------------ main step
local wasActive, wasActing = false, false
local granted = {} -- tech ids granted this load (avoid repeated calls)

local function step()
    local state = readState()
    local active = state ~= nil and state.connected and state.session ~= ""
        and (os.time() - state.heartbeat) <= HEARTBEAT_MAX_AGE
    if active ~= wasActive then
        log(active and ("client connected, session " .. state.session) or "client not connected; bridge idle")
        wasActive = active
        granted = {}
    end
    if not active then
        restoreNames()
        restoreIcons()
        wasActing = false
        return
    end

    if os.time() < settleUntil then return end
    local rs = getResearchState()
    if not rs then return end
    local loadId = currentLoad(rs)
    if not loadId then return end
    local acting = state.approved == loadId
    if acting ~= wasActing then
        log(acting and ("save approved by the client (load " .. loadId .. ")")
            or ("waiting for the client to approve this save (load " .. loadId .. ")"))
        wasActing = acting
        granted = {}
        if not acting then restoreNames(); restoreIcons() end
    end

    -- Index the tree and the trader.
    local techByName, isStart, researched = {}, {}, {}
    local research = rs.Research
    for i = 1, #research do
        local r = research[i]
        local tech = r.Technology
        local name = objName(tech)
        if name then
            techByName[name] = tech
            if tech.bStartUnlocked then isStart[name] = true
            elseif r.bUnlocked then table.insert(researched, name) end
        end
    end
    local vendor = vendorTechs()
    local purchased = {}
    for name, tech in pairs(vendor) do
        -- Trader techs that are checks are never granted as techs by this mod,
        -- so "unlocked" means bought.
        local ok, owned = pcall(function() return rs:IsTechnologyUnlocked(tech) end)
        if ok and owned then table.insert(purchased, name) end
    end

    -- Report (always, so the client can judge which save this is).
    writeChecks({ session = state.session, load = loadId, acting = acting, rank = playerRank(rs),
        researched = researched, purchased = purchased })
    if not acting then return end

    -- 1. grant received tree techs ("open" tree only). In the "strict" tree a received
    --    tech gives only its rewards (step 2 adds them), so the game does not count it as
    --    owned and its dependent nodes stay locked until the node itself is researched.
    local missionTechs = listHas(rs.MissionTechnologies)
    for name in pairs(state.treeMode == "open" and state.received or {}) do
        local tech = techByName[name]
        if tech and not missionTechs[name] and not granted[name] then
            rs:UnlockMissionTechnology(tech)
            granted[name] = true
            log("received " .. name)
        end
    end

    -- 2. hold-back reconcile
    local allowed, managed, objects, kinds = {}, {}, {}, {}
    local function note(tech, isAllowed)
        local u = tech.Unlocks
        for i = 1, #u do
            local kind, obj, n = unlockTarget(u[i])
            local list = LIST_FOR_KIND[kind]
            if list and n then
                managed[n] = list
                objects[n] = obj
                kinds[n] = kind
                if isAllowed then allowed[n] = true end
            end
        end
    end
    for name, tech in pairs(techByName) do
        note(tech, isStart[name] or state.received[name] == true)
    end
    for name, tech in pairs(vendor) do
        if state.trade[name] then note(tech, state.received[name] == true) end
    end
    -- Unlocks from mission technologies that are not checks stay allowed.
    local mt = rs.MissionTechnologies
    for i = 1, #mt do
        local tech = mt[i]
        local name = objName(tech)
        if name and not techByName[name] and not state.trade[name] then
            local u = tech.Unlocks
            for j = 1, #u do
                local _, _, n = unlockTarget(u[j])
                if n then allowed[n] = true end
            end
        end
    end

    for _, list in ipairs({ "UnlockedBuildables", "UnlockedRecipes", "UnlockedBlocks", "UnlockedItems" }) do
        local arr = rs[list]
        local remove = {}
        for n, l in pairs(managed) do
            if l == list and not allowed[n] then remove[n] = true end
        end
        local removed = removeNames(arr, remove)
        if #removed > 0 then log("held back " .. list .. ": " .. table.concat(removed, ", ")) end
        -- Received rewards must be present (this is also how received trader techs arrive).
        local have = listHas(arr)
        for n, l in pairs(managed) do
            if l == list and allowed[n] and not have[n] and objects[n] then
                arr[#arr + 1] = objects[n]
                log("restored " .. list .. ": " .. n)
            end
        end
    end

    -- 3. filler
    applyFiller(rs, state)

    -- 4. names and messages
    local named = {}
    for n, t in pairs(techByName) do named[n] = t end
    for n, t in pairs(vendor) do named[n] = t end
    applyNames(named, state.names)
    applyIcons(rs, named)
    applyRewardIcons(rs, managed, allowed, objects, kinds)
    patchTiles(true)
    showMessages(rs, state.msgs)
end

log("v" .. MOD_VERSION .. " loaded; IPC folder " .. tostring(IPC_DIR))

if IPC_DIR then
    LoopAsync(1000, function()
        ExecuteInGameThread(function()
            local ok, err = pcall(step)
            if not ok then log("step error: " .. tostring(err)) end
        end)
        return false
    end)
end
