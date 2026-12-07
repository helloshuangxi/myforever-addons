local _, NS = ...
local Core = NS.Core

local Secure = {}
NS.Secure = Secure

-- Restricted PreClick snippet for the single regular hotkey button (e.g. F, BUTTON4, ALT-Q).
-- Runs in Blizzard's restricted environment, so it works 100% in combat:
--   * KeyDown (down == true): temporarily captures MOUSEWHEELUP/DOWN on wheelOwner.
--   * KeyUp   (down == false): immediately clears temporary wheel bindings (restoring camera zoom),
--     and casts the selected seal if in "release-to-cast" mode OR if the user tapped without scrolling.
local KEY_PRECLICK = [[
    if down then
        if not control:GetAttribute("holding") then
            control:SetAttribute("holding", true)
            control:SetAttribute("scrolled", false)
            local upName = control:GetAttribute("upBtnName")
            local downName = control:GetAttribute("downBtnName")
            if upName and downName then
                control:SetBindingClick(true, "MOUSEWHEELUP", upName, "LeftButton")
                control:SetBindingClick(true, "MOUSEWHEELDOWN", downName, "LeftButton")
                local modPrefix = control:GetAttribute("modPrefix")
                if modPrefix and modPrefix ~= "" then
                    control:SetBindingClick(true, modPrefix .. "-MOUSEWHEELUP", upName, "LeftButton")
                    control:SetBindingClick(true, modPrefix .. "-MOUSEWHEELDOWN", downName, "LeftButton")
                end
            end
            control:CallMethod("OnHoldStart")
        end
        self:SetAttribute("type", nil)
    else
        control:ClearBindings()
        local wasScrolled = control:GetAttribute("scrolled")
        control:SetAttribute("holding", false)
        control:SetAttribute("scrolled", false)

        local count = control:GetAttribute("sealCount") or 0
        local idx = control:GetAttribute("sealIndex") or 1
        if idx < 1 or idx > count then idx = 1 end
        local spell = count > 0 and control:GetAttribute("seal" .. idx) or nil
        local castOnWheel = control:GetAttribute("castOnWheel")

        if spell and (not castOnWheel or not wasScrolled) then
            self:SetAttribute("type", "spell")
            self:SetAttribute("spell", spell)
        else
            self:SetAttribute("type", nil)
        end
        control:CallMethod("OnHoldEnd", idx, wasScrolled)
    end
]]

-- Restricted PreClick snippet for wheel up / wheel down buttons.
-- Advances or rewinds sealIndex inside the restricted environment and sets the spell to cast.
local WHEEL_PRECLICK = [[
    local count = control:GetAttribute("sealCount") or 0
    if count <= 0 then
        self:SetAttribute("type", nil)
        return
    end
    local idx = control:GetAttribute("sealIndex") or 1
    local dir = self:GetAttribute("wheelDir") or 1
    local nextIdx = idx + dir
    if nextIdx < 1 then
        nextIdx = count
    elseif nextIdx > count then
        nextIdx = 1
    end
    control:SetAttribute("sealIndex", nextIdx)
    control:SetAttribute("scrolled", true)

    local spell = control:GetAttribute("seal" .. nextIdx)
    if spell and control:GetAttribute("castOnWheel") then
        self:SetAttribute("type", "spell")
        self:SetAttribute("spell", spell)
    else
        self:SetAttribute("type", nil)
    end
    control:CallMethod("OnWheelStep", nextIdx, dir)
]]

Secure.SNIPPET_KEY_PRECLICK = KEY_PRECLICK
Secure.SNIPPET_WHEEL_PRECLICK = WHEEL_PRECLICK

local function canBuildSecure()
    return type(CreateFrame) == "function"
        and type(SecureHandlerWrapScript) == "function"
        and type(SetOverrideBindingClick) == "function"
        and type(ClearOverrideBindings) == "function"
end

function Secure.Init()
    if Secure.initialized then return true end
    if not canBuildSecure() then return false end

    -- Separate binding owners:
    --   keyOwner   holds the persistent single hotkey override (or modifier+wheel in modifier-only mode).
    --   wheelOwner holds ONLY temporary MOUSEWHEELUP/DOWN overrides while a regular hotkey is held,
    --              so wheelOwner:ClearBindings() never removes the user's persistent hotkey.
    local keyOwner = CreateFrame("Frame", "MyForeverSealWheelKeyOwner", UIParent)
    local wheelOwner = CreateFrame("Frame", "MyForeverSealWheelOwner", UIParent, "SecureHandlerStateTemplate")

    local keyBtn = CreateFrame("Button", "MyForeverSealWheelKeyBtn", wheelOwner, "SecureActionButtonTemplate")
    keyBtn:RegisterForClicks("AnyDown", "AnyUp")
    keyBtn:SetAttribute("useOnKeyDown", false)

    local upBtn = CreateFrame("Button", "MyForeverSealWheelUpBtn", wheelOwner, "SecureActionButtonTemplate")
    upBtn:RegisterForClicks("AnyDown")
    upBtn:SetAttribute("useOnKeyDown", true)
    upBtn:SetAttribute("wheelDir", -1)

    local downBtn = CreateFrame("Button", "MyForeverSealWheelDownBtn", wheelOwner, "SecureActionButtonTemplate")
    downBtn:RegisterForClicks("AnyDown")
    downBtn:SetAttribute("useOnKeyDown", true)
    downBtn:SetAttribute("wheelDir", 1)

    wheelOwner:SetAttribute("upBtnName", upBtn:GetName())
    wheelOwner:SetAttribute("downBtnName", downBtn:GetName())
    wheelOwner:SetAttribute("holding", false)
    wheelOwner:SetAttribute("scrolled", false)
    wheelOwner:SetAttribute("sealCount", 0)
    wheelOwner:SetAttribute("sealIndex", 1)
    wheelOwner:SetAttribute("castOnWheel", true)

    -- Insecure visual callbacks invoked via control:CallMethod(...) from restricted snippets.
    wheelOwner.OnHoldStart = function()
        Secure.isHolding = true
        if NS.HUD and NS.HUD.OnHoldStart then
            NS.HUD.OnHoldStart()
        end
    end

    wheelOwner.OnHoldEnd = function(_, idx, wasScrolled)
        Secure.isHolding = false
        Core.SetSelectedIndex(idx)
        if NS.HUD and NS.HUD.OnHoldEnd then
            NS.HUD.OnHoldEnd(idx, wasScrolled)
        end
    end

    wheelOwner.OnWheelStep = function(_, idx, dir)
        Core.SetSelectedIndex(idx)
        if NS.HUD and NS.HUD.OnWheelStep then
            NS.HUD.OnWheelStep(idx, dir)
        end
    end

    SecureHandlerWrapScript(keyBtn, "PreClick", wheelOwner, KEY_PRECLICK)
    SecureHandlerWrapScript(upBtn, "PreClick", wheelOwner, WHEEL_PRECLICK)
    SecureHandlerWrapScript(downBtn, "PreClick", wheelOwner, WHEEL_PRECLICK)

    Secure.keyOwner = keyOwner
    Secure.wheelOwner = wheelOwner
    Secure.keyBtn = keyBtn
    Secure.upBtn = upBtn
    Secure.downBtn = downBtn
    Secure.isHolding = false
    Secure.boundMode = nil
    Secure.boundKey = nil
    Secure.initialized = true
    return true
end

function Secure.ClearAllBindings()
    if Core.InCombat() then
        Core.state.pendingSync = true
        return false
    end
    if Secure.keyOwner and type(ClearOverrideBindings) == "function" then
        ClearOverrideBindings(Secure.keyOwner)
    end
    if Secure.wheelOwner and type(ClearOverrideBindings) == "function" then
        ClearOverrideBindings(Secure.wheelOwner)
        Secure.wheelOwner:SetAttribute("holding", false)
        Secure.wheelOwner:SetAttribute("scrolled", false)
    end
    Secure.isHolding = false
    Secure.boundMode = nil
    Secure.boundKey = nil
    return true
end

-- Release stuck temporary wheel bindings (e.g. if player Alt-Tabbed while holding a key).
function Secure.ReleaseHold()
    if Core.InCombat() then return false end
    if Secure.wheelOwner and type(ClearOverrideBindings) == "function" then
        ClearOverrideBindings(Secure.wheelOwner)
        Secure.wheelOwner:SetAttribute("holding", false)
        Secure.wheelOwner:SetAttribute("scrolled", false)
    end
    Secure.isHolding = false
    return true
end

-- Sync seal list, direction, cast mode, and single hotkey override binding (OOC only; defers if in combat).
function Secure.Sync()
    if Core.InCombat() then
        Core.state.pendingSync = true
        return false, "combat"
    end
    if not Secure.Init() then
        return false, "unavailable"
    end

    Core.state.pendingSync = false
    local db = Core.EnsureDB()
    local owner = Secure.wheelOwner
    local keyOwner = Secure.keyOwner

    ClearOverrideBindings(keyOwner)
    ClearOverrideBindings(owner)
    owner:SetAttribute("holding", false)
    owner:SetAttribute("scrolled", false)
    Secure.isHolding = false
    Secure.boundMode = nil
    Secure.boundKey = nil

    -- Populate ordered enabled seals onto secure attributes.
    local seals = Core.state.activeSeals or {}
    local prevCount = owner:GetAttribute("sealCount") or 0
    local count = #seals
    owner:SetAttribute("sealCount", count)
    for i = 1, count do
        owner:SetAttribute("seal" .. i, seals[i].name)
    end
    for i = count + 1, prevCount do
        owner:SetAttribute("seal" .. i, nil)
    end

    local idx = Core.state.selectedIndex or 1
    if count > 0 then
        if idx < 1 or idx > count then idx = 1 end
        owner:SetAttribute("sealIndex", idx)
        Core.state.selectedIndex = idx
    else
        owner:SetAttribute("sealIndex", 1)
    end

    -- Wheel direction: default up = previous (-1), down = next (+1).
    local upDir = db.invertWheel and 1 or -1
    local downDir = db.invertWheel and -1 or 1
    Secure.upBtn:SetAttribute("wheelDir", upDir)
    Secure.downBtn:SetAttribute("wheelDir", downDir)

    -- Do not install any override binding if disabled, non-Paladin, no seals, or no hotkey.
    if not Core.IsPaladin() or not db.enabled or count == 0 then
        return true, "idle"
    end

    local parsed = Core.ParseHotkey(db.hotkey)
    if not parsed then
        return true, "unbound"
    end

    if parsed.isModifierOnly then
        -- Pure modifier mode (e.g. ALT / CTRL / SHIFT):
        -- Bind ALT-MOUSEWHEELUP and ALT-MOUSEWHEELDOWN directly; always cast on wheel step.
        owner:SetAttribute("castOnWheel", true)
        owner:SetAttribute("modPrefix", "")
        local upKey = parsed.modifiers .. "-MOUSEWHEELUP"
        local downKey = parsed.modifiers .. "-MOUSEWHEELDOWN"
        SetOverrideBindingClick(keyOwner, false, upKey, Secure.upBtn:GetName(), "LeftButton")
        SetOverrideBindingClick(keyOwner, false, downKey, Secure.downBtn:GetName(), "LeftButton")
        Secure.boundMode = "modifier"
        Secure.boundKey = parsed.raw
        return true, "modifier"
    else
        -- Regular key / combo / mouse side button mode (e.g. F, BUTTON4, ALT-Q):
        -- Bind ONE single key to KeyBtn; KeyDown captures wheel, KeyUp releases wheel & casts if needed.
        owner:SetAttribute("castOnWheel", db.castOnWheel == true)
        owner:SetAttribute("modPrefix", parsed.modifiers or "")
        SetOverrideBindingClick(keyOwner, false, parsed.raw, Secure.keyBtn:GetName(), "LeftButton")
        Secure.boundMode = "hold"
        Secure.boundKey = parsed.raw
        return true, "hold"
    end
end

-- Out of combat, sync secure selectedIndex when the player casts a seal from another action bar.
function Secure.SyncSelectedIndex(idx)
    if Core.InCombat() or not Secure.wheelOwner then return false end
    local count = Secure.wheelOwner:GetAttribute("sealCount") or 0
    if count <= 0 then return false end
    idx = tonumber(idx) or 1
    if idx < 1 or idx > count then return false end
    Secure.wheelOwner:SetAttribute("sealIndex", idx)
    return true
end
