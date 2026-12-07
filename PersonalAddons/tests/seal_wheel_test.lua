-- Lua 5.1 simulation tests for MyForeverSealWheel (hotkey parsing, spellbook scan,
-- restricted PreClick snippets in combat, modifier & hold-key modes, and cast tracking).

local ADDON_DIR = "_forever_/Interface/AddOns/MyForeverSealWheel/"

local inCombat = false
local playerClass = "PALADIN"
local nowTime = 100
local overrideBindings = {} -- [owner] = { [key] = { target, button } }
local wrappedScripts = {}   -- [frame] = { [script] = { header, preBody } }
local registeredEvents = {}
local activeAuras = {}
local chatLog = {}

local function makeFrame(frameType, name, parent, template)
    local f = {
        _type = frameType,
        _name = name,
        _parent = parent,
        _template = template,
        _attrs = {},
        _scripts = {},
        _shown = true,
        _alpha = 1,
        _width = 100,
        _height = 40,
        _points = {},
        _level = 1,
        _enabled = true,
    }
    if name then _G[name] = f end

    function f:GetName() return self._name end
    function f:SetAttribute(k, v) self._attrs[k] = v end
    function f:GetAttribute(k) return self._attrs[k] end
    function f:SetScript(ev, fn) self._scripts[ev] = fn end
    function f:GetScript(ev) return self._scripts[ev] end
    function f:RegisterForClicks(...) self._clicks = { ... } end
    function f:RegisterForDrag(...) self._drag = { ... } end
    function f:RegisterEvent(ev) registeredEvents[ev] = true end
    function f:RegisterUnitEvent(ev, unit) registeredEvents[ev] = unit end
    function f:Show() self._shown = true end
    function f:Hide() self._shown = false end
    function f:SetShown(v) self._shown = not not v end
    function f:IsShown() return self._shown end
    function f:IsVisible() return self._shown end
    function f:SetAlpha(a) self._alpha = a end
    function f:GetAlpha() return self._alpha end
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
        return "CENTER", UIParent, "CENTER", 0, -135
    end
    function f:SetFrameStrata(s) self._strata = s end
    function f:SetFrameLevel(l) self._level = l end
    function f:GetFrameLevel() return self._level end
    function f:SetMovable(v) self._movable = v end
    function f:EnableMouse(v) self._mouse = v end
    function f:EnableKeyboard(v) self._keyboard = v end
    function f:SetPropagateKeyboardInput(v) self._prop = v end
    function f:SetClampedToScreen(v) self._clamped = v end
    function f:SetEnabled(v) self._enabled = not not v end
    function f:IsEnabled() return self._enabled end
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
        function t:SetSize() end
        function t:SetWidth() end
        function t:SetHeight() end
        function t:SetTexture() end
        function t:SetColorTexture() end
        function t:SetVertexColor() end
        function t:SetTexCoord() end
        function t:SetDesaturated() end
        function t:SetAlpha() end
        function t:Show() end
        function t:Hide() end
        return t
    end
    function f:CreateFontString()
        local fs = { _text = "" }
        function fs:SetPoint() end
        function fs:SetWidth() end
        function fs:SetFont() end
        function fs:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
        function fs:SetTextColor() end
        function fs:SetJustifyH() end
        function fs:SetText(t) self._text = t end
        function fs:GetText() return self._text end
        function fs:GetStringWidth() return #tostring(self._text or "") * 6 end
        function fs:Show() end
        function fs:Hide() end
        return fs
    end
    return f
end

-- WoW Globals stub
UIParent = makeFrame("Frame", "UIParent", nil)
SlashCmdList = {}
UISpecialFrames = {}
GetTime = function() return nowTime end
InCombatLockdown = function() return inCombat end
UnitClass = function() return "圣骑士", playerClass end
local origPrint = print
print = function(msg) chatLog[#chatLog + 1] = tostring(msg) end

CreateFrame = function(frameType, name, parent, template)
    return makeFrame(frameType, name, parent, template)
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

-- Execute a wrapped PreClick snippet inside a restricted handle wrapper (allowed even in combat!).
local function runWrappedPreClick(btn, buttonName, down)
    local wrap = wrappedScripts[btn] and wrappedScripts[btn].PreClick
    assert(wrap, "Expected PreClick wrap on " .. tostring(btn:GetName()))
    local owner = wrap.header
    local controlHandle = {
        GetAttribute = function(_, k) return owner:GetAttribute(k) end,
        SetAttribute = function(_, k, v) owner:SetAttribute(k, v) end,
        SetBindingClick = function(_, priority, key, targetName, clickBtn)
            overrideBindings[owner] = overrideBindings[owner] or {}
            overrideBindings[owner][key] = { target = targetName, button = clickBtn, priority = priority }
        end,
        ClearBindings = function()
            overrideBindings[owner] = {}
        end,
        CallMethod = function(_, methodName, ...)
            local fn = owner[methodName]
            assert(type(fn) == "function", "Missing CallMethod target: " .. tostring(methodName))
            fn(owner, ...)
        end,
    }
    local selfHandle = {
        GetAttribute = function(_, k) return btn:GetAttribute(k) end,
        SetAttribute = function(_, k, v) btn:SetAttribute(k, v) end,
    }
    local chunk, err = loadstring("return function(self, control, button, down)\n" .. wrap.preBody .. "\nend")
    assert(chunk, "Restricted snippet syntax error: " .. tostring(err))
    local fn = chunk()
    fn(selfHandle, controlHandle, buttonName or "LeftButton", down)
end

-- SpellBook & Spell stubs
Enum = {
    SpellBookSpellBank = { Player = 0 },
    SpellBookItemType = { Spell = 1 },
}

local mockSpellBook = {
    { itemType = 1, spellID = 20154, name = "正义圣印", iconID = 135963 },
    { itemType = 1, spellID = 20293, name = "正义圣印", iconID = 135963 },
    { itemType = 1, spellID = 20920, name = "命令圣印", iconID = 132347 },
    { itemType = 1, spellID = 20357, name = "智慧圣印", iconID = 135960 },
    { itemType = 1, spellID = 1311649, name = "烈焰圣印", iconID = 135961 },
    { itemType = 1, spellID = 20271, name = "审判", iconID = 135959 },
    { itemType = 1, spellID = 635, name = "圣光术", iconID = 135920 },
}

local idToName = {}
for _, item in ipairs(mockSpellBook) do
    idToName[item.spellID] = item.name
end

C_Spell = {
    GetSpellName = function(id) return idToName[id] end,
    GetSpellTexture = function() return 135963 end,
    GetSpellCooldown = function() return { startTime = 0, duration = 0, isEnabled = true } end,
}

C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #mockSpellBook } end,
    GetSpellBookItemInfo = function(slot) return mockSpellBook[slot] end,
    IsSpellKnown = function(id) return idToName[id] ~= nil end,
}

C_UnitAuras = {
    GetAuraDataByIndex = function(unit, idx)
        if unit ~= "player" then return nil end
        return activeAuras[idx]
    end,
}

-- Load addon files in TOC order
local NS = {}
local function loadAddonFile(file)
    local chunk, err = loadfile(ADDON_DIR .. file)
    assert(chunk, "Failed loading " .. file .. ": " .. tostring(err))
    chunk("MyForeverSealWheel", NS)
end

loadAddonFile("MyForeverStyle.lua")
loadAddonFile("Core.lua")
loadAddonFile("Secure.lua")
loadAddonFile("HUD.lua")
loadAddonFile("Config.lua")
loadAddonFile("Main.lua")

local Core = NS.Core
local Secure = NS.Secure
local HUD = NS.HUD
local Config = NS.Config
local Main = NS.Main

-- 0. Event registration guard: never register removed pre-11.x events like LEARNED_SPELL_IN_TAB
assert(registeredEvents["LEARNED_SPELL_IN_TAB"] == nil, "Removed event LEARNED_SPELL_IN_TAB must not be registered")
assert(registeredEvents["SPELLS_CHANGED"] == true)

-- 1. Hotkey parsing tests
local p1 = Core.ParseHotkey("alt")
assert(p1 and p1.raw == "ALT" and p1.isModifierOnly == true and p1.display == "Alt")

local p2 = Core.ParseHotkey("shift-LALT")
assert(p2 and p2.raw == "ALT-SHIFT" and p2.isModifierOnly == true and p2.display == "Alt + Shift")

local p3 = Core.ParseHotkey("f")
assert(p3 and p3.raw == "F" and p3.isModifierOnly == false and p3.baseKey == "F" and p3.display == "F")

local p4 = Core.ParseHotkey("ctrl-alt-q")
assert(p4 and p4.raw == "ALT-CTRL-Q" and p4.isModifierOnly == false and p4.modifiers == "ALT-CTRL" and p4.baseKey == "Q")

local p5 = Core.ParseHotkey("middlebutton")
assert(p5 and p5.raw == "BUTTON3" and p5.display == "鼠标中键")

local p6 = Core.ParseHotkey("button4")
assert(p6 and p6.raw == "BUTTON4" and p6.display == "鼠标侧键 4")

local p7 = Core.ParseHotkey("alt--")
assert(p7 and p7.raw == "ALT--" and p7.baseKey == "-")

assert(Core.ParseHotkey("ESCAPE") == nil)
assert(Core.ParseHotkey("MOUSEWHEELUP") == nil)
assert(Core.ParseHotkey("MOUSEWHEELDOWN") == nil)
assert(Core.ParseHotkey("BUTTON1") == nil)
assert(Core.ParseHotkey("LMETA") == nil)
assert(Core.ParseHotkey("") == nil)

-- 2. Spellbook scan & deduplication
local seals = Core.ScanKnownSeals()
assert(#seals == 4, "Expected 4 unique seals (deduped 正义圣印 + custom 烈焰圣印), got " .. #seals)
assert(seals[1].name == "命令圣印")
assert(seals[2].name == "正义圣印" and seals[2].spellID == 20293, "Should keep max rank spellID")
assert(seals[3].name == "智慧圣印")
assert(seals[4].name == "烈焰圣印")

-- 3. Enable/disable & reorder
Core.SetSealEnabled("烈焰圣印", false)
assert(#Core.state.activeSeals == 3)
assert(Core.MoveSeal("智慧圣印", -1) == true)
-- Order is now: 命令圣印, 智慧圣印, 正义圣印 (烈焰圣印 disabled)
assert(Core.state.activeSeals[1].name == "命令圣印")
assert(Core.state.activeSeals[2].name == "智慧圣印")
assert(Core.state.activeSeals[3].name == "正义圣印")

-- 4. Pure modifier mode (default ALT) in combat!
local db = Core.EnsureDB()
db.hotkey = "ALT"
db.enabled = true
local ok, mode = Secure.Sync()
assert(ok and mode == "modifier")
assert(overrideBindings[Secure.keyOwner]["ALT-MOUSEWHEELUP"].target == "MyForeverSealWheelUpBtn")
assert(overrideBindings[Secure.keyOwner]["ALT-MOUSEWHEELDOWN"].target == "MyForeverSealWheelDownBtn")

inCombat = true
-- Starting at index 1 (命令圣印), scroll down -> 2 (智慧圣印), cast immediately!
runWrappedPreClick(Secure.downBtn, "LeftButton", true)
assert(Secure.wheelOwner:GetAttribute("sealIndex") == 2)
assert(Secure.downBtn:GetAttribute("type") == "spell")
assert(Secure.downBtn:GetAttribute("spell") == "智慧圣印")
assert(Core.state.selectedIndex == 2)

-- Scroll down -> 3 (正义圣印)
runWrappedPreClick(Secure.downBtn, "LeftButton", true)
assert(Secure.wheelOwner:GetAttribute("sealIndex") == 3)
assert(Secure.downBtn:GetAttribute("spell") == "正义圣印")

-- Scroll down wraps -> 1 (命令圣印)
runWrappedPreClick(Secure.downBtn, "LeftButton", true)
assert(Secure.wheelOwner:GetAttribute("sealIndex") == 1)
assert(Secure.downBtn:GetAttribute("spell") == "命令圣印")

-- Scroll up wraps -> 3 (正义圣印)
runWrappedPreClick(Secure.upBtn, "LeftButton", true)
assert(Secure.wheelOwner:GetAttribute("sealIndex") == 3)
assert(Secure.upBtn:GetAttribute("spell") == "正义圣印")

-- 5. Combat deferral test
db.hotkey = "F"
local okCombat, reasonCombat = Secure.Sync()
assert(not okCombat and reasonCombat == "combat")
assert(Core.state.pendingSync == true)

-- Exit combat and sync
inCombat = false
ok, mode = Secure.Sync()
assert(ok and mode == "hold")
assert(Core.state.pendingSync == false)
assert(overrideBindings[Secure.keyOwner]["F"].target == "MyForeverSealWheelKeyBtn")
assert(overrideBindings[Secure.keyOwner]["ALT-MOUSEWHEELUP"] == nil)

-- 6. Single regular key mode (F) with castOnWheel = true in combat!
inCombat = true
-- Hold F down -> captures MOUSEWHEELUP/DOWN on wheelOwner, does NOT cast yet
runWrappedPreClick(Secure.keyBtn, "LeftButton", true)
assert(Secure.keyBtn:GetAttribute("type") == nil)
assert(overrideBindings[Secure.wheelOwner]["MOUSEWHEELUP"].target == "MyForeverSealWheelUpBtn")
assert(overrideBindings[Secure.wheelOwner]["MOUSEWHEELDOWN"].target == "MyForeverSealWheelDownBtn")
assert(overrideBindings[Secure.keyOwner]["F"].target == "MyForeverSealWheelKeyBtn")

-- Scroll down while holding F -> switches from 3 -> 1 (命令圣印) and casts immediately
runWrappedPreClick(Secure.downBtn, "LeftButton", true)
assert(Secure.downBtn:GetAttribute("type") == "spell")
assert(Secure.downBtn:GetAttribute("spell") == "命令圣印")

-- Release F -> clears wheelOwner bindings (camera zoom restored), keyOwner F stays intact, no double-cast!
runWrappedPreClick(Secure.keyBtn, "LeftButton", false)
assert(overrideBindings[Secure.wheelOwner]["MOUSEWHEELUP"] == nil)
assert(overrideBindings[Secure.wheelOwner]["MOUSEWHEELDOWN"] == nil)
assert(overrideBindings[Secure.keyOwner]["F"].target == "MyForeverSealWheelKeyBtn")
assert(Secure.keyBtn:GetAttribute("type") == nil, "Should not double-cast on release after wheel cast")

-- Quick tap F (no scrolling) -> casts current seal (命令圣印) on release!
runWrappedPreClick(Secure.keyBtn, "LeftButton", true)
assert(Secure.keyBtn:GetAttribute("type") == nil)
runWrappedPreClick(Secure.keyBtn, "LeftButton", false)
assert(Secure.keyBtn:GetAttribute("type") == "spell")
assert(Secure.keyBtn:GetAttribute("spell") == "命令圣印")

-- 7. Single regular key mode (ALT-Q) with castOnWheel = false (release-to-cast)
inCombat = false
db.hotkey = "ALT-Q"
db.castOnWheel = false
ok, mode = Secure.Sync()
assert(ok and mode == "hold")

inCombat = true
runWrappedPreClick(Secure.keyBtn, "LeftButton", true)
-- Must bind both plain and ALT-prefixed wheel keys while holding ALT-Q
assert(overrideBindings[Secure.wheelOwner]["MOUSEWHEELUP"] ~= nil)
assert(overrideBindings[Secure.wheelOwner]["ALT-MOUSEWHEELUP"] ~= nil)
-- Scroll twice without casting intermediate seals
runWrappedPreClick(Secure.downBtn, "LeftButton", true)
assert(Secure.downBtn:GetAttribute("type") == nil)
runWrappedPreClick(Secure.downBtn, "LeftButton", true)
assert(Secure.downBtn:GetAttribute("type") == nil)
assert(Secure.wheelOwner:GetAttribute("sealIndex") == 3)
-- Release ALT-Q -> clears wheel bindings & casts seal #3 (正义圣印)!
runWrappedPreClick(Secure.keyBtn, "LeftButton", false)
assert(overrideBindings[Secure.wheelOwner]["ALT-MOUSEWHEELUP"] == nil)
assert(Secure.keyBtn:GetAttribute("type") == "spell")
assert(Secure.keyBtn:GetAttribute("spell") == "正义圣印")

-- 8. Combat cast tracking filters passive procs
Core.state.activeBuffName = nil
-- Passive proc (SUCCEEDED without SENT) must be ignored
assert(Core.OnSpellcastSucceeded("Cast-999", 20920) == nil)
assert(Core.state.activeBuffName == nil)
-- Explicit cast (SENT + matching SUCCEEDED) updates activeBuffName
Core.OnSpellcastSent("Cast-100", 20920)
assert(Core.OnSpellcastSucceeded("Cast-100", 20920) == "命令圣印")
assert(Core.state.activeBuffName == "命令圣印")

-- 9. Slash command & Config UI smoke test
inCombat = false
Main.HandleSlash("key button4")
assert(db.hotkey == "BUTTON4" and Secure.boundKey == "BUTTON4")
Config.Open()
HUD.SetPreview(true)
assert(HUD.IsPreviewing() == true)
HUD.SetPreview(false)
assert(HUD.IsPreviewing() == false)

-- 10. Non-Paladin class guard installs zero bindings
playerClass = "PRIEST"
Core.ScanKnownSeals()
assert(#Core.state.knownSeals == 0)
ok, mode = Secure.Sync()
assert(ok and mode == "idle")
assert(next(overrideBindings[Secure.keyOwner]) == nil)

origPrint("seal_wheel_test: all checks passed (simulated; in-game validation separate)")
