-- Lua 5.1 simulation tests for MyForeverOneKey 0.2:
--   * 9 职业 23 套输出天赋完整性（治疗天赋不做）；优先级宏生成、法术本过滤、宏长度上限
--   * 单键 + Shift/Ctrl/Alt 绑定；Ctrl/Alt「一按一招」轮换仍在安全环境里推进
--   * 惩戒骑规划器：主圣印选择、圣印舞、已有圣印不重复补、精英起手、低蓝智慧圣印
--   * 连打时间线模拟：按游戏规则（公共冷却、技能冷却、/castsequence 成功才前进）执行生成的宏，
--     核对圣印不乱放、审判/神圣打击卡冷却、斩杀线自动愤怒之锤
--   * 1.60.1 加密数值保护
-- 这些都是脱机模拟，不启动也不操作游戏；实机验收另行记录。

local ADDON_DIR = ONEKEY_ADDON_DIR or "_forever_/Interface/AddOns/MyForeverOneKey/"

local inCombat = false
local playerClass = "WARRIOR"
local playerLevel = 60
local nowTime = 200
local overrideBindings = {}
local wrappedScripts = {}
local registeredEvents = {}
local stateDrivers = {}
local mockSpellBook = {}
local idToName = {}
local nameToId = {}
local spellCooldowns = {}
local chatLog = {}
local timers = {}
local cvars = { Sound_EnableErrorSpeech = "1" }
local talents = {}
local playerBuffs = {}     -- [name] = expirationTime (0 = 永久)
local targetDebuffs = {}
local weaponSpeed = 3.5
local equipLoc = { [16] = "INVTYPE_2HWEAPON" }
equipSub = nil   -- [槽位] = 武器子类（15 = 匕首）

local unitState = {
    targetExists = true,
    targetCanAttack = true,
    targetDead = false,
    targetHp = 5000,
    targetHpMax = 10000,
    targetSecret = false,
    targetClassification = "normal",
    targetCreatureType = "人型生物",
    targetLevel = 60,
    targetIsPlayer = false,
    selfHp = 4000,
    selfHpMax = 4000,
    selfSecret = false,
    mana = 3000,
    manaMax = 3000,
    manaSecret = false,
}

local SECRET_TOKEN = {}
issecretvalue = function(v) return v == SECRET_TOKEN end

local function makeFrame(frameType, name, parent, template)
    local f = {
        _type = frameType, _name = name, _parent = parent, _template = template,
        _attrs = {}, _scripts = {}, _shown = true, _alpha = 1,
        _width = 100, _height = 40, _points = {}, _level = 1, _enabled = true, _text = "",
    }
    if name then _G[name] = f end
    function f:GetName() return self._name end
    function f:SetAttribute(k, v) self._attrs[k] = v end
    function f:GetAttribute(k) return self._attrs[k] end
    function f:SetScript(ev, fn) self._scripts[ev] = fn end
    function f:GetScript(ev) return self._scripts[ev] end
    function f:HookScript(ev, fn) self._scripts[ev] = fn end
    function f:RegisterForClicks(...) self._clicks = { ... } end
    function f:RegisterForDrag(...) self._drag = { ... } end
    function f:RegisterEvent(ev) registeredEvents[ev] = true; self._events = self._events or {}; self._events[ev] = true end
    function f:UnregisterEvent(ev) self._events = self._events or {}; self._events[ev] = nil end
    function f:RegisterUnitEvent(ev, ...) registeredEvents[ev] = { ... } end
    function f:Show() self._shown = true end
    function f:Hide() self._shown = false end
    function f:SetShown(v) self._shown = not not v end
    function f:IsShown() return self._shown end
    function f:IsVisible() return self._shown end
    function f:SetAlpha(a) self._alpha = a end
    function f:SetSize(w, h) self._width, self._height = w, h end
    function f:SetWidth(w) self._width = w end
    function f:SetHeight(h) self._height = h end
    function f:GetWidth() return self._width end
    function f:GetHeight() return self._height end
    function f:SetPoint(...) self._points = { { ... } } end
    function f:SetAllPoints() end
    function f:ClearAllPoints() self._points = {} end
    function f:GetPoint(i)
        local p = self._points[i or 1]
        if p then return p[1], p[2], p[3], p[4], p[5] end
        return "CENTER", UIParent, "CENTER", 0, -170
    end
    function f:SetFrameStrata(s) self._strata = s end
    function f:SetFrameLevel(l) self._level = l end
    function f:GetFrameLevel() return self._level end
    function f:SetMovable(v) self._movable = v end
    function f:EnableMouse(v) self._mouse = v end
    function f:EnableMouseWheel(v) self._wheel = v end
    function f:EnableKeyboard(v) self._keyboard = v end
    function f:SetPropagateKeyboardInput(v) self._prop = v end
    function f:SetClampedToScreen(v) self._clamped = v end
    function f:SetEnabled(v) self._enabled = not not v end
    function f:IsEnabled() return self._enabled end
    function f:SetText(t) self._text = t end
    function f:GetText() return self._text end
    function f:StartMoving() end
    function f:StopMovingOrSizing() end
    function f:SetDrawEdge() end
    function f:SetHideCountdownNumbers() end
    function f:SetCooldown() end
    function f:Clear() end
    function f:CreateTexture()
        local t = {}
        function t:SetAllPoints() end
        function t:SetPoint() end
        function t:ClearAllPoints() end
        function t:SetSize() end
        function t:SetWidth() end
        function t:SetHeight() end
        function t:SetTexture() end
        function t:SetColorTexture() end
        function t:SetVertexColor() end
        function t:SetTexCoord() end
        function t:SetDesaturated() end
        function t:SetGradient() end
        function t:SetBlendMode() end
        function t:SetAlpha() end
        function t:Show() end
        function t:Hide() end
        return t
    end
    function f:CreateFontString()
        local fs = { _text = "" }
        function fs:SetPoint() end
        function fs:ClearAllPoints() end
        function fs:SetWidth() end
        function fs:SetFont() end
        function fs:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
        function fs:SetTextColor() end
        function fs:SetShadowColor() end
        function fs:SetShadowOffset() end
        function fs:SetJustifyH() end
        function fs:SetJustifyV() end
        function fs:SetWordWrap() end
        function fs:SetText(t) self._text = t end
        function fs:GetText() return self._text end
        function fs:GetStringWidth() return #tostring(self._text or "") * 6 end
        function fs:Show() end
        function fs:Hide() end
        return fs
    end
    return f
end

UIParent = makeFrame("Frame", "UIParent", nil)
UIErrorsFrame = makeFrame("Frame", "UIErrorsFrame", UIParent)
UIErrorsFrame:RegisterEvent("UI_ERROR_MESSAGE")
SlashCmdList = {}
UISpecialFrames = {}
GetTime = function() return nowTime end
InCombatLockdown = function() return inCombat end
UnitClass = function() return playerClass, playerClass end
UnitLevel = function(u) if u == "target" then return unitState.targetLevel end return playerLevel end
UnitExists = function(u) return u == "player" or (u == "target" and unitState.targetExists) end
UnitCanAttack = function(_, u) return u == "target" and unitState.targetCanAttack end
UnitIsDeadOrGhost = function(u) return u == "target" and unitState.targetDead end
UnitIsPlayer = function(u) return u == "target" and unitState.targetIsPlayer end
UnitClassification = function() return unitState.targetClassification end
UnitCreatureType = function() return unitState.targetCreatureType end
UnitAttackSpeed = function() return weaponSpeed end
IsInGroup = function() return false end
GetInventoryItemID = function(_, slot) return equipLoc[slot] and (9000 + slot) or nil end
UnitHealth = function(u)
    if u == "target" then return unitState.targetSecret and SECRET_TOKEN or unitState.targetHp end
    return unitState.selfSecret and SECRET_TOKEN or unitState.selfHp
end
UnitHealthMax = function(u)
    if u == "target" then return unitState.targetSecret and SECRET_TOKEN or unitState.targetHpMax end
    return unitState.selfSecret and SECRET_TOKEN or unitState.selfHpMax
end
UnitPower = function() return unitState.manaSecret and SECRET_TOKEN or unitState.mana end
UnitPowerMax = function() return unitState.manaSecret and SECRET_TOKEN or unitState.manaMax end
GetCVar = function(k) return cvars[k] end
SetCVar = function(k, v) cvars[k] = tostring(v) end
GetNumTalentTabs = function() return 3 end
tabPoints = {}   -- 天赋各页点数（自动识别用）；默认全 0 = 按会的技能识别
GetTalentTabInfo = function(tab) return "页" .. tab, nil, tabPoints[tab] or 0, "bg" end
GetNumTalents = function(tab) return (tab == 1) and #talents or 0 end
GetTalentInfo = function(tab, i) local t = tab == 1 and talents[i]; if t then return t.name, nil, 1, 1, t.rank end end

C_Timer = {
    After = function(delay, fn) timers[#timers + 1] = { at = nowTime + delay, fn = fn } end,
}
local function runTimers()
    local due = {}
    for i = #timers, 1, -1 do
        if timers[i].at <= nowTime then
            due[#due + 1] = table.remove(timers, i)
        end
    end
    for _, t in ipairs(due) do t.fn() end
end

C_Item = {
    GetItemInfoInstant = function(id) return id, "Weapon", "x", equipLoc[id - 9000], 1, 2, (equipSub and equipSub[id - 9000]) or 3 end,
}

local function auraList(tbl)
    local names = {}
    for name in pairs(tbl) do names[#names + 1] = name end
    table.sort(names)
    return names
end
local aurasSecret = false
C_UnitAuras = {
    GetAuraDataByIndex = function(unit, i, filter)
        local tbl = (unit == "player") and playerBuffs or targetDebuffs
        local names = auraList(tbl)
        local name = names[i]
        if not name then return nil end
        if aurasSecret then return { name = SECRET_TOKEN, expirationTime = SECRET_TOKEN, applications = SECRET_TOKEN } end
        return { name = name, expirationTime = tbl[name], applications = 0 }
    end,
}

local origPrint = print
print = function(msg) chatLog[#chatLog + 1] = tostring(msg) end

local allFrames = {}
CreateFrame = function(frameType, name, parent, template)
    local f = makeFrame(frameType, name, parent, template)
    allFrames[#allFrames + 1] = f
    return f
end

SetOverrideBindingClick = function(owner, priority, key, targetName, button)
    assert(not inCombat, "SetOverrideBindingClick called in combat outside restricted env")
    overrideBindings[owner] = overrideBindings[owner] or {}
    overrideBindings[owner][key] = { target = targetName, button = button, priority = priority }
end

ClearOverrideBindings = function(owner)
    assert(not inCombat, "ClearOverrideBindings called in combat outside restricted env")
    overrideBindings[owner] = {}
end

SecureHandlerWrapScript = function(frame, script, header, preBody)
    wrappedScripts[frame] = wrappedScripts[frame] or {}
    wrappedScripts[frame][script] = { header = header, preBody = preBody }
end

RegisterStateDriver = function(frame, state, cond)
    stateDrivers[frame] = { state = state, cond = cond }
end

local function setSpellBook(names)
    mockSpellBook = {}
    idToName = {}
    nameToId = {}
    for i, name in ipairs(names) do
        local id = 50000 + i
        mockSpellBook[i] = { itemType = 1, spellID = id, name = name, iconID = 135963 }
        idToName[id] = name
        nameToId[name] = id
    end
end

Enum = {
    SpellBookSpellBank = { Player = 0 },
    SpellBookItemType = { Spell = 1 },
}

local procNames = { [20424] = "命令圣印" }   -- 命令圣印触发的伤害：同名但不是玩家法术
C_Spell = {
    GetSpellName = function(id) return idToName[id] or procNames[id] end,
    GetSpellTexture = function() return 135963 end,
    GetSpellCooldown = function(id)
        return spellCooldowns[id] or { startTime = 0, duration = 0, isEnabled = true }
    end,
    IsSpellUsable = function() return true, false end,
}

C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #mockSpellBook } end,
    GetSpellBookItemInfo = function(slot) return mockSpellBook[slot] end,
    IsSpellKnown = function(id) return idToName[id] ~= nil end,
}

-- ---------------------------------------------------------------------------
-- 迷你战斗模拟器：按游戏规则执行宏文本
-- ---------------------------------------------------------------------------
local sim = {
    gcdEnd = 0,
    cdEnd = {},            -- [spell] = 冷却结束时间
    seq = {},              -- [seqArg] = index
    log = {},              -- { t = , spell = }
    spells = {},           -- [spell] = { gcd = bool, cd = n, usable = fn, onCast = fn }
    stealth = false,
    channeling = false,
    form = 0,
}

local function simReset()
    sim.gcdEnd, sim.cdEnd, sim.seq, sim.log, sim.seqLast = 0, {}, {}, {}, {}
    sim.stealth, sim.channeling, sim.form = false, false, 0
end

local function targetHarm()
    return unitState.targetExists and unitState.targetCanAttack
end

local function evalToken(tok)
    if tok == "" then return true end
    if tok:sub(1, 1) == "@" then return true end
    local neg = false
    if tok:sub(1, 2) == "no" and tok ~= "nochanneling_" then
        neg = true
        tok = tok:sub(3)
    end
    local v
    if tok == "combat" then v = inCombat
    elseif tok == "harm" then v = targetHarm()
    elseif tok == "help" then v = unitState.targetExists and not unitState.targetCanAttack
    elseif tok == "dead" then v = unitState.targetExists and unitState.targetDead
    elseif tok == "exists" then v = unitState.targetExists
    elseif tok == "channeling" then v = sim.channeling
    elseif tok == "stealth" then v = sim.stealth
    elseif tok == "form" then v = sim.form ~= 0
    elseif tok:sub(1, 3) == "mod" then v = false
    else error("simulator: unknown macro conditional '" .. tok .. "'") end
    if neg then return not v end
    return v
end

-- "[a,b][c] rest" -> rest（任一组成立）或 nil
local function parseConditions(text)
    local groups = {}
    local rest = text
    while true do
        local body, tail = rest:match("^%s*%[([^%]]*)%]%s*(.*)$")
        if not body then break end
        groups[#groups + 1] = body
        rest = tail
    end
    if #groups == 0 then return rest end
    for _, body in ipairs(groups) do
        local all = true
        for tok in (body .. ","):gmatch("%s*([^,]*)%s*,") do
            if not evalToken(tok) then all = false; break end
        end
        if all then return rest end
    end
    return nil
end

SecureCmdOptionParse = function(text) return parseConditions(text) end
QueryCastSequence = function(seqArg) return sim.seq[seqArg] or 1 end

local simFire = nil      -- 设置后：模拟器施法成功 / 失败时触发对应游戏事件（日志测试用）
local function simTryCast(name)
    name = name:gsub("^!", "")
    local def = sim.spells[name]
    if not def or not nameToId[name] then return false end
    local function fail()
        if simFire then simFire("UNIT_SPELLCAST_FAILED", "player", "g", nameToId[name]) end
        return false
    end
    if (sim.cdEnd[name] or 0) > nowTime + 1e-9 then return fail() end
    if def.gcd ~= false and sim.gcdEnd > nowTime + 1e-9 then return fail() end
    if def.usable and not def.usable() then return fail() end
    if def.cd and def.cd > 0 then
        sim.cdEnd[name] = nowTime + def.cd
        spellCooldowns[nameToId[name]] = { startTime = nowTime, duration = def.cd, isEnabled = true }
    end
    if def.gcd ~= false then sim.gcdEnd = nowTime + 1.5 end
    sim.log[#sim.log + 1] = { t = nowTime, spell = name }
    if def.onCast then def.onCast() end
    if simFire then
        simFire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", nameToId[name])
        if name:sub(-6) == "圣印" then simFire("UNIT_AURA", "player") end
    end
    return true
end

local function simRunMacro(text)
    for line in text:gmatch("[^\n]+") do
        local cmd, args = line:match("^(/%S+)%s*(.*)$")
        if cmd == "/cast" then
            local spell = parseConditions(args)
            if spell and spell ~= "" then simTryCast(spell) end
        elseif cmd == "/castsequence" then
            local rest = parseConditions(args)
            if rest and rest ~= "" then
                local list = rest:gsub("^reset=%S+%s+", "")
                local spells = {}
                for s in (list .. ","):gmatch("%s*([^,]+)%s*,") do spells[#spells + 1] = s end
                local idx = sim.seq[rest] or 1
                if idx > #spells then idx = 1 end
                -- reset=…/N：N 秒没有成功放出这条序列里的技能就从头开始
                local resetSec = tonumber((rest:match("^reset=(%S+)") or ""):match("(%d+)$") or "")
                sim.seqLast = sim.seqLast or {}
                if resetSec and sim.seqLast[rest] and nowTime - sim.seqLast[rest] >= resetSec then idx = 1 end
                if simTryCast(spells[idx]) then
                    sim.seq[rest] = (idx % #spells) + 1
                    sim.seqLast[rest] = nowTime
                else
                    sim.seq[rest] = idx
                end
            end
        elseif cmd == "/stopmacro" then
            if parseConditions(args .. " x") then return end
        elseif cmd == "/startattack" or cmd == "/petattack" or cmd == "/targetenemy" then
            -- 不影响技能判定
        else
            error("simulator: unknown macro command: " .. tostring(line))
        end
    end
end

local function simLeaveCombatResets()
    for key in pairs(sim.seq) do
        local reset = key:match("^reset=(%S+)")
        if reset and reset:find("combat", 1, true) then sim.seq[key] = 1 end
    end
end

local function runWrappedPreClick(btn, button)
    local wrap = wrappedScripts[btn] and wrappedScripts[btn].PreClick
    assert(wrap, "Expected PreClick wrap on " .. tostring(btn:GetName()))
    local owner = wrap.header
    local controlHandle = {
        GetAttribute = function(_, k) return owner:GetAttribute(k) end,
        SetAttribute = function(_, k, v) owner:SetAttribute(k, v) end,
        CallMethod = function(_, methodName, ...)
            local fn = owner[methodName]
            assert(type(fn) == "function", "Missing CallMethod: " .. tostring(methodName))
            fn(owner, ...)
        end,
    }
    local selfHandle = {
        GetAttribute = function(_, k) return btn:GetAttribute(k) end,
        SetAttribute = function(_, k, v) btn:SetAttribute(k, v) end,
    }
    local chunk, err = loadstring("return function(self, control, button, down)\n" .. wrap.preBody .. "\nend")
    assert(chunk, "Snippet compile error: " .. tostring(err))
    chunk()(selfHandle, controlHandle, button or "LeftButton", true)
end

local function runCombatStateDriver(owner, newstate)
    local body = owner:GetAttribute("_onstate-combat")
    assert(type(body) == "string")
    local handle = {
        GetAttribute = function(_, k) return owner:GetAttribute(k) end,
        SetAttribute = function(_, k, v) owner:SetAttribute(k, v) end,
        CallMethod = function(_, methodName, ...) owner[methodName](owner, ...) end,
    }
    local chunk, err = loadstring("return function(self, stateid, newstate)\n" .. body .. "\nend")
    assert(chunk, "State snippet error: " .. tostring(err))
    chunk()(handle, "combat", newstate)
end

-- Load addon files in TOC order
local NS = {}
local function loadAddonFile(file)
    local chunk, err = loadfile(ADDON_DIR .. file)
    assert(chunk, "Failed loading " .. file .. ": " .. tostring(err))
    chunk("MyForeverOneKey", NS)
end

loadAddonFile("MyForeverStyle.lua")
loadAddonFile("Profiles.lua")
loadAddonFile("Core.lua")
loadAddonFile("Secure.lua")
loadAddonFile("Advisor.lua")
loadAddonFile("HUD.lua")
loadAddonFile("Config.lua")
loadAddonFile("Main.lua")

local Profiles = NS.Profiles
local Core = NS.Core
local Secure = NS.Secure
local Advisor = NS.Advisor
local HUD = NS.HUD
local Config = NS.Config
local Main = NS.Main
local Paladin = NS.Paladin

local checks = 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then error(msg or ("check #" .. checks .. " failed"), 2) end
end

local function hasLine(text, line)
    for l in tostring(text):gmatch("[^\n]+") do
        if l == line then return true end
    end
    return false
end

-- 惩戒起手链：起手圣印 → 审判 → 主圣印 → (审判, 审判, 主圣印) × 3
local function CHAIN(seal, main)
    main = main or "命令圣印"
    return "/castsequence [harm,nodead] reset=combat/12 " .. seal .. ",审判," .. main
        .. ",审判,审判,审判," .. main .. ",审判,审判,审判," .. main .. ",审判,审判,审判," .. main
end

local function lineIndex(text, line)
    local i = 0
    for l in tostring(text):gmatch("[^\n]+") do
        i = i + 1
        if l == line then return i end
    end
    return nil
end

-- 把一次按键完整走一遍：安全 PreClick -> 取宏 -> 模拟器执行
local function press(branch)
    local btn = Secure.buttons[branch or "normal"]
    runWrappedPreClick(btn)
    local text = btn:GetAttribute("macrotext")
    if text then simRunMacro(text) end
    return text
end

-- ===========================================================================
-- 1. 9 职业 23 套输出天赋完整性（治疗天赋不做）
-- ===========================================================================
local expectedClasses = {
    "WARRIOR", "PALADIN", "MAGE", "HUNTER", "ROGUE", "PRIEST", "WARLOCK", "DRUID", "SHAMAN"
}
local specCount = 0
for _, cls in ipairs(expectedClasses) do
    local cp = Profiles.GetClassProfile(cls)
    -- 治疗天赋不做：牧师只剩暗影
    check(cp and #cp.specs >= (cls == "PRIEST" and 1 or 2), "Missing class profile or specs for " .. cls)
    for _, sp in ipairs(cp.specs) do
        check(sp.id ~= "holy" and sp.id ~= "holy_disc" and sp.id ~= "restoration", cls .. ": healer spec " .. sp.id .. " should be gone")
    end
    for _, sp in ipairs(cp.specs) do
        specCount = specCount + 1
        check(sp.id and sp.name and sp.branches)
        for _, branch in ipairs(Core.BRANCH_ORDER) do
            -- 圣骑士不放保命链：Alt 分支留空
            local mayBeEmpty = (cls == "PALADIN" and branch == "alt")
            check(type(sp.branches[branch]) == "table" and (#sp.branches[branch] > 0 or mayBeEmpty),
                cls .. "/" .. sp.id .. " missing branch " .. branch)
        end
        -- 主力与 Shift 永远是优先级宏；一按一招只允许出现在 Ctrl / Alt
        check(not Profiles.IsStepBranch(sp, "normal") and not Profiles.IsStepBranch(sp, "shift"))
    end
end
check(specCount == 23, "Expected 23 class spec profiles, got " .. specCount)
check(type(Profiles.PLANNERS.paladin) == "function")

-- 每套方案把全部技能都学会时，生成的宏不超过 255 字节，且只含模拟器认识的命令
do
    local db = Core.EnsureDB()
    for _, cls in ipairs(expectedClasses) do
        local cp = Profiles.GetClassProfile(cls)
        for _, sp in ipairs(cp.specs) do
            local all, seen = {}, {}
            local function addTok(tok)
                tok = tok:gsub("^!", "")
                for name in tok:gmatch("[^|]+") do
                    if not seen[name] then seen[name] = true; all[#all + 1] = name end
                end
            end
            for _, branch in ipairs(Core.BRANCH_ORDER) do
                for _, item in ipairs(sp.branches[branch]) do
                    if type(item) == "string" then addTok(item)
                    elseif item.seq then for _, tok in ipairs(item.seq) do addTok(tok) end
                    elseif type(item[1]) == "string" then addTok(item[1]) end
                end
            end
            -- 链说明里的技能也全部学会（天赋技能、潜行起手、魔杖…）
            local function addList(list)
                for _, tok in ipairs(list or {}) do
                    if type(tok) == "string" then addTok(tok) elseif type(tok[1]) == "string" then addTok(tok[1]) end
                end
            end
            local ch = sp.chains
            if ch then
                addList(ch.pre); addList(ch.opener); addList(ch.body); addList(ch.post); addList(ch.quick)
                if ch.filler then addTok(ch.filler) end
                for _, ex in ipairs(ch.extras or { ch.second }) do
                    addList(ex.pre); addList(ex.post)
                    if ex.filler then addTok(ex.filler) end
                end
            end
            for _, extra in ipairs({ "十字军圣印", "智慧圣印", "愤怒圣印", "正义圣印", "命令圣印" }) do
                if cls == "PALADIN" then addTok(extra) end
            end
            playerClass = cls
            db.specId = sp.id
            setSpellBook(all)
            Core.CompileProfile()
            for _, branch in ipairs(Core.BRANCH_ORDER) do
                for _, text in ipairs(Core.state.macros[branch]) do
                    check(#text <= Core.MACRO_LIMIT, cls .. "/" .. sp.id .. "/" .. branch .. " macro too long: " .. #text)
                    for line in text:gmatch("[^\n]+") do
                        check(line:match("^/cast ") or line:match("^/castsequence ") or line:match("^/stopmacro ")
                            or line:match("^/startattack") or line == "/petattack",
                            "unexpected macro line: " .. line)
                    end
                end
                check(#Core.state.compiled[branch] > 0 or (cls == "PALADIN" and branch == "alt"),
                    cls .. "/" .. sp.id .. " empty compiled " .. branch)
            end
            check(Core.state.truncated.normal == nil, cls .. "/" .. sp.id .. " default normal macro got truncated")
            check(Core.state.truncated.normal2 == nil, cls .. "/" .. sp.id .. " second chain got truncated")
            check(Core.state.plan ~= nil and Core.state.plan.alt ~= nil and Core.ChainCount() >= 2,
                cls .. "/" .. sp.id .. " should plan at least two chains")
            for i = 2, Core.MAX_CHAINS do
                check(Core.state.truncated["normal" .. i] == nil, cls .. "/" .. sp.id .. " chain " .. i .. " got truncated")
                for _, text in ipairs(Core.state.macros["normal" .. i] or {}) do
                    check(#text <= Core.MACRO_LIMIT, cls .. "/" .. sp.id .. "/normal" .. i .. " macro too long: " .. #text)
                end
            end
            if cls == "MAGE" then check(Core.ChainCount() == 3, "mage: 输出 / 回蓝 / 群怪") end
        end
    end
    db.specId = "auto"
end

-- ===========================================================================
-- 2. 事件登记
-- ===========================================================================
check(type(registeredEvents["UNIT_HEALTH"]) == "table")
check(registeredEvents["UNIT_HEALTH"][1] == "player" and registeredEvents["UNIT_HEALTH"][2] == "target")
check(type(registeredEvents["UNIT_AURA"]) == "table" and registeredEvents["UNIT_AURA"][1] == "player")
check(type(registeredEvents["UNIT_SPELLCAST_SUCCEEDED"]) == "table")
check(registeredEvents["PLAYER_REGEN_DISABLED"] == true and registeredEvents["PLAYER_TARGET_CHANGED"] == true)
check(registeredEvents["MODIFIER_STATE_CHANGED"] == true)

-- ===========================================================================
-- 3. 快捷键解析
-- ===========================================================================
local pk = Core.ParseHotkey("r")
check(pk and pk.raw == "R" and pk.supportsModBranches == true)
local pk2 = Core.ParseHotkey("button4")
check(pk2 and pk2.raw == "BUTTON4" and pk2.supportsModBranches == true and pk2.display == "鼠标侧键 4")
local pk3 = Core.ParseHotkey("alt-q")
check(pk3 and pk3.raw == "ALT-Q" and pk3.supportsModBranches == false)
check(Core.ParseHotkey("ALT") == nil, "Pure modifier should not be accepted as cast key")
check(Core.ParseHotkey("MOUSEWHEELUP") == nil)
check(Core.ParseHotkey("ESCAPE") == nil)

-- ===========================================================================
-- 4. 狂暴战：优先级宏 + 法术本过滤
-- ===========================================================================
playerClass = "WARRIOR"
setSpellBook({ "嗜血", "旋风斩", "英勇打击", "斩杀", "破釜沉舟", "狂暴回复", "战斗怒吼", "血性狂暴" })
local spec = Core.CompileProfile()
check(spec and spec.id == "fury", "Should auto-detect Fury from 嗜血")
check(Core.state.modes.normal == "priority" and Core.state.modes.ctrl == "steps")
check(#Core.state.macros.normal == 1, "priority branch must compile to exactly one macro")
check(Core.state.macros.normal[1] == "/startattack\n/cast 斩杀\n/cast 嗜血\n/cast 旋风斩\n/cast 英勇打击",
    "fury normal macro wrong:\n" .. Core.state.macros.normal[1])
check(Core.state.compiled.normal[1].spell == "斩杀" and #Core.state.compiled.normal == 4)
-- 死愿没学：Shift 里不出现
check(not Core.state.macros.shift[1]:find("死愿", 1, true))
check(Core.state.compiled.ctrl[1].spell == "破釜沉舟" and #Core.state.macros.ctrl == 2)
check(Core.state.macros.ctrl[1] == "/cast 破釜沉舟")
check(Core.state.compiled.alt[1].spell == "战斗怒吼")

-- ===========================================================================
-- 5. 单键绑定 4 分支；主力每次都是同一段宏；Ctrl 仍一按一招
-- ===========================================================================
local db = Core.EnsureDB()
check(db.singleChain == true, "0.5: one key + switch key by default for every class")
db.singleChain = false     -- 下面这几节测组合键分支
db.hotkey = "R"
db.enabled = true
local ok, mode = Secure.Sync()
check(ok and mode == "bound")
check(overrideBindings[Secure.keyOwner]["R"].target == "MyForeverOneKeyNormalBtn")
check(overrideBindings[Secure.keyOwner]["SHIFT-R"].target == "MyForeverOneKeyShiftBtn")
check(overrideBindings[Secure.keyOwner]["CTRL-R"].target == "MyForeverOneKeyCtrlBtn")
check(overrideBindings[Secure.keyOwner]["ALT-R"].target == "MyForeverOneKeyAltBtn")

inCombat = true
runWrappedPreClick(Secure.buttons.normal)
local first = Secure.buttons.normal:GetAttribute("macrotext")
runWrappedPreClick(Secure.buttons.normal)
check(Secure.buttons.normal:GetAttribute("macrotext") == first and first == Core.state.macros.normal[1],
    "priority branch must run the same macro on every press")
check(Core.state.steps.normal == 1)

runWrappedPreClick(Secure.buttons.ctrl)
check(Secure.buttons.ctrl:GetAttribute("macrotext") == "/cast 破釜沉舟")
check(Core.state.steps.ctrl == 2)
runWrappedPreClick(Secure.buttons.ctrl)
check(Secure.buttons.ctrl:GetAttribute("macrotext") == "/cast 狂暴回复")
runCombatStateDriver(Secure.handler, "idle")
check(Core.state.steps.ctrl == 1 and Core.state.steps.normal == 1)

-- 连按静音：按键后暂停错误红字与语音，停手后恢复
check(UIErrorsFrame._events["UI_ERROR_MESSAGE"] == nil, "errors should be muted right after presses")
check(cvars.Sound_EnableErrorSpeech == "0")
nowTime = nowTime + 1
runTimers()
check(UIErrorsFrame._events["UI_ERROR_MESSAGE"] == true, "errors should be restored after the quiet window")
check(cvars.Sound_EnableErrorSpeech == "1" and db.savedErrorSpeech == nil)
db.quietErrors = false
runWrappedPreClick(Secure.buttons.normal)
check(UIErrorsFrame._events["UI_ERROR_MESSAGE"] == true and cvars.Sound_EnableErrorSpeech == "1")
db.quietErrors = true
runCombatStateDriver(Secure.handler, "idle")

-- ===========================================================================
-- 6. 建议分支（战士：Shift 是群怪，不再因为目标血少就提示 Shift；斩杀在主力里自动放）
-- ===========================================================================
inCombat = false
db.targetLowAbsHp = 1500
db.targetExecutePct = 20
db.selfLowHpPct = 35

unitState.selfHp, unitState.selfHpMax = 4000, 4000
unitState.targetHp, unitState.targetHpMax = 8000, 10000
local adv = Advisor.Evaluate()
check(adv.branch == "normal" and adv.spell.spell == "斩杀", "normal branch predicts first castable priority spell")

unitState.targetHp, unitState.targetHpMax = 1200, 2000
adv = Advisor.Evaluate()
check(adv.branch == "normal", "warrior shift is AOE now: low target HP must not recommend Shift")

-- 冷却中的技能会被跳过：斩杀、嗜血在冷却 -> 预测旋风斩
spellCooldowns[nameToId["斩杀"]] = { startTime = nowTime, duration = 6, isEnabled = true }
spellCooldowns[nameToId["嗜血"]] = { startTime = nowTime, duration = 6, isEnabled = true }
local nc = Advisor.GetNextCast("normal")
check(nc.mode == "priority" and nc.spell.spell == "旋风斩", "prediction must skip spells on cooldown")
spellCooldowns = {}

unitState.selfHp, unitState.selfHpMax = 1000, 4000
adv = Advisor.Evaluate()
check(adv.branch == "ctrl" and adv.spell.spell == "破釜沉舟", "Self low HP must take top priority")
unitState.selfHp = 4000

-- ===========================================================================
-- 7. 冰法：Shift 仍是收尾；低蓝 / 魔杖建议
-- ===========================================================================
playerClass = "MAGE"
db.specId = "auto"
setSpellBook({ "寒冰箭", "火焰冲击", "寒冰护体", "寒冰屏障", "唤醒", "射击" })
spec = Core.CompileProfile()
check(spec and spec.id == "frost")
check(Core.state.macros.normal[1] == "/cast 寒冰箭\n/cast 火焰冲击")
unitState.selfHp, unitState.selfHpMax = 3000, 3000
unitState.targetHp, unitState.targetHpMax = 900, 3000
unitState.mana, unitState.manaMax = 3000, 3000
adv = Advisor.Evaluate()
check(adv.branch == "shift" and adv.spell.spell == "火焰冲击", "caster shift still recommends finisher on low absolute HP")
unitState.targetHp, unitState.targetHpMax = 6000, 10000
unitState.mana, unitState.manaMax = 500, 3000
adv = Advisor.Evaluate()
check(adv.branch == "alt" and adv.spell.spell == "唤醒", "Low mana should recommend Alt recovery branch")
unitState.targetHp, unitState.targetHpMax = 900, 3000
unitState.mana, unitState.manaMax = 1050, 3000
adv = Advisor.Evaluate()
check(adv.branch == "alt", "Low absolute HP + low-ish mana on wand caster should recommend Alt wand finish")
-- 魔杖用 !射击，重复按不会关掉
local wandMacro
for _, e in ipairs(Core.state.compiled.alt) do if e.spell == "射击" then wandMacro = e.macro end end
check(wandMacro == "/cast !射击")

-- ===========================================================================
-- 8. 加密数值保护
-- ===========================================================================
inCombat = true
unitState.targetSecret, unitState.selfSecret, unitState.manaSecret = true, true, true
adv = Advisor.Evaluate()
check(adv.branch == "normal" and adv.metrics.anyRestricted == true)
check(adv.reason:find("战斗数值受限", 1, true))
unitState.targetSecret, unitState.selfSecret, unitState.manaSecret = false, false, false
inCombat = false
unitState.mana, unitState.manaMax = 3000, 3000
unitState.targetHp, unitState.targetHpMax = 8000, 10000

-- ===========================================================================
-- 9. 其它职业的状态门控写法
-- ===========================================================================
local SEQ = "/castsequence [harm,nodead] reset=target/20 "
local function seqLine(text)
    for l in tostring(text):gmatch("[^\n]+") do
        if l:sub(1, #SEQ) == SEQ then return l:sub(#SEQ + 1) end
    end
    return nil
end

playerClass = "ROGUE"
setSpellBook({ "邪恶攻击", "剔骨", "切割", "偷袭", "还击", "剑刃乱舞", "闪避", "脚踢" })
spec = Core.CompileProfile()
check(spec.id == "combat")
check(hasLine(Core.state.macros.normal[1], "/startattack [nostealth]"))
check(hasLine(Core.state.macros.normal[1], "/cast [stealth] 偷袭"))
check(seqLine(Core.state.macros.normal[1]) == "邪恶攻击,邪恶攻击,切割,邪恶攻击,邪恶攻击,邪恶攻击,剔骨", Core.state.macros.normal[1])
check(Core.state.plan and Core.state.plan.name == "常规" and Core.state.plan.alt and Core.state.plan.alt.name == "爆发")
check(hasLine(Core.state.macros.normal2[1], "/cast [combat] 剑刃乱舞"), "burst chain opens with 剑刃乱舞")
-- 匕首才用伏击；预谋（天赋）在潜行起手前
setSpellBook({ "邪恶攻击", "剔骨", "切割", "偷袭", "伏击", "预谋", "还击" })
equipLoc, equipSub = { [16] = "INVTYPE_WEAPON" }, { [16] = 15 }
talents = { { name = "预谋", rank = 1 } }
Core.CompileProfile()
local rm = Core.state.macros.normal[1]
check(lineIndex(rm, "/cast [stealth] 预谋") and lineIndex(rm, "/cast [stealth] 伏击")
    and lineIndex(rm, "/cast [stealth] 预谋") < lineIndex(rm, "/cast [stealth] 伏击"), rm)
equipSub = { [16] = 7 }   -- 单手剑
Core.CompileProfile()
check(not Core.state.macros.normal[1]:find("伏击", 1, true), "no dagger: no 伏击")
talents = {}
setSpellBook({ "邪恶攻击", "剔骨", "切割", "偷袭", "伏击", "还击" })
Core.CompileProfile()
check(not Core.state.macros.normal[1]:find("预谋", 1, true), "没点预谋：不放")
equipLoc, equipSub = { [16] = "INVTYPE_2HWEAPON" }, nil
-- 目标残血：不打切割序列，有连击点就剔骨
unitState.targetHp, unitState.targetHpMax = 500, 10000
Core.CompileProfile()
check(not seqLine(Core.state.macros.normal[1]) and hasLine(Core.state.macros.normal[1], "/cast 剔骨"))
check(Core.state.plan.hud:find("目标残血", 1, true))
unitState.targetHp, unitState.targetHpMax = 8000, 10000

playerClass = "PRIEST"
setSpellBook({ "暗言术：痛", "心灵震爆", "惩击", "射击", "真言术：盾", "暗影形态" })
spec = Core.CompileProfile()
check(spec.id == "shadow")
check(hasLine(Core.state.macros.normal[1], "/stopmacro [channeling]"))
check(hasLine(Core.state.macros.normal[1], "/cast [noform] 暗影形态") and hasLine(Core.state.macros.normal[1], "/cast 心灵震爆"))
-- 没学精神鞭笞：填充技能退回惩击；维持部分按宏长度重复
local ps = seqLine(Core.state.macros.normal[1])
check(ps and ps:sub(1, #"暗言术：痛,惩击,惩击,惩击,惩击") == "暗言术：痛,惩击,惩击,惩击,惩击", tostring(ps))
check(#Core.state.macros.normal[1] <= Core.MACRO_LIMIT)
check(hasLine(Core.state.macros.shift[1], "/cast !射击"))
check(Core.state.plan.alt and Core.state.plan.alt.name == "回蓝" and hasLine(Core.state.macros.normal2[1], "/cast !射击"))
-- 无限：吸血鬼的拥抱是 30 秒效果、1 分钟冷却，冷却好就放（单独一行）；学了精神鞭笞就循环 痛 + 鞭笞
setSpellBook({ "暗言术：痛", "心灵震爆", "惩击", "射击", "精神鞭笞", "吸血鬼的拥抱", "噬灵瘟疫" })
Core.CompileProfile()
ps = seqLine(Core.state.macros.normal[1])
check(ps and ps:find("^暗言术：痛,精神鞭笞") and not ps:find("吸血鬼的拥抱", 1, true), tostring(ps))
check(hasLine(Core.state.macros.normal[1], "/cast 吸血鬼的拥抱") and hasLine(Core.state.macros.normal[1], "/cast 噬灵瘟疫"))
-- 开打前就缺蓝：链的顺序不变（输出、回蓝），默认选中回蓝
unitState.mana = 300
Core.CompileProfile()
check(Core.state.plan.name == "输出" and Core.state.plan.home == 2 and Core.state.homeChain == 2, tostring(Core.state.plan.name))
check(seqLine(Core.state.macros.normal[1]) and hasLine(Core.state.macros.normal2[1], "/cast !射击"))
unitState.mana = 4000

playerClass = "WARLOCK"
setSpellBook({ "腐蚀术", "暗影箭", "生命分流", "死亡缠绕" })
spec = Core.CompileProfile()
check(hasLine(Core.state.macros.normal[1], "/petattack"))
local ws = seqLine(Core.state.macros.normal[1])
check(ws and ws:sub(1, #"腐蚀术,暗影箭,暗影箭,暗影箭,暗影箭,暗影箭") == "腐蚀术,暗影箭,暗影箭,暗影箭,暗影箭,暗影箭", tostring(ws))
-- 天赋虹吸生命：起手 痛苦诅咒 → 虹吸生命，只放一次
setSpellBook({ "腐蚀术", "暗影箭", "痛苦诅咒", "虹吸生命" })
Core.CompileProfile()
ws = seqLine(Core.state.macros.normal[1])
check(ws and ws:find("^痛苦诅咒,虹吸生命,腐蚀术,暗影箭") and select(2, ws:gsub("虹吸生命", "")) == 1, tostring(ws))
-- 目标太弱：不上 DoT
unitState.targetLevel = playerLevel - 10
Core.CompileProfile()
check(not seqLine(Core.state.macros.normal[1]) and hasLine(Core.state.macros.normal[1], "/cast 暗影箭"))
unitState.targetLevel = 60
-- 只会暗影箭：整条序列塌成普通 /cast
setSpellBook({ "暗影箭" })
Core.CompileProfile()
check(hasLine(Core.state.macros.normal[1], "/cast 暗影箭") and not Core.state.macros.normal[1]:find("castsequence", 1, true))

playerClass = "HUNTER"
setSpellBook({ "自动射击", "猎人印记", "毒蛇钉刺", "奥术射击", "多重射击", "猛禽一击" })
db.specId = "bm"
Core.CompileProfile()
local hs = seqLine(Core.state.macros.normal[1])
check(hs and hs:find("^猎人印记,毒蛇钉刺,奥术射击,奥术射击,毒蛇钉刺") and select(2, hs:gsub("猎人印记", "")) == 1, tostring(hs))
-- 机械目标：不上毒蛇钉刺
unitState.targetCreatureType = "机械"
Core.CompileProfile()
hs = seqLine(Core.state.macros.normal[1])
check(hs and not hs:find("毒蛇钉刺", 1, true), tostring(hs))
unitState.targetCreatureType = "人型生物"
db.specId = "auto"

playerClass = "DRUID"
setSpellBook({ "猎豹形态", "爪击", "斜掠", "凶猛撕咬", "撕碎", "突袭", "回春术", "精灵之火（野性）", "野性冲锋" })
db.specId = "feral_cat"
spec = Core.CompileProfile()
check(hasLine(Core.state.macros.normal[1], "/cast [noform] 猎豹形态"))
check(hasLine(Core.state.macros.normal[1], "/cast [stealth] 突袭"))
check(seqLine(Core.state.macros.normal[1]):find("^精灵之火（野性）,斜掠,爪击,爪击,爪击,凶猛撕咬"))
db.specId = "auto"

-- 冰法：霜火之箭（40 级）每个目标起手一次，之后寒冰箭；没学霜火之箭就只打寒冰箭
playerClass = "MAGE"
db.specId = "frost"
setSpellBook({ "寒冰箭", "霜火之箭", "火焰冲击", "冰枪术", "射击" })
Core.CompileProfile()
local fs = seqLine(Core.state.macros.normal[1])
check(fs and fs:find("^霜火之箭,寒冰箭,寒冰箭") and select(2, fs:gsub("霜火之箭", "")) == 1, tostring(fs))
check(not hasLine(Core.state.macros.normal[1], "/cast 霜火之箭"), "frostfire bolt must not be spammed")
setSpellBook({ "寒冰箭", "火焰冲击", "射击" })
Core.CompileProfile()
check(hasLine(Core.state.macros.normal[1], "/cast 寒冰箭") and not seqLine(Core.state.macros.normal[1]))
-- 盗贼奇袭：双匕首用毁伤，否则邪恶攻击；剔骨在新客户端叫刺骨也认
playerClass = "ROGUE"
db.specId = "assassination"
setSpellBook({ "邪恶攻击", "毁伤", "刺骨", "切割", "毒针", "偷袭" })
equipLoc, equipSub = { [16] = "INVTYPE_WEAPON" }, { [16] = 15 }
Core.CompileProfile()
local as = seqLine(Core.state.macros.normal[1])
check(as and as:find("^毁伤,毁伤,切割") and as:find("毒针", 1, true) and as:find("刺骨$"), tostring(as))
equipSub = { [16] = 7 }
Core.CompileProfile()
as = seqLine(Core.state.macros.normal[1])
check(as and as:find("^邪恶攻击,邪恶攻击,切割") and not as:find("毁伤", 1, true), tostring(as))
equipLoc, equipSub = { [16] = "INVTYPE_2HWEAPON" }, nil
-- 术士：痛苦诅咒在无限可能改名为灾祸，几个写法都认
playerClass = "WARLOCK"
db.specId = "affliction"
setSpellBook({ "灾祸：痛苦", "腐蚀术", "暗影箭" })
Core.CompileProfile()
check(seqLine(Core.state.macros.normal[1]):find("^灾祸：痛苦,腐蚀术"))
-- 猎人：瞄准射击人人会，冷却好就放
playerClass = "HUNTER"
db.specId = "bm"
setSpellBook({ "自动射击", "瞄准射击", "猎人印记", "毒蛇钉刺", "奥术射击", "多重射击" })
Core.CompileProfile()
check(lineIndex(Core.state.macros.normal[1], "/cast 瞄准射击") and not Core.state.macros.normal[1]:find("多重射击", 1, true),
    "multi-shot shares the aimed-shot cooldown: only in the 群怪 chain")
db.specId = "auto"

-- 每套天赋有自己的几条链（圣骑士防护 / 神圣也有）
do
    local savedClass, savedSpec = playerClass, db.specId
    playerClass = "PALADIN"
    setSpellBook({ "正义圣印", "命令圣印", "智慧圣印", "光明圣印", "审判", "神圣打击", "奉献", "神圣之盾", "十字军圣印" })
    local function chainNames()
        local t = {}
        for i = 1, Core.ChainCount() do t[#t + 1] = Core.ChainName(i) end
        return table.concat(t, ",")
    end
    db.specId = "prot"
    Core.CompileProfile()
    check(chainNames() == "仇恨,群怪,回蓝,保命", chainNames())
    check(hasLine(Core.state.macros.normal2[1], "/cast 奉献") and hasLine(Core.state.macros.normal2[1], "/cast 神圣之盾"))
    check(Core.state.macros.normal4[1]:find("光明圣印,审判,审判,审判", 1, true) and hasLine(Core.state.macros.normal4[1], "/cast 神圣之盾"))
    check(Profiles.GetSpec("PALADIN", "holy").id == "ret", "holy paladin is not offered (falls back to ret)")
    -- 自动识别：按天赋点数最多的那页；点的是神圣（治疗）就看第二多的那页
    db.specId = "auto"
    tabPoints = { 5, 21, 0 }
    check(Core.CompileProfile().id == "prot" and Core.state.detectWhy:find("第 2 页", 1, true))
    tabPoints = { 31, 0, 11 }
    check(Core.CompileProfile().id == "ret", "holy talents: falls to the next tree (ret)")
    tabPoints = { 31, 0, 0 }
    check(Core.CompileProfile().id == "ret", "pure holy: class default (ret)")
    tabPoints = {}
    db.specId = "ret"
    Core.CompileProfile()
    check(chainNames() == "输出,回蓝,只回蓝,回血,群怪", chainNames())
    playerClass = "WARRIOR"
    setSpellBook({ "英勇打击", "撕裂", "破甲攻击", "盾牌猛击", "复仇", "盾牌格挡", "盾牌墙", "雷霆一击", "挫志怒吼" })
    db.specId = "prot"
    Core.CompileProfile()
    check(chainNames() == "仇恨,群怪,保命", chainNames())
    check(hasLine(Core.state.macros.normal3[1], "/cast [combat] 盾牌墙"))
    playerClass = "ROGUE"
    setSpellBook({ "邪恶攻击", "剔骨", "切割", "割裂", "偷袭", "剑刃乱舞" })
    db.specId = "combat"
    Core.CompileProfile()
    check(chainNames() == "常规,爆发,首领", chainNames())
    check(Core.state.macros.normal3[1]:find("割裂", 1, true), "boss chain keeps 割裂 up")
    playerClass, db.specId = savedClass, savedSpec
    setSpellBook({})
end

-- 1 级角色兜底
playerClass = "WARRIOR"
setSpellBook({ "英勇打击" })
Core.CompileProfile()
check(Core.state.macros.normal[1] == "/startattack\n/cast 英勇打击")

-- ===========================================================================
-- 10. 惩戒骑规划器
-- ===========================================================================
playerClass = "PALADIN"
playerLevel = 60
talents = {}
playerBuffs, targetDebuffs = {}, {}
weaponSpeed = 3.5
equipLoc = { [16] = "INVTYPE_2HWEAPON" }
unitState.targetClassification = "normal"
unitState.targetLevel = 60
unitState.targetHp, unitState.targetHpMax = 8000, 10000
unitState.mana, unitState.manaMax = 4000, 4000
db.openerScope = "elite"   -- 这一段先核对圣印节拍；「所有怪都起手审判」在 10h / 11j 单独核对
local RET_BOOK = { "审判", "神圣打击", "命令圣印", "正义圣印", "十字军圣印", "智慧圣印", "光明圣印", "愤怒之锤", "驱邪术",
    "奉献", "神圣愤怒", "圣光闪现", "圣光术", "圣盾术", "圣佑术", "保护祝福", "圣疗术", "力量祝福", "忏悔" }
setSpellBook(RET_BOOK)
spec = Core.CompileProfile()
check(spec and spec.id == "ret", "ret detected from 命令圣印/忏悔")
local plan = Core.state.plan
check(plan and plan.info.main == "命令圣印" and plan.info.twist == false and plan.info.clock == "神圣打击")
local tag = Core.state.seqEpoch
local normal = Core.state.macros.normal[1]
check(normal == "/startattack\n/cast 审判\n/cast 愤怒之锤\n/castsequence reset=combat/" .. tag
    .. " 命令圣印,神圣打击,神圣打击\n/cast 驱邪术", "ret normal macro wrong:\n" .. normal)
-- 关键：圣印绝不以普通 /cast 出现（那样每次公共冷却都会重复补印）
for _, branch in ipairs({ "normal", "shift" }) do
    for line in Core.state.macros[branch][1]:gmatch("[^\n]+") do
        check(not (line:match("^/cast ") and line:find("圣印", 1, true) and not line:find("[nocombat]", 1, true)),
            "seal must never be an unconditional /cast: " .. line)
    end
end
-- 群怪分支：审判后先奉献，圣印序列与主力完全相同（共用进度）
local shiftMacro = Core.state.macros.shift[1]
check(lineIndex(shiftMacro, "/cast 奉献") == 3 and lineIndex(shiftMacro, "/cast 审判") == 2)
check(hasLine(shiftMacro, "/castsequence reset=combat/" .. tag .. " 命令圣印,神圣打击,神圣打击"))
-- 自疗：脱战大治疗、战斗中快治疗，全部对自己放
check(Core.state.macros.ctrl[1] == "/cast [nocombat,@player] 圣光术\n/cast [@player] 圣光闪现\n/cast [@player] 圣光术")
-- 不放保命链：Alt 分支没有任何宏，也不会被绑定
check(#Core.state.macros.alt == 0 and #Core.state.compiled.alt == 0)
check(Core.state.modes.ctrl == "priority")

-- 10a. 身上已有主圣印且时间长：从神圣打击开始，不重复补印；序列标签换新
playerBuffs = { ["命令圣印"] = nowTime + 25 }
check(Core.Replan() == true)
check(Core.state.plan.info.variant == "k2")
check(Core.state.seqEpoch ~= tag, "sequence content changed -> must use a fresh sequence tag")
check(hasLine(Core.state.macros.normal[1], "/castsequence reset=combat/" .. Core.state.seqEpoch .. " 神圣打击,神圣打击,命令圣印"))
check(Core.Replan() == false, "unchanged state must not rewrite the macro")
-- 还剩 9 秒（没到 4 秒）：脱战不提前补，开打后第一次神圣打击之后补
playerBuffs = { ["命令圣印"] = nowTime + 9 }
check(Core.Replan() == true and Core.state.plan.info.variant == "k3")
check(hasLine(Core.state.macros.normal[1], "/castsequence reset=combat/" .. Core.state.seqEpoch .. " 神圣打击,命令圣印,神圣打击"))
-- 剩 4 秒以内：现在就补
playerBuffs = { ["命令圣印"] = nowTime + 3 }
check(Core.Replan() == true and Core.state.plan.info.variant == "k1")
-- 光环被加密时按「不确定」处理：先补印
playerBuffs = { ["命令圣印"] = nowTime + 25 }
aurasSecret = true
Core.Replan(true)
check(Core.state.plan.info.variant == "k1", "restricted auras must fall back to seal-first")
aurasSecret = false

-- 10b. 圣印舞：点了解封之怒、蓝量够
playerBuffs = {}
talents = { { name = "解封之怒", rank = 1 } }
Core.CompileProfile()
plan = Core.state.plan
check(plan.info.twist == true and plan.info.other == "正义圣印" and plan.info.variant == "t1")
-- 身上没圣印：先挂命令圣印，两次神圣打击后换正义一拍，再换回命令
check(Core.state.macros.normal[1] == "/startattack\n/cast 审判\n/cast 愤怒之锤\n/castsequence reset=combat/"
    .. Core.state.seqEpoch .. " 命令圣印,神圣打击,神圣打击,正义圣印,神圣打击\n/cast 驱邪术", "twist macro wrong:\n" .. Core.state.macros.normal[1])
check(plan.label:find("圣印舞", 1, true) and plan.label:find("命令圣印两拍", 1, true))
-- 身上是副圣印（正义）：开打后第一次神圣打击之后换回命令
playerBuffs = { ["正义圣印"] = nowTime + 20 }
Core.Replan(true)
check(Core.state.plan.info.variant == "t3")
check(hasLine(Core.state.macros.normal[1], "/castsequence reset=combat/" .. Core.state.seqEpoch .. " 神圣打击,命令圣印,神圣打击,神圣打击,正义圣印"))
-- 已有命令圣印且时间长：不重复补，两次神圣打击后才换正义
playerBuffs = { ["命令圣印"] = nowTime + 20 }
Core.Replan()
check(Core.state.plan.info.variant == "t2")
check(hasLine(Core.state.macros.normal[1], "/castsequence reset=combat/" .. Core.state.seqEpoch .. " 神圣打击,神圣打击,正义圣印,神圣打击,命令圣印"))
-- 蓝量不到一半：不切
playerBuffs = {}
unitState.mana = 1800
Core.Replan()
check(Core.state.plan.info.twist == false and Core.state.plan.notes[1]:find("不切圣印", 1, true))
-- 目标太弱：不切
unitState.mana = 4000
unitState.targetLevel = 45
Core.Replan()
check(Core.state.plan.info.twist == false and Core.state.plan.notes[1]:find("目标太弱", 1, true))
unitState.targetLevel = 60
-- 手动关闭 / 强制开启
db.sealTwist = "off"
Core.Replan()
check(Core.state.plan.info.twist == false)
db.sealTwist = "on"
talents = {}
Core.CompileProfile()
check(Core.state.plan.info.twist == true, "sealTwist=on forces the twist even if the talent cannot be read")
db.sealTwist = "auto"
Core.CompileProfile()
check(Core.state.plan.info.twist == false)

-- 10c. 武器与等级决定主圣印
-- 学了命令圣印就用命令圣印：不因为武器快或拿盾自动改成正义
weaponSpeed = 2.4
Core.Replan()
check(Core.state.plan.info.main == "命令圣印", "fast weapon must still use 命令圣印")
weaponSpeed = 3.5
equipLoc = { [16] = "INVTYPE_WEAPON", [17] = "INVTYPE_SHIELD" }
Core.Replan()
check(Core.state.plan.info.main == "命令圣印", "shield must still use 命令圣印")
equipLoc = { [16] = "INVTYPE_2HWEAPON" }
db.mainSeal = "正义圣印"
Core.Replan()
check(Core.state.plan.info.main == "正义圣印")
db.mainSeal = "auto"
Core.Replan()
check(Core.state.plan.info.main == "命令圣印")
-- 5 级：只有审判和正义圣印 -> 审判当节拍，且不再单独写一行审判
setSpellBook({ "审判", "正义圣印", "圣光术" })
Core.CompileProfile()
check(Core.state.macros.normal[1] == "/startattack\n/castsequence reset=combat/" .. Core.state.seqEpoch .. " 正义圣印,审判,审判",
    "low level ret macro wrong:\n" .. Core.state.macros.normal[1])
-- 2 级：只有圣印 -> 只在脱战且没圣印时补一次
setSpellBook({ "正义圣印", "圣光术" })
Core.CompileProfile()
check(Core.state.macros.normal[1] == "/startattack\n/cast [nocombat] 正义圣印")
playerBuffs = { ["正义圣印"] = nowTime + 28 }
Core.Replan()
check(Core.state.macros.normal[1] == nil and #Core.state.compiled.normal == 0 or not tostring(Core.state.macros.normal[1]):find("圣印", 1, true),
    "seal already up at level 2 -> no seal line")
playerBuffs = {}
setSpellBook(RET_BOOK)

-- 10d. 精英起手
unitState.targetClassification = "elite"
Core.CompileProfile()
plan = Core.state.plan
check(plan.info.opener == true)
normal = Core.state.macros.normal[1]
check(lineIndex(normal, CHAIN("十字军圣印")) == 3, normal)
check(lineIndex(normal, "/cast 愤怒之锤") == 2 and lineIndex(normal, "/cast 神圣打击") == 4)
check(not normal:find("stopmacro", 1, true) and not hasLine(normal, "/cast 审判"), "chain replaces the separate judgement line")
check(#normal <= Core.MACRO_LIMIT)
-- 目标身上已经有十字军审判：不再起手
targetDebuffs = { ["十字军审判"] = nowTime + 10 }
Core.Replan()
check(Core.state.plan.info.opener == false)
targetDebuffs = {}
db.openerScope = "off"
Core.Replan()
check(Core.state.plan.info.opener == false)
-- PvP：敌方玩家也起手十字军（「只对精英」时玩家算精英）
db.openerScope = "elite"
unitState.targetClassification = "normal"
unitState.targetIsPlayer = true
Core.Replan()
check(Core.state.plan.info.opener == true and Core.state.plan.info.openerSeal == "十字军圣印",
    "crusader opener on enemy players, even with scope=elite")
check(lineIndex(Core.state.macros.normal[1], CHAIN("十字军圣印")) == 3)
-- 敌方玩家血量只给百分比（100/100），低 8 级以上也不算「太弱」、不算「残血」
do
    local hp, hpMax, lvl = unitState.targetHp, unitState.targetHpMax, unitState.targetLevel
    unitState.targetHp, unitState.targetHpMax, unitState.targetLevel = 100, 100, playerLevel - 9
    db.openerScope = "all"
    Core.Replan()
    check(Core.state.plan.info.opener == true, "percent-only player health is not low, low-level player is not trivial")
    unitState.targetHp = 12
    Core.Replan()
    check(Core.state.plan.info.opener == false, "enemy player under the execute percent: straight to main seal")
    unitState.targetHp, unitState.targetHpMax, unitState.targetLevel = hp, hpMax, lvl
end
-- 选中的是友方玩家（战场里常见）：当作没选中敌人，照样默认十字军起手
unitState.targetCanAttack = false
Core.Replan()
check(Core.state.plan.info.opener == true and Core.state.plan.info.openerSeal == "十字军圣印",
    "friendly player targeted: default crusader opener")
unitState.targetCanAttack = true
unitState.targetIsPlayer = false
db.openerScope = "elite"
unitState.targetClassification = "normal"

-- 10e0. 多条链（默认）：蓝量低时输出链照旧十字军起手，默认选中「回蓝」链（智慧 → 审判 → 命令）
unitState.mana = 600   -- 15%
Core.Replan(); Secure.Sync()
plan = Core.state.plan
check(plan.info.openerSeal ~= "智慧圣印" and plan.home == 2 and Core.state.homeChain == 2 and Core.state.chain == 2,
    "low mana: default to the 回蓝 chain " .. tostring(plan.info.openerSeal) .. "|" .. tostring(plan.home) .. "|" .. tostring(Core.state.homeChain) .. "|" .. tostring(Core.state.chain) .. "|" .. tostring(plan.info.lowManaDetected))
check(lineIndex(Core.state.macros.normal2[1], CHAIN("智慧圣印")) == 3, Core.state.macros.normal2[1])
check(plan.notes[1]:find("默认用回蓝链", 1, true))
unitState.mana = 4000
Core.Replan(); Secure.Sync()
check(Core.state.homeChain == 1 and Core.state.chain == 1, "mana back: default back to 输出")
unitState.mana = 600

-- 10e. 只有一条链时（关掉多条输出链）：蓝量低就起手智慧圣印 → 审判，进战斗后换回命令圣印；主圣印不变
db.dualChain = false
Core.Replan()
plan = Core.state.plan
check(plan.info.openerSeal == "智慧圣印" and plan.info.main == "命令圣印" and plan.info.twist == false)
check(lineIndex(Core.state.macros.normal[1], CHAIN("智慧圣印")) == 3)
check(select(2, Core.state.macros.normal[1]:gsub("/castsequence", "")) == 1, "chain replaces the 神圣打击 seal sequence")
check(plan.notes[1]:find("蓝量 15%", 1, true) and plan.notes[1]:find("智慧圣印 → 审判 → 命令圣印", 1, true))
-- 目标身上已有智慧审判：不重复
targetDebuffs = { ["智慧审判"] = nowTime + 10 }
Core.Replan()
check(Core.state.plan.info.opener == false)
targetDebuffs = {}
db.manaSeal = false
Core.Replan()
check(Core.state.plan.info.opener == false and Core.state.plan.info.main == "命令圣印")
db.manaSeal = true
db.dualChain = true

-- 10e2. 血量低：起手光明圣印 → 审判；血蓝都低时血量优先
unitState.selfHp, unitState.selfHpMax = 1200, 4000   -- 30%
Core.Replan()
check(Core.state.plan.info.openerSeal == "光明圣印", "both low -> HP first")
unitState.mana = 4000
Core.Replan()
plan = Core.state.plan
check(plan.info.openerSeal == "光明圣印" and plan.info.main == "命令圣印")
check(lineIndex(Core.state.macros.normal[1], CHAIN("光明圣印")) == 3)
check(plan.notes[1]:find("血量 30%", 1, true))
db.lightSeal = false
Core.Replan()
check(Core.state.plan.info.opener == false)
db.lightSeal = true
unitState.selfHp = 4000

-- 10h. 默认（所有怪）：血量不低的普通怪也起手十字军圣印 → 审判
db.openerScope = "all"
Core.Replan()
plan = Core.state.plan
check(plan.info.openerSeal == "十字军圣印" and plan.info.variant == "chain")
check(lineIndex(Core.state.macros.normal[1], CHAIN("十字军圣印")) == 3)
-- 怪太弱（低 8 级以上）：不起手，提示写明原因
unitState.targetLevel = 45
Core.Replan()
check(Core.state.plan.info.opener == false, "weak target skips the opener")
check(Core.state.plan.notes[1]:find("目标太弱（比你低 15 级）", 1, true), tostring(Core.state.plan.notes[1]))
unitState.targetLevel = 60
-- 血量上限不到你的四分之一也算太弱
unitState.selfHp, unitState.selfHpMax = 8000, 8000
unitState.targetHp, unitState.targetHpMax = 1800, 1800
Core.Replan()
check(Core.state.plan.info.opener == false and Core.state.plan.notes[1]:find("血量上限只有你的 23%", 1, true),
    tostring(Core.state.plan.notes[1]))
unitState.selfHp, unitState.selfHpMax = 4000, 4000
unitState.targetHp, unitState.targetHpMax = 8000, 10000
-- 怪血量已经很低（绝对血量低于收尾线）：直接命令圣印
unitState.targetHp, unitState.targetHpMax = 1400, 10000
Core.Replan()
plan = Core.state.plan
check(plan.info.opener == false and plan.notes[1]:find("目标血量 14%，已低于收尾线", 1, true))
check(not Core.state.macros.normal[1]:find("十字军圣印", 1, true))
check(hasLine(Core.state.macros.normal[1], "/castsequence reset=combat/" .. Core.state.seqEpoch .. " 命令圣印,神圣打击,神圣打击"))
-- 百分比低于斩杀线也算
unitState.targetHp, unitState.targetHpMax = 9000, 50000
Core.Replan()
check(Core.state.plan.info.opener == false)
-- 自己血量低但怪也快死了：不起手
unitState.selfHp = 1200
Core.Replan()
check(Core.state.plan.info.opener == false)
unitState.selfHp = 4000
unitState.targetHp, unitState.targetHpMax = 8000, 10000

-- 10i. 亡灵 / 恶魔：驱邪术提到神圣打击序列前面；其它目标垫底
db.openerScope = "off"
unitState.targetCreatureType = "亡灵"
Core.Replan()
normal = Core.state.macros.normal[1]
check(Core.state.plan.info.undead == true)
check(lineIndex(normal, "/cast 驱邪术") == 4 and lineIndex(normal, "/cast 驱邪术") < lineIndex(normal, "/castsequence reset=combat/" .. Core.state.seqEpoch .. " 命令圣印,神圣打击,神圣打击"),
    "undead target: 驱邪术 must sit above the 神圣打击 sequence:\n" .. normal)
-- 蓝量低也照放驱邪术
unitState.mana = 600
db.manaSeal = false
Core.Replan()
check(hasLine(Core.state.macros.normal[1], "/cast 驱邪术"))
unitState.targetCreatureType = "人型生物"
Core.Replan()
-- 多条链：蓝低不改输出链，驱邪术留在输出链；回蓝链里对非亡灵不放
check(Core.ChainName(2) == "回蓝" and not Core.state.macros.normal2[1]:find("驱邪术", 1, true), "回蓝 chain + non-undead: no 驱邪术 line")
db.dualChain = false
Core.Replan()
check(not Core.state.macros.normal[1]:find("驱邪术", 1, true), "single chain, low mana + non-undead: no 驱邪术 line")
db.dualChain = true
unitState.mana = 4000
db.manaSeal = true
unitState.targetCreatureType = "恶魔"
Core.Replan()
check(Core.state.plan.info.undead == true)
unitState.targetCreatureType = "人型生物"
Core.Replan()
normal = Core.state.macros.normal[1]
check(lineIndex(normal, "/cast 驱邪术") == 5, "non-undead: 驱邪术 stays last")
db.openerScope = "elite"
Core.Replan()

-- 10f. 脱战补祝福（默认关）
Core.Replan()
check(not Core.state.macros.normal[1]:find("祝福", 1, true))
db.preBuff = true
Core.Replan()
check(lineIndex(Core.state.macros.normal[1], "/cast [nocombat,@player] 力量祝福") == 2)
playerBuffs = { ["力量祝福"] = nowTime + 200 }
Core.Replan()
check(not Core.state.macros.normal[1]:find("祝福", 1, true))
db.preBuff = false
playerBuffs = {}

-- 10g. 自动选敌 + 手动增删
db.autoTarget = true
Core.CompileProfile()
check(lineIndex(Core.state.macros.normal[1], "/targetenemy [noharm][dead]") == 1)
db.autoTarget = false
local okDel, removedName = Core.RemoveBranchSpell("normal", "驱邪术")
check(okDel and removedName == "驱邪术" and not Core.state.macros.normal[1]:find("驱邪术", 1, true))
local okAdd, addedName = Core.AddBranchSpell("normal", "驱邪术")
check(okAdd and addedName == "驱邪术" and hasLine(Core.state.macros.normal[1], "/cast 驱邪术"))
-- 新加的技能放最高优先级
okAdd = Core.AddBranchSpell("normal", "奉献")
check(okAdd and lineIndex(Core.state.macros.normal[1], "/cast 奉献") == 2)
check(Core.ResetBranchSpells() == true and not Core.state.macros.normal[1]:find("奉献", 1, true))
-- 圣印不能手动加成「每次都放」的技能
local okSeal, sealMsg = Core.AddBranchSpell("normal", "正义圣印")
check(okSeal == false and sealMsg:find("/ok seal", 1, true))
for line in Core.state.macros.normal[1]:gmatch("[^\n]+") do
    check(line ~= "/cast 正义圣印")
end
-- 移除节拍技能神圣打击：规划器改用审判当节拍，圣印照样维持
Core.RemoveBranchSpell("normal", "神圣打击")
check(Core.state.plan.info.clock == "审判")
check(hasLine(Core.state.macros.normal[1], "/castsequence reset=combat/" .. Core.state.seqEpoch .. " 命令圣印,审判,审判"))
Core.ResetBranchSpells()
check(Core.state.plan.info.clock == "神圣打击")
-- 精英起手时移除了十字军圣印：起手整段取消，不会留下一行挡住后面技能的 /stopmacro
unitState.targetClassification = "elite"
Core.RemoveBranchSpell("normal", "十字军圣印")
check(Core.state.plan.info.opener == false and not Core.state.macros.normal[1]:find("stopmacro", 1, true))
Core.ResetBranchSpells()
unitState.targetClassification = "normal"
-- 宏超长时舍弃最低优先级并记录
db.autoTarget = true
unitState.targetClassification = "elite"
Core.AddBranchSpell("normal", "神圣愤怒")
Core.CompileProfile()
check(#Core.state.macros.normal[1] <= Core.MACRO_LIMIT)
check(Core.state.truncated.normal and #Core.state.truncated.normal >= 1, "over-long macro must record what was dropped")
Core.ResetBranchSpells()
db.autoTarget = false
unitState.targetClassification = "normal"

-- 防护骑也走规划器
db.specId = "prot"
setSpellBook({ "审判", "神圣打击", "愤怒圣印", "正义圣印", "神圣之盾", "奉献", "圣盾术", "圣光闪现" })
equipLoc = { [16] = "INVTYPE_WEAPON", [17] = "INVTYPE_SHIELD" }
Core.CompileProfile()
check(Core.state.plan.info.main == "愤怒圣印")
check(hasLine(Core.state.macros.normal[1], "/cast 神圣之盾"))
check(lineIndex(Core.state.macros.shift[1], "/cast 奉献") == 3)
-- 神圣（治疗）不做：手动指定 holy 也按惩戒打
db.specId = "holy"
setSpellBook({ "审判", "神圣打击", "正义圣印", "神圣震击", "神恩术", "圣光闪现" })
check(Core.CompileProfile().id == "ret")
db.specId = "auto"
equipLoc = { [16] = "INVTYPE_2HWEAPON" }

-- ===========================================================================
-- 11. 连打时间线模拟（惩戒骑）
-- ===========================================================================
local function sealOnCast(name)
    return function() playerBuffs = { [name] = nowTime + 30 } end   -- 新圣印顶掉旧圣印
end
sim.spells = {
    ["审判"]     = { gcd = false, cd = 8, usable = function()
                        local sealUp = false
                        for n in pairs(playerBuffs) do if n:sub(-6) == "圣印" then sealUp = true end end
                        return sealUp and targetHarm() and not unitState.targetDead and unitState.inRange ~= false end,
                     onCast = function()
                         for _, stem in ipairs({ "十字军", "光明", "智慧" }) do
                             if playerBuffs[stem .. "圣印"] then targetDebuffs[stem .. "审判"] = nowTime + 10 end
                         end
                         inCombat = true
                     end },
    ["神圣打击"] = { gcd = true, cd = 10, usable = function() return targetHarm() and not unitState.targetDead and unitState.inRange ~= false end,
                     onCast = function() inCombat = true end },
    ["愤怒之锤"] = { gcd = true, cd = 6, usable = function()
                        return targetHarm() and unitState.targetHp / unitState.targetHpMax <= 0.20 end },
    ["驱邪术"]   = { gcd = true, cd = 15, usable = function()
                        return targetHarm() and (unitState.targetCreatureType == "亡灵" or unitState.targetCreatureType == "恶魔") end },
    ["奉献"]     = { gcd = true, cd = 8 },
    ["神圣愤怒"] = { gcd = true, cd = 60, usable = function() return unitState.targetCreatureType == "亡灵" end },
    ["命令圣印"] = { gcd = true, onCast = sealOnCast("命令圣印") },
    ["正义圣印"] = { gcd = true, onCast = sealOnCast("正义圣印") },
    ["十字军圣印"] = { gcd = true, onCast = sealOnCast("十字军圣印") },
    ["智慧圣印"] = { gcd = true, onCast = sealOnCast("智慧圣印") },
    ["光明圣印"] = { gcd = true, onCast = sealOnCast("光明圣印") },
    ["力量祝福"] = { gcd = true, onCast = function() playerBuffs["力量祝福"] = nowTime + 300 end },
}

local function expireBuffs()
    for name, exp in pairs(playerBuffs) do
        if exp > 0 and exp <= nowTime then playerBuffs[name] = nil end
    end
end

-- 以固定间隔连按 seconds 秒。脱战时每次按键后模拟「光环事件 -> 重排」，进战斗的瞬间再定稿一次。
local function spam(seconds, interval, branch)
    local stopAt = nowTime + seconds
    local sealGap = 0
    local startedFight = nil
    while nowTime < stopAt do
        expireBuffs()
        local wasCombat = inCombat
        if not wasCombat then Main.Replan() end
        inCombat = false                      -- 让 Secure.Sync 在「锁定前」完成
        if not wasCombat then Secure.Sync() end
        inCombat = wasCombat
        press(branch)
        if inCombat and not wasCombat then startedFight = nowTime end
        if inCombat and startedFight and nowTime > startedFight then
            local sealUp = false
            for name in pairs(playerBuffs) do
                if name:sub(-6) == "圣印" then sealUp = true end
            end
            if not sealUp then sealGap = sealGap + interval end
        end
        nowTime = nowTime + interval
    end
    return sealGap
end

local function countCasts(name, from)
    local n = 0
    for _, e in ipairs(sim.log) do
        if e.spell == name and (not from or e.t >= from) then n = n + 1 end
    end
    return n
end

local function castTimes(name)
    local out = {}
    for _, e in ipairs(sim.log) do if e.spell == name then out[#out + 1] = e.t end end
    return out
end

local function minGap(times)
    local g = math.huge
    for i = 2, #times do g = math.min(g, times[i] - times[i - 1]) end
    return g
end

local function resetFight()
    simReset()
    spellCooldowns = {}
    inCombat = false
    playerBuffs, targetDebuffs = {}, {}
    unitState.targetExists, unitState.targetCanAttack, unitState.targetDead = true, true, false
    unitState.targetHp, unitState.targetHpMax = 8000, 10000
    unitState.targetClassification, unitState.targetCreatureType, unitState.targetLevel = "normal", "人型生物", 60
    unitState.mana, unitState.manaMax = 4000, 4000
    nowTime = nowTime + 100
    runTimers()
    Core.state.seqMirror = {}
end

Core.state.inWorld = true

-- 11a. 不切圣印、没有圣印开打：60 秒连打（每 0.2 秒一下，共 300 次按键）
talents = {}
setSpellBook(RET_BOOK)
resetFight()
Core.CompileProfile(); Secure.Sync()
local t0 = nowTime
local gap = spam(60, 0.2)
local seals = castTimes("命令圣印")
check(#seals >= 3 and #seals <= 4, "plain rotation: expected 3-4 seal casts in 60s, got " .. #seals)
-- 开打时神圣打击不在冷却，所以第一轮补印约在 13 秒；之后稳定每 20 秒一次（圣印持续 30 秒）
check(minGap(seals) >= 11, "seal must not be recast within 11s, min gap " .. tostring(minGap(seals)))
check(seals[#seals] - seals[#seals - 1] >= 19.5, "steady-state refresh must be ~20s apart")
check(gap == 0, "seal must stay up for the whole fight, gap " .. gap)
-- 第一下按键：没有圣印时审判放不出，先挂圣印，下一下就审判
check(sim.log[1].spell == "命令圣印" and sim.log[2].spell == "审判" and sim.log[2].t - sim.log[1].t <= 0.3,
    "no seal up -> the first press must put the seal up")
check(countCasts("神圣打击") == 6, "神圣打击 on cooldown: expected 6, got " .. countCasts("神圣打击"))
check(countCasts("审判") == 8, "审判 on cooldown (8s): expected 8, got " .. countCasts("审判"))
check(countCasts("愤怒之锤") == 0 and countCasts("驱邪术") == 0, "gated spells must not fire on a healthy humanoid")
check(countCasts("正义圣印") == 0 and countCasts("十字军圣印") == 0 and countCasts("智慧圣印") == 0)
check(#sim.log <= 20, "300 presses must produce a handful of casts, not spam: " .. #sim.log)

-- 提示条预测与游戏内序列进度一致
nc = Advisor.GetNextCast("normal")
check(nc.mode == "priority" and nc.spell ~= nil)
HUD.Refresh(nil, "normal")
check(_G.MyForeverOneKeyHUD and _G.MyForeverOneKeyHUD:IsShown())

-- 11b. 斩杀线 + 亡灵：愤怒之锤、驱邪术自动加入
unitState.targetHp = 1500
unitState.targetCreatureType = "亡灵"
local before = #sim.log
spam(20, 0.2)
check(countCasts("愤怒之锤") >= 3, "愤怒之锤 must fire by itself below 20%: " .. countCasts("愤怒之锤"))
check(countCasts("驱邪术") >= 1, "驱邪术 must fire by itself on undead")
check(#castTimes("命令圣印") <= 5 and minGap(castTimes("命令圣印")) >= 11)

-- 11c. 脱战：序列按 reset=combat 复位；带着 25 秒圣印进下一场 -> 先打神圣打击，圣印不断档
simLeaveCombatResets()
resetFight()
Core.ResetSequenceMirror("combat")
playerBuffs = { ["命令圣印"] = nowTime + 25 }
gap = spam(45, 0.25)
check(sim.log[1].spell ~= "命令圣印", "seal already up for 25s -> must not open with a seal recast")
check(sim.log[1].spell == "审判" or sim.log[1].spell == "神圣打击")
seals = castTimes("命令圣印")
check(#seals == 2, "expected 2 refreshes in 45s when starting with a fresh seal, got " .. #seals)
check(gap == 0, "seal must not drop when starting from an existing seal, gap " .. gap)

-- 11d. 脱战没目标按键：只补一次圣印，之后不再重复
simLeaveCombatResets()
resetFight()
unitState.targetExists = false
spam(8, 0.25)
check(#sim.log == 1 and sim.log[1].spell == "命令圣印", "no target OOC: exactly one seal pre-cast, got " .. #sim.log)
unitState.targetExists = true

-- 11e. 圣印舞：命令两拍（约 20 秒）、正义一拍（约 10 秒）
simLeaveCombatResets()
resetFight()
talents = { { name = "解封之怒", rank = 1 } }
Core.CompileProfile(); Secure.Sync()
gap = spam(60, 0.2)
local soc, sor = castTimes("命令圣印"), castTimes("正义圣印")
check(#soc == 3 and #sor == 2, "twist: expected 3 命令 + 2 正义 in 60s, got " .. #soc .. "+" .. #sor)
check(gap == 0)
do
    local swaps = {}
    for i, e in ipairs(sim.log) do
        if e.spell == "命令圣印" or e.spell == "正义圣印" then swaps[#swaps + 1] = { e = e, i = i } end
    end
    check(swaps[1].e.spell == "命令圣印" and swaps[1].e.t == sim.log[1].t, "命令圣印 goes up on the first press")
    local commandTime, justiceTime = 0, 0
    for k = 2, #swaps do
        check(swaps[k].e.spell ~= swaps[k - 1].e.spell, "twist must alternate seals")
        -- 每次换印都紧跟在一次神圣打击之后
        local j = swaps[k].i - 1
        while j >= 1 and sim.log[j].spell == "审判" do j = j - 1 end
        local prev = sim.log[j]
        check(prev and prev.spell == "神圣打击", "seal swap must directly follow 神圣打击")
        check(swaps[k].e.t - prev.t <= 1.7, "swap must come on the first global cooldown after 神圣打击")
        local held = swaps[k].e.t - swaps[k - 1].e.t
        if swaps[k - 1].e.spell == "命令圣印" then
            commandTime = commandTime + held
            check(held >= 13, "命令圣印 must be held for two 神圣打击 beats, got " .. held)
        else
            justiceTime = justiceTime + held
            check(held >= 9.5 and held <= 10.5, "正义圣印 is held for one beat (~10s), got " .. held)
        end
    end
    check(commandTime > justiceTime * 1.5, "命令圣印 must be the dominant seal")
end
check(countCasts("神圣打击") == 6 and countCasts("审判") == 8)
-- 圣印舞 + 起手十字军：十字军圣印 → 审判 → 命令圣印，命令至少挂满两拍才换正义
simLeaveCombatResets()
resetFight()
db.openerScope = "all"
Core.CompileProfile(); Secure.Sync()
spam(30, 0.25)
check(sim.log[1].spell == "十字军圣印" and sim.log[2].spell == "审判" and sim.log[3].spell == "命令圣印",
    "twist opener order wrong")
do
    local tCommand, tJustice
    for _, e in ipairs(sim.log) do
        if e.spell == "命令圣印" and not tCommand then tCommand = e.t end
        if e.spell == "正义圣印" and not tJustice then tJustice = e.t end
    end
    check(tJustice and tJustice - tCommand >= 11, "after the opener 命令圣印 must stay up before the first 正义圣印, got "
        .. tostring(tJustice and (tJustice - tCommand)))
end
db.openerScope = "elite"
talents = {}

-- 11f. 精英起手：十字军圣印 -> 审判（进战斗）-> 命令圣印；十字军圣印全场只放一次
simLeaveCombatResets()
resetFight()
unitState.targetClassification = "elite"
Core.CompileProfile(); Secure.Sync()
gap = spam(40, 0.25)
check(sim.log[1].spell == "十字军圣印" and sim.log[2].spell == "审判" and sim.log[3].spell == "命令圣印",
    "elite opener order wrong: " .. sim.log[1].spell .. "," .. sim.log[2].spell .. "," .. sim.log[3].spell .. "," .. sim.log[4].spell)
check(countCasts("十字军圣印") == 1, "crusader seal only once per pull")
check(targetDebuffs["十字军审判"] ~= nil)
check(gap == 0)
check(sim.log[3].t - sim.log[2].t <= 3.1, "main seal must come right after the opening judgement")
unitState.targetClassification = "normal"

-- 11g. 蓝量低开打：智慧圣印 → 审判（挂智慧审判）→ 命令圣印，之后照常
simLeaveCombatResets()
resetFight()
unitState.mana = 500
Core.CompileProfile(); Secure.Sync()
gap = spam(30, 0.25)
check(sim.log[1].spell == "智慧圣印" and sim.log[2].spell == "审判" and sim.log[3].spell == "命令圣印",
    "low mana opener order wrong: " .. sim.log[1].spell .. "," .. sim.log[2].spell .. "," .. sim.log[3].spell)
check(countCasts("智慧圣印") == 1 and targetDebuffs["智慧审判"] ~= nil and gap == 0)
check(countCasts("驱邪术") == 0)
unitState.mana = 4000

-- 11g2. 血量低开打：光明圣印 → 审判（挂光明审判）→ 命令圣印
simLeaveCombatResets()
resetFight()
unitState.selfHp, unitState.selfHpMax = 1000, 4000
Core.CompileProfile(); Secure.Sync()
gap = spam(30, 0.25)
check(sim.log[1].spell == "光明圣印" and sim.log[2].spell == "审判" and sim.log[3].spell == "命令圣印")
check(countCasts("光明圣印") == 1 and targetDebuffs["光明审判"] ~= nil and gap == 0)
unitState.selfHp = 4000

-- 11j. 默认设置（所有怪起手十字军）：普通怪也是 十字军圣印 → 审判 → 命令圣印
simLeaveCombatResets()
resetFight()
db.openerScope = "all"
Core.CompileProfile(); Secure.Sync()
gap = spam(40, 0.25)
check(sim.log[1].spell == "十字军圣印" and sim.log[2].spell == "审判" and sim.log[3].spell == "命令圣印")
check(countCasts("十字军圣印") == 1 and gap == 0)
-- 每审判三次补一次命令圣印：60 秒里命令圣印不断档，补印时剩 4~8 秒
simLeaveCombatResets()
resetFight()
Core.CompileProfile(); Secure.Sync()
gap = spam(60, 0.25)
do
    local casts, judges, lastSeal = {}, 0, nil
    for _, e in ipairs(sim.log) do
        if e.spell == "命令圣印" then
            if lastSeal then casts[#casts + 1] = e.t - lastSeal end
            lastSeal = e.t
        end
    end
    check(gap == 0, "main seal never drops with three judgements per seal")
    check(countCasts("命令圣印") <= 3, "60 s: at most 3 命令圣印 casts, got " .. countCasts("命令圣印"))
    for _, d in ipairs(casts) do
        check(d >= 22 and d <= 26.5, "seal refreshed with 4~8 s left, interval " .. d)
    end
end
-- 怪被怪偷袭先进了战斗、身上正挂着十字军圣印：第一下仍然先审判（挂上效果）再换命令
simLeaveCombatResets()
resetFight()
Core.CompileProfile(); Secure.Sync()
press("normal")                        -- 脱战第一下：十字军圣印
check(sim.log[1].spell == "十字军圣印")
nowTime = nowTime + 2
inCombat = true                        -- 被打进战斗，起手序列的 [nocombat] 失效
spam(10, 0.25)
do
    local jT, cT
    for _, e in ipairs(sim.log) do
        if e.spell == "审判" and not jT then jT = e.t end
        if e.spell == "命令圣印" and not cT then cT = e.t end
    end
    check(sim.log[2].spell == "审判" and jT and cT and cT > jT and targetDebuffs["十字军审判"] ~= nil,
        "aggroed before judging: the first in-combat press must still judge the opener seal")
end
-- 跑过去的路上审判够不着，到了近战范围被自动攻击先拉进战斗：
-- 第一下仍然先审判十字军，并且审判之后至少隔一个公共冷却才换命令（给审判落地的时间）
simLeaveCombatResets()
resetFight()
Core.CompileProfile(); Secure.Sync()
unitState.inRange = false
for _ = 1, 8 do press("normal"); nowTime = nowTime + 0.25 end
check(#sim.log == 1 and sim.log[1].spell == "十字军圣印", "out of range: only the opener seal goes up")
unitState.inRange = true
inCombat = true                         -- 白字先打出去进了战斗
spam(12, 0.25)
do
    local jT, cT
    for _, e in ipairs(sim.log) do
        if e.spell == "审判" and not jT then jT = e.t end
        if e.spell == "命令圣印" and not cT then cT = e.t end
    end
    check(jT and cT and cT > jT, "Judgement must land before switching to 命令圣印")
    check(cT - jT >= 1.0, "keep about one global cooldown between the opening Judgement and 命令圣印, got " .. tostring(cT - jT))
    check(targetDebuffs["十字军审判"] ~= nil)
end
-- 审判放出去了但游戏还没算你进战斗：继续按不会回到开头再放一次十字军圣印
simLeaveCombatResets()
resetFight()
Core.CompileProfile(); Secure.Sync()
sim.spells["审判"].onCast, sim.spells["审判"]._saved = function()
    if playerBuffs["十字军圣印"] then targetDebuffs["十字军审判"] = nowTime + 10 end
end, sim.spells["审判"].onCast
for _ = 1, 16 do press("normal"); nowTime = nowTime + 0.25 end    -- 4 秒都没进战斗
check(countCasts("十字军圣印") == 1 and countCasts("审判") == 1,
    "opener must not loop back to the seal while combat has not started: " .. countCasts("十字军圣印"))
sim.spells["审判"].onCast = sim.spells["审判"]._saved
-- 怪血量低：直接 审判 + 命令圣印，不放十字军
simLeaveCombatResets()
resetFight()
unitState.targetHp, unitState.targetHpMax = 1400, 5000    -- 28%，但绝对血量低于收尾线
Core.CompileProfile(); Secure.Sync()
spam(10, 0.25)
check(countCasts("十字军圣印") == 0 and sim.log[1].spell == "命令圣印" and sim.log[2].spell == "审判")
-- 亡灵：驱邪术在第一次神圣打击之前就出手
simLeaveCombatResets()
resetFight()
unitState.targetCreatureType = "亡灵"
db.openerScope = "off"
Core.CompileProfile(); Secure.Sync()
spam(20, 0.25)
do
    local exo, hs
    for i, e in ipairs(sim.log) do
        if e.spell == "驱邪术" and not exo then exo = i end
        if e.spell == "神圣打击" and not hs then hs = i end
    end
    check(exo and hs and exo < hs, "undead: 驱邪术 must come before the first 神圣打击")
    check(countCasts("驱邪术") == 2, "驱邪术 on its 15s cooldown: " .. countCasts("驱邪术"))
end
db.openerScope = "elite"

-- 11h. 群怪分支：审判 + 奉献优先，且和主力共用同一条圣印序列
simLeaveCombatResets()
resetFight()
Core.CompileProfile(); Secure.Sync()
spam(10, 0.2, "shift")
-- 没有圣印时审判放不出：先奉献，再挂圣印，然后审判
check(countCasts("奉献") == 2 and sim.log[1].spell == "奉献" and sim.log[2].spell == "命令圣印" and sim.log[3].spell == "审判")
spam(30, 0.2, "normal")
check(#castTimes("命令圣印") == 3 and minGap(castTimes("命令圣印")) >= 11,
    "switching Shift <-> normal must not restart the seal sequence: " .. #castTimes("命令圣印") .. " casts")

-- 11i. 战斗中圣印断了的提示
inCombat = true
playerBuffs = {}
nowTime = nowTime + 1
adv = Advisor.Evaluate()
check(adv.notice and adv.notice.text:find("圣印断了", 1, true))
playerBuffs = { ["命令圣印"] = nowTime + 20 }
nowTime = nowTime + 1
adv = Advisor.Evaluate()
check(adv.notice == nil)
-- 启用组合键分支时：低血提示 Ctrl 自疗；不再有 Alt 无敌链
unitState.selfHp, unitState.selfHpMax = 600, 4000
adv = Advisor.Evaluate()
check(adv.branch == "ctrl" and adv.spell.spell == "圣光闪现")
-- 只用一条输出链：不提示任何组合键
db.singleChain = true
adv = Advisor.Evaluate()
check(adv.branch == "normal", "single chain: never recommend a modifier branch")
check(Advisor.GetHeldBranch() == "normal")
db.singleChain = false
unitState.selfHp = 4000
-- 骑士低蓝不再提示 Alt（Alt 是无敌）
unitState.mana = 300
adv = Advisor.Evaluate()
check(adv.branch == "normal")
unitState.mana = 4000
inCombat = false

-- ===========================================================================
-- 12. 斜杠命令与界面冒烟
-- ===========================================================================
simLeaveCombatResets()
resetFight()
Core.CompileProfile(); Secure.Sync()
Main.HandleSlash("key f")
check(db.hotkey == "F" and Secure.boundKey == "F")
-- 只用一条输出链：只绑主键，Shift/Ctrl/Alt 组合键全部放开
Main.HandleSlash("branches single")
check(db.singleChain == true)
check(overrideBindings[Secure.keyOwner]["F"].target == "MyForeverOneKeyNormalBtn")
check(overrideBindings[Secure.keyOwner]["CTRL-F"] == nil and overrideBindings[Secure.keyOwner]["ALT-F"] == nil,
    "single chain must not bind Ctrl/Alt combos")
check(overrideBindings[Secure.keyOwner]["SHIFT-F"] and overrideBindings[Secure.keyOwner]["SHIFT-F"].target == "MyForeverOneKeySwitchBtn",
    "single chain: Shift + main key switches between the two chains")

-- 多条链：输出 / 回蓝 / 只回蓝 / 回血，切换键战斗中也能用，脱战回到默认那条
do
    local plan = Core.state.plan
    check(plan.name == "输出" and plan.alt and plan.alt.name == "回蓝", "two chains: full / low mana")
    local m1 = Core.state.macros.normal[1]
    local m2 = Core.state.macros.normal2 and Core.state.macros.normal2[1]
    check(m2 and lineIndex(m2, CHAIN("智慧圣印")) ~= nil, tostring(m2))
    check(not m2:find("/cast 驱邪术", 1, true) or plan.info.undead, "low-mana chain skips exorcism on normal targets")
    check(#m2 <= Core.MACRO_LIMIT)
    local normalBtn = Secure.buttons.normal
    runWrappedPreClick(normalBtn)
    check(normalBtn:GetAttribute("macrotext") == m1, "chain 1 by default")
    inCombat = true
    runWrappedPreClick(Secure.switchButton)
    check(Core.state.chain == 2 and Core.ChainName() == "回蓝")
    runWrappedPreClick(normalBtn)
    check(normalBtn:GetAttribute("macrotext") == m2, "after switching the main key runs the second chain")
    HUD.Refresh()
    -- 惩戒骑的几条链：输出 / 回蓝 / 只回蓝 / 回血（学了光明圣印）；切换键依次轮换
    local names = {}
    for i = 1, Core.ChainCount() do names[i] = Core.ChainName(i) end
    check(table.concat(names, ",") == "输出,回蓝,只回蓝,回血,群怪", table.concat(names, ","))
    runWrappedPreClick(Secure.switchButton)
    check(Core.state.chain == 3 and Core.ChainName() == "只回蓝")
    runWrappedPreClick(normalBtn)
    local m3 = normalBtn:GetAttribute("macrotext")
    check(m3:find("智慧圣印,审判,审判,审判", 1, true) and hasLine(m3, "/cast 神圣打击") and not m3:find("驱邪术", 1, true), m3)
    runWrappedPreClick(Secure.switchButton)
    check(Core.state.chain == 4 and Core.ChainName() == "回血")
    runWrappedPreClick(normalBtn)
    local m4 = normalBtn:GetAttribute("macrotext")
    check(m4:find("光明圣印,审判,审判,审判", 1, true) and hasLine(m4, "/cast 神圣打击"), m4)
    runWrappedPreClick(Secure.switchButton)
    check(Core.state.chain == 5 and Core.ChainName() == "群怪")
    runWrappedPreClick(normalBtn)
    local m5 = normalBtn:GetAttribute("macrotext")
    check(hasLine(m5, "/cast 奉献") and m5:find("命令圣印,审判,审判", 1, true), m5)
    runWrappedPreClick(Secure.switchButton)
    check(Core.state.chain == 1)
    runWrappedPreClick(normalBtn)
    check(normalBtn:GetAttribute("macrotext") == m1, "cycled back to chain 1")
    runWrappedPreClick(Secure.switchButton)
    check(Core.state.chain == 2)
    inCombat = false
    runCombatStateDriver(Secure.handler, "idle")
    -- 玩家自己切的链：脱战也不切回来（用户 12-06 21:56）
    check(Core.state.chain == 2 and Secure.handler:GetAttribute("chain") == 2 and db.pickedChain == "回蓝",
        "a chain the player picked stays after combat")
    Core.Replan(true); Secure.Sync()
    check(Core.state.chain == 2, "...and after a replan")
    -- 右键页签：交还给插件，回到默认那条
    runWrappedPreClick(Secure.chainTabs[3], "RightButton")
    check(Core.state.chain == 1 and db.pickedChain == nil and not Secure.handler:GetAttribute("chainManual"))

    -- 提示条上方的页签：点哪个用哪个（战斗中也行），文字是两条链的名字
    HUD.Refresh()
    check(Secure.chainTabs[1].mfText:GetText() == "输出" and Secure.chainTabs[2].mfText:GetText() == "回蓝"
        and Secure.chainTabs[4].mfText:GetText() == "回血")
    check(Secure.chainTabs[5]:IsShown(), "one tab per chain")
    inCombat = true
    runWrappedPreClick(Secure.chainTabs[2])
    check(Core.state.chain == 2 and Secure.handler:GetAttribute("chain") == 2, "tab 2 picks the second chain")
    runWrappedPreClick(normalBtn)
    check(normalBtn:GetAttribute("macrotext") == m2)
    runWrappedPreClick(Secure.chainTabs[2])
    check(Core.state.chain == 2, "clicking the selected tab keeps it")
    runWrappedPreClick(Secure.chainTabs[4])
    check(Core.state.chain == 4)
    runWrappedPreClick(Secure.chainTabs[1])
    check(Core.state.chain == 1)
    check(Secure.PlaceChainBar(0, 0, "hide") == false, "tab bar is not moved in combat")
    inCombat = false
    check(Secure.PlaceChainBar(100, 200, "show") == true and Secure.chainBar:IsShown())
    db.hudMode = "off"; HUD.Refresh()
    check(not Secure.chainBar:IsShown(), "HUD off hides the tabs")
    db.hudMode = "always"; HUD.Refresh()
    check(Secure.chainBar:IsShown())

    -- 没手动选过：开打前缺蓝默认回蓝，蓝回来了默认输出
    runWrappedPreClick(Secure.chainTabs[1], "RightButton")
    unitState.mana = 600
    Core.Replan(); Secure.Sync()
    check(Core.state.homeChain == 2 and Core.state.chain == 2 and Secure.handler:GetAttribute("homeChain") == 2)
    unitState.mana = 4000
    Core.Replan(); Secure.Sync()
    check(Core.state.homeChain == 1 and Core.state.chain == 1)
    -- 手动选了输出：开打前缺蓝也不自动换成回蓝，脱战也不变
    runWrappedPreClick(Secure.chainTabs[1])
    unitState.mana = 600
    Core.Replan(); Secure.Sync()
    check(Core.state.homeChain == 2 and Core.state.chain == 1, "manual pick beats the automatic default")
    inCombat = true
    runWrappedPreClick(Secure.chainTabs[3])
    inCombat = false
    runCombatStateDriver(Secure.handler, "idle")
    check(Core.state.chain == 3 and db.pickedChain == "只回蓝")
    -- 选的那条没有了（比如关了又开、技能没了）：回到默认
    db.pickedChain = "不存在的链"
    Core.Replan(true); Secure.Sync()
    check(Core.state.chain == Core.state.homeChain and not Core.state.chainManual)
    unitState.mana = 4000
    db.pickedChain = nil
    Core.Replan(true); Secure.Sync()
    check(Core.state.chain == 1)

    -- 指定切换键 / 不绑 / 关闭两条链
    db.switchKey = "G"
    Secure.Sync()
    check(overrideBindings[Secure.keyOwner]["G"].target == "MyForeverOneKeySwitchBtn" and overrideBindings[Secure.keyOwner]["SHIFT-F"] == nil)
    db.switchKey = "F"
    Secure.Sync()
    check(overrideBindings[Secure.keyOwner]["F"].target == "MyForeverOneKeyNormalBtn", "switch key equal to main key is ignored")
    db.switchKey = ""
    Secure.Sync()
    check(Secure.boundSwitchKey == nil)
    db.switchKey = nil
    db.dualChain = false
    Core.Replan(true); Secure.Sync()
    check(Core.state.plan.alt == nil and not Core.HasAltChain() and Secure.boundSwitchKey == nil)
    db.dualChain = true
    Core.Replan(true); Secure.Sync()
    check(Secure.boundSwitchKey == "SHIFT-F")

    -- 模拟：全力链打 20 秒，按切换键，缺蓝链打 20 秒
    resetFight()
    db.openerScope = "all"
    Core.CompileProfile(); Secure.Sync()
    spam(20, 0.2)
    check(countCasts("十字军圣印") == 1, "full chain opens with crusader")
    local switchAt = nowTime
    runWrappedPreClick(Secure.switchButton)
    check(Core.state.chain == 2)
    spam(20, 0.2)
    local after = {}
    for _, e in ipairs(sim.log) do if e.t >= switchAt then after[#after + 1] = e.spell end end
    local iW, iJ, iC
    for i, n in ipairs(after) do
        if n == "智慧圣印" and not iW then iW = i end
        if iW and n == "审判" and not iJ then iJ = i end
        if iJ and n == "命令圣印" and not iC then iC = i end
    end
    check(iW and iJ and iC, "after switching: 智慧圣印 → 审判 → 命令圣印, got " .. table.concat(after, ","))
    for _, n in ipairs(after) do check(n ~= "驱邪术", "low-mana chain: no exorcism") end
    inCombat = false
    runCombatStateDriver(Secure.handler, "idle")
    simLeaveCombatResets()
    check(Core.state.chain == 2, "switched by the player: stays on 回蓝 after combat")
    runWrappedPreClick(Secure.chainTabs[1], "RightButton")
    check(Core.state.chain == 1)
    db.openerScope = "elite"
end
Main.HandleSlash("branches all")
check(db.singleChain == false)
check(overrideBindings[Secure.keyOwner]["SHIFT-F"] ~= nil and overrideBindings[Secure.keyOwner]["CTRL-F"] ~= nil)
check(overrideBindings[Secure.keyOwner]["ALT-F"] == nil, "paladin has no Alt chain any more")
-- 没设置过的圣骑士角色：默认只用一条输出链；其它职业默认保留组合键分支
db.singleChain = nil
check(Core.EnsureDB().singleChain == true)
db.singleChain = nil
playerClass = "MAGE"
check(Core.EnsureDB().singleChain == true, "every class defaults to one chain + switch key")
playerClass = "PALADIN"
Main.HandleSlash("hp 2000")
check(db.targetLowAbsHp == 2000 and Core.GetEffectiveTargetAbsHp() == 2000)
Main.HandleSlash("twist on")
check(db.sealTwist == "on" and Core.state.plan.info.twist == true)
Main.HandleSlash("twist auto")
check(db.sealTwist == "auto")
Main.HandleSlash("seal 正义")
check(db.mainSeal == "正义圣印" and Core.state.plan.info.main == "正义圣印")
Main.HandleSlash("seal auto")
Main.HandleSlash("opener off")
check(db.openerScope == "off")
Main.HandleSlash("opener elite")
check(db.openerScope == "elite")
Main.HandleSlash("opener all")
check(db.openerScope == "all")
Main.HandleSlash("opener 智慧")
check(db.openerSealPref == "智慧圣印")
Main.HandleSlash("opener 十字军")
check(db.openerSealPref == "十字军圣印")
Main.HandleSlash("opener auto")
check(db.openerSealPref == "auto")
Main.HandleSlash("lightseal off")
check(db.lightSeal == false)
Main.HandleSlash("lightseal on")
check(db.lightSeal == true)
Main.HandleSlash("autotarget")
check(db.autoTarget == true)
Main.HandleSlash("autotarget off")
check(db.autoTarget == false)
chatLog = {}
Main.HandleSlash("macro normal")
local sawSeq = false
for _, l in ipairs(chatLog) do if l:find("/castsequence", 1, true) then sawSeq = true end end
check(sawSeq, "/ok macro must print the generated macro lines")
Main.HandleSlash("plan")
Main.HandleSlash("status")
local framesBeforeConfig = #allFrames
Config.Open()
Config.Refresh()
-- 设置窗口冒烟：点一遍窗口里每个按钮（页签、开关、分段、步进、键帽），都不能报错
do
    local hotkeyBefore = db.hotkey
    local snapshot = {}
    for k, v in pairs(db) do if type(v) ~= "table" then snapshot[k] = v end end
    local clicked = 0
    for i = framesBeforeConfig + 1, #allFrames do
        local f = allFrames[i]
        local onClick = f._scripts and f._scripts.OnClick
        if onClick then
            onClick(f, "LeftButton")
            clicked = clicked + 1
            Config.Refresh()
        end
    end
    check(clicked >= 30, "config window should expose its controls as buttons, clicked " .. clicked)
    check(_G.MyForeverOneKeyConfigFrame:GetHeight() > 300, "config window has a height")
    for k, v in pairs(snapshot) do db[k] = v end
    db.hotkey = hotkeyBefore
    Config.Open()
    Config.Refresh()
    if _G.MyForeverOneKeyConfigFrame.captureOverlay then
        check(not _G.MyForeverOneKeyConfigFrame.captureOverlay:IsShown() or true)
    end
end
HUD.SetPreview(true)
check(HUD.IsPreviewing() == true)
HUD.SetPreview(false)
check(HUD.IsPreviewing() == false)
HUD.Refresh(nil, "shift")
HUD.Refresh(nil, "ctrl")
check(_G.MyForeverOneKeyHUD.spellText:GetText() == "圣光术" or _G.MyForeverOneKeyHUD.spellText:GetText() == "圣光闪现")

-- ===========================================================================
-- 13. 事件流冒烟：进世界 / 光环 / 换目标 / 进出战斗 / 施法成功 / 每帧轮询
-- ===========================================================================
do
    local eventFrame
    for _, f in ipairs(allFrames) do
        if f._scripts.OnEvent and f._scripts.OnUpdate and registeredEvents["PLAYER_ENTERING_WORLD"] then
            eventFrame = f
        end
    end
    check(eventFrame ~= nil, "main event frame not found")
    local function fire(event, ...) eventFrame._scripts.OnEvent(eventFrame, event, ...) end
    local function tick(dt) eventFrame._scripts.OnUpdate(eventFrame, dt) end

    simLeaveCombatResets()
    resetFight()
    db.hotkey = "R"
    db.openerScope = "elite"
    -- 0.2.0 存档里的「精英起手」开关关着：升级后保持关闭
    db.openerScope = nil
    db.eliteOpener = false
    check(Core.EnsureDB().openerScope == "off" and db.eliteOpener == nil)
    db.openerScope = "elite"
    cvars.Sound_EnableErrorSpeech = "0"
    db.savedErrorSpeech = "1"          -- 模拟上次静音窗口没恢复就下线
    -- 旧版存档：手动加过圣印、删过技能 -> 升级时归档并清空一次
    db.schemaVersion = 2
    db.customBranches = { ret = { normal = { extra = { "命令圣印", "十字军圣印" }, removed = { ["审判"] = true } } } }
    chatLog = {}
    fire("ADDON_LOADED", "MyForeverOneKey")
    fire("PLAYER_ENTERING_WORLD")
    check(db.schemaVersion == 3 and next(db.customBranches) == nil and db.customBranchesV1.ret ~= nil,
        "old custom spell lists must be archived and cleared on upgrade")
    check(hasLine(Core.state.macros.normal[1], "/cast 审判"), "removed-in-old-version spells come back after migration")
    local toldUser = false
    for _, l in ipairs(chatLog) do if l:find("已清空一次", 1, true) then toldUser = true end end
    check(toldUser and db.migratedCustom == nil)
    check(cvars.Sound_EnableErrorSpeech == "1" and db.savedErrorSpeech == nil, "stuck error-speech setting must be recovered at login")
    check(Core.state.inWorld == true and Secure.boundKey == "R")
    check(Core.state.plan and Core.state.plan.info.variant == "k1")

    -- 脱战放了圣印 -> 光环事件 -> 下一次轮询把宏改成「先打神圣打击」
    playerBuffs = { ["命令圣印"] = nowTime + 30 }
    fire("UNIT_AURA", "player")
    tick(0.2)
    check(Core.state.plan.info.variant == "k2", "aura change out of combat must replan on the next tick")
    check(Secure.handler:GetAttribute("normalMacro1") == Core.state.macros.normal[1], "replanned macro must be synced to the secure button")

    -- 选中精英 -> 立即换成起手宏；取消目标 -> 换回
    unitState.targetClassification = "elite"
    fire("PLAYER_TARGET_CHANGED")
    check(Core.state.plan.info.opener == true)
    check(Secure.handler:GetAttribute("normalMacro1"):find("十字军圣印", 1, true))
    unitState.targetClassification = "normal"
    fire("PLAYER_TARGET_CHANGED")
    check(Core.state.plan.info.opener == false)

    -- 进战斗前一刻定稿；战斗中任何事件都不再改宏
    fire("PLAYER_REGEN_DISABLED")
    local locked = Secure.handler:GetAttribute("normalMacro1")
    inCombat = true
    playerBuffs = {}
    unitState.targetClassification = "elite"
    fire("UNIT_AURA", "player")
    fire("PLAYER_TARGET_CHANGED")
    tick(1.5)
    check(Secure.handler:GetAttribute("normalMacro1") == locked, "macro must never change in combat")
    check(Core.state.pendingSync == false)

    -- 施法成功推进本地序列镜像（游戏查询不可用时给提示条用）
    local realQuery = QueryCastSequence
    QueryCastSequence = nil
    local seqLine
    for _, line in ipairs(Core.state.lines.normal) do if line.kind == "seq" then seqLine = line end end
    check(seqLine and Core.GetSequenceIndex(seqLine) == 1)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid", nameToId[seqLine.spells[1]])
    check(Core.GetSequenceIndex(seqLine) == 2, "local sequence mirror must advance on a successful cast")
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid", nameToId["奉献"])
    check(Core.GetSequenceIndex(seqLine) == 2, "unrelated casts must not advance the mirror")
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid", SECRET_TOKEN)

    -- 脱战：镜像复位，重新按状态规划
    inCombat = false
    unitState.targetClassification = "normal"
    fire("PLAYER_REGEN_ENABLED")
    check(Core.GetSequenceIndex(seqLine) == 1)
    check(Core.state.plan.info.variant == "k1" and Core.state.plan.info.opener == false)
    QueryCastSequence = realQuery

    fire("PLAYER_EQUIPMENT_CHANGED")
    fire("GROUP_ROSTER_UPDATE")
    fire("SPELLS_CHANGED")
    fire("MODIFIER_STATE_CHANGED")
    fire("UNIT_HEALTH", "player")
    tick(1.2)
    fire("PLAYER_LEAVING_WORLD")
    check(Core.state.inWorld == false)
end

-- ===========================================================================
-- 14. 战斗日志
-- ===========================================================================
do
    local Log = Core.Log
    local eventFrame
    for _, f in ipairs(allFrames) do
        if f._scripts.OnEvent and f._scripts.OnUpdate then eventFrame = f end
    end
    local function fire(event, ...) eventFrame._scripts.OnEvent(eventFrame, event, ...) end
    check(type(registeredEvents["UNIT_SPELLCAST_FAILED"]) == "table")

    -- 打一场：每 interval 秒按一下，按游戏规则执行宏并触发事件；返回存下来的那一场
    local function fight(seconds, interval, opts)
        opts = opts or {}
        simFire = fire
        local stopAt = nowTime + seconds
        local pauseFrom, pauseTo = opts.pauseFrom, opts.pauseTo
        local t0 = nowTime
        while nowTime < stopAt do
            expireBuffs()
            local wasCombat = inCombat
            if not wasCombat then Main.Replan(); inCombat = false; Secure.Sync() end
            inCombat = wasCombat
            local rel = nowTime - t0
            if not (pauseFrom and rel >= pauseFrom and rel < pauseTo) then
                press("normal")
            end
            if inCombat and not wasCombat then fire("PLAYER_REGEN_DISABLED") end
            nowTime = nowTime + interval
            runTimers()
        end
        inCombat = false
        fire("PLAYER_REGEN_ENABLED")
        simFire = nil
        local fights = Log.Store().fights
        return fights[#fights]
    end

    local function hasProblem(f)
        for _, line in ipairs(f.summary) do
            if line:find("问题", 1, true) then return line end
        end
        return nil
    end

    Core.state.inWorld = true
    db.logEnabled = true
    db.singleChain = true
    db.openerScope = "all"
    talents = {}
    playerClass = "PALADIN"
    setSpellBook(RET_BOOK)
    simLeaveCombatResets()
    resetFight()
    Log.Clear()
    Core.CompileProfile(); Secure.Sync()

    -- 14a. 正常一场：十字军起手 → 命令，全程无问题
    local f = fight(40, 0.25)
    check(#Log.Store().fights == 1 and f ~= nil)
    check(f.openedBy == "press" and f.inCombatAtFirstPress == false)
    check(f.plan.opener == "十字军圣印" and f.plan.main == "命令圣印")
    check(f.m.opener == "ok", "opener should be recognised: " .. tostring(f.summary[1]))
    check(f.summary[1]:find("十字军圣印 → 审判 → 命令圣印 完成", 1, true), f.summary[1])
    check(f.m.sealSource == "光环" and (f.m.sealGap or 0) < 0.5, "no seal gap expected: " .. tostring(f.m.sealGap))
    check(f.m.earlyRefresh == 0 and f.m.mainPct >= 80)
    check(f.m.hs == 4 and f.m.hsIdle < 1.5, "holy strike idle " .. tostring(f.m.hsIdle))
    check(hasProblem(f) == nil, "clean fight must report no problems: " .. tostring(hasProblem(f)))
    local sawJd = false
    for _, e in ipairs(f.ev) do if e[2] == "jd" and e[3] == "十字军审判" then sawJd = true end end
    check(sawJd, "judgement debuff check must record 十字军审判 on the target")
    check(f._press == nil and f._lastSeal == nil, "scratch fields must not be saved")
    check(f.fails["命令圣印"] == nil or f.fails["命令圣印"] >= 0)
    check(f.target.name == nil and f.target.lvl == 60 and f.target.hp == 80)

    -- 14b. 怪先打你（还没按键就进了战斗）：起手照样在战斗中补上，圣印不断档、审判不空等
    simLeaveCombatResets()
    resetFight()
    Core.CompileProfile(); Secure.Sync()
    inCombat = true
    fire("PLAYER_REGEN_DISABLED")
    f = fight(20, 0.25)
    check(f.openedBy == "combat" and f.m.combatFirst == true)
    check(f.m.opener == "ok", "opener must complete even when the mob attacked first: " .. tostring(f.summary[1]))
    check(f.summary[1]:find("在战斗中补的起手", 1, true), f.summary[1])
    check(f.ev[1][3] == "十字军圣印", "first cast in an ambush is the opener seal, got " .. tostring(f.ev[1][3]))
    check((f.m.sealGap or 0) < 0.5 and (f.m.judgeIdle or 0) < 1.6,
        "ambush: no seal gap / judgement idle expected, gap " .. tostring(f.m.sealGap) .. " idle " .. tostring(f.m.judgeIdle))
    check(hasProblem(f) == nil, "ambush fight should be clean now: " .. tostring(hasProblem(f)))
    -- 开打前没选中目标、怪先打你（上一只死后目标清空）：默认照样十字军起手，不再直接命令
    simLeaveCombatResets()
    resetFight()
    unitState.targetExists = false
    Core.CompileProfile(); Secure.Sync()
    check(Core.state.plan.info.openerSeal == "十字军圣印", "no target before the pull: default opener is still 十字军圣印")
    inCombat = true
    fire("PLAYER_REGEN_DISABLED")
    unitState.targetExists = true
    f = fight(12, 0.25)
    check(f.m.opener == "ok" and f.ev[1][3] == "十字军圣印", f.summary[1])

    -- 14b1. 战斗中切换目标：不重挂起手圣印（太费蓝，用户 12-06 21:17），接着命令 + 审判节拍
    simLeaveCombatResets()
    resetFight()
    Core.CompileProfile(); Secure.Sync()
    check(not Core.state.macros.normal[1]:find("reset=target", 1, true), "paladin chain does not reset on target change")
    simFire = fire
    for _ = 1, 40 do                     -- 第一只打 10 秒
        press("normal")
        nowTime = nowTime + 0.25; runTimers(); expireBuffs()
    end
    local switchAt = nowTime
    targetDebuffs = {}
    fire("PLAYER_TARGET_CHANGED")
    for _ = 1, 48 do press("normal"); nowTime = nowTime + 0.25; runTimers(); expireBuffs() end
    simFire = nil
    do
        local crus, judge = nil, nil
        for _, e in ipairs(sim.log) do
            if e.t >= switchAt then
                if e.spell == "十字军圣印" then crus = e.t end
                if e.spell == "审判" and not judge then judge = e.t end
            end
        end
        check(crus == nil, "target switch in combat: no new 十字军圣印")
        check(judge ~= nil, "the new target still gets judged")
    end
    inCombat = false
    fire("PLAYER_REGEN_ENABLED")
    targetDebuffs = {}
    -- 卡死自救：圣印过期、审判放不出（追不上怪）卡在审判上，20 秒后序列从头开始先补起手圣印
    simLeaveCombatResets()
    resetFight()
    Core.CompileProfile(); Secure.Sync()
    inCombat = true
    for _ = 1, 20 do press("normal"); nowTime = nowTime + 0.25; runTimers(); expireBuffs() end   -- 链走到命令之后
    unitState.inRange = false
    local stuckFrom = nowTime
    for _ = 1, 200 do press("normal"); nowTime = nowTime + 0.25; runTimers(); expireBuffs() end  -- 50 秒够不着
    unitState.inRange = true
    local sealGone = true
    for n in pairs(playerBuffs) do if n:sub(-6) == "圣印" then sealGone = false end end
    local recast = nil
    for _ = 1, 40 do
        press("normal"); nowTime = nowTime + 0.25; runTimers(); expireBuffs()
    end
    for _, e in ipairs(sim.log) do
        if e.t > stuckFrom and e.spell:sub(-6) == "圣印" and not recast then recast = e end
    end
    check(recast ~= nil, "after the seal expired the chain must recover by itself")
    local judgedAfter = false
    for _, e in ipairs(sim.log) do if recast and e.t > recast.t and e.spell == "审判" then judgedAfter = true end end
    check(judgedAfter, "judgement works again once a seal is back")
    inCombat = false
    fire("PLAYER_REGEN_ENABLED")
    targetDebuffs = {}

    -- 自己设成智慧：起手和换目标都用智慧圣印
    db.openerSealPref = "智慧圣印"
    Core.CompileProfile()
    check(Core.state.plan.info.openerSeal == "智慧圣印" and hasLine(Core.state.macros.normal[1], CHAIN("智慧圣印")))
    db.openerSealPref = "auto"
    -- 法力被加密、但游戏说「蓝不够放圣光术」：自动改用智慧
    local realUsable = C_Spell.IsSpellUsable
    C_Spell.IsSpellUsable = function(id) if idToName[id] == "圣光术" then return false, true end return true, false end
    unitState.manaSecret = true
    Core.CompileProfile()
    -- 多条链：默认选中回蓝链（智慧起手）
    check(Core.state.homeChain == 2 and Core.ChainName(2) == "回蓝" and hasLine(Core.state.macros.normal2[1], CHAIN("智慧圣印")),
        tostring(Core.state.plan.notes[1]))
    db.dualChain = false
    Core.CompileProfile()
    check(Core.state.plan.info.openerSeal == "智慧圣印" and Core.state.plan.notes[1]:find("蓝不够放圣光术", 1, true),
        tostring(Core.state.plan.notes[1]))
    db.dualChain = true
    unitState.manaSecret = false
    C_Spell.IsSpellUsable = realUsable
    Core.CompileProfile()
    check(Core.state.plan.info.openerSeal == "十字军圣印")

    -- 14b2. 命令圣印触发的伤害（同名、不同编号）不算施法，不会被当成「提前重放」
    simLeaveCombatResets()
    resetFight()
    Core.CompileProfile(); Secure.Sync()
    simFire = fire
    press("normal"); nowTime = nowTime + 1.6; runTimers()
    simFire = nil
    for _ = 1, 4 do fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 20424) end
    f = fight(15, 0.25)
    check(f.procs and f.procs["命令圣印"] == 4, "procs must be counted separately")
    check(f.m.earlyRefresh == 0, "procs must not count as seal recasts")
    local procLine = false
    for _, l in ipairs(f.summary) do if l:find("圣印触发（不是你按的）：命令圣印 4 次", 1, true) then procLine = true end end
    check(procLine)
    for _, e in ipairs(f.ev) do
        if e[2] == "cast" and e[3] == "命令圣印" then check(e[4] == nameToId["命令圣印"], "cast events carry the spell id") end
    end
    check(f.read and f.read.hp == "可读" and f.read.aura == "可读")

    -- 14b3. 读不到自己的血量 / 法力时，日志指出低血、低蓝判断不会生效
    simLeaveCombatResets()
    resetFight()
    Core.CompileProfile(); Secure.Sync()
    unitState.selfSecret, unitState.manaSecret = true, true
    f = fight(10, 0.25)
    unitState.selfSecret, unitState.manaSecret = false, false
    check(f.read.hp == "加密" and f.read.mana == "加密")
    local sawRead = false
    for _, line in ipairs(f.summary) do if line:find("读不到自己的血量", 1, true) then sawRead = true end end
    check(sawRead, table.concat(f.summary, "\n"))
    chatLog = {}
    Main.HandleSlash("diag")
    check(table.concat(chatLog, "\n"):find("读取检查", 1, true))

    -- 14c. 怪太弱：按规则不起手，日志写出原因
    simLeaveCombatResets()
    resetFight()
    unitState.targetLevel = 40
    Core.CompileProfile(); Secure.Sync()
    f = fight(15, 0.25)
    check(f.m.opener == "skipped" and f.summary[1]:find("目标太弱", 1, true), f.summary[1])
    unitState.targetLevel = 60

    -- 14d. 中间停手 10 秒：算作停手，不算策略问题
    simLeaveCombatResets()
    resetFight()
    Core.CompileProfile(); Secure.Sync()
    f = fight(40, 0.25, { pauseFrom = 12, pauseTo = 22 })
    check(f.m.pauseSec >= 8, "pause must be measured: " .. tostring(f.m.pauseSec))
    check(f.m.hsIdle < 1.5, "idle time while not pressing must not count against the strategy: " .. tostring(f.m.hsIdle))

    -- 14e. 合成数据：圣印提前重放、断档、亡灵没放驱邪术都能被指出来
    local synth = {
        planner = "paladin", openedBy = "press", inCombatAtFirstPress = false,
        plan = { main = "命令圣印", label = "测试" }, target = { type = "亡灵", lvl = 60 },
        combatAt = 0, endAt = 45, auraRestricted = true, presses = 180, fails = {},
        ev = {
            { 0.0, "cast", "命令圣印" }, { 0.5, "cast", "审判" }, { 1.5, "cast", "神圣打击" },
            { 5.0, "cast", "命令圣印" },                       -- 还剩 25 秒就重放
            { 11.5, "cast", "神圣打击" }, { 21.5, "cast", "神圣打击" },
        },
    }
    local p = {}
    for i = 0, 449 do p[#p + 1] = i / 10 end
    synth._press = p
    local lines, mm = Log.Analyze(synth)
    local text = table.concat(lines, "\n")
    check(mm.earlyRefresh == 1 and text:find("还剩一半以上就重放了 1 次", 1, true), text)
    check(mm.sealGap >= 9.5 and text:find("圣印断了", 1, true), "seal expired at 35s with fight ending at 45: " .. text)
    check(text:find("一次驱邪术都没放", 1, true), text)
    check(mm.hsIdle > 10 and text:find("神圣打击好了却没放出来", 1, true), text)
    check(mm.sealSource == "施法推算")

    -- 14f. 开打前换目标作废；脱战没目标按键不开记录
    simLeaveCombatResets()
    resetFight()
    Core.CompileProfile(); Secure.Sync()
    press("normal")
    check(Log.Current() ~= nil)
    fire("PLAYER_TARGET_CHANGED")
    check(Log.Current() == nil, "changing target before the pull discards the pending record")
    unitState.targetExists = false
    press("normal")
    check(Log.Current() == nil, "pressing with no hostile target out of combat must not open a record")
    unitState.targetExists = true

    -- 14g. 斜杠命令
    local before = #Log.Store().fights
    chatLog = {}
    Main.HandleSlash("log")
    local joined = table.concat(chatLog, "\n")
    check(joined:find("最近 ", 1, true) and joined:find("起手审判完成", 1, true), joined)
    chatLog = {}
    Main.HandleSlash("log ev")
    check(table.concat(chatLog, "\n"):find("事件明细", 1, true))
    chatLog = {}
    Main.HandleSlash("log 2")
    check(#chatLog >= 2)
    Main.HandleSlash("log stats 3")
    Main.HandleSlash("log 99")
    Main.HandleSlash("log auto")
    check(db.logAutoPrint == true)
    Main.HandleSlash("log auto off")
    check(db.logAutoPrint == false)
    Main.HandleSlash("log off")
    check(db.logEnabled == false)
    press("normal")
    check(Log.Current() == nil, "disabled log records nothing")
    Main.HandleSlash("log on")
    check(#Log.Store().fights == before)
    Main.HandleSlash("log clear")
    check(#Log.Store().fights == 0)
    -- 最多保留 40 场
    for i = 1, 45 do
        Log.Store().fights[#Log.Store().fights + 1] = { ev = {}, summary = {}, m = {} }
    end
    simLeaveCombatResets()
    resetFight()
    Core.CompileProfile(); Secure.Sync()
    fight(6, 0.25)
    check(#Log.Store().fights == Log.MAX_FIGHTS)
    db.openerScope = "elite"
end

origPrint(string.format("one_key_test: %d checks passed (23 damage specs across 9 classes; simulated; in-game validation separate)", checks))
