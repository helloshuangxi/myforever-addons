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

local Config = {}
NS.Config = Config

local PANEL_WIDTH = 416
local CONTENT_WIDTH = PANEL_WIDTH - 28
local ROW_HEIGHT = 30
local MAX_SEAL_ROWS = 10

local frame
local capturing = false
local pendingModifier = nil
local sealRows = {}

local function notify(msg, kind)
    if S and S.Toast then
        S.Toast(frame, msg, kind or "info")
    else
        Core.Print(msg)
    end
end

local function applyChanges(toastMsg, toastKind)
    local ok, reason = false, nil
    if NS.Secure and NS.Secure.Sync then
        ok, reason = NS.Secure.Sync()
    end
    if NS.HUD and NS.HUD.Refresh then
        NS.HUD.Refresh()
    end
    Config.Refresh()
    if reason == "combat" then
        notify("战斗中：已保存设置，脱战后自动生效", "pending")
    elseif toastMsg then
        notify(toastMsg, toastKind or "success")
    end
    return ok, reason
end

local function currentModifiers()
    local mods = {}
    if type(IsAltKeyDown) == "function" and IsAltKeyDown() then mods[#mods + 1] = "ALT" end
    if type(IsControlKeyDown) == "function" and IsControlKeyDown() then mods[#mods + 1] = "CTRL" end
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then mods[#mods + 1] = "SHIFT" end
    return table.concat(mods, "-")
end

local function stopCapture()
    capturing = false
    pendingModifier = nil
    if frame and frame.captureOverlay then
        frame.captureOverlay:EnableKeyboard(false)
        frame.captureOverlay:Hide()
    end
    Config.Refresh()
end

local function commitHotkey(raw)
    local parsed = Core.ParseHotkey(raw)
    if not parsed then
        notify("该按键不可作为圣印快捷键，请换一个按键", "danger")
        stopCapture()
        return false
    end
    local db = Core.EnsureDB()
    db.hotkey = parsed.raw
    stopCapture()
    applyChanges("快捷键已设为：" .. parsed.display, "success")
    return true
end

local function clearHotkey()
    local db = Core.EnsureDB()
    db.hotkey = ""
    stopCapture()
    applyChanges("已清除快捷键", "info")
end

local function startCapture()
    if not frame or not frame.captureOverlay then return end
    capturing = true
    pendingModifier = nil
    frame.captureOverlay:Show()
    frame.captureOverlay:EnableKeyboard(true)
    if frame.captureOverlay.SetPropagateKeyboardInput then
        frame.captureOverlay:SetPropagateKeyboardInput(false)
    end
    Config.Refresh()
end

local function usageTextFor(db)
    if not db.enabled then
        return "当前已暂停，不会接管任何按键或鼠标滚轮。"
    end
    local parsed = Core.ParseHotkey(db.hotkey)
    if not parsed then
        return "尚未设置快捷键。点击上方按钮按下任意键（支持 Alt/Ctrl/Shift、字母键或鼠标侧键）。"
    end
    if parsed.isModifierOnly then
        return string.format("按住 %s + 滚轮上下：立即切换并施放圣印；平时滚轮保持视角缩放。", parsed.display)
    end
    if db.castOnWheel then
        return string.format("按住 %s + 滚轮上下：每滚一格立即切换并施放；单按 %s：直接补放当前圣印。", parsed.display, parsed.display)
    end
    return string.format("按住 %s + 滚轮上下选择圣印，松开 %s 时施放；单按 %s 直接补放当前圣印。", parsed.display, parsed.display, parsed.display)
end

local function statusSummary(db)
    if not Core.IsPaladin() then
        return "非圣骑士角色（未启用）", "muted"
    end
    if not db.enabled then
        return "已暂停", "muted"
    end
    if Core.state.pendingSync then
        return "已记住，脱战后生效", "warning"
    end
    if #Core.state.activeSeals == 0 then
        return "未勾选任何圣印", "warning"
    end
    local parsed = Core.ParseHotkey(db.hotkey)
    if not parsed then
        return "请设置快捷键", "warning"
    end
    return "已就绪 · " .. parsed.display .. " + 滚轮", "success"
end

local function buildSealRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(CONTENT_WIDTH, ROW_HEIGHT)
    if S and S.Round then
        S.Round(row, "side", 0.9, 6)
    end

    local toggle = S.Button(row, "✓", 24, 22, function()
        if not row.sealName then return end
        local db = Core.EnsureDB()
        local nowEnabled = db.disabled[row.sealName] == true
        Core.SetSealEnabled(row.sealName, nowEnabled)
        applyChanges(nil)
    end, "selected")
    toggle:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.toggle = toggle

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", toggle, "RIGHT", 8, 0)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.icon = icon

    local nameText = S.Text(row, "body", 190, "")
    nameText:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    row.nameText = nameText

    local downBtn = S.Button(row, "↓", 24, 22, function()
        if row.sealName and Core.MoveSeal(row.sealName, 1) then
            applyChanges(nil)
        end
    end, "quiet")
    downBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.downBtn = downBtn

    local upBtn = S.Button(row, "↑", 24, 22, function()
        if row.sealName and Core.MoveSeal(row.sealName, -1) then
            applyChanges(nil)
        end
    end, "quiet")
    upBtn:SetPoint("RIGHT", downBtn, "LEFT", -4, 0)
    row.upBtn = upBtn

    sealRows[index] = row
    return row
end

local function buildFrame()
    if frame then return frame end
    if type(CreateFrame) ~= "function" or not UIParent or not S then return nil end

    frame = CreateFrame("Frame", "MyForeverSealWheelConfigFrame", UIParent)
    frame:SetSize(PANEL_WIDTH, 520)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    applyLayer(frame, { toplevel = true })
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    S.Panel(frame, "window")

    local bar = S.TitleBar(frame, "滚轮圣印", function()
        stopCapture()
        if NS.HUD and NS.HUD.IsPreviewing() then NS.HUD.SetPreview(false) end
        frame:Hide()
    end)
    bar.handle:EnableMouse(true)
    bar.handle:RegisterForDrag("LeftButton")
    bar.handle:SetScript("OnDragStart", function() frame:StartMoving() end)
    bar.handle:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
    local MFS = rawget(_G, "MyForeverStyle")
    if type(MFS) == "table" and MFS.AddLayerButton then frame.layerButton = MFS.AddLayerButton(bar, "sealwheel", bar.close) end

    local y = -46

    -- 1. Enable toggle + live status
    local enableBtn = S.Button(frame, "启用中", 86, 26, function()
        local db = Core.EnsureDB()
        db.enabled = not db.enabled
        applyChanges(db.enabled and "已启用滚轮圣印" or "已暂停滚轮圣印", db.enabled and "success" or "info")
    end, "primary")
    enableBtn:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    frame.enableBtn = enableBtn

    local statusText = S.Text(frame, "secondary", CONTENT_WIDTH - 100, "")
    statusText:SetPoint("LEFT", enableBtn, "RIGHT", 12, 0)
    frame.statusText = statusText
    y = y - 38

    -- 2. Single Hotkey section
    local keyHeading = S.Text(frame, "heading", CONTENT_WIDTH, "快捷键（只需设置这一个键）")
    keyHeading:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    y = y - 22

    local keyBtn = S.Button(frame, "Alt", CONTENT_WIDTH, 34, nil, "default")
    keyBtn:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    keyBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    keyBtn:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            clearHotkey()
        elseif capturing then
            stopCapture()
        else
            startCapture()
        end
    end)
    frame.keyBtn = keyBtn
    y = y - 40

    -- Quick preset pills (Alt / Ctrl / Shift / 清除)
    local presets = {
        { label = "Alt", key = "ALT" },
        { label = "Ctrl", key = "CTRL" },
        { label = "Shift", key = "SHIFT" },
        { label = "清除", key = "" },
    }
    frame.presetBtns = {}
    local px = 14
    for i, item in ipairs(presets) do
        local pill = S.Pill(frame, item.label, item.key == "" and 56 or 60, function()
            if item.key == "" then
                clearHotkey()
            else
                commitHotkey(item.key)
            end
        end)
        pill:SetPoint("TOPLEFT", frame, "TOPLEFT", px, y)
        pill.presetKey = item.key
        frame.presetBtns[i] = pill
        px = px + (item.key == "" and 56 or 60) + 6
    end
    local keyTip = S.Text(frame, "caption", 136, "右键按键框可清除")
    keyTip:SetPoint("LEFT", frame.presetBtns[#presets], "RIGHT", 8, 0)
    y = y - 30

    local usageText = S.Text(frame, "caption", CONTENT_WIDTH, "")
    usageText:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    frame.usageText = usageText
    y = y - 34

    local rule1 = S.Rule(frame)
    rule1:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    rule1:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, y)
    y = y - 14

    -- 3. Cast timing & wheel direction
    local castHeading = S.Text(frame, "heading", CONTENT_WIDTH, "施法时机与滚轮方向")
    castHeading:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    y = y - 22

    local castWheelBtn = S.Pill(frame, "滚轮切换时立即施放", 156, function()
        local db = Core.EnsureDB()
        db.castOnWheel = true
        applyChanges("已切换为：滚轮时立即施放", "info")
    end)
    castWheelBtn:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    frame.castWheelBtn = castWheelBtn

    local castReleaseBtn = S.Pill(frame, "松开快捷键时施放", 146, function()
        local db = Core.EnsureDB()
        local parsed = Core.ParseHotkey(db.hotkey)
        if parsed and parsed.isModifierOnly then
            notify("纯修饰键（如 Alt）不支持松开施放，请改设字母键或侧键", "info")
            return
        end
        db.castOnWheel = false
        applyChanges("已切换为：滚轮选择、松开快捷键时施放", "info")
    end)
    castReleaseBtn:SetPoint("LEFT", castWheelBtn, "RIGHT", 8, 0)
    frame.castReleaseBtn = castReleaseBtn

    local invertBtn = S.Pill(frame, "反转滚轮", 78, function()
        local db = Core.EnsureDB()
        db.invertWheel = not db.invertWheel
        applyChanges(db.invertWheel and "滚轮方向已反转" or "滚轮方向已恢复默认", "info")
    end)
    invertBtn:SetPoint("LEFT", castReleaseBtn, "RIGHT", 8, 0)
    frame.invertBtn = invertBtn
    y = y - 32

    -- 4. HUD display mode & position
    local hudModes = {
        { label = "切换时浮现", value = "auto", w = 88 },
        { label = "常驻显示", value = "always", w = 78 },
        { label = "隐藏提示", value = "off", w = 78 },
    }
    frame.hudModeBtns = {}
    local hx = 14
    for i, item in ipairs(hudModes) do
        local b = S.Pill(frame, item.label, item.w, function()
            local db = Core.EnsureDB()
            db.hudMode = item.value
            if NS.HUD and NS.HUD.Refresh then NS.HUD.Refresh() end
            Config.Refresh()
        end)
        b:SetPoint("TOPLEFT", frame, "TOPLEFT", hx, y)
        b.modeValue = item.value
        frame.hudModeBtns[i] = b
        hx = hx + item.w + 6
    end

    local previewBtn = S.Pill(frame, "拖动位置", 72, function()
        if NS.HUD and NS.HUD.SetPreview then
            NS.HUD.SetPreview(not NS.HUD.IsPreviewing())
            Config.Refresh()
        end
    end)
    previewBtn:SetPoint("LEFT", frame.hudModeBtns[#hudModes], "RIGHT", 6, 0)
    frame.previewBtn = previewBtn

    local resetBtn = S.Pill(frame, "还原", 46, function()
        if NS.HUD and NS.HUD.ResetPosition then
            NS.HUD.ResetPosition()
            notify("已还原提示条默认位置", "info")
        end
    end)
    resetBtn:SetPoint("LEFT", previewBtn, "RIGHT", 4, 0)
    y = y - 34

    local rule2 = S.Rule(frame)
    rule2:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    rule2:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, y)
    y = y - 14

    -- 5. Learned Seals list (enable/disable + reorder)
    local sealHeading = S.Text(frame, "heading", CONTENT_WIDTH, "参与滚轮切换的圣印（自动读取本角色法术本）")
    sealHeading:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    y = y - 24

    frame.sealListTop = y
    local emptyText = S.Text(frame, "secondary", CONTENT_WIDTH, "当前角色尚未学会任何圣印，学会后将自动识别。")
    emptyText:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, y)
    frame.emptyText = emptyText

    -- Full-frame capture overlay: catches keyboard keys (including pure modifiers on release)
    -- and mouse middle/side buttons cleanly without leaking into game actions.
    local overlay = CreateFrame("Button", nil, frame)
    overlay:SetAllPoints(frame)
    overlay:SetFrameLevel(frame:GetFrameLevel() + 20)
    overlay:EnableMouse(true)
    overlay:EnableKeyboard(false)
    overlay:RegisterForClicks("AnyDown")
    if S and S.Round then
        S.Round(overlay, "outer", 0.78, 12)
    end

    local capTitle = S.Text(overlay, "title", CONTENT_WIDTH - 24, "请按下要绑定的快捷键")
    capTitle:SetPoint("CENTER", overlay, "CENTER", 0, 22)
    capTitle:SetJustifyH("CENTER")
    overlay.title = capTitle

    local capSub = S.Text(overlay, "secondary", CONTENT_WIDTH - 36, "支持 Alt / Ctrl / Shift、任意字母/数字/功能键、组合键或鼠标侧键\n按 Esc 取消")
    capSub:SetPoint("TOP", capTitle, "BOTTOM", 0, -10)
    capSub:SetJustifyH("CENTER")
    overlay.sub = capSub

    overlay:SetScript("OnKeyDown", function(_, key)
        if not capturing then return end
        local upper = type(key) == "string" and key:upper() or ""
        if upper == "ESCAPE" then
            stopCapture()
            return
        end
        local mod = Core.NormalizeModifierKey(upper)
        if mod then
            local mods = currentModifiers()
            pendingModifier = mods ~= "" and mods or mod
            overlay.title:SetText("正在按住 " .. Core.FormatHotkey(pendingModifier) .. "…")
            overlay.sub:SetText("松开即设为纯 " .. Core.FormatHotkey(pendingModifier) .. " 键；继续按其他键可设为组合键\n按 Esc 取消")
            return
        end
        -- Regular key (possibly with held modifiers)
        local mods = currentModifiers()
        local raw = mods ~= "" and (mods .. "-" .. upper) or upper
        commitHotkey(raw)
    end)

    overlay:SetScript("OnKeyUp", function(_, key)
        if not capturing or not pendingModifier then return end
        local upper = type(key) == "string" and key:upper() or ""
        if Core.NormalizeModifierKey(upper) then
            commitHotkey(pendingModifier)
        end
    end)

    overlay:SetScript("OnMouseDown", function(_, mouseBtn)
        if not capturing then return end
        if mouseBtn == "LeftButton" or mouseBtn == "RightButton" then
            stopCapture()
            return
        end
        local upper = type(mouseBtn) == "string" and mouseBtn:upper() or ""
        if upper == "MIDDLEBUTTON" then upper = "BUTTON3" end
        local mods = currentModifiers()
        local raw = mods ~= "" and (mods .. "-" .. upper) or upper
        commitHotkey(raw)
    end)

    overlay:Hide()
    frame.captureOverlay = overlay

    if type(UISpecialFrames) == "table" then
        local exists = false
        for _, name in ipairs(UISpecialFrames) do
            if name == "MyForeverSealWheelConfigFrame" then exists = true; break end
        end
        if not exists then
            table.insert(UISpecialFrames, "MyForeverSealWheelConfigFrame")
        end
    end

    frame:SetScript("OnHide", function()
        stopCapture()
        if NS.HUD and NS.HUD.IsPreviewing() then
            NS.HUD.SetPreview(false)
        end
    end)

    frame:Hide()
    return frame
end

function Config.Refresh()
    if not frame then return end
    local db = Core.EnsureDB()
    local parsed = Core.ParseHotkey(db.hotkey)

    frame.enableBtn:SetText(db.enabled and "已启用" or "已暂停")
    S.SetButtonKind(frame.enableBtn, db.enabled and "primary" or "default")

    local stText, stColor = statusSummary(db)
    frame.statusText:SetText(stText)
    S.SetType(frame.statusText, "secondary", stColor)

    if capturing then
        frame.keyBtn:SetText("等待按键…（Esc 取消）")
        S.SetButtonKind(frame.keyBtn, "selected")
        if not pendingModifier then
            frame.captureOverlay.title:SetText("请按下要绑定的快捷键")
            frame.captureOverlay.sub:SetText("支持 Alt / Ctrl / Shift、任意字母/数字/功能键、组合键或鼠标侧键\n按 Esc 取消")
        end
    else
        local display = parsed and parsed.display or "点击设置快捷键"
        frame.keyBtn:SetText("当前快捷键：" .. display)
        S.SetButtonKind(frame.keyBtn, parsed and "selected" or "default")
    end

    for _, pill in ipairs(frame.presetBtns) do
        local active = (pill.presetKey ~= "" and parsed and parsed.raw == pill.presetKey)
        S.SetButtonKind(pill, active and "selected" or "quiet")
    end

    frame.usageText:SetText(usageTextFor(db))

    local modifierOnly = parsed and parsed.isModifierOnly
    local wheelCastActive = modifierOnly or db.castOnWheel
    S.SetButtonKind(frame.castWheelBtn, wheelCastActive and "selected" or "quiet")
    S.SetButtonKind(frame.castReleaseBtn, (not modifierOnly and not db.castOnWheel) and "selected" or "quiet")
    frame.castReleaseBtn:SetAlpha(modifierOnly and 0.45 or 1)

    S.SetButtonKind(frame.invertBtn, db.invertWheel and "selected" or "quiet")

    for _, b in ipairs(frame.hudModeBtns) do
        S.SetButtonKind(b, db.hudMode == b.modeValue and "selected" or "quiet")
    end
    local isPrev = NS.HUD and NS.HUD.IsPreviewing()
    S.SetButtonKind(frame.previewBtn, isPrev and "selected" or "quiet")
    frame.previewBtn:SetText(isPrev and "结束拖动" or "拖动位置")

    -- Populate learned seals
    local known = Core.GetOrderedKnownSeals()
    local shownCount = math.min(#known, MAX_SEAL_ROWS)
    if shownCount == 0 then
        frame.emptyText:Show()
    else
        frame.emptyText:Hide()
    end

    local activeBuff = Core.state.activeBuffName
    for i = 1, shownCount do
        local seal = known[i]
        local row = sealRows[i] or buildSealRow(frame, i)
        row.sealName = seal.name
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, frame.sealListTop - (i - 1) * (ROW_HEIGHT + 4))

        local isEnabled = not db.disabled[seal.name]
        row.toggle:SetText(isEnabled and "✓" or "")
        S.SetButtonKind(row.toggle, isEnabled and "selected" or "default")
        row.icon:SetTexture(seal.icon or "Interface\\Icons\\Ability_ThunderBolt")
        row.icon:SetDesaturated(not isEnabled)

        local suffix = (activeBuff == seal.name) and " |cff4fd39a（当前）|r" or ""
        row.nameText:SetText(seal.name .. suffix)
        S.SetType(row.nameText, "body", isEnabled and "text" or "muted")

        row.upBtn:SetEnabled(i > 1)
        row.downBtn:SetEnabled(i < shownCount)
        row:Show()
    end
    for i = shownCount + 1, #sealRows do
        sealRows[i]:Hide()
    end

    local listHeight = shownCount > 0 and (shownCount * (ROW_HEIGHT + 4)) or 28
    local totalHeight = math.abs(frame.sealListTop) + listHeight + 20
    frame:SetHeight(math.max(360, totalHeight))
end

function Config.Toggle()
    local f = buildFrame()
    if not f then return end
    if f:IsShown() then
        f:Hide()
    else
        Core.ScanKnownSeals()
        Core.RefreshActiveBuff()
        Config.Refresh()
        f:Show()
    end
end

function Config.Open()
    local f = buildFrame()
    if not f then return end
    Core.ScanKnownSeals()
    Core.RefreshActiveBuff()
    Config.Refresh()
    f:Show()
end
