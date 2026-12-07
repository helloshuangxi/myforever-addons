local addonName, NS = ...

local Core = {}
NS.Core = Core
NS.addonName = addonName or "MyForeverSealWheel"

local S = _G.MyForeverStyle

-- Known Paladin Seal spell IDs across Classic / Forever (Camelot 1.60.1) / TBC+.
-- Spellbook scanning also detects any localized spell containing "圣印" or "Seal of ",
-- so custom Forever seals are picked up automatically even if their IDs change.
Core.KNOWN_SEAL_IDS = {
    -- 正义圣印 (Seal of Righteousness)
    [20154] = true, [21084] = true, [20287] = true, [20288] = true,
    [20289] = true, [20290] = true, [20291] = true, [20292] = true, [20293] = true,
    [27155] = true,
    -- 十字军圣印 (Seal of the Crusader)
    [21082] = true, [20162] = true, [20305] = true, [20306] = true,
    [20307] = true, [20308] = true, [27158] = true,
    -- 公正圣印 (Seal of Justice)
    [20164] = true, [31895] = true,
    -- 命令圣印 (Seal of Command)
    [20375] = true, [20915] = true, [20918] = true, [20919] = true,
    [20920] = true, [27170] = true,
    -- 光明圣印 (Seal of Light)
    [20165] = true, [20347] = true, [20348] = true, [20349] = true, [27160] = true,
    -- 智慧圣印 (Seal of Wisdom)
    [20166] = true, [20356] = true, [20357] = true, [27166] = true,
    -- 殉难 / 鲜血 / 复仇 / 腐蚀 / 真理 / 洞察圣印 & Camelot 自定义圣印
    [53720] = true, [31892] = true, [31801] = true, [53736] = true,
    [348704] = true, [1311649] = true, [1311656] = true,
    [20163] = true, [20419] = true, [20421] = true, [20422] = true, [20423] = true,
}

-- Default display priority for common Paladin seals (new/unknown seals sort after).
Core.DEFAULT_ORDER = {
    ["命令圣印"] = 1,
    ["正义圣印"] = 2,
    ["十字军圣印"] = 3,
    ["智慧圣印"] = 4,
    ["光明圣印"] = 5,
    ["公正圣印"] = 6,
    ["殉难圣印"] = 7,
    ["鲜血圣印"] = 8,
    ["复仇圣印"] = 9,
}

Core.DEFAULTS = {
    enabled = true,
    hotkey = "ALT",          -- Single hotkey: pure modifier ("ALT"/"CTRL"/"SHIFT") or any key ("F"/"BUTTON4"/"ALT-Q")
    castOnWheel = true,      -- true = cast immediately on each wheel step; false = select on wheel, cast on hotkey release
    invertWheel = false,     -- false: wheel up = previous, wheel down = next
    hudMode = "auto",        -- "auto" (show while holding/switching then fade) | "always" | "off"
    hudLocked = false,
    hudPoint = { "CENTER", "CENTER", 0, -135 },
    order = {},              -- ordered array of seal spell names
    disabled = {},           -- map of [sealName] = true for excluded seals
    selectedName = nil,      -- last chosen seal name
    announced = false,
}

Core.state = {
    knownSeals = {},         -- all learned seals: { { name, spellID, icon }, ... }
    activeSeals = {},        -- ordered & enabled seals used by the wheel
    selectedIndex = 1,       -- 1..#activeSeals
    activeBuffName = nil,    -- currently active seal buff on player (best-effort; combat tracked via casts)
    pendingCastSpell = nil,  -- tracks UNIT_SPELLCAST_SENT for combat aura sync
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

local FORBIDDEN_BASE_KEYS = {
    ESCAPE = true,
    MOUSEWHEELUP = true,
    MOUSEWHEELDOWN = true,
    BUTTON1 = true,
    BUTTON2 = true,
    LEFTBUTTON = true,
    RIGHTBUTTON = true,
    UNKNOWN = true,
    PRINTSCREEN = true,
    LMETA = true,
    RMETA = true,
    META = true,
}

function Core.InCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

function Core.IsPaladin()
    if type(UnitClass) ~= "function" then return false end
    return select(2, UnitClass("player")) == "PALADIN"
end

function Core.Print(msg)
    local prefix = (S and S.Prefix and S.Prefix("滚轮圣印")) or "|cff7c93ff我的无限 · 滚轮圣印|r"
    if type(print) == "function" then
        print(prefix .. "：" .. tostring(msg))
    end
end

local function isSecret(value)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if ok and secret then return true end
    end
    return false
end

function Core.IsSafeString(value)
    return not isSecret(value) and type(value) == "string" and value ~= ""
end

local function copyPoint(src)
    if type(src) == "table" and type(src[1]) == "string" and type(src[2]) == "string"
        and type(src[3]) == "number" and type(src[4]) == "number" then
        return { src[1], src[2], src[3], src[4] }
    end
    return { "CENTER", "CENTER", 0, -135 }
end

function Core.EnsureDB()
    if type(MyForeverSealWheelDB) ~= "table" then
        MyForeverSealWheelDB = {}
    end
    local db = MyForeverSealWheelDB
    if db.enabled == nil then db.enabled = Core.DEFAULTS.enabled end
    if db.hotkey == nil then db.hotkey = Core.DEFAULTS.hotkey end
    if db.castOnWheel == nil then db.castOnWheel = Core.DEFAULTS.castOnWheel end
    if db.invertWheel == nil then db.invertWheel = Core.DEFAULTS.invertWheel end
    if db.hudMode ~= "auto" and db.hudMode ~= "always" and db.hudMode ~= "off" then
        db.hudMode = Core.DEFAULTS.hudMode
    end
    if db.hudLocked == nil then db.hudLocked = Core.DEFAULTS.hudLocked end
    db.hudPoint = copyPoint(db.hudPoint)
    if type(db.order) ~= "table" then db.order = {} end
    if type(db.disabled) ~= "table" then db.disabled = {} end
    if db.announced == nil then db.announced = false end
    return db
end

-- Normalize any raw hotkey string into canonical WoW binding order (ALT-CTRL-SHIFT-KEY).
-- Accepts pure modifiers ("ALT", "CTRL", "SHIFT", "ALT-CTRL") as well as single keys and combos.
function Core.ParseHotkey(raw)
    if type(raw) ~= "string" then return nil end
    local trimmed = raw:gsub("^%s+", ""):gsub("%s+$", ""):upper()
    if trimmed == "" then return nil end

    local hasAlt, hasCtrl, hasShift = false, false, false
    local baseKey = nil

    -- Split on '-' while preserving a literal '-' key if it appears at the end (e.g. "ALT--")
    local tokens = {}
    local pos = 1
    local len = #trimmed
    while pos <= len do
        local dash = trimmed:find("-", pos, true)
        if not dash then
            tokens[#tokens + 1] = trimmed:sub(pos)
            break
        elseif dash == len then
            -- Trailing '-' is the minus key itself.
            if dash > pos then
                tokens[#tokens + 1] = trimmed:sub(pos, dash - 1)
            end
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
        if mod == "ALT" then
            hasAlt = true
        elseif mod == "CTRL" then
            hasCtrl = true
        elseif mod == "SHIFT" then
            hasShift = true
        else
            if tok == "MIDDLEBUTTON" then tok = "BUTTON3" end
            if FORBIDDEN_BASE_KEYS[tok] or baseKey ~= nil then
                return nil
            end
            baseKey = tok
        end
    end

    local mods = {}
    if hasAlt then mods[#mods + 1] = "ALT" end
    if hasCtrl then mods[#mods + 1] = "CTRL" end
    if hasShift then mods[#mods + 1] = "SHIFT" end

    if not baseKey and #mods == 0 then
        return nil
    end

    local modString = table.concat(mods, "-")
    local canonical
    if baseKey then
        canonical = modString ~= "" and (modString .. "-" .. baseKey) or baseKey
    else
        canonical = modString
    end

    local displayParts = {}
    for _, m in ipairs(mods) do
        displayParts[#displayParts + 1] = KEY_DISPLAY_NAMES[m] or m
    end
    if baseKey then
        displayParts[#displayParts + 1] = KEY_DISPLAY_NAMES[baseKey] or baseKey
    end

    return {
        raw = canonical,
        isModifierOnly = (baseKey == nil),
        modifiers = modString,
        baseKey = baseKey,
        display = table.concat(displayParts, " + "),
    }
end

function Core.FormatHotkey(raw)
    local parsed = Core.ParseHotkey(raw)
    return parsed and parsed.display or "未设置"
end

function Core.NormalizeModifierKey(key)
    if type(key) ~= "string" then return nil end
    return MODIFIER_ALIASES[key:upper()]
end

function Core.IsSealSpell(spellID, name)
    if type(spellID) == "number" and Core.KNOWN_SEAL_IDS[spellID] then
        return true
    end
    if Core.IsSafeString(name) then
        if name:find("圣印", 1, true) then
            return true
        end
        if name:sub(1, 8) == "Seal of " then
            return true
        end
    end
    return false
end

local function spellIcon(spellID, fallback)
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
    return fallback or "Interface\\Icons\\Ability_ThunderBolt"
end

local function spellNameFromID(spellID)
    if type(spellID) ~= "number" then return nil end
    if C_Spell and type(C_Spell.GetSpellName) == "function" then
        local ok, name = pcall(C_Spell.GetSpellName, spellID)
        if ok and Core.IsSafeString(name) then return name end
    end
    if type(GetSpellInfo) == "function" then
        local ok, name = pcall(GetSpellInfo, spellID)
        if ok and Core.IsSafeString(name) then return name end
    end
    return nil
end

-- Scan the player's spellbook for all known Paladin seals, deduplicated by localized name
-- (keeping the highest rank ID for icon/cooldown queries; casting by name always uses max rank).
function Core.ScanKnownSeals()
    local foundByName = {}
    local list = {}

    if not Core.IsPaladin() then
        Core.state.knownSeals = list
        return list
    end

    local function record(name, spellID, icon)
        if not Core.IsSafeString(name) then return end
        local existing = foundByName[name]
        if existing then
            if type(spellID) == "number" and (not existing.spellID or spellID > existing.spellID) then
                existing.spellID = spellID
                existing.icon = icon or spellIcon(spellID, existing.icon)
            end
        else
            local entry = {
                name = name,
                spellID = spellID,
                icon = icon or spellIcon(spellID),
            }
            foundByName[name] = entry
            list[#list + 1] = entry
        end
    end

    local scannedBook = false
    if C_SpellBook and type(C_SpellBook.GetNumSpellBookSkillLines) == "function"
        and type(C_SpellBook.GetSpellBookSkillLineInfo) == "function"
        and type(C_SpellBook.GetSpellBookItemInfo) == "function"
        and Enum and Enum.SpellBookSpellBank then
        local bank = Enum.SpellBookSpellBank.Player
        local spellType = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
        local ok = pcall(function()
            local numLines = C_SpellBook.GetNumSpellBookSkillLines() or 0
            for line = 1, numLines do
                local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
                if skill and not skill.offSpecID then
                    local startSlot = (skill.itemIndexOffset or 0) + 1
                    local endSlot = (skill.itemIndexOffset or 0) + (skill.numSpellBookItems or 0)
                    for slot = startSlot, endSlot do
                        local info = C_SpellBook.GetSpellBookItemInfo(slot, bank)
                        if info and (not spellType or info.itemType == spellType)
                            and not info.isPassive and not info.isOffSpec and not info.isHidden then
                            local id = info.spellID or info.actionID
                            local name = info.name or spellNameFromID(id)
                            local known = false
                            if id and type(C_SpellBook.IsSpellKnown) == "function" then
                                known = C_SpellBook.IsSpellKnown(id, bank) == true
                            elseif id and type(IsPlayerSpell) == "function" then
                                known = IsPlayerSpell(id) == true
                            else
                                known = true
                            end
                            if known and Core.IsSealSpell(id, name) then
                                record(name, id, info.iconID or spellIcon(id))
                            end
                        end
                    end
                end
            end
        end)
        scannedBook = ok
    end

    -- Fallback for classic SpellBook APIs if C_SpellBook was unavailable.
    if (not scannedBook or #list == 0) and type(GetNumSpellTabs) == "function"
        and type(GetSpellTabInfo) == "function" and type(GetSpellBookItemInfo) == "function" then
        pcall(function()
            for tab = 1, GetNumSpellTabs() do
                local _, _, offset, numSlots = GetSpellTabInfo(tab)
                for slot = (offset or 0) + 1, (offset or 0) + (numSlots or 0) do
                    local itemType, id = GetSpellBookItemInfo(slot, "spell")
                    if itemType == "SPELL" then
                        local name = type(GetSpellBookItemName) == "function" and GetSpellBookItemName(slot, "spell") or spellNameFromID(id)
                        if Core.IsSealSpell(id, name) then
                            record(name, id, spellIcon(id))
                        end
                    end
                end
            end
        end)
    end

    -- Final safety probe against known seal IDs if spellbook tabs were empty at login.
    if #list == 0 then
        local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
        for id in pairs(Core.KNOWN_SEAL_IDS) do
            local known = false
            if C_SpellBook and type(C_SpellBook.IsSpellKnown) == "function" and bank ~= nil then
                local ok, res = pcall(C_SpellBook.IsSpellKnown, id, bank)
                known = ok and res == true
            elseif type(IsPlayerSpell) == "function" then
                local ok, res = pcall(IsPlayerSpell, id)
                known = ok and res == true
            end
            if known then
                local name = spellNameFromID(id)
                if name then record(name, id, spellIcon(id)) end
            end
        end
    end

    table.sort(list, function(a, b)
        local pa = Core.DEFAULT_ORDER[a.name] or 999
        local pb = Core.DEFAULT_ORDER[b.name] or 999
        if pa ~= pb then return pa < pb end
        return a.name < b.name
    end)

    Core.state.knownSeals = list
    Core.RebuildOrder()
    return list
end

-- Merge discovered seals into saved order and build the active (enabled) rotation list.
function Core.RebuildOrder()
    local db = Core.EnsureDB()
    local byName = {}
    for _, seal in ipairs(Core.state.knownSeals) do
        byName[seal.name] = seal
    end

    -- Keep existing saved ordering for still-known seals, append newly learned seals.
    local cleanOrder, seen = {}, {}
    for _, name in ipairs(db.order) do
        if byName[name] and not seen[name] then
            seen[name] = true
            cleanOrder[#cleanOrder + 1] = name
        end
    end
    for _, seal in ipairs(Core.state.knownSeals) do
        if not seen[seal.name] then
            seen[seal.name] = true
            cleanOrder[#cleanOrder + 1] = seal.name
        end
    end
    db.order = cleanOrder

    local active = {}
    for _, name in ipairs(cleanOrder) do
        if not db.disabled[name] and byName[name] then
            active[#active + 1] = byName[name]
        end
    end
    Core.state.activeSeals = active

    -- Restore selectedIndex from selectedName if possible.
    local matched = nil
    if db.selectedName then
        for i, seal in ipairs(active) do
            if seal.name == db.selectedName then
                matched = i
                break
            end
        end
    end
    if matched then
        Core.state.selectedIndex = matched
    elseif #active > 0 then
        local idx = Core.state.selectedIndex or 1
        if idx < 1 or idx > #active then idx = 1 end
        Core.state.selectedIndex = idx
        db.selectedName = active[idx].name
    else
        Core.state.selectedIndex = 1
    end

    return active
end

function Core.GetOrderedKnownSeals()
    local db = Core.EnsureDB()
    local byName = {}
    for _, seal in ipairs(Core.state.knownSeals) do
        byName[seal.name] = seal
    end
    local ordered = {}
    for _, name in ipairs(db.order) do
        if byName[name] then
            ordered[#ordered + 1] = byName[name]
        end
    end
    return ordered
end

function Core.SetSealEnabled(name, enabled)
    local db = Core.EnsureDB()
    if enabled then
        db.disabled[name] = nil
    else
        db.disabled[name] = true
    end
    Core.RebuildOrder()
end

function Core.MoveSeal(name, delta)
    local db = Core.EnsureDB()
    local idx
    for i, n in ipairs(db.order) do
        if n == name then idx = i; break end
    end
    if not idx then return false end
    local target = idx + delta
    if target < 1 or target > #db.order then return false end
    db.order[idx], db.order[target] = db.order[target], db.order[idx]
    Core.RebuildOrder()
    return true
end

function Core.SetSelectedIndex(index)
    local active = Core.state.activeSeals
    if #active == 0 then
        Core.state.selectedIndex = 1
        return nil
    end
    index = tonumber(index) or 1
    if index < 1 then index = 1 elseif index > #active then index = #active end
    Core.state.selectedIndex = index
    local seal = active[index]
    Core.EnsureDB().selectedName = seal and seal.name or nil
    return seal
end

function Core.GetSelectedSeal()
    return Core.state.activeSeals[Core.state.selectedIndex]
end

-- Out of combat, read the player's actual active Seal buff via C_UnitAuras / UnitBuff.
-- In 1.60.1 combat, aura reads may be restricted/secret, so skip and preserve cast-tracked state.
function Core.RefreshActiveBuff()
    if Core.InCombat() then
        return Core.state.activeBuffName
    end

    local knownByName = {}
    for _, seal in ipairs(Core.state.knownSeals) do
        knownByName[seal.name] = true
    end

    local found = nil
    local apiAvailable = false

    if C_UnitAuras and type(C_UnitAuras.GetAuraDataByIndex) == "function" then
        apiAvailable = true
        for i = 1, 80 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or not aura then break end
            local name = aura.name
            local id = aura.spellId
            if Core.IsSafeString(name) and (knownByName[name] or Core.IsSealSpell(id, name)) then
                found = name
                break
            end
        end
    elseif type(UnitBuff) == "function" then
        apiAvailable = true
        for i = 1, 80 do
            local ok, name, _, _, _, _, _, _, _, _, id = pcall(UnitBuff, "player", i)
            if not ok or not name then break end
            if Core.IsSafeString(name) and (knownByName[name] or Core.IsSealSpell(id, name)) then
                found = name
                break
            end
        end
    end

    if apiAvailable then
        Core.state.activeBuffName = found
    end
    return Core.state.activeBuffName
end

-- Combat-safe tracking of manually/wheel-cast seals via UNIT_SPELLCAST_SENT + SUCCEEDED.
-- Matching castGUID ensures passive melee procs (e.g. Seal of Command proc) do not fake a cast.
function Core.OnSpellcastSent(castGUID, spellID)
    local name = spellNameFromID(spellID)
    if name and Core.IsSealSpell(spellID, name) then
        Core.state.pendingCastSpell = name
        Core.state.pendingCastGUID = Core.IsSafeString(castGUID) and castGUID or nil
    end
end

function Core.OnSpellcastSucceeded(castGUID, spellID)
    local name = spellNameFromID(spellID)
    if not (name and Core.IsSealSpell(spellID, name)) then
        return nil
    end
    local pending = Core.state.pendingCastSpell
    local pendingGUID = Core.state.pendingCastGUID
    local matched = (pending == name)
        and (not pendingGUID or not Core.IsSafeString(castGUID) or pendingGUID == castGUID)
    if matched then
        Core.state.activeBuffName = name
        Core.state.pendingCastSpell = nil
        Core.state.pendingCastGUID = nil
        return name
    end
    return nil
end

function Core.GetSealCooldown(spellID)
    if type(spellID) ~= "number" then return 0, 0, false end
    if C_Spell and type(C_Spell.GetSpellCooldown) == "function" then
        local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
        if ok and type(info) == "table" and not isSecret(info.startTime) and not isSecret(info.duration) then
            return tonumber(info.startTime) or 0, tonumber(info.duration) or 0, info.isEnabled ~= false
        end
    elseif type(GetSpellCooldown) == "function" then
        local ok, startTime, duration, enabled = pcall(GetSpellCooldown, spellID)
        if ok and not isSecret(startTime) and not isSecret(duration) then
            return tonumber(startTime) or 0, tonumber(duration) or 0, enabled ~= 0
        end
    end
    return 0, 0, false
end
