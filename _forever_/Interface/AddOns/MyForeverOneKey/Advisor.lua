local _, NS = ...
local Core = NS.Core

local Advisor = {}
NS.Advisor = Advisor

local function safeUnitBool(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, val = pcall(fn, ...)
    if not ok or Core.IsSecret(val) then return nil end
    return val == true or val == 1
end

local function safeUnitNum(fn, ...)
    if type(fn) ~= "function" then return nil, false end
    local ok, val = pcall(fn, ...)
    if not ok then return nil, false end
    if Core.IsSecret(val) then return nil, true end
    return type(val) == "number" and val or nil, false
end

local function now()
    return type(GetTime) == "function" and GetTime() or 0
end

-- 身边正在战斗的敌对姓名板数量（读不到返回 nil）。0.5 秒缓存。
local enemyCache = { at = -1, count = nil }
function Advisor.CountEnemies()
    local t = now()
    if enemyCache.at >= 0 and t - enemyCache.at < 0.5 and t >= enemyCache.at then
        return enemyCache.count
    end
    enemyCache.at = t
    enemyCache.count = nil
    if not (C_NamePlate and type(C_NamePlate.GetNamePlates) == "function") then return nil end
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if not ok or type(plates) ~= "table" then return nil end
    local count = 0
    for _, plate in ipairs(plates) do
        local unit = type(plate) == "table" and (plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)) or nil
        if type(unit) == "string" and not Core.IsSecret(unit) then
            if safeUnitBool(UnitCanAttack, "player", unit)
                and not safeUnitBool(UnitIsDeadOrGhost, unit)
                and safeUnitBool(UnitAffectingCombat, unit) then
                count = count + 1
            end
        end
    end
    enemyCache.count = count
    return count
end

-- Collect current target absolute HP, self HP, and self Mana with strict 1.60.1 secret-value guards.
function Advisor.ReadMetrics()
    local m = {
        hasHostileTarget = false,
        targetHp = nil,
        targetHpMax = nil,
        targetHpPct = nil,
        targetRestricted = false,
        selfHp = nil,
        selfHpMax = nil,
        selfHpPct = nil,
        selfHpRestricted = false,
        mana = nil,
        manaMax = nil,
        manaPct = nil,
        manaRestricted = false,
        anyRestricted = false,
        enemyCount = nil,
    }

    -- Target state
    local exists = safeUnitBool(UnitExists, "target")
    local canAttack = exists and safeUnitBool(UnitCanAttack, "player", "target")
    local isDead = exists and safeUnitBool(UnitIsDeadOrGhost, "target")
    if exists and canAttack and not isDead then
        m.hasHostileTarget = true
        local hp, hpSec = safeUnitNum(UnitHealth, "target")
        local hpMax, maxSec = safeUnitNum(UnitHealthMax, "target")
        m.targetRestricted = hpSec or maxSec
        if hp and hpMax and hpMax > 0 then
            m.targetHp = hp
            m.targetHpMax = hpMax
            m.targetHpPct = (hp / hpMax) * 100
        elseif hp then
            m.targetHp = hp
        end
    end

    -- Self HP
    local shp, shpSec = safeUnitNum(UnitHealth, "player")
    local shpMax, smaxSec = safeUnitNum(UnitHealthMax, "player")
    m.selfHpRestricted = shpSec or smaxSec
    if shp and shpMax and shpMax > 0 then
        m.selfHp = shp
        m.selfHpMax = shpMax
        m.selfHpPct = (shp / shpMax) * 100
    end

    -- Self Mana (powerType 0 = Mana)
    local mp, mpSec = safeUnitNum(UnitPower, "player", 0)
    local mpMax, mpMaxSec = safeUnitNum(UnitPowerMax, "player", 0)
    m.manaRestricted = mpSec or mpMaxSec
    if mp and mpMax and mpMax > 0 then
        m.mana = mp
        m.manaMax = mpMax
        m.manaPct = (mp / mpMax) * 100
    end

    if Core.InCombat() then
        m.enemyCount = Advisor.CountEnemies()
    end

    m.anyRestricted = m.targetRestricted or m.selfHpRestricted or m.manaRestricted
    return m
end

-- 宏条件现在是否成立。能问游戏就问游戏（和按键时的判断完全一致）。
local function evalCond(cond)
    if type(cond) ~= "string" or cond == "" then return true end
    if type(SecureCmdOptionParse) == "function" then
        local ok, res = pcall(SecureCmdOptionParse, cond .. " x")
        if ok then return res ~= nil end
    end
    if cond == "[combat]" then return Core.InCombat() end
    if cond == "[nocombat]" then return not Core.InCombat() end
    return true
end
Advisor.EvalCond = evalCond

-- 只能打某些怪的技能：游戏的「能不能用」不看目标类型，预测时自己过滤，免得对人形怪提示驱邪术
local UNDEAD_ONLY = { ["驱邪术"] = true, ["神圣愤怒"] = true }
local UNDEAD_TYPES = { ["亡灵"] = true, ["恶魔"] = true, Undead = true, Demon = true }
local function targetAllows(name)
    if not UNDEAD_ONLY[name] then return true end
    if type(UnitCreatureType) ~= "function" then return true end
    local ok, ct = pcall(UnitCreatureType, "target")
    ct = ok and Core.SafeString(ct) or nil
    if not ct then return true end
    return UNDEAD_TYPES[ct] == true
end

local function isCastable(entry)
    if not entry then return false end
    if not targetAllows(entry.spell) then return false end
    if not Core.IsSpellReady(entry.spellID) then return false end
    if Core.IsSpellUsable(entry.spellID) == false then return false end
    return true
end

-- 优先级分支：按宏的逐行顺序预测「现在按下去最可能放出哪一招」。
-- 返回 primary(entry), queue(entries), ready(bool)
function Advisor.PredictPriority(branch)
    local st = Core.state
    local lines = st.lines and st.lines[Core.ChainKey(branch)]
    local known = st.knownSpells or {}
    if not lines then return nil, {}, false end

    local candidates, seen = {}, {}
    local function candidate(name)
        if name and known[name] and not seen[name] then
            seen[name] = true
            local e = known[name]
            candidates[#candidates + 1] = { spell = name, spellID = e.spellID, icon = e.icon }
        end
    end

    for _, line in ipairs(lines) do
        if line.kind == "stop" then
            if evalCond(line.cond) then break end
        elseif line.kind == "cast" then
            if evalCond(line.cond) then candidate(line.spell) end
        elseif line.kind == "seq" then
            if evalCond(line.cond) then
                candidate(line.spells[Core.GetSequenceIndex(line)])
            end
        end
    end
    if #candidates == 0 then return nil, {}, false end

    local ready, waiting = {}, {}
    for _, c in ipairs(candidates) do
        if isCastable(c) then ready[#ready + 1] = c
        elseif targetAllows(c.spell) then waiting[#waiting + 1] = c end
    end
    if #ready == 0 and #waiting == 0 then return candidates[1], { candidates[1] }, false end
    local queue = {}
    for _, c in ipairs(ready) do queue[#queue + 1] = c end
    for _, c in ipairs(waiting) do queue[#queue + 1] = c end
    while #queue > 3 do queue[#queue] = nil end
    return queue[1], queue, #ready > 0
end

-- Pick the best ready spell in a「一按一招」branch (current step if ready, else first ready spell).
local function pickStepSpell(branch)
    local list = Core.state.compiled[branch] or {}
    local n = #list
    if n == 0 then return nil, 1 end

    local cur = Core.state.steps[branch] or 1
    if cur < 1 or cur > n then cur = 1 end

    if Core.IsSpellReady(list[cur].spellID) then
        return list[cur], cur
    end
    for i = 1, n do
        if Core.IsSpellReady(list[i].spellID) then
            return list[i], i
        end
    end
    return list[cur], cur
end

local function isStepBranch(branch)
    return Core.state.modes and Core.state.modes[branch] == "steps"
end

local function buildQueuePreview(branch, startIdx, maxItems)
    local list = Core.state.compiled[branch] or {}
    local n = #list
    local out = {}
    if n == 0 then return out end
    local count = math.min(maxItems or 3, n)
    for offset = 0, count - 1 do
        local idx = ((startIdx - 1 + offset) % n) + 1
        out[#out + 1] = list[idx]
    end
    return out
end

-- 分支里是否有现在就能放的技能
local function branchHasReady(branch)
    if isStepBranch(branch) then
        for _, e in ipairs(Core.state.compiled[branch] or {}) do
            if Core.IsSpellReady(e.spellID) then return true end
        end
        return false
    end
    local _, _, ready = Advisor.PredictPriority(branch)
    return ready
end

local function branchPrimary(branch)
    if isStepBranch(branch) then
        local spell, idx = pickStepSpell(branch)
        return spell, idx, buildQueuePreview(branch, idx, 3)
    end
    local primary, queue = Advisor.PredictPriority(branch)
    return primary, 1, queue
end

-- Detect which modifier branch the player is currently holding (Shift / Ctrl / Alt).
function Advisor.GetHeldBranch()
    local db = Core.EnsureDB()
    local parsed = Core.ParseHotkey(db.hotkey)
    if not Core.ModBranchesEnabled(parsed) then
        return "normal"
    end
    local compiled = Core.state.compiled
    if type(IsControlKeyDown) == "function" and IsControlKeyDown() and #(compiled.ctrl or {}) > 0 then
        return "ctrl"
    end
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() and #(compiled.shift or {}) > 0 then
        return "shift"
    end
    if type(IsAltKeyDown) == "function" and IsAltKeyDown() and #(compiled.alt or {}) > 0 then
        return "alt"
    end
    return "normal"
end

-- 现在按下该分支的键会放什么：
--   「一按一招」分支：和安全按钮里的步数一一对应；
--   优先级分支：按宏的逐行顺序 + 冷却 + 序列进度预测。
function Advisor.GetNextCast(branch)
    branch = branch or Advisor.GetHeldBranch()
    local keyLabel = Core.FormatBranchKey(Core.EnsureDB().hotkey, branch)
    local list = Core.state.compiled[Core.ChainKey(branch)] or {}
    local n = #list
    if n == 0 then
        return { branch = branch, spell = nil, stepIndex = 1, total = 0, keyLabel = keyLabel, queue = {}, mode = "none" }
    end
    if isStepBranch(branch) then
        local cur = Core.state.steps[branch] or 1
        if cur < 1 or cur > n then cur = 1 end
        return {
            branch = branch, mode = "steps",
            spell = list[cur], stepIndex = cur, total = n,
            keyLabel = keyLabel, queue = buildQueuePreview(branch, cur, 3),
        }
    end
    local primary, queue, ready = Advisor.PredictPriority(branch)
    return {
        branch = branch, mode = "priority",
        spell = primary or list[1], stepIndex = 1, total = n, ready = ready,
        keyLabel = keyLabel, queue = (#queue > 0) and queue or { list[1] },
    }
end

-- 圣骑士战斗中：圣印是否还在（0.5 秒缓存；读不到返回 nil）
local sealCache = { at = -1, value = nil }
local function paladinSealActive()
    local t = now()
    if sealCache.at >= 0 and t - sealCache.at < 0.5 and t >= sealCache.at then
        return sealCache.value
    end
    sealCache.at = t
    sealCache.value = nil
    local buffs, restricted = Core.ReadAuras("player", "HELPFUL")
    if restricted then return nil end
    local name = NS.Paladin and NS.Paladin.FindSeal and NS.Paladin.FindSeal(buffs) or nil
    sealCache.value = name or false
    return sealCache.value
end

-- 这个技能现在是不是因为蓝不够放不出（读不到返回 nil）
local function noManaFor(name)
    local entry = Core.state.knownSpells and Core.state.knownSpells[name]
    if not entry or type(entry.spellID) ~= "number" then return nil end
    if C_Spell and type(C_Spell.IsSpellUsable) == "function" then
        local ok, _, noMana = pcall(C_Spell.IsSpellUsable, entry.spellID)
        if ok and type(noMana) == "boolean" and not Core.IsSecret(noMana) then return noMana end
    elseif type(IsUsableSpell) == "function" then
        local ok, _, noMana = pcall(IsUsableSpell, entry.spellID)
        if ok and not Core.IsSecret(noMana) and noMana ~= nil then return noMana == true or noMana == 1 end
    end
    return nil
end
Advisor.NoManaFor = noManaFor

-- 多条链：战斗中蓝不够时提示切到回蓝链（再不够切只回蓝）；已经不在默认那条时提示当前是哪条
local function chainNotice(m)
    local plan = Core.state.plan
    if not (plan and Core.HasAltChain()) then return nil end
    local sk = Core.GetSwitchKey()
    local keyText = sk and sk.display or "切换键"
    local cur = Core.state.chain or 1
    local curInfo = Core.ChainInfo(cur) or {}

    -- 找回蓝类的链（kind = "low"），按顺序：回蓝、只回蓝
    local lows = {}
    for i = 1, Core.ChainCount() do
        local c = Core.ChainInfo(i)
        if c and c.kind == "low" then lows[#lows + 1] = i end
    end
    if Core.InCombat() and #lows > 0 then
        local line = Core.EnsureDB().selfLowManaPct or 25
        local target
        if curInfo.kind ~= "low" then
            local low
            if plan.info and plan.info.variant == "generic" then
                local probe = plan.info.icons and plan.info.icons[1]
                low = (m and m.manaPct ~= nil and m.manaPct <= line) or (probe and noManaFor(probe) == true)
            else
                low = (m and m.manaPct ~= nil and m.manaPct <= line) or noManaFor("圣光术") == true
            end
            if low then target = lows[1] end
        elseif cur == lows[1] and lows[2] then
            local veryLow = (m and m.manaPct ~= nil and m.manaPct <= line / 2)
                or noManaFor("命令圣印") == true or noManaFor("神圣打击") == true
            if veryLow then target = lows[2] end
        end
        if target then
            return { text = string.format("蓝不够了：点「%s」或按 %s", Core.ChainName(target) or "回蓝", keyText), tone = "warning" }
        end
    end
    if cur ~= 1 then
        return { text = string.format("%s链 · 点「%s」或按 %s 换回", Core.ChainName(cur) or "", Core.ChainName(1) or "输出", keyText), tone = "info" }
    end
    return nil
end
Advisor.ChainNotice = chainNotice

local function planNotice(spec, m)
    local plan = Core.state.plan
    if not plan then return nil end
    if spec and spec.planner == "paladin" and Core.InCombat() and plan.info and plan.info.main then
        if paladinSealActive() == false then
            return { text = "圣印断了：继续按，下一次" .. (plan.info.clock or "攻击") .. "后自动补上", tone = "warning" }
        end
        return chainNotice(m)
    end
    local cn = chainNotice(m)
    if cn then return cn end
    if not Core.InCombat() and (plan.hud or (plan.notes and plan.notes[1])) then
        return { text = plan.hud or plan.notes[1], tone = "info" }
    end
    return nil
end

-- Evaluate current state and return both:
--   * nextCast : what pressing the hotkey RIGHT NOW will cast (tracks held Shift/Ctrl/Alt)
--   * branch/spell/reason/tone : situational recommendation (self HP, target HP, mana, enemy count)
function Advisor.Evaluate(metricsOverride, heldBranchOverride)
    local db = Core.EnsureDB()
    local cp = Core.state.classProfile
    local spec = Core.state.activeSpec
    local m = metricsOverride or Advisor.ReadMetrics()

    local heldBranch = heldBranchOverride or Advisor.GetHeldBranch()
    local nextCast = Advisor.GetNextCast(heldBranch)

    if not cp or not spec then
        return {
            branch = "normal",
            spell = nil,
            reason = "等待读取职业与天赋",
            tone = "muted",
            keyLabel = Core.FormatBranchKey(db.hotkey, "normal"),
            queue = {},
            nextCast = nextCast,
            metrics = m,
        }
    end

    local compiled = Core.state.compiled
    local parsed = Core.ParseHotkey(db.hotkey)
    local modSupported = Core.ModBranchesEnabled(parsed)
    local specUsesMana = (spec.usesMana ~= nil) and spec.usesMana or (cp.usesMana == true)
    local absLimit = Core.GetEffectiveTargetAbsHp()
    local pctLimit = db.targetExecutePct or spec.executePct or 20
    local roles = spec.roles or {}
    local shiftRole = roles.shift or "execute"
    local ctrlRole = roles.ctrl or "survive"
    local altRole = roles.alt or "mana"

    local chosenBranch = "normal"
    local reason = nil
    local tone = "accent"

    local function has(branch) return #(compiled[branch] or {}) > 0 end

    -- 0. 危急：Alt 是保命无敌的职业，血量跌到保命线的六成以下直接提示
    local critical = math.max(15, math.floor((db.selfLowHpPct or 35) * 0.6))
    if modSupported and altRole == "emergency" and m.selfHpPct ~= nil and m.selfHpPct <= critical
        and has("alt") and branchHasReady("alt") then
        chosenBranch = "alt"
        reason = string.format("自身血量 %d%% · 危急，开%s", math.floor(m.selfHpPct + 0.5), spec.altLabel or "无敌")
        tone = "danger"

    -- 1. Self survival priority (Ctrl + Key)
    elseif modSupported and m.selfHpPct ~= nil and m.selfHpPct <= db.selfLowHpPct and has("ctrl") then
        chosenBranch = "ctrl"
        reason = string.format("自身血量 %d%% (%d HP) · 优先%s",
            math.floor(m.selfHpPct + 0.5), math.floor(m.selfHp or 0),
            ctrlRole == "heal" and "自疗" or "保命/自疗")
        tone = "danger"

    -- 2a. 群怪：Shift 是 AOE 的职业，身边 3 个以上敌人时提示
    elseif modSupported and shiftRole == "aoe" then
        if m.enemyCount ~= nil and m.enemyCount >= 3 and has("shift")
            and not (specUsesMana and m.manaPct ~= nil and m.manaPct <= db.selfLowManaPct) then
            chosenBranch = "shift"
            reason = string.format("身边 %d 个敌人 · 切%s", m.enemyCount, spec.shiftLabel or "群怪")
            tone = "warning"
        end

    -- 2b. Target low absolute HP (checked FIRST) or execute percentage
    elseif modSupported and m.hasHostileTarget and m.targetHp ~= nil then
        local lowAbs = (m.targetHp <= absLimit)
        local lowPct = (m.targetHpPct ~= nil and m.targetHpPct <= pctLimit)

        if lowAbs and cp.wandConserve and specUsesMana and altRole == "mana"
            and m.manaPct ~= nil and m.manaPct <= (db.selfLowManaPct + 15)
            and has("alt") then
            chosenBranch = "alt"
            reason = string.format("目标仅剩 %d HP · 蓝量 %d%%，省蓝/魔杖收尾",
                math.floor(m.targetHp), math.floor(m.manaPct + 0.5))
            tone = "info"
        elseif (lowAbs or lowPct) and has("shift") then
            chosenBranch = "shift"
            if lowAbs then
                reason = string.format("目标血量 %d HP (≤%d) · 切%s",
                    math.floor(m.targetHp), absLimit, spec.shiftLabel or "斩杀/收尾")
            else
                reason = string.format("目标血量 %d%% (%d HP) · 切%s",
                    math.floor(m.targetHpPct + 0.5), math.floor(m.targetHp), spec.shiftLabel or "斩杀/收尾")
            end
            tone = "warning"
        end
    end

    -- 3. Self low mana conservation / recovery (Alt + Key)
    if chosenBranch == "normal" and modSupported and specUsesMana and altRole == "mana"
        and m.manaPct ~= nil and m.manaPct <= db.selfLowManaPct
        and has("alt") then
        chosenBranch = "alt"
        reason = string.format("蓝量偏低 %d%% (%d) · 切%s",
            math.floor(m.manaPct + 0.5), math.floor(m.mana or 0), spec.altLabel or "回蓝/控蓝")
        tone = "info"
    end

    -- 4. Default core rotation (Normal single key)
    local primary, stepIdx, queue = branchPrimary(chosenBranch)
    if not reason then
        local plan = Core.state.plan
        local head = (plan and plan.label) or "主力循环"
        if isStepBranch("normal") then
            head = string.format("%s (%d/%d)", head, stepIdx, math.max(1, #(compiled.normal or {})))
        end
        if m.hasHostileTarget and m.targetHp ~= nil then
            reason = string.format("%s · 目标 %d HP", head, math.floor(m.targetHp))
        elseif m.targetRestricted and Core.InCombat() then
            reason = head .. " · 战斗数值受限"
        else
            reason = string.format("%s%s · %s", spec.name, cp.label, head)
        end
    end

    return {
        branch = chosenBranch,
        spell = primary,
        stepIndex = stepIdx,
        reason = reason,
        tone = tone,
        keyLabel = Core.FormatBranchKey(db.hotkey, chosenBranch),
        queue = queue or {},
        nextCast = nextCast,
        metrics = m,
        notice = (chosenBranch == "normal") and planNotice(spec, m) or nil,
    }
end
