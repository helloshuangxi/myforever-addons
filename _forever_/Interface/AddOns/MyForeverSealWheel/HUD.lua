local _, NS = ...
-- 界面层级：跟随「我的无限」的层级设置（默认低，不挡背包和系统菜单）。
local function applyLayer(frame, opts)
    local Style = rawget(_G, "MyForeverStyle")
    if type(Style) == "table" and Style.ApplyLayer then return Style.ApplyLayer(frame, "sealwheel", opts) end
    local owner = type(opts) == "table" and (opts.above or opts.follow) or nil
    if frame and frame.SetFrameStrata then
        frame:SetFrameStrata(owner and owner.GetFrameStrata and owner:GetFrameStrata() or "LOW")
    end
    if frame and frame.SetFrameLevel and type(opts) == "table" then
        if owner and owner.GetFrameLevel then frame:SetFrameLevel((owner:GetFrameLevel() or 0) + (opts.raise or 10))
        elseif opts.level then frame:SetFrameLevel(opts.level) end
    end
    return frame
end
local Core = NS.Core
local S = _G.MyForeverStyle

local HUD = {}
NS.HUD = HUD

local SLOT_SIZE = 36
local SLOT_GAP = 6
local PAD_X = 12
local PAD_TOP = 26
local PAD_BOTTOM = 10
local HOLD_SECONDS = 1.8
local FADE_SECONDS = 0.45

local frame
local slots = {}
local holding = false
local previewing = false
local fadeTimer = nil

local function getTime()
    return type(GetTime) == "function" and GetTime() or 0
end

local function applyPosition(f)
    local db = Core.EnsureDB()
    local p = db.hudPoint or Core.DEFAULTS.hudPoint
    f:ClearAllPoints()
    f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

local function savePosition(f)
    local point, _, relPoint, x, y = f:GetPoint(1)
    if type(point) == "string" and type(x) == "number" and type(y) == "number" then
        local db = Core.EnsureDB()
        db.hudPoint = { point, relPoint or point, math.floor(x + 0.5), math.floor(y + 0.5) }
    end
end

local function resetPosition()
    local db = Core.EnsureDB()
    db.hudPoint = { "CENTER", "CENTER", 0, -135 }
    if frame then applyPosition(frame) end
end
HUD.ResetPosition = resetPosition

local function shouldAllowMouse()
    local db = Core.EnsureDB()
    if previewing then return true end
    if db.hudMode == "always" and not db.hudLocked then return true end
    if S and S.layout and S.layout.active then return true end
    return false
end

local function updateMouseInteractive()
    if not frame then return end
    local allow = shouldAllowMouse()
    frame:EnableMouse(allow)
    frame:SetMovable(true)
    if allow then
        frame:RegisterForDrag("LeftButton")
    else
        frame:RegisterForDrag()
    end
end

local function createSlot(parent, index)
    local slot = CreateFrame("Frame", nil, parent)
    slot:SetSize(SLOT_SIZE, SLOT_SIZE)

    -- Outer selection ring (colored dynamically for selected vs normal)
    local border = slot:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints(slot)
    border:SetColorTexture(0.20, 0.24, 0.38, 0.8)
    slot.border = border

    -- Dark inner matte
    local inner = slot:CreateTexture(nil, "BORDER")
    inner:SetPoint("TOPLEFT", 2, -2)
    inner:SetPoint("BOTTOMRIGHT", -2, 2)
    inner:SetColorTexture(0.05, 0.07, 0.12, 1)

    -- Spell icon
    local icon = slot:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    slot.icon = icon

    -- Subtle highlight sheen for selected slot
    local sheen = slot:CreateTexture(nil, "OVERLAY")
    sheen:SetPoint("TOPLEFT", 2, -2)
    sheen:SetPoint("BOTTOMRIGHT", -2, 2)
    sheen:SetColorTexture(1, 0.93, 0.65, 0.14)
    sheen:Hide()
    slot.sheen = sheen

    -- Active buff indicator bar at the bottom edge of the icon
    local activeBar = slot:CreateTexture(nil, "OVERLAY")
    activeBar:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 3, 2)
    activeBar:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -3, 2)
    activeBar:SetHeight(3)
    activeBar:SetColorTexture(0.31, 0.83, 0.60, 0.95)
    activeBar:Hide()
    slot.activeBar = activeBar

    -- Cooldown sweep (GCD / spell CD)
    if type(CreateFrame) == "function" then
        local ok, cd = pcall(CreateFrame, "Cooldown", nil, slot, "CooldownFrameTemplate")
        if ok and cd then
            cd:SetPoint("TOPLEFT", 2, -2)
            cd:SetPoint("BOTTOMRIGHT", -2, 2)
            if cd.SetDrawEdge then cd:SetDrawEdge(false) end
            if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
            slot.cooldown = cd
        end
    end

    slots[index] = slot
    return slot
end

local function onUpdate(self)
    local db = Core.EnsureDB()
    if previewing or holding or db.hudMode == "always" or (S and S.layout and S.layout.active) then
        self:SetAlpha(1)
        return
    end
    if not fadeTimer then
        self:SetScript("OnUpdate", nil)
        self:Hide()
        return
    end
    local elapsed = getTime() - fadeTimer
    if elapsed < HOLD_SECONDS then
        self:SetAlpha(1)
    elseif elapsed < HOLD_SECONDS + FADE_SECONDS then
        local t = (elapsed - HOLD_SECONDS) / FADE_SECONDS
        self:SetAlpha(math.max(0, 1 - t))
    else
        fadeTimer = nil
        self:SetAlpha(0)
        self:SetScript("OnUpdate", nil)
        self:Hide()
    end
end

local function ensureFrame()
    if frame then return frame end
    if type(CreateFrame) ~= "function" or not UIParent then return nil end

    frame = CreateFrame("Frame", "MyForeverSealWheelHUD", UIParent)
    applyLayer(frame)
    frame:SetClampedToScreen(true)
    frame:SetSize(220, PAD_TOP + SLOT_SIZE + PAD_BOTTOM)
    applyPosition(frame)

    if S and S.Panel then
        S.Panel(frame, "hud")
    end

    local title = (S and S.Text and S.Text(frame, "body", nil, "")) or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD_X, -7)
    if S and S.Color then
        title:SetTextColor(S.Color("titleText"))
    end
    frame.title = title

    local badge = (S and S.Text and S.Text(frame, "caption", nil, "")) or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badge:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD_X, -8)
    if S and S.Color then
        badge:SetTextColor(S.Color("muted"))
    end
    frame.badge = badge

    frame:SetScript("OnDragStart", function(self)
        if not shouldAllowMouse() then return end
        if S and S.BeginDrag then S.BeginDrag(self) end
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if S and S.SnapToGrid then S.SnapToGrid(self) end
        savePosition(self)
    end)

    if S and S.RegisterLayout then
        S.RegisterLayout(frame, "滚轮圣印条", {
            save = savePosition,
            reset = resetPosition,
        })
    end

    frame:Hide()
    return frame
end

function HUD.UpdateCooldowns()
    if not frame or not frame:IsShown() then return end
    local seals = Core.state.activeSeals or {}
    for i, seal in ipairs(seals) do
        local slot = slots[i]
        if slot and slot.cooldown then
            local startTime, duration, enabled = Core.GetSealCooldown(seal.spellID)
            if enabled and startTime > 0 and duration > 0 then
                if type(CooldownFrame_Set) == "function" then
                    CooldownFrame_Set(slot.cooldown, startTime, duration, true)
                elseif slot.cooldown.SetCooldown then
                    slot.cooldown:SetCooldown(startTime, duration)
                end
            elseif slot.cooldown.Clear then
                slot.cooldown:Clear()
            end
        end
    end
end

function HUD.Refresh()
    local db = Core.EnsureDB()
    local seals = Core.state.activeSeals or {}
    local count = #seals

    if not Core.IsPaladin() or (count == 0 and not previewing) then
        if frame then frame:Hide() end
        return
    end

    local f = ensureFrame()
    if not f then return end

    local selIdx = Core.state.selectedIndex or 1
    if selIdx < 1 or selIdx > count then selIdx = 1 end
    local selSeal = seals[selIdx]
    local activeBuff = Core.state.activeBuffName

    local rowWidth = count > 0 and (count * SLOT_SIZE + (count - 1) * SLOT_GAP) or 140
    local minWidth = 188
    local totalWidth = math.max(minWidth, rowWidth + PAD_X * 2)
    f:SetSize(totalWidth, PAD_TOP + SLOT_SIZE + PAD_BOTTOM)

    local startX = math.floor((totalWidth - rowWidth) / 2 + 0.5)
    for i = 1, count do
        local seal = seals[i]
        local slot = slots[i] or createSlot(f, i)
        slot:ClearAllPoints()
        slot:SetPoint("TOPLEFT", f, "TOPLEFT", startX + (i - 1) * (SLOT_SIZE + SLOT_GAP), -PAD_TOP)
        slot.icon:SetTexture(seal.icon or "Interface\\Icons\\Ability_ThunderBolt")

        local isSelected = (i == selIdx)
        local isBuffActive = (activeBuff ~= nil and activeBuff == seal.name)

        if isSelected then
            slot.border:SetColorTexture(0.95, 0.80, 0.38, 1)
            slot.sheen:Show()
            slot.icon:SetDesaturated(false)
            slot.icon:SetAlpha(1)
        else
            slot.border:SetColorTexture(0.20, 0.24, 0.38, 0.7)
            slot.sheen:Hide()
            slot.icon:SetDesaturated(false)
            slot.icon:SetAlpha(isBuffActive and 0.92 or 0.65)
        end

        if isBuffActive then
            slot.activeBar:Show()
        else
            slot.activeBar:Hide()
        end

        slot:Show()
    end
    for i = count + 1, #slots do
        slots[i]:Hide()
    end

    if selSeal then
        local statusTag = (activeBuff == selSeal.name) and " |cff4fd39a●|r" or ""
        f.title:SetText(selSeal.name .. statusTag)
    else
        f.title:SetText("暂无启用的圣印")
    end

    local keyLabel = Core.FormatHotkey(db.hotkey)
    if previewing then
        f.badge:SetText("拖动调整位置")
    elseif keyLabel ~= "未设置" then
        f.badge:SetText(keyLabel .. " + 滚轮")
    else
        f.badge:SetText("未设快捷键")
    end

    updateMouseInteractive()

    if previewing or holding or db.hudMode == "always" then
        f:SetAlpha(1)
        f:Show()
        if db.hudMode == "always" or previewing then
            f:SetScript("OnUpdate", nil)
        else
            f:SetScript("OnUpdate", onUpdate)
        end
    elseif db.hudMode == "off" then
        fadeTimer = nil
        f:SetScript("OnUpdate", nil)
        f:Hide()
    elseif fadeTimer then
        f:Show()
        f:SetScript("OnUpdate", onUpdate)
    else
        f:Hide()
    end

    HUD.UpdateCooldowns()
end

function HUD.PulseShow()
    local db = Core.EnsureDB()
    if db.hudMode == "off" and not previewing then return end
    fadeTimer = getTime()
    local f = ensureFrame()
    if not f then return end
    HUD.Refresh()
    f:SetAlpha(1)
    f:Show()
    if db.hudMode == "auto" and not previewing then
        f:SetScript("OnUpdate", onUpdate)
    end
end

function HUD.OnHoldStart()
    holding = true
    fadeTimer = getTime()
    HUD.PulseShow()
end

function HUD.OnHoldEnd()
    holding = false
    fadeTimer = getTime()
    local db = Core.EnsureDB()
    if frame and db.hudMode == "auto" and not previewing then
        frame:SetScript("OnUpdate", onUpdate)
    end
    HUD.Refresh()
end

function HUD.OnWheelStep()
    fadeTimer = getTime()
    HUD.PulseShow()
end

function HUD.SetPreview(active)
    previewing = active == true
    if previewing then
        fadeTimer = nil
        local f = ensureFrame()
        if f then
            f:SetAlpha(1)
            f:Show()
            f:SetScript("OnUpdate", nil)
        end
    else
        fadeTimer = nil
    end
    HUD.Refresh()
end

function HUD.IsPreviewing()
    return previewing
end
