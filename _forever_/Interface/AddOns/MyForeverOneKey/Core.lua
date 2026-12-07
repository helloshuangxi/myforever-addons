local addonName, NS = ...
local Profiles = NS.Profiles
local S = _G.MyForeverStyle

local Core = {}
NS.Core = Core
NS.addonName = addonName or "MyForeverOneKey"

Core.BRANCH_ORDER = { "normal", "shift", "ctrl", "alt" }

Core.DEFAULTS = {
    enabled = true,
    hotkey = "R",            -- Single bare key (e.g. "R", "F", "Q", "BUTTON4"); automatically drives Normal/Shift/Ctrl/Alt branches
    specId = "auto",         -- "auto" or explicit spec id from Profiles
    hudMode = "always",      -- "always" (always show next-cast spell icon) | "combat" (combat/target only) | "off"
    hudLocked = false,
    hudPoint = { "CENTER", "CENTER", 0, -115 },
    targetLowAbsHp = 0,      -- 0 = auto-scale by player level (e.g. 60级默认 1500 HP); >0 = explicit absolute HP threshold
    targetExecutePct = 20,   -- % execute threshold paired with absolute HP priority
    selfLowHpPct = 35,       -- % self HP threshold to recommend Ctrl (Survival/Heal)
    selfLowManaPct = 25,     -- % self Mana threshold to recommend Alt (Conserve/Recover)
    announced = false,
    -- v0.2 状态判断开关
    sealTwist = "auto",      -- 圣印舞：auto（点了解封之怒且蓝量够才切）/ on / off
    mainSeal = "auto",       -- 惩戒主圣印：auto / 命令圣印 / 正义圣印
    openerScope = "all",     -- 起手十字军审判：all（所有血量不低的怪）/ elite（只对精英首领）/ off
    openerSealPref = "auto", -- 起手用哪个圣印：auto（十字军；蓝不够放圣光术时智慧）/ 十字军圣印 / 智慧圣印
    lightSeal = true,        -- 开打前自己血量低于保命线：起手改用光明圣印 → 审判
    manaSeal = true,         -- 开打前蓝量低于控蓝线：起手改用智慧圣印 → 审判
    autoTarget = false,      -- 没有可攻击目标时自动选最近的敌人
    quietErrors = true,      -- 连按时屏蔽「技能还没准备好」之类的红字与语音
    preBuff = false,         -- 脱战且身上没有祝福时，先补一个祝福
    logEnabled = true,       -- 战斗日志（/ok log）
    logAutoPrint = false,    -- 每场打完自动在聊天框打印问题
    -- singleChain：只用一条输出链（只绑主键，不占 Shift/Ctrl/Alt）。未设置时圣骑士默认开。
    dualChain = true,        -- 每场两条链（输出 / 回蓝），切换键在两条之间来回切
    -- switchKey：nil = 自动（Shift + 主键，组合键分支关着时）；"" = 不绑；其它 = 指定的键
}

Core.state = {
    classFile = nil,
    classProfile = nil,
    activeSpec = nil,
    knownSpells = {},        -- [spellName] = { spellID = ..., icon = ... }
    compiled = {             -- [branch] = { { spell = ..., macro = ..., spellID = ..., icon = ... }, ... }
        normal = {},
        shift = {},
        ctrl = {},
        alt = {},
    },
    chain = 1,               -- 现在用第几条链（页签 / 切换键切换，脱战回到默认那条）
    chains = { { key = "normal" } },
    homeChain = 1,
    steps = {
        normal = 1,
        shift = 1,
        ctrl = 1,
        alt = 1,
    },
    macros = { normal = {}, shift = {}, ctrl = {}, alt = {} },  -- [branch] = { 宏文本, ... }
    lines = {},              -- [branch] = 优先级分支的逐行结构（供提示条预测下一招）
    modes = {},              -- [branch] = "priority" | "steps"
    truncated = {},          -- [branch] = 因宏长度上限被舍弃的技能
    plan = nil,              -- 规划器给出的当前方案 { key, label, notes, info }
    planKey = nil,
    talents = {},
    passives = {},
    seqMirror = {},
    seqEpoch = 900,
    lastCastSpell = nil,
    lastCastTime = 0,
    pendingSync = false,
    inWorld = false,
}

local MODIFIER_ALIASES = {
    LALT = "ALT", RALT = "ALT", ALT = "ALT",
    LCTRL = "CTRL", RCTRL = "CTRL", CTRL = "CTRL",
    LSHIFT = "SHIFT", RSHIFT = "SHIFT", SHIFT = "SHIFT",
}

local KEY_DISPLAY_NAMES = {
    ALT = "Alt",
    CTRL = "Ctrl",
    SHIFT = "Shift",
    BUTTON3 = "鼠标中键",
    BUTTON4 = "鼠标侧键 4",
    BUTTON5 = "鼠标侧键 5",
    SPACE = "空格",
    TAB = "Tab",
    BACKSPACE = "退格",
    ENTER = "回车",
    CAPSLOCK = "CapsLock",
    UP = "↑",
    DOWN = "↓",
    LEFT = "←",
    RIGHT = "→",
}

local FORBIDDEN_KEYS = {
    ESCAPE = true,
    BUTTON1 = true,
    BUTTON2 = true,
    LEFTBUTTON = true,
    RIGHTBUTTON = true,
    MOUSEWHEELUP = true,
    MOUSEWHEELDOWN = true,
    UNKNOWN = true,
    PRINTSCREEN = true,
    LMETA = true,
    RMETA = true,
    META = true,
}

function Core.InCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

function Core.IsSecret(value)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if ok and secret then return true end
    end
    return false
end

function Core.SafeString(value)
    return not Core.IsSecret(value) and type(value) == "string" and value ~= "" and value or nil
end

function Core.SafeNumber(value)
    return not Core.IsSecret(value) and type(value) == "number" and value == value and value or nil
end

function Core.Print(msg)
    local prefix = (S and S.Prefix and S.Prefix("一键输出")) or "|cff7c93ff我的无限 · 一键输出|r"
    if type(print) == "function" then
        print(prefix .. "：" .. tostring(msg))
    end
end

local function copyPoint(src)
    if type(src) == "table" and type(src[1]) == "string" and type(src[2]) == "string"
        and type(src[3]) == "number" and type(src[4]) == "number" then
        return { src[1], src[2], src[3], src[4] }
    end
    return { "CENTER", "CENTER", 0, -115 }
end

function Core.EnsureDB()
    if type(MyForeverOneKeyDB) ~= "table" then
        MyForeverOneKeyDB = {}
    end
    local db = MyForeverOneKeyDB
    if db.enabled == nil then db.enabled = Core.DEFAULTS.enabled end
    if db.hotkey == nil then db.hotkey = Core.DEFAULTS.hotkey end
    if type(db.specId) ~= "string" or db.specId == "" then db.specId = Core.DEFAULTS.specId end
    if db.hudMode ~= "auto" and db.hudMode ~= "combat" and db.hudMode ~= "always" and db.hudMode ~= "off" then
        db.hudMode = Core.DEFAULTS.hudMode
    end
    -- Migrate v1 default ("combat") -> "always" once so players who loaded v0.1.0 see the next-cast icon immediately.
    if (tonumber(db.schemaVersion) or 0) < 2 then
        if db.hudMode == "combat" or db.hudMode == "auto" then
            db.hudMode = "always"
        end
        db.schemaVersion = 2
    end
    if db.hudMode == "auto" then db.hudMode = "always" end
    if db.hudLocked == nil then db.hudLocked = Core.DEFAULTS.hudLocked end
    db.hudPoint = copyPoint(db.hudPoint)
    if type(db.targetLowAbsHp) ~= "number" or db.targetLowAbsHp < 0 then
        db.targetLowAbsHp = Core.DEFAULTS.targetLowAbsHp
    end
    if type(db.targetExecutePct) ~= "number" or db.targetExecutePct < 5 or db.targetExecutePct > 60 then
        db.targetExecutePct = Core.DEFAULTS.targetExecutePct
    end
    if type(db.selfLowHpPct) ~= "number" or db.selfLowHpPct < 10 or db.selfLowHpPct > 80 then
        db.selfLowHpPct = Core.DEFAULTS.selfLowHpPct
    end
    if type(db.selfLowManaPct) ~= "number" or db.selfLowManaPct < 5 or db.selfLowManaPct > 70 then
        db.selfLowManaPct = Core.DEFAULTS.selfLowManaPct
    end
    if type(db.customBranches) ~= "table" then db.customBranches = {} end
    -- 0.5 起所有职业默认一条主键 + 一个切换键（Shift + 主键）；想要 Shift/Ctrl/Alt 分支在设置里打开
    if type(db.singleChain) ~= "boolean" then db.singleChain = true end
    -- v3：主力/Shift 从「轮转」改成「优先级宏」，旧版手动增删的技能含义变了
    -- （旧版加进去的圣印在新版会变成每次都放），所以归档后清空一次。
    if (tonumber(db.schemaVersion) or 0) < 3 then
        if next(db.customBranches) ~= nil then
            db.customBranchesV1 = db.customBranches
            db.customBranches = {}
            db.migratedCustom = true
        end
        db.schemaVersion = 3
    end
    if db.announced == nil then db.announced = false end
    if db.sealTwist ~= "auto" and db.sealTwist ~= "on" and db.sealTwist ~= "off" then
        db.sealTwist = Core.DEFAULTS.sealTwist
    end
    if type(db.mainSeal) ~= "string" or db.mainSeal == "" then db.mainSeal = Core.DEFAULTS.mainSeal end
    if db.openerScope ~= "all" and db.openerScope ~= "elite" and db.openerScope ~= "off" then
        -- 0.2.0 的「精英起手」开关：关着的保持关，其余用新默认（所有怪）
        db.openerScope = (db.eliteOpener == false) and "off" or Core.DEFAULTS.openerScope
    end
    db.eliteOpener = nil
    if db.openerSealPref ~= "auto" and db.openerSealPref ~= "十字军圣印" and db.openerSealPref ~= "智慧圣印" then
        db.openerSealPref = Core.DEFAULTS.openerSealPref
    end
    for _, key in ipairs({ "lightSeal", "manaSeal", "autoTarget", "quietErrors", "preBuff", "logEnabled", "logAutoPrint" }) do
        if type(db[key]) ~= "boolean" then db[key] = Core.DEFAULTS[key] end
    end
    return db
end

-- Parse a single hotkey for OneKey.
-- Bare keys (e.g. "R", "F", "BUTTON4", "1") enable all 4 branches (Normal / Shift / Ctrl / Alt).
-- Pure modifiers alone cannot be cast keys and are rejected.
function Core.ParseHotkey(raw)
    if type(raw) ~= "string" then return nil end
    local trimmed = raw:gsub("^%s+", ""):gsub("%s+$", ""):upper()
    if trimmed == "" then return nil end

    local hasAlt, hasCtrl, hasShift = false, false, false
    local baseKey = nil

    local tokens = {}
    local pos, len = 1, #trimmed
    while pos <= len do
        local dash = trimmed:find("-", pos, true)
        if not dash then
            tokens[#tokens + 1] = trimmed:sub(pos)
            break
        elseif dash == len then
            if dash > pos then tokens[#tokens + 1] = trimmed:sub(pos, dash - 1) end
            tokens[#tokens + 1] = "-"
            break
        elseif dash == pos then
            tokens[#tokens + 1] = "-"
            pos = dash + 1
        else
            tokens[#tokens + 1] = trimmed:sub(pos, dash - 1)
            pos = dash + 1
        end
    end

    for _, tok in ipairs(tokens) do
        local mod = MODIFIER_ALIASES[tok]
        if mod == "ALT" then hasAlt = true
        elseif mod == "CTRL" then hasCtrl = true
        elseif mod == "SHIFT" then hasShift = true
        else
            if tok == "MIDDLEBUTTON" then tok = "BUTTON3" end
            if FORBIDDEN_KEYS[tok] or baseKey ~= nil then
                return nil
            end
            baseKey = tok
        end
    end

    if not baseKey then
        return nil
    end

    local mods = {}
    if hasAlt then mods[#mods + 1] = "ALT" end
    if hasCtrl then mods[#mods + 1] = "CTRL" end
    if hasShift then mods[#mods + 1] = "SHIFT" end

    local modString = table.concat(mods, "-")
    local canonical = modString ~= "" and (modString .. "-" .. baseKey) or baseKey

    local displayParts = {}
    for _, m in ipairs(mods) do
        displayParts[#displayParts + 1] = KEY_DISPLAY_NAMES[m] or m
    end
    displayParts[#displayParts + 1] = KEY_DISPLAY_NAMES[baseKey] or baseKey

    return {
        raw = canonical,
        baseKey = baseKey,
        modifiers = modString,
        supportsModBranches = (modString == ""),
        display = table.concat(displayParts, " + "),
    }
end

-- 两条链之间的切换键。nil（默认）= Shift + 主键（只在组合键分支关着、主键是单个裸键时）；
-- "" = 不绑；其它 = 玩家指定的键（和主键相同时不绑）。
function Core.GetSwitchKey()
    local db = Core.EnsureDB()
    local main = Core.ParseHotkey(db.hotkey)
    if db.switchKey == "" then return nil end
    if db.switchKey == nil then
        if main and main.supportsModBranches and not Core.ModBranchesEnabled(main) then
            return Core.ParseHotkey("SHIFT-" .. main.baseKey), true
        end
        return nil
    end
    local parsed = Core.ParseHotkey(db.switchKey)
    if parsed and main and parsed.raw == main.raw then return nil end
    if parsed and main and Core.ModBranchesEnabled(main) then
        for _, m in ipairs({ "SHIFT-", "CTRL-", "ALT-" }) do
            if parsed.raw == m .. main.baseKey then return nil end
        end
    end
    return parsed
end

-- 链：1 = 输出（主链），2.. = 回蓝 / 只回蓝 / 回血 / 群怪 / 爆发…（每套天赋不同，最多 MAX_CHAINS 条）
Core.MAX_CHAINS = 5

function Core.ChainCount()
    return Core.state.chains and #Core.state.chains or 1
end

function Core.HasAltChain()
    return Core.ChainCount() > 1
end

function Core.ChainKey(branch)
    if branch ~= "normal" then return branch end
    local c = Core.state.chains and Core.state.chains[Core.state.chain or 1]
    return c and c.key or "normal"
end

function Core.ChainName(index)
    local c = Core.state.chains and Core.state.chains[index or Core.state.chain or 1]
    if c and c.name then return c.name end
    local plan = Core.state.plan
    if (index or Core.state.chain or 1) == 1 and plan then return plan.name end
    return nil
end

function Core.ChainInfo(index)
    return Core.state.chains and Core.state.chains[index or Core.state.chain or 1]
end

-- Shift / Ctrl / Alt 分支现在是否启用：快捷键是单个裸键，且没有选「只用一条输出链」
function Core.ModBranchesEnabled(parsed)
    local db = Core.EnsureDB()
    parsed = parsed or Core.ParseHotkey(db.hotkey)
    return parsed ~= nil and parsed.supportsModBranches == true and db.singleChain ~= true
end

function Core.FormatHotkey(raw)
    local parsed = Core.ParseHotkey(raw)
    return parsed and parsed.display or "未设置"
end

function Core.FormatBranchKey(raw, branch)
    local parsed = Core.ParseHotkey(raw)
    if not parsed then return "未设快捷键" end
    if branch == "normal" or not parsed.supportsModBranches then
        return parsed.display
    elseif branch == "shift" then
        return "Shift + " .. parsed.display
    elseif branch == "ctrl" then
        return "Ctrl + " .. parsed.display
    elseif branch == "alt" then
        return "Alt + " .. parsed.display
    end
    return parsed.display
end

function Core.GetPlayerLevel()
    if type(UnitLevel) == "function" then
        local lvl = Core.SafeNumber(UnitLevel("player"))
        if lvl and lvl > 0 then return lvl end
    end
    return 60
end

-- Auto-scaled default absolute target HP threshold when user leaves targetLowAbsHp == 0.
-- Scales sensibly from level 1 (~90 HP) up to level 60 (~1500 HP).
function Core.GetEffectiveTargetAbsHp()
    local db = Core.EnsureDB()
    if db.targetLowAbsHp and db.targetLowAbsHp > 0 then
        return db.targetLowAbsHp
    end
    local lvl = Core.GetPlayerLevel()
    return math.floor(60 + lvl * lvl * 0.40)
end

local function spellIconFor(spellID)
    if type(spellID) == "number" then
        if C_Spell and type(C_Spell.GetSpellTexture) == "function" then
            local ok, tex = pcall(C_Spell.GetSpellTexture, spellID)
            if ok and tex then return tex end
        end
        if type(GetSpellTexture) == "function" then
            local ok, tex = pcall(GetSpellTexture, spellID)
            if ok and tex then return tex end
        end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function spellNameFor(spellID)
    if type(spellID) ~= "number" then return nil end
    if C_Spell and type(C_Spell.GetSpellName) == "function" then
        local ok, name = pcall(C_Spell.GetSpellName, spellID)
        if ok then return Core.SafeString(name) end
    end
    if type(GetSpellInfo) == "function" then
        local ok, name = pcall(GetSpellInfo, spellID)
        if ok then return Core.SafeString(name) end
    end
    return nil
end

-- Scan all active player spells from the SpellBook (deduplicated by localized name, keeping max rank ID).
function Core.ScanSpellBook()
    local known = {}
    local passives = {}
    local function record(name, id, icon)
        name = Core.SafeString(name)
        if not name then return end
        local cur = known[name]
        if not cur or (type(id) == "number" and (not cur.spellID or id > cur.spellID)) then
            known[name] = {
                name = name,
                spellID = id,
                icon = icon or spellIconFor(id),
            }
        end
    end

    local scanned = false
    if C_SpellBook and type(C_SpellBook.GetNumSpellBookSkillLines) == "function"
        and type(C_SpellBook.GetSpellBookSkillLineInfo) == "function"
        and type(C_SpellBook.GetSpellBookItemInfo) == "function"
        and Enum and Enum.SpellBookSpellBank then
        local bank = Enum.SpellBookSpellBank.Player
        local spellType = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
        scanned = pcall(function()
            local lines = C_SpellBook.GetNumSpellBookSkillLines() or 0
            for line = 1, lines do
                local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
                if skill and (not skill.offSpecID or skill.offSpecID == 0) then
                    local s1 = (skill.itemIndexOffset or 0) + 1
                    local s2 = (skill.itemIndexOffset or 0) + (skill.numSpellBookItems or 0)
                    for slot = s1, s2 do
                        local info = C_SpellBook.GetSpellBookItemInfo(slot, bank)
                        if info and info.isPassive and not info.isOffSpec then
                            local pname = Core.SafeString(info.name) or spellNameFor(info.spellID)
                            if pname then passives[pname] = true end
                        end
                        if info and (not spellType or info.itemType == spellType)
                            and not info.isPassive and not info.isOffSpec and not info.isHidden then
                            local id = info.spellID or info.actionID
                            local name = Core.SafeString(info.name) or spellNameFor(info.spellID) or spellNameFor(info.actionID)
                            local isKnown = false
                            if type(C_SpellBook.IsSpellKnown) == "function" then
                                if info.spellID and C_SpellBook.IsSpellKnown(info.spellID, bank) == true then isKnown = true end
                                if not isKnown and info.actionID and C_SpellBook.IsSpellKnown(info.actionID, bank) == true then isKnown = true end
                            end
                            if not isKnown and type(IsPlayerSpell) == "function" then
                                if info.spellID and IsPlayerSpell(info.spellID) == true then isKnown = true end
                                if not isKnown and info.actionID and IsPlayerSpell(info.actionID) == true then isKnown = true end
                            end
                            -- Active non-passive, non-future Spell items in the player's own SpellBook
                            -- (e.g. Forever 1.60.1 custom spells with override IDs) are known spells.
                            if not isKnown and spellType and info.itemType == spellType then
                                isKnown = true
                            end
                            if isKnown and name then
                                record(name, id, info.iconID or spellIconFor(id))
                            end
                        end
                    end
                end
            end
        end)
    end

    if (not scanned or next(known) == nil) and type(GetNumSpellTabs) == "function"
        and type(GetSpellTabInfo) == "function" and type(GetSpellBookItemInfo) == "function" then
        pcall(function()
            for tab = 1, GetNumSpellTabs() do
                local _, _, offset, numSlots = GetSpellTabInfo(tab)
                for slot = (offset or 0) + 1, (offset or 0) + (numSlots or 0) do
                    local itemType, id = GetSpellBookItemInfo(slot, "spell")
                    if itemType == "SPELL" then
                        local name = (type(GetSpellBookItemName) == "function" and GetSpellBookItemName(slot, "spell"))
                            or spellNameFor(id)
                        if name then record(name, id, spellIconFor(id)) end
                    end
                end
            end
        end)
    end

    Core.state.knownSpells = known
    Core.state.passives = passives
    return known
end

-- Auto-detect the player's active specialization via:
--   1. Signature spells known in the SpellBook (most reliable on Forever 1.60.1)
--   2. Classic 3-tree talent points (GetNumTalentTabs / GetTalentTabInfo)
--   3. Default class spec fallback
-- 每一页天赋点了几点：先问 GetTalentTabInfo（经典版第 3 个返回值、新版第 5 个），读不到再把各天赋层数加起来
function Core.TalentTabPoints()
    local points = {}
    if type(GetNumTalentTabs) ~= "function" then return points end
    pcall(function()
        for tab = 1, (GetNumTalentTabs() or 0) do
            local v
            if type(GetTalentTabInfo) == "function" then
                local r = { GetTalentTabInfo(tab) }
                if type(r[1]) == "number" and type(r[5]) == "number" then
                    v = Core.SafeNumber(r[5])
                elseif type(r[3]) == "number" then
                    v = Core.SafeNumber(r[3])
                end
            end
            if v == nil and type(GetNumTalents) == "function" and type(GetTalentInfo) == "function" then
                v = 0
                for i = 1, (GetNumTalents(tab) or 0) do
                    local _, _, _, _, rank = GetTalentInfo(tab, i)
                    rank = Core.SafeNumber(rank)
                    if rank and rank > 0 then v = v + rank end
                end
            end
            points[tab] = v or 0
        end
    end)
    return points
end

-- 德鲁伊野性一页有猫和熊两套：开打前在熊形态就用熊，其它用猫
local function druidInBearForm()
    local auras = Core.ReadAuras("player", "HELPFUL")
    return auras ~= nil and (auras["巨熊形态"] ~= nil or auras["熊形态"] ~= nil)
end

-- 自动识别天赋：
--   1. 有天赋点：按点数最多的那一页选（治疗天赋页不做，跳到点数第二多的那页）
--   2. 还没有天赋点（10 级前）：看会不会某套天赋的标志技能
--   3. 都没有：这个职业的默认（练级常用）那套
function Core.DetectSpec(classFile, known)
    local cp = Profiles.GetClassProfile(classFile)
    if not cp then return nil end
    Core.state.detectWhy = nil

    local points = Core.TalentTabPoints()
    local order = {}
    for tab, pts in pairs(points) do
        if pts > 0 then order[#order + 1] = tab end
    end
    table.sort(order, function(a, b) return points[a] > points[b] end)
    for _, tab in ipairs(order) do
        local candidates = {}
        for _, spec in ipairs(cp.specs) do
            if spec.tabIndex == tab then candidates[#candidates + 1] = spec end
        end
        if #candidates > 0 then
            local pick = candidates[1]
            if classFile == "DRUID" and #candidates > 1 then
                local want = druidInBearForm() and "feral_bear" or "feral_cat"
                for _, c in ipairs(candidates) do if c.id == want then pick = c end end
            end
            Core.state.detectWhy = string.format("天赋第 %d 页点数最多（%d 点）", tab, points[tab])
            return pick
        end
    end

    local bestSpec, bestHits = nil, 0
    for _, spec in ipairs(cp.specs) do
        local hits = 0
        for _, sig in ipairs(spec.signature or {}) do
            if known[sig] then hits = hits + 1 end
        end
        if hits > bestHits then
            bestHits = hits
            bestSpec = spec
        end
    end
    if bestSpec then
        Core.state.detectWhy = "还没有天赋点，按会的技能判断"
        return bestSpec
    end

    Core.state.detectWhy = "还没有天赋点，用这个职业的默认方案"
    if classFile == "DRUID" and druidInBearForm() then return Profiles.GetSpec(classFile, "feral_bear") end
    return Profiles.GetSpec(classFile, cp.defaultSpec)
end

-- 天赋名 -> 已点层数（经典三系天赋接口）。读取失败时返回空表。
function Core.ScanTalents()
    local talents = {}
    if type(GetNumTalentTabs) == "function" and type(GetNumTalents) == "function"
        and type(GetTalentInfo) == "function" then
        pcall(function()
            for tab = 1, (GetNumTalentTabs() or 0) do
                for i = 1, (GetNumTalents(tab) or 0) do
                    local name, _, _, _, rank = GetTalentInfo(tab, i)
                    name = Core.SafeString(name)
                    rank = Core.SafeNumber(rank)
                    if name and rank and rank > 0 then
                        talents[name] = rank
                    end
                end
            end
        end)
    end
    Core.state.talents = talents
    return talents
end

function Core.HasTalent(name)
    local st = Core.state
    return (st.talents and st.talents[name] ~= nil)
        or (st.passives and st.passives[name] == true)
        or (st.knownSpells and st.knownSpells[name] ~= nil)
end

-- 读取单位身上的增益/减益：[名字] = { remaining = 剩余秒数或 nil, stacks = 层数 }
-- 第二个返回值为 true 表示有条目被客户端加密（战斗受限），调用方应当把结果当作「不确定」。
function Core.ReadAuras(unit, filter)
    local out, restricted = {}, false
    local now = type(GetTime) == "function" and GetTime() or 0
    if C_UnitAuras and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
        for i = 1, 60 do
            local ok, name, rem, stacks, stop = pcall(function()
                local aura = C_UnitAuras.GetAuraDataByIndex(unit, i, filter)
                if aura == nil then return nil, nil, nil, true end
                if Core.IsSecret(aura) or type(aura) ~= "table" then return nil, nil, nil, false end
                local n = Core.SafeString(aura.name)
                local exp = Core.SafeNumber(aura.expirationTime)
                local r = (exp and exp > 0) and (exp - now) or nil
                return n, r, Core.SafeNumber(aura.applications) or 0, false
            end)
            if not ok then restricted = true; break end
            if stop then break end
            if name then
                out[name] = { remaining = rem, stacks = stacks or 0 }
            else
                restricted = true
            end
        end
    elseif type(UnitBuff) == "function" and filter == "HELPFUL"
        or type(UnitDebuff) == "function" and filter == "HARMFUL" then
        local fn = (filter == "HELPFUL") and UnitBuff or UnitDebuff
        for i = 1, 60 do
            local ok, name, _, count, _, _, exp = pcall(fn, unit, i)
            if not ok then restricted = true; break end
            if name == nil then break end
            name = Core.SafeString(name)
            if name then
                exp = Core.SafeNumber(exp)
                out[name] = {
                    remaining = (exp and exp > 0) and (exp - now) or nil,
                    stacks = Core.SafeNumber(count) or 0,
                }
            else
                restricted = true
            end
        end
    else
        restricted = true
    end
    return out, restricted
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return nil end
    return a, b, c
end

local function safeBool(fn, ...)
    local v = safeCall(fn, ...)
    if v == nil or Core.IsSecret(v) then return nil end
    return v == true or v == 1
end

local function pctOf(cur, max)
    cur, max = Core.SafeNumber(cur), Core.SafeNumber(max)
    if cur and max and max > 0 then return cur / max * 100 end
    return nil
end

local function equipLocOf(slot)
    local id = Core.SafeNumber(safeCall(GetInventoryItemID, "player", slot))
    if not id then return nil, false end
    local loc, sub
    if C_Item and type(C_Item.GetItemInfoInstant) == "function" then
        local ok, _, _, _, l, _, _, sc = pcall(C_Item.GetItemInfoInstant, id)
        if ok then loc, sub = l, sc end
    elseif type(GetItemInfoInstant) == "function" then
        local ok, _, _, _, l, _, _, sc = pcall(GetItemInfoInstant, id)
        if ok then loc, sub = l, sc end
    end
    return Core.SafeString(loc), true, Core.SafeNumber(sub)
end

local ELITE_CLASS = { elite = true, rareelite = true, worldboss = true }

-- 把「自己 + 目标」的当前状态收成一张表，交给职业规划器。
-- 任何读不到 / 被加密的值都留 nil，规划器必须按「不确定」处理。
function Core.ReadContext()
    local db = Core.EnsureDB()
    local st = Core.state
    local ctx = {
        db = db,
        known = st.knownSpells or {},
        level = Core.GetPlayerLevel(),
        inCombat = Core.InCombat(),
        hasTalent = Core.HasTalent,
    }

    -- 玩家在主力分支手动移除的技能：规划器当作没学会
    ctx.removed = {}
    local spec = st.activeSpec
    local custom = spec and db.customBranches[spec.id]
    if custom and custom.normal and type(custom.normal.removed) == "table" then
        for name, on in pairs(custom.normal.removed) do
            if on then ctx.removed[name] = true end
        end
    end

    ctx.hpPct = pctOf(safeCall(UnitHealth, "player"), safeCall(UnitHealthMax, "player"))
    ctx.manaPct = pctOf(safeCall(UnitPower, "player", 0), safeCall(UnitPowerMax, "player", 0))
    -- 法力被加密时的替代判断：游戏会告诉我们「某个技能现在蓝够不够放」。
    -- 返回 true = 蓝不够，false = 够，nil = 问不到。
    ctx.noManaFor = function(name)
        local entry = st.knownSpells and st.knownSpells[name]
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
    ctx.weaponSpeed = Core.SafeNumber(safeCall(UnitAttackSpeed, "player"))
    if ctx.weaponSpeed and ctx.weaponSpeed <= 0 then ctx.weaponSpeed = nil end

    local mainLoc, mainRead, mainSub = equipLocOf(16)
    -- 主手是不是匕首（盗贼背刺 / 伏击）；读不到留 nil
    if mainRead and mainSub ~= nil then ctx.mainDagger = (mainSub == 15) end
    local offLoc, offRead = equipLocOf(17)
    if mainRead then ctx.twoHand = (mainLoc == "INVTYPE_2HWEAPON") end
    if offRead then ctx.hasShield = (offLoc == "INVTYPE_SHIELD")
    elseif mainRead then ctx.hasShield = false end

    ctx.inGroup = safeBool(IsInGroup) or false

    ctx.buffs, ctx.buffsRestricted = Core.ReadAuras("player", "HELPFUL")
    ctx.lastCastSpell = st.lastCastSpell
    if st.lastCastSpell and type(GetTime) == "function" then
        ctx.lastCastAge = GetTime() - (st.lastCastTime or 0)
    end

    local t = { exists = false }
    if safeBool(UnitExists, "target") then
        t.exists = true
        t.hostile = safeBool(UnitCanAttack, "player", "target") or false
        t.dead = safeBool(UnitIsDeadOrGhost, "target") or false
        t.isPlayer = safeBool(UnitIsPlayer, "target") or false
        t.classification = Core.SafeString(safeCall(UnitClassification, "target"))
        t.creatureType = Core.SafeString(safeCall(UnitCreatureType, "target"))
        t.level = Core.SafeNumber(safeCall(UnitLevel, "target"))
        t.hpMax = Core.SafeNumber(safeCall(UnitHealthMax, "target"))
        t.hp = Core.SafeNumber(safeCall(UnitHealth, "target"))
        t.hpPct = (t.hp and t.hpMax and t.hpMax > 0) and (t.hp / t.hpMax * 100) or nil
        -- 目标血量已经很低：绝对血量低于收尾线，或百分比低于斩杀线（两条线都在设置里）
        -- 敌方玩家的血量只给百分比（上限读成 100），绝对血量线对玩家不适用，只看百分比
        t.lowHp = (not t.isPlayer and t.hp ~= nil and t.hp <= Core.GetEffectiveTargetAbsHp())
            or (t.hpPct ~= nil and t.hpPct <= (db.targetExecutePct or 20))
        t.elite = (t.classification ~= nil and ELITE_CLASS[t.classification] == true)
            or (t.level ~= nil and t.level == -1)
        -- 明显打不了几下的目标：等级低 8 级以上，或血量上限不到自己四分之一
        local myMax = Core.SafeNumber(safeCall(UnitHealthMax, "player"))
        local lowLevel = t.level ~= nil and t.level > 0 and t.level <= ctx.level - 8
        local smallHp = t.hpMax ~= nil and myMax ~= nil and myMax > 0 and t.hpMax < myMax * 0.25
        -- 玩家不算「太弱」：再低几级的玩家也会还手、会跑、会回血
        t.trivial = (not t.elite) and (not t.isPlayer) and (lowLevel or smallHp)
        if t.trivial then
            t.trivialWhy = lowLevel and string.format("比你低 %d 级", ctx.level - t.level)
                or string.format("血量上限只有你的 %d%%", math.floor(t.hpMax / myMax * 100 + 0.5))
        end
        if t.hostile and not t.dead then
            t.debuffs = Core.ReadAuras("target", "HARMFUL")
        end
    end
    ctx.target = t

    -- 序列标签：同一种序列内容复用同一个标签；内容一变就换新标签，
    -- 让游戏把它当成一条全新的 /castsequence（从第一格开始），不会沿用旧进度。
    ctx.seqTag = function(variantKey)
        if st.seqEpochKey ~= variantKey then
            st.seqEpochKey = variantKey
            st.seqEpoch = 900 + (((st.seqEpoch or 900) - 900 + 1) % 100)
        end
        return st.seqEpoch or 900
    end
    return ctx
end

-- ---------------------------------------------------------------------------
-- 宏生成
-- ---------------------------------------------------------------------------

Core.MACRO_LIMIT = 255

-- 重复按不会关掉的开关型技能
local TOGGLE_SPELLS = { ["自动射击"] = true, ["射击"] = true }

-- 「一按一招」分支里默认对自己放的治疗/保护技能
local SELF_CAST_SPELLS = {
    ["圣光闪现"] = true, ["圣光术"] = true, ["圣疗术"] = true, ["快速治疗"] = true,
    ["强效治疗术"] = true, ["恢复"] = true, ["真言术：盾"] = true, ["回春术"] = true,
    ["治疗之触"] = true, ["愈合"] = true, ["次级治疗波"] = true, ["治疗波"] = true,
    ["保护祝福"] = true,
}

-- "!甲|乙" -> 第一个已学会且没被玩家移除的名字, 是否开关型
local function resolveSpell(token, known, removed)
    if type(token) ~= "string" then return nil end
    local toggle = false
    if token:sub(1, 1) == "!" then
        toggle = true
        token = token:sub(2)
    end
    for name in token:gmatch("[^|]+") do
        if known[name] and not (removed and removed[name]) then
            return name, (toggle or TOGGLE_SPELLS[name] == true)
        end
    end
    return nil
end
Core.ResolveSpellToken = resolveSpell

local function condWithSelf(cond, selfCast)
    if not selfCast then return cond end
    if type(cond) == "string" and cond ~= "" then
        return (cond:gsub("%]$", ",@player]"))
    end
    return "[@player]"
end

local function castText(name, toggle, cond)
    return "/cast " .. ((cond and cond ~= "") and (cond .. " ") or "") .. (toggle and "!" or "") .. name
end

-- 「一按一招」分支：每个技能一条独立的小宏
local function buildStepMacro(spec, branch, spellName)
    local lines = {}
    if branch == "normal" or branch == "shift" then
        if spec.autoAttack then lines[#lines + 1] = "/startattack" end
        if spec.petAttack then lines[#lines + 1] = "/petattack" end
    end
    if TOGGLE_SPELLS[spellName] then
        lines[#lines + 1] = "/cast !" .. spellName
    elseif branch == "ctrl" and SELF_CAST_SPELLS[spellName] then
        lines[#lines + 1] = "/cast [@player] " .. spellName
    else
        lines[#lines + 1] = "/cast " .. spellName
    end
    return table.concat(lines, "\n")
end

local function getBranchCustom(specId, branch, create)
    local db = Core.EnsureDB()
    local sp = db.customBranches[specId]
    if not sp then
        if not create then return nil end
        sp = {}
        db.customBranches[specId] = sp
    end
    local bc = sp[branch]
    if not bc then
        if not create then return nil end
        bc = { extra = {}, removed = {} }
        sp[branch] = bc
    end
    if type(bc.extra) ~= "table" then bc.extra = {} end
    if type(bc.removed) ~= "table" then bc.removed = {} end
    return bc
end

function Core.GetKnownSpellList()
    local list = {}
    for _, entry in pairs(Core.state.knownSpells or {}) do
        list[#list + 1] = entry
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function Core.ResolveKnownSpellName(query)
    if type(query) ~= "string" then return nil end
    local q = query:gsub("^%s+", ""):gsub("%s+$", "")
    if q == "" then return nil end
    local known = Core.state.knownSpells or {}
    if known[q] then return q end
    -- Substring fallback if uniquely matched (e.g. "十字军" -> "十字军圣印")
    local matches = {}
    for name in pairs(known) do
        if name:find(q, 1, true) then
            matches[#matches + 1] = name
        end
    end
    table.sort(matches)
    if #matches == 1 then return matches[1] end
    return nil, matches
end

-- 需要「维持」而不是「每次都放」的技能：写成普通 /cast 会每个公共冷却重复施放
function Core.IsUpkeepSpell(name)
    return type(name) == "string" and #name > 6 and name:sub(-6) == "圣印"
end

local function branchHasSpell(branch, name)
    for _, e in ipairs(Core.state.compiled[branch] or {}) do
        if e.spell == name then return true end
    end
    return false
end

function Core.AddBranchSpell(branch, spellName)
    local spec = Core.state.activeSpec
    if not spec then return false, "尚未识别当前天赋" end
    local resolved, matches = Core.ResolveKnownSpellName(spellName)
    if not resolved then
        if matches and #matches > 1 then
            return false, "匹配到多个技能，请写全名：" .. table.concat(matches, "、")
        end
        return false, "法术本中未找到技能：" .. tostring(spellName)
    end
    if Core.IsUpkeepSpell(resolved) and not Profiles.IsStepBranch(spec, branch) then
        return false, resolved .. "由圣印序列自动维护，不能加成每次按键都放的技能；想换主圣印用 /ok seal 命令 或 /ok seal 正义"
    end
    local bc = getBranchCustom(spec.id, branch, true)
    bc.removed[resolved] = nil
    Core.CompileProfile()
    if not branchHasSpell(branch, resolved) then
        local exists = false
        for _, n in ipairs(bc.extra) do
            if n == resolved then exists = true; break end
        end
        if not exists then
            table.insert(bc.extra, 1, resolved)
        end
        Core.CompileProfile()
    end
    return true, resolved
end

function Core.RemoveBranchSpell(branch, spellName)
    local spec = Core.state.activeSpec
    if not spec then return false, "尚未识别当前天赋" end
    local resolved, matches = Core.ResolveKnownSpellName(spellName)
    local target = resolved or (type(spellName) == "string" and spellName:gsub("^%s+", ""):gsub("%s+$", "") or "")
    if target == "" then
        if matches and #matches > 1 then
            return false, "匹配到多个技能，请写全名：" .. table.concat(matches, "、")
        end
        return false, "请指定要移除的技能名"
    end
    local bc = getBranchCustom(spec.id, branch, true)
    bc.removed[target] = true
    for i = #bc.extra, 1, -1 do
        if bc.extra[i] == target then
            table.remove(bc.extra, i)
        end
    end
    Core.CompileProfile()
    return true, target
end

function Core.ResetBranchSpells(branch)
    local spec = Core.state.activeSpec
    if not spec then return false end
    local db = Core.EnsureDB()
    if branch and db.customBranches[spec.id] then
        db.customBranches[spec.id][branch] = nil
    else
        db.customBranches[spec.id] = nil
    end
    Core.CompileProfile()
    return true
end

local function displayEntry(known, name, macro)
    local entry = known[name]
    return { spell = name, spellID = entry.spellID, icon = entry.icon, macro = macro }
end

-- 优先级分支：把条目表编成一段宏（逐行）。返回 lines, display, truncatedNames
function Core.BuildPriorityBranch(spec, branch, program, known, custom, db)
    local removed = custom and custom.removed or {}
    local lines = {}
    local function push(line) lines[#lines + 1] = line end

    local attackBranch = (branch == "normal" or branch == "shift")
    if attackBranch then
        if db.autoTarget then
            push({ kind = "raw", text = "/targetenemy [noharm][dead]" })
        end
        if spec.autoAttack then
            push({ kind = "raw", text = spec.stealth and "/startattack [nostealth]" or "/startattack" })
        end
        if spec.petAttack then
            push({ kind = "raw", text = "/petattack" })
        end
        if spec.protectChannel then
            push({ kind = "stop", cond = "[channeling]", text = "/stopmacro [channeling]" })
        end
    end

    local placed = {}
    local function pushCast(name, toggle, cond)
        push({ kind = "cast", spell = name, cond = cond, text = castText(name, toggle, cond) })
        placed[name] = true
    end

    -- 条目里明确写到的技能（玩家手动加的技能不重复插入）
    local inProgram = {}
    for _, item in ipairs(program or {}) do
        if type(item) == "string" then
            local n = resolveSpell(item, known, removed)
            if n then inProgram[n] = true end
        elseif type(item) == "table" then
            if item.seq then
                for _, tok in ipairs(item.seq) do
                    local n = resolveSpell(tok, known, removed)
                    if n then inProgram[n] = true end
                end
            elseif type(item[1]) == "string" then
                local n = resolveSpell(item[1], known, removed)
                if n then inProgram[n] = true end
            end
        end
    end

    -- 玩家手动加入的技能放在最高优先级
    if custom and custom.extra then
        for _, name in ipairs(custom.extra) do
            if known[name] and not removed[name] and not inProgram[name] and not placed[name]
                and not Core.IsUpkeepSpell(name) then
                pushCast(name, TOGGLE_SPELLS[name] == true, nil)
            end
        end
    end

    local prevCount = #lines
    local prevProduced = false
    for _, item in ipairs(program or {}) do
        prevProduced = (#lines > prevCount)
        prevCount = #lines
        if type(item) == "string" then
            local name, toggle = resolveSpell(item, known, removed)
            if name then pushCast(name, toggle, nil) end
        elseif type(item) == "table" then
            if item.raw then
                push({ kind = "raw", text = item.raw })
            elseif item.stop then
                -- ifPrev：只有上一条真的生成了宏行才加（否则会把后面的技能白白挡掉）
                if not item.ifPrev or prevProduced then
                    push({ kind = "stop", cond = item.stop, text = "/stopmacro " .. item.stop })
                end
            elseif item.seq then
                local names, plain, distinct, nDistinct = {}, {}, {}, 0
                for _, tok in ipairs(item.seq) do
                    local name, toggle = resolveSpell(tok, known, removed)
                    if name then
                        names[#names + 1] = (toggle and "!" or "") .. name
                        plain[#plain + 1] = name
                        if not distinct[name] then
                            distinct[name] = true
                            nDistinct = nDistinct + 1
                        end
                    end
                end
                if #names > 0 and nDistinct >= (item.min or 1) then
                    if nDistinct == 1 then
                        -- 整条序列只剩同一个技能：直接当普通优先级技能
                        pushCast(plain[1], names[1]:sub(1, 1) == "!", item.cond)
                    else
                        local seqArg = (item.reset and ("reset=" .. tostring(item.reset) .. " ") or "")
                            .. table.concat(names, ",")
                        push({
                            kind = "seq", spells = plain, seqArg = seqArg, cond = item.cond,
                            reset = item.reset and tostring(item.reset) or nil,
                            text = "/castsequence " .. ((item.cond and item.cond ~= "") and (item.cond .. " ") or "") .. seqArg,
                        })
                    end
                end
            elseif type(item[1]) == "string" then
                local name, toggle = resolveSpell(item[1], known, removed)
                if name then
                    pushCast(name, toggle, condWithSelf(item.cond, item.self))
                end
            end
        end
    end

    -- 超出宏长度上限时，从优先级最低的技能行开始舍弃
    local truncated = {}
    local function total()
        local n = 0
        for i, line in ipairs(lines) do
            n = n + #line.text + (i > 1 and 1 or 0)
        end
        return n
    end
    while total() > Core.MACRO_LIMIT do
        local dropped = false
        -- 先舍弃排在最后的普通技能行；圣印 / DoT 序列是循环的骨架，留到最后才动
        for _, kind in ipairs({ "cast", "seq" }) do
            for i = #lines, 1, -1 do
                local line = lines[i]
                if line.kind == kind then
                    table.remove(lines, i)
                    truncated[#truncated + 1] = line.spell or table.concat(line.spells or {}, "/")
                    dropped = true
                    break
                end
            end
            if dropped then break end
        end
        if not dropped then break end
    end

    local display, seen = {}, {}
    for _, line in ipairs(lines) do
        if line.kind == "cast" then
            if not seen[line.spell] then
                seen[line.spell] = true
                display[#display + 1] = displayEntry(known, line.spell)
            end
        elseif line.kind == "seq" then
            for _, name in ipairs(line.spells) do
                if not seen[name] then
                    seen[name] = true
                    display[#display + 1] = displayEntry(known, name)
                end
            end
        end
    end
    return lines, display, truncated
end

local function linesToMacro(lines)
    local texts = {}
    for i, line in ipairs(lines) do texts[i] = line.text end
    return table.concat(texts, "\n")
end

-- 「一按一招」分支：返回 display（每项带 macro）
local function buildStepBranch(spec, branch, program, known, custom)
    local removed = custom and custom.removed or {}
    local out, seen = {}, {}
    local function add(name)
        if name and known[name] and not removed[name] and not seen[name] then
            seen[name] = true
            out[#out + 1] = displayEntry(known, name, buildStepMacro(spec, branch, name))
        end
    end
    if custom and custom.extra then
        for _, name in ipairs(custom.extra) do add(name) end
    end
    for _, item in ipairs(program or {}) do
        if type(item) == "string" then
            add((resolveSpell(item, known, removed)))
        elseif type(item) == "table" and type(item[1]) == "string" then
            add((resolveSpell(item[1], known, removed)))
        end
    end
    return out
end

-- 按当前方案（静态或规划器生成）把 4 个分支编成宏
function Core.BuildBranches(spec, program, plan)
    local db = Core.EnsureDB()
    local st = Core.state
    local known = st.knownSpells or {}
    local compiled = { normal = {}, shift = {}, ctrl = {}, alt = {} }
    local macros = { normal = {}, shift = {}, ctrl = {}, alt = {} }
    local lineSets, modes, truncated = {}, {}, {}

    for _, branch in ipairs(Core.BRANCH_ORDER) do
        local bc = getBranchCustom(spec.id, branch, false)
        if Profiles.IsStepBranch(spec, branch) then
            modes[branch] = "steps"
            compiled[branch] = buildStepBranch(spec, branch, program[branch], known, bc)
            for i, e in ipairs(compiled[branch]) do macros[branch][i] = e.macro end
        else
            modes[branch] = "priority"
            local lines, display, cut = Core.BuildPriorityBranch(spec, branch, program[branch], known, bc, db)
            if #display > 0 then
                compiled[branch] = display
                lineSets[branch] = lines
                macros[branch][1] = linesToMacro(lines)
                if #cut > 0 then truncated[branch] = cut end
            end
        end
    end

    -- 其它链（只有主力分支有）：战斗中点提示条上的页签或按切换键换过去
    local chains = { { key = "normal", name = plan and plan.name or nil, kind = plan and plan.kind or "main",
        plan = plan } }
    local home = 1
    if plan and plan.extra then
        local bc = getBranchCustom(spec.id, "normal", false)
        for i, ch in ipairs(plan.extra) do
            if #chains >= Core.MAX_CHAINS then break end
            if ch.branches and ch.branches.normal then
                local lines, display, cut = Core.BuildPriorityBranch(spec, "normal", ch.branches.normal, known, bc, db)
                if #display > 0 then
                    local key = "normal" .. (#chains + 1)
                    compiled[key] = display
                    lineSets[key] = lines
                    macros[key] = { linesToMacro(lines) }
                    modes[key] = "priority"
                    if #cut > 0 then truncated[key] = cut end
                    chains[#chains + 1] = { key = key, name = ch.name, kind = ch.kind, plan = ch }
                    if plan.home == i + 1 then home = #chains end
                end
            end
        end
    end

    -- 低等级兜底：主力分支一个技能都没有时，放进法术本里任何能打人的技能
    if #compiled.normal == 0 then
        local fallback = {}
        for _, name in ipairs({ "英勇打击", "火球术", "寒冰箭", "奥术射击", "!自动射击",
            "邪恶攻击", "惩击", "暗影箭", "愤怒", "闪电箭", "猛禽一击" }) do
            fallback[#fallback + 1] = name
        end
        modes.normal = "priority"
        local lines, display = Core.BuildPriorityBranch(spec, "normal", fallback, known, nil, db)
        if #display > 0 then
            compiled.normal = display
            lineSets.normal = lines
            macros.normal = { linesToMacro(lines) }
        end
    end

    st.compiled = compiled
    st.macros = macros
    st.lines = lineSets
    st.modes = modes
    st.truncated = truncated
    st.plan = plan
    st.planKey = plan and plan.key or nil
    st.seqMirror = {}
    st.chains = chains or { { key = "normal" } }
    st.homeChain = home or 1
    if (st.chain or 1) > #st.chains then st.chain = st.homeChain end

    for _, branch in ipairs(Core.BRANCH_ORDER) do
        local cur = st.steps[branch] or 1
        local n = #macros[branch]
        if n == 0 or cur < 1 or cur > n then
            st.steps[branch] = 1
        end
    end
end

local function runPlanner(spec)
    local planner = spec and spec.planner and Profiles.PLANNERS[spec.planner]
    if type(planner) ~= "function" then return nil end
    local ok, plan = pcall(planner, Core.ReadContext(), spec)
    if ok and type(plan) == "table" and type(plan.branches) == "table" then
        return plan
    end
    if not ok then Core.state.plannerError = tostring(plan) end
    return nil
end

-- 读法术本 + 天赋，识别专精，生成 4 个分支。
function Core.CompileProfile()
    local db = Core.EnsureDB()
    local classFile = type(UnitClass) == "function" and select(2, UnitClass("player")) or nil
    Core.state.classFile = classFile
    local cp = Profiles.GetClassProfile(classFile)
    Core.state.classProfile = cp

    local known = Core.ScanSpellBook()
    Core.ScanTalents()
    if not cp then
        Core.state.activeSpec = nil
        Core.state.compiled = { normal = {}, shift = {}, ctrl = {}, alt = {} }
        Core.state.macros = { normal = {}, shift = {}, ctrl = {}, alt = {} }
        Core.state.lines, Core.state.modes, Core.state.truncated = {}, {}, {}
        Core.state.plan, Core.state.planKey = nil, nil
        Core.state.chains, Core.state.homeChain, Core.state.chain = { { key = "normal" } }, 1, 1
        return nil
    end

    local spec
    if db.specId == "auto" then
        spec = Core.DetectSpec(classFile, known)
    else
        spec = Profiles.GetSpec(classFile, db.specId)
    end
    Core.state.activeSpec = spec

    local plan = runPlanner(spec)
    Core.BuildBranches(spec, plan and plan.branches or spec.branches, plan)
    return spec
end

-- 轻量重排：只有带规划器的专精需要。状态（圣印、蓝量、目标、武器）变了才重写宏。
-- 返回 true 表示宏内容有变化，需要 Secure.Sync()。战斗中不做任何事。
function Core.Replan(force)
    local spec = Core.state.activeSpec
    if not spec or not spec.planner then return false end
    if Core.InCombat() and not force then return false end
    local plan = runPlanner(spec)
    if not plan then return false end
    if not force and plan.key == Core.state.planKey then
        Core.state.plan = plan      -- 宏不变，但说明文字（原因）可能变了
        return false
    end
    Core.BuildBranches(spec, plan.branches, plan)
    return true
end

-- 某条 /castsequence 现在轮到第几格：优先问游戏，问不到用本地镜像
function Core.GetSequenceIndex(line)
    if not line or line.kind ~= "seq" then return 1 end
    local n = #line.spells
    if type(QueryCastSequence) == "function" then
        local ok, idx = pcall(QueryCastSequence, line.seqArg)
        idx = ok and Core.SafeNumber(idx) or nil
        if idx and idx >= 1 and idx <= n then return idx end
    end
    local mirror = Core.state.seqMirror and Core.state.seqMirror[line.seqArg]
    if mirror and mirror >= 1 and mirror <= n then return mirror end
    return 1
end

-- 这次「施法成功」是不是自己放的：命令圣印等圣印触发的伤害也叫「命令圣印」，但法术编号不同。
function Core.IsOwnCast(name, spellID)
    local entry = Core.state.knownSpells and Core.state.knownSpells[name]
    if not entry then return false end
    if type(spellID) ~= "number" or Core.IsSecret(spellID) then return true end
    if entry.spellID == spellID then return true end
    if type(IsPlayerSpell) == "function" then
        local ok, v = pcall(IsPlayerSpell, spellID)
        if ok and v == true then return true end
    end
    if C_SpellBook and type(C_SpellBook.IsSpellKnown) == "function" then
        local ok, v = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and v == true then return true end
    end
    return false
end

-- 本地镜像：玩家成功放出某技能时，把正等着它的序列推进一格
function Core.NoteSpellCast(spellName)
    if type(spellName) ~= "string" then return end
    local st = Core.state
    st.seqMirror = st.seqMirror or {}
    local done = {}
    for _, branch in ipairs(Core.BRANCH_ORDER) do
        for _, line in ipairs((st.lines and st.lines[branch]) or {}) do
            if line.kind == "seq" and not done[line.seqArg] then
                done[line.seqArg] = true
                local idx = st.seqMirror[line.seqArg] or 1
                if line.spells[idx] == spellName then
                    st.seqMirror[line.seqArg] = (idx % #line.spells) + 1
                end
            end
        end
    end
    st.lastCastSpell = spellName
    st.lastCastTime = type(GetTime) == "function" and GetTime() or 0
end

-- 镜像复位：what = "combat"（脱战）或 "target"（换目标）
function Core.ResetSequenceMirror(what)
    local st = Core.state
    if not st.seqMirror then return end
    for _, branch in ipairs(Core.BRANCH_ORDER) do
        for _, line in ipairs((st.lines and st.lines[branch]) or {}) do
            if line.kind == "seq" and line.reset and line.reset:find(what, 1, true) then
                st.seqMirror[line.seqArg] = 1
            end
        end
    end
end

-- 技能当前是否可用（法力/怒气够、满足施放前提）。读不到时返回 nil。
function Core.IsSpellUsable(spellID)
    if type(spellID) ~= "number" then return nil end
    if C_Spell and type(C_Spell.IsSpellUsable) == "function" then
        local ok, usable = pcall(C_Spell.IsSpellUsable, spellID)
        if ok and not Core.IsSecret(usable) and type(usable) == "boolean" then return usable end
    elseif type(IsUsableSpell) == "function" then
        local ok, usable = pcall(IsUsableSpell, spellID)
        if ok and not Core.IsSecret(usable) then return usable == true or usable == 1 end
    end
    return nil
end

function Core.GetSpellCooldown(spellID)
    if type(spellID) ~= "number" then return 0, 0, true end
    if C_Spell and type(C_Spell.GetSpellCooldown) == "function" then
        local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
        if ok and type(info) == "table" then
            local st = Core.SafeNumber(info.startTime)
            local dur = Core.SafeNumber(info.duration)
            if st and dur then
                return st, dur, info.isEnabled ~= false
            end
        end
    elseif type(GetSpellCooldown) == "function" then
        local ok, st, dur, en = pcall(GetSpellCooldown, spellID)
        if ok then
            st, dur = Core.SafeNumber(st), Core.SafeNumber(dur)
            if st and dur then
                return st, dur, en ~= 0
            end
        end
    end
    return 0, 0, true
end

function Core.IsSpellReady(spellID)
    local st, dur, en = Core.GetSpellCooldown(spellID)
    if not en then return false end
    if dur <= 1.6 then return true end -- treat GCD as ready for branch advice
    local now = type(GetTime) == "function" and GetTime() or 0
    return (st + dur - now) <= 0.4
end

-- ===========================================================================
-- 战斗日志：记录每一场「按键 → 施放 → 圣印变化」，脱战后自动分析问题。
-- 存在本角色存档 MyForeverOneKeyDB.log 里（下线或 /reload 时写入硬盘），最多保留 40 场。
-- 只记自己的施法、圣印和目标的等级 / 类型 / 血量百分比；目标是玩家时不记名字。
-- ===========================================================================

local Log = {}
NS.Log = Log
Core.Log = Log

Log.MAX_FIGHTS = 40
Log.MAX_EVENTS = 300
Log.PRE_COMBAT_TIMEOUT = 20     -- 按了键但这么久都没进战斗：当作没开打，丢弃
Log.PAUSE_GAP = 1.5             -- 两次按键间隔超过这么多秒算「停手」

local cur = nil                 -- 正在记录的一场

local function now()
    return type(GetTime) == "function" and GetTime() or 0
end

local function stamp()
    if type(date) == "function" then
        local ok, s = pcall(date, "%m-%d %H:%M:%S")
        if ok then return s end
    end
    if type(os) == "table" and type(os.date) == "function" then
        return os.date("%m-%d %H:%M:%S")
    end
    return "?"
end

local function round1(x) return math.floor((x or 0) * 10 + 0.5) / 10 end

function Log.Store()
    local db = Core.EnsureDB()
    if type(db.log) ~= "table" or db.log.v ~= 1 then
        db.log = { v = 1, fights = {} }
    end
    if type(db.log.fights) ~= "table" then db.log.fights = {} end
    return db.log
end

function Log.Enabled()
    return Core.EnsureDB().logEnabled ~= false
end

function Log.Current() return cur end

local function isSeal(name)
    return Core.IsUpkeepSpell(name)
end

local function currentSeal()
    local buffs, restricted = Core.ReadAuras("player", "HELPFUL")
    if restricted then return nil, nil, true end
    local name, rem = nil, nil
    if NS.Paladin and NS.Paladin.FindSeal then name, rem = NS.Paladin.FindSeal(buffs) end
    return name or false, rem, false
end

local function targetSnapshot()
    local function b(fn, ...)
        if type(fn) ~= "function" then return nil end
        local ok, v = pcall(fn, ...)
        if not ok or Core.IsSecret(v) then return nil end
        return v
    end
    if not b(UnitExists, "target") then return { none = true } end
    local snap = {
        player = b(UnitIsPlayer, "target") and true or false,
        lvl = Core.SafeNumber(b(UnitLevel, "target")),
        cls = Core.SafeString(b(UnitClassification, "target")),
        type = Core.SafeString(b(UnitCreatureType, "target")),
        dead = b(UnitIsDeadOrGhost, "target") and true or false,
    }
    if not snap.player then snap.name = Core.SafeString(b(UnitName, "target")) end
    local hp, mx = Core.SafeNumber(b(UnitHealth, "target")), Core.SafeNumber(b(UnitHealthMax, "target"))
    if hp and mx and mx > 0 then
        snap.hp = math.floor(hp / mx * 100 + 0.5)
        snap.hpMax = mx
    end
    return snap
end

local function planSnapshot()
    local st = Core.state
    local plan = st.plan
    local snap = { macro = st.macros and st.macros.normal and st.macros.normal[1] or nil }
    if plan then
        snap.label = plan.label
        snap.key = plan.key
        snap.notes = {}
        for i, n in ipairs(plan.notes or {}) do snap.notes[i] = n end
        local info = plan.info or {}
        snap.main, snap.opener, snap.twist, snap.other = info.main, info.openerSeal, info.twist, info.other
    end
    return snap
end

local function addEvent(kind, a, b)
    if not cur then return end
    if #cur.ev >= Log.MAX_EVENTS then
        cur.evDropped = (cur.evDropped or 0) + 1
        return
    end
    cur.ev[#cur.ev + 1] = { round1(now() - cur.t0), kind, a, b }
end

local function open(reason)
    local st = Core.state
    local db = Core.EnsureDB()
    local seal, rem, restricted = currentSeal()
    local mhp, mmx = Core.SafeNumber(UnitHealth and UnitHealth("player")), Core.SafeNumber(UnitHealthMax and UnitHealthMax("player"))
    local mp, mpx = Core.SafeNumber(UnitPower and UnitPower("player", 0)), Core.SafeNumber(UnitPowerMax and UnitPowerMax("player", 0))
    cur = {
        v = 1,
        at = stamp(),
        t0 = now(),
        lvl = Core.GetPlayerLevel(),
        spec = st.activeSpec and st.activeSpec.id or nil,
        planner = st.activeSpec and st.activeSpec.planner or nil,
        openedBy = reason,                         -- "press" | "combat"
        inCombatAtFirstPress = nil,
        plan = planSnapshot(),
        target = targetSnapshot(),
        me = {
            hp = (mhp and mmx and mmx > 0) and math.floor(mhp / mmx * 100 + 0.5) or nil,
            mana = (mp and mpx and mpx > 0) and math.floor(mp / mpx * 100 + 0.5) or nil,
        },
        seal0 = seal or nil,
        seal0Rem = rem and round1(rem) or nil,
        auraRestricted = restricted or nil,
        presses = 0,
        ev = {},
        fails = {},
        _press = {},
        _lastSeal = seal,
    }
    cur.singleChain = db.singleChain and true or nil
    cur.read = Log.ReadCheck()
    if reason == "press" then cur.inCombatAtFirstPress = Core.InCombat() end
end

-- 这一刻哪些数值读得到（游戏把战斗相关数值加密时读不到，规划器会把它们当作「不知道」）
function Log.ReadCheck()
    local function probe(fn, ...)
        if type(fn) ~= "function" then return "无接口" end
        local ok, v = pcall(fn, ...)
        if not ok then return "出错" end
        if Core.IsSecret(v) then return "加密" end
        if v == nil then return "空" end
        return "可读"
    end
    local auraState = "可读"
    local _, restricted = Core.ReadAuras("player", "HELPFUL")
    if restricted then auraState = "加密" end
    local tAura = "无目标"
    if type(UnitExists) == "function" and UnitExists("target") then
        local _, tr = Core.ReadAuras("target", "HARMFUL")
        tAura = tr and "加密" or "可读"
    end
    return {
        hp = probe(UnitHealth, "player"), hpMax = probe(UnitHealthMax, "player"),
        mana = probe(UnitPower, "player", 0), manaMax = probe(UnitPowerMax, "player", 0),
        tHp = probe(UnitHealth, "target"), tHpMax = probe(UnitHealthMax, "target"),
        aura = auraState, tAura = tAura,
        combat = Core.InCombat() and "战斗中" or "脱战",
    }
end

function Log.PrintReadCheck(r)
    r = r or Log.ReadCheck()
    Core.Print(string.format("读取检查（%s）：自己血量 %s / 上限 %s，法力 %s / 上限 %s，目标血量 %s / 上限 %s，自己光环 %s，目标减益 %s",
        r.combat, r.hp, r.hpMax, r.mana, r.manaMax, r.tHp, r.tHpMax, r.aura, r.tAura))
end

function Log.OnPress(branch)
    if not Log.Enabled() then return end
    local t = now()
    if cur and not cur.combatAt and cur._lastPress and t - cur._lastPress > Log.PRE_COMBAT_TIMEOUT then
        cur = nil                                  -- 上次按了键却没开打：丢弃
    end
    if not cur then
        if not Core.InCombat() then
            -- 脱战按键：没有可攻击目标就不开新记录（例如城里补圣印）
            local okE, exists = pcall(UnitExists, "target")
            local ok, harm = pcall(UnitCanAttack, "player", "target")
            if not (okE and exists == true and ok and harm == true) then return end
        end
        open("press")
    end
    cur.presses = cur.presses + 1
    cur._lastPress = t
    if #cur._press < 3000 then cur._press[#cur._press + 1] = round1(t - cur.t0) end
    if branch and branch ~= "normal" then
        cur.branches = cur.branches or {}
        cur.branches[branch] = (cur.branches[branch] or 0) + 1
    end
end

function Log.OnCast(name, spellID)
    if not cur or not name then return end
    addEvent("cast", name, (type(spellID) == "number" and not Core.IsSecret(spellID)) and spellID or nil)
    if isSeal(name) then cur._sealCasts = (cur._sealCasts or 0) + 1 end
    if name == "审判" and C_Timer and type(C_Timer.After) == "function" then
        local mine = cur
        C_Timer.After(0.2, function()
            if cur ~= mine then return end
            local st, dur = Core.GetSpellCooldown(spellID)
            if dur and dur > 1.6 then mine.judgeCD = round1(dur) end
        end)
        C_Timer.After(0.6, function()
            if cur ~= mine then return end
            local debuffs, restricted = Core.ReadAuras("target", "HARMFUL")
            if restricted then
                addEvent("jd", "读不到")
                return
            end
            local names = {}
            for n in pairs(debuffs) do
                if n:find("审判", 1, true) then names[#names + 1] = n end
            end
            table.sort(names)
            addEvent("jd", #names > 0 and table.concat(names, ",") or "无")
        end)
    end
end

-- 圣印等触发的效果（不是自己按出来的）：只计数，不当成施法
function Log.OnProc(name)
    if not cur or not name then return end
    cur.procs = cur.procs or {}
    cur.procs[name] = (cur.procs[name] or 0) + 1
end

function Log.OnFail(name)
    if not cur or not name then return end
    cur.fails[name] = (cur.fails[name] or 0) + 1
end

function Log.OnAura()
    if not cur then return end
    local seal, rem, restricted = currentSeal()
    if restricted then
        if not cur.auraRestricted then
            cur.auraRestricted = true
            addEvent("note", "光环读取受限")
        end
        return
    end
    if seal ~= cur._lastSeal then
        cur._lastSeal = seal
        addEvent("seal", seal or "无", rem and round1(rem) or nil)
    end
end

function Log.OnTarget()
    if not cur then return end
    if not cur.combatAt then
        cur = nil                                  -- 开打前换了目标：这场作废，下次按键重新开始
        return
    end
    local snap = targetSnapshot()
    local parts = {}
    if snap.none then parts[1] = "无目标"
    else
        parts[#parts + 1] = snap.name or (snap.player and "玩家" or "?")
        if snap.lvl then parts[#parts + 1] = "L" .. snap.lvl end
        if snap.type then parts[#parts + 1] = snap.type end
        if snap.hp then parts[#parts + 1] = snap.hp .. "%" end
        if snap.dead then parts[#parts + 1] = "已死" end
    end
    addEvent("tgt", table.concat(parts, " "))
end

-- 切换键：战斗中换到第二条链 / 换回主链
function Log.OnChainSwitch(chain)
    if not cur then return end
    addEvent("chain", tostring(Core.ChainName(chain) or chain))
    cur.switches = (cur.switches or 0) + 1
end

function Log.OnPlan()
    if not cur then return end
    local snap = planSnapshot()
    if snap.key ~= (cur._planKey or (cur.plan and cur.plan.key)) then
        cur._planKey = snap.key
        addEvent("plan", snap.label, snap.notes and snap.notes[1] or nil)
    end
end

function Log.OnCombatStart()
    if not Log.Enabled() then return end
    if cur and not cur.combatAt and cur._lastPress and now() - cur._lastPress > Log.PRE_COMBAT_TIMEOUT then
        cur = nil
    end
    if not cur then open("combat") end
    cur.combatAt = round1(now() - cur.t0)
    local snap = planSnapshot()
    if snap.key ~= (cur.plan and cur.plan.key) then
        cur.planFinal = snap
    end
    cur.read = cur.read or Log.ReadCheck()
end

function Log.OnCombatEnd()
    if not cur then return end
    if not cur.combatAt then return end
    cur.endAt = round1(now() - cur.t0)
    local fight = cur
    cur = nil
    fight.summary, fight.m = Log.Analyze(fight)
    fight._press, fight._lastPress, fight._lastSeal, fight._sealCasts, fight._planKey = nil, nil, nil, nil, nil
    local store = Log.Store()
    table.insert(store.fights, fight)
    while #store.fights > Log.MAX_FIGHTS do table.remove(store.fights, 1) end
    if Core.EnsureDB().logAutoPrint then
        Log.PrintFight(fight, true)
    end
    return fight
end

-- ---------------------------------------------------------------------------
-- 分析
-- ---------------------------------------------------------------------------

local SEAL_DURATION = 30
local HS_CD = 10

-- 用 0.1 秒一格的时间轴算各种「多少秒」
local function bins(a, b)
    a = math.floor(a * 10 + 0.5)
    b = math.floor(b * 10 + 0.5)
    return a, b
end

function Log.Analyze(f)
    local lines, m = {}, {}
    local cs, ce = f.combatAt or 0, f.endAt or f.combatAt or 0
    local dur = math.max(0, ce - cs)
    m.duration = round1(dur)
    local function add(s) lines[#lines + 1] = s end

    local casts = {}
    for _, e in ipairs(f.ev) do
        if e[2] == "cast" then casts[#casts + 1] = { t = e[1], s = e[3] } end
    end

    -- 1. 起手 -------------------------------------------------------------
    local plan = f.plan or {}
    local main = plan.main
    m.main = main
    local first = {}
    for i = 1, math.min(4, #casts) do first[#first + 1] = string.format("%s(%.1f)", casts[i].s, casts[i].t) end
    local firstText = #first > 0 and table.concat(first, " → ") or "没有施法"
    local inCombatStart = (f.openedBy == "combat") or (f.inCombatAtFirstPress == true)
    if inCombatStart then m.combatFirst = true end
    if f.planner == "paladin" then
        if plan.opener then
            local sealT, judgeT, mainT
            for _, c in ipairs(casts) do
                if not sealT and c.s == plan.opener then sealT = c.t
                elseif sealT and not judgeT and c.s == "审判" then judgeT = c.t
                elseif judgeT and not mainT and c.s == main then mainT = c.t end
            end
            if sealT and judgeT and mainT then
                add(string.format("起手：%s → 审判 → %s 完成（审判后 %.1f 秒挂上%s）%s",
                    plan.opener, main, mainT - judgeT, main, inCombatStart and "；怪先打你，在战斗中补的起手" or ""))
                m.opener = "ok"
                if mainT - judgeT > 3 then
                    add(string.format("  问题：审判后 %.1f 秒才换%s，这段时间挂的是%s", mainT - judgeT, main, plan.opener))
                end
            else
                add("起手：计划 " .. plan.opener .. " → 审判 → " .. tostring(main) .. "，实际：" .. firstText)
                m.opener = "broken"
            end
            for _, e in ipairs(f.ev) do
                if e[2] == "jd" then
                    add("  审判后目标身上的审判效果：" .. tostring(e[3]))
                    break
                end
            end
        elseif inCombatStart then
            add("起手：开打前没有选中可起手的目标（怪先打你或上一场没脱战），没有起手审判。实际：" .. firstText)
            m.opener = (f.openedBy == "combat") and "combat_first" or "in_combat"
        else
            local why = plan.notes and plan.notes[1] or "未开启"
            add("起手：没安排起手审判（" .. why .. "）。实际：" .. firstText)
            m.opener = "skipped"
        end
    else
        add("开头几下：" .. firstText)
    end

    -- 2. 圣印 -------------------------------------------------------------
    if f.planner == "paladin" and dur > 0 then
        -- 时间轴：优先用光环事件，读不到时按施法推算（施放后 30 秒到期，被新圣印顶掉）
        local useAura = not f.auraRestricted
        local segs = {}         -- { from, to, name }
        if useAura then
            local curName, curFrom = f.seal0, 0
            for _, e in ipairs(f.ev) do
                if e[2] == "seal" then
                    if curName then segs[#segs + 1] = { curFrom, e[1], curName } end
                    curName = (e[3] ~= "无") and e[3] or nil
                    curFrom = e[1]
                end
            end
            if curName then segs[#segs + 1] = { curFrom, ce, curName } end
            m.sealSource = "光环"
        else
            local curName, curFrom, curExp = f.seal0, 0, f.seal0Rem or (f.seal0 and SEAL_DURATION) or 0
            for _, c in ipairs(casts) do
                if isSeal(c.s) then
                    if curName then segs[#segs + 1] = { curFrom, math.min(c.t, curExp), curName } end
                    curName, curFrom, curExp = c.s, c.t, c.t + SEAL_DURATION
                end
            end
            if curName then segs[#segs + 1] = { curFrom, math.min(ce, curExp), curName } end
            m.sealSource = "施法推算"
        end

        local by, covered = {}, 0
        for _, sg in ipairs(segs) do
            local a, b = math.max(sg[1], cs), math.min(sg[2], ce)
            if b > a then
                by[sg[3]] = (by[sg[3]] or 0) + (b - a)
                covered = covered + (b - a)
            end
        end
        local gapTotal = math.max(0, dur - covered)
        -- 断档次数
        local gaps, lastEnd = 0, cs
        table.sort(segs, function(x, y) return x[1] < y[1] end)
        for _, sg in ipairs(segs) do
            local a, b = math.max(sg[1], cs), math.min(sg[2], ce)
            if b > a then
                if a - lastEnd > 0.3 then gaps = gaps + 1 end
                if b > lastEnd then lastEnd = b end
            end
        end
        if ce - lastEnd > 0.3 then gaps = gaps + 1 end

        local parts = {}
        local names = {}
        for n in pairs(by) do names[#names + 1] = n end
        table.sort(names, function(x, y) return by[x] > by[y] end)
        for _, n in ipairs(names) do
            parts[#parts + 1] = string.format("%s %d%%", n, math.floor(by[n] / dur * 100 + 0.5))
        end
        if gapTotal > 0.2 then parts[#parts + 1] = string.format("无圣印 %d%%", math.floor(gapTotal / dur * 100 + 0.5)) end
        add(string.format("圣印（战斗 %.0f 秒，%s）：%s", dur, m.sealSource, #parts > 0 and table.concat(parts, "，") or "全程没有圣印"))
        m.sealBy, m.sealGap, m.sealGaps = by, round1(gapTotal), gaps
        if gapTotal > 1 then
            add(string.format("  问题：圣印断了 %d 次，共 %.1f 秒", gaps, gapTotal))
        end
        if main and dur >= 8 then
            -- 起手圣印挂着的那几秒是故意的：主圣印占比从主圣印第一次挂上算起
            local mainFrom = cs
            for _, sg in ipairs(segs) do
                if sg[3] == main then mainFrom = math.max(cs, sg[1]); break end
            end
            local window = math.max(1, ce - mainFrom)
            local mainPct = math.min(100, (by[main] or 0) / window * 100)
            m.mainPct = math.floor(mainPct + 0.5)
            local expected = plan.twist and 55 or 80
            if mainPct < expected then
                add(string.format("  问题：%s只挂了 %d%%（预期 %d%% 以上）", main, math.floor(mainPct + 0.5), expected))
            end
        end

        -- 提前重补：同一个圣印还剩一半（15 秒）以上又放了一次（按施法推算）。
        -- 起手链按两次审判（约 16 秒）补一次印，剩 14 秒左右是设计如此，不算问题。
        local early, lastName, lastAt = 0, f.seal0, f.seal0 and (-(SEAL_DURATION - (f.seal0Rem or SEAL_DURATION))) or nil
        for _, c in ipairs(casts) do
            if isSeal(c.s) then
                if lastName == c.s and lastAt and (lastAt + SEAL_DURATION - c.t) > 15 then
                    early = early + 1
                end
                lastName, lastAt = c.s, c.t
            end
        end
        m.earlyRefresh = early
        if early > 0 then
            add(string.format("  问题：同一个圣印还剩一半以上就重放了 %d 次（浪费公共冷却和蓝）", early))
        end
        local sealCasts = 0
        for _, c in ipairs(casts) do if isSeal(c.s) then sealCasts = sealCasts + 1 end end
        m.sealCasts = sealCasts
    end

    -- 3. 冷却利用：你在连按、技能也好了，却没放出来的秒数 -------------------
    if dur > 0 then
        local a0, a1 = bins(cs, ce)
        local n = a1 - a0
        if n > 0 and n < 36000 then
            local pressing = {}
            local pauseBins = 0
            for _, pt in ipairs(f._press or {}) do
                local p0, p1 = bins(pt, pt + Log.PAUSE_GAP)
                for i = math.max(p0, a0), math.min(p1, a1) - 1 do pressing[i] = true end
            end
            for i = a0, a1 - 1 do if not pressing[i] then pauseBins = pauseBins + 1 end end
            m.pauseSec = round1(pauseBins / 10)

            -- 圣印施法占用的公共冷却：这段时间神圣打击本来就放不出，不算空转
            local gcdBusy = {}
            for _, c in ipairs(casts) do
                if isSeal(c.s) then
                    local g0, g1 = bins(c.t, c.t + 1.5)
                    for i = g0, g1 - 1 do gcdBusy[i] = true end
                end
            end
            local function idle(spell, cd, skipGcd)
                local times = {}
                for _, c in ipairs(casts) do if c.s == spell then times[#times + 1] = c.t end end
                local readyFrom = cs
                local wasted = 0
                local function count(fromT, toT)
                    local b0, b1 = bins(math.max(fromT, cs), math.min(toT, ce))
                    for i = b0, b1 - 1 do
                        if pressing[i] and not (skipGcd and gcdBusy[i]) then wasted = wasted + 1 end
                    end
                end
                local prev = nil
                for _, t in ipairs(times) do
                    if prev then readyFrom = prev + cd end
                    if t > readyFrom and t >= cs then count(readyFrom, t) end
                    prev = t
                end
                if prev then readyFrom = prev + cd end
                count(readyFrom, ce)
                return #times, round1(wasted / 10)
            end

            if f.planner == "paladin" then
                local hsN, hsIdle = idle("神圣打击", HS_CD, true)
                local jcd = f.judgeCD or 8
                local jN, jIdle = idle("审判", jcd)
                m.hs, m.hsIdle, m.judge, m.judgeIdle = hsN, hsIdle, jN, jIdle
                add(string.format("冷却：神圣打击 %d 次，审判 %d 次（冷却按 %.0f 秒算）", hsN, jN, jcd))
                if hsIdle > 1.5 then
                    add(string.format("  问题：你在连按时，神圣打击好了却没放出来共 %.1f 秒", hsIdle))
                end
                if jIdle > 1.5 then
                    add(string.format("  问题：你在连按时，审判好了却没放出来共 %.1f 秒", jIdle))
                end
                local tt = f.target and f.target.type
                if tt == "亡灵" or tt == "恶魔" then
                    local ex = 0
                    for _, c in ipairs(casts) do if c.s == "驱邪术" then ex = ex + 1 end end
                    m.exorcism = ex
                    if ex == 0 and dur > 6 then add("  问题：目标是" .. tt .. "，一次驱邪术都没放") end
                end
            end
            add(string.format("按键：%d 次，停手共 %.1f 秒", f.presses or 0, pauseBins / 10))
        end
    end

    if f.procs then
        local parts = {}
        for name, c in pairs(f.procs) do parts[#parts + 1] = name .. " " .. c .. " 次" end
        table.sort(parts)
        add("圣印触发（不是你按的）：" .. table.concat(parts, "、"))
    end
    if f.read and (f.read.hp ~= "可读" or f.read.mana ~= "可读") then
        add(string.format("  问题：开打时读不到自己的血量（%s）/ 法力（%s），低血光明、低蓝智慧这两条判断不会生效",
            f.read.hp, f.read.mana))
    end

    -- 4. 放不出的次数（只列前 3）----------------------------------------
    local failList = {}
    for name, c in pairs(f.fails or {}) do failList[#failList + 1] = { name, c } end
    table.sort(failList, function(x, y) return x[2] > y[2] end)
    if #failList > 0 then
        local parts = {}
        for i = 1, math.min(3, #failList) do parts[#parts + 1] = failList[i][1] .. " " .. failList[i][2] end
        add("放不出（正常现象，优先级宏会逐行试）：" .. table.concat(parts, "、"))
    end
    if f.auraRestricted then add("提示：战斗中光环读取受限，圣印时间按施法推算") end
    if f.evDropped then add(string.format("提示：事件太多，后面 %d 条没记", f.evDropped)) end
    return lines, m
end

-- ---------------------------------------------------------------------------
-- 输出
-- ---------------------------------------------------------------------------

local function targetText(t)
    if not t or t.none then return "无目标" end
    local parts = {}
    parts[#parts + 1] = t.name or (t.player and "玩家" or "?")
    if t.lvl then parts[#parts + 1] = (t.lvl == -1) and "首领" or ("L" .. t.lvl) end
    if t.cls and t.cls ~= "normal" then parts[#parts + 1] = t.cls end
    if t.type then parts[#parts + 1] = t.type end
    if t.hp then parts[#parts + 1] = t.hp .. "%" end
    return table.concat(parts, " ")
end
Log.TargetText = targetText

function Log.PrintFight(f, brief)
    if not f then return end
    local me = f.me or {}
    Core.Print(string.format("【%s】%s · 战斗 %.0f 秒 · 你 血%s%% 蓝%s%%",
        f.at or "?", targetText(f.target), (f.endAt or 0) - (f.combatAt or 0),
        tostring(me.hp or "?"), tostring(me.mana or "?")))
    if f.plan and f.plan.label then Core.Print("  方案：" .. f.plan.label) end
    for i, line in ipairs(f.summary or {}) do
        if not brief or line:find("问题", 1, true) or i == 1 then
            Core.Print("  " .. line)
        end
    end
end

function Log.PrintEvents(f)
    if not f then return end
    Core.Print(string.format("【%s】事件明细（秒，从第一下按键算起；进战斗 %.1f，脱战 %.1f）",
        f.at or "?", f.combatAt or 0, f.endAt or 0))
    local buf = {}
    local function flush()
        if #buf > 0 then Core.Print("  " .. table.concat(buf, "  ")); buf = {} end
    end
    for _, e in ipairs(f.ev or {}) do
        local text
        if e[2] == "cast" then text = string.format("%.1f %s", e[1], e[3])
        elseif e[2] == "seal" then text = string.format("%.1f [圣印→%s]", e[1], tostring(e[3]))
        elseif e[2] == "jd" then text = string.format("%.1f [目标审判:%s]", e[1], tostring(e[3]))
        elseif e[2] == "tgt" then text = string.format("%.1f [换目标:%s]", e[1], tostring(e[3]))
        elseif e[2] == "chain" then text = string.format("%.1f [切到%s链]", e[1], tostring(e[3]))
        elseif e[2] == "plan" then text = string.format("%.1f [方案:%s]", e[1], tostring(e[3]))
        else text = string.format("%.1f [%s]", e[1], tostring(e[3])) end
        buf[#buf + 1] = text
        if #buf >= 6 then flush() end
    end
    flush()
end

-- 最近 n 场的汇总
function Log.PrintStats(n)
    local fights = Log.Store().fights
    n = math.min(n or 10, #fights)
    if n == 0 then
        Core.Print("还没有战斗记录。打几只怪后再输入 /ok log。")
        return
    end
    local opener, ok, gapTotal, gapFights, hsIdle, early, durTotal = 0, 0, 0, 0, 0, 0, 0
    local reasons = {}
    for i = #fights - n + 1, #fights do
        local m = fights[i].m or {}
        durTotal = durTotal + (m.duration or 0)
        if m.opener then
            opener = opener + 1
            if m.opener == "ok" then ok = ok + 1
            else reasons[m.opener] = (reasons[m.opener] or 0) + 1 end
        end
        if (m.sealGap or 0) > 1 then gapFights = gapFights + 1; gapTotal = gapTotal + m.sealGap end
        hsIdle = hsIdle + (m.hsIdle or 0)
        early = early + (m.earlyRefresh or 0)
    end
    local reasonName = {
        combat_first = "怪先打你", in_combat = "按第一下时已在战斗中",
        skipped = "按规则不起手", broken = "起手没走完",
    }
    local rparts = {}
    for k, c in pairs(reasons) do rparts[#rparts + 1] = (reasonName[k] or k) .. " " .. c end
    table.sort(rparts)
    Core.Print(string.format("最近 %d 场（共战斗 %.0f 秒）：", n, durTotal))
    if opener > 0 then
        Core.Print(string.format("  起手审判完成 %d/%d 场%s", ok, opener,
            #rparts > 0 and ("；没完成：" .. table.concat(rparts, "，")) or ""))
    end
    Core.Print(string.format("  圣印断档：%d 场，共 %.1f 秒；同圣印提前重放 %d 次", gapFights, gapTotal, early))
    Core.Print(string.format("  连按时神圣打击空转共 %.1f 秒", hsIdle))
    Core.Print("  输入 /ok log 1 看最近一场详情，/ok log ev 看事件明细。")
end

function Log.Clear()
    local store = Log.Store()
    store.fights = {}
    cur = nil
end
