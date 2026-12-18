local _, ns = ...
local S = MyForeverStyle
local WIDTH, HEIGHT = 252, 132
local frame, picker, mapName, pointName, pickButton
local moving = false

-- Store the centre in UIParent units, so changing scale doesn't move the HUD.
local function savePosition()
    local x, y = frame:GetCenter()
    if not x or not y then return end
    local scale = frame:GetScale()
    ns.db.x = x * scale - UIParent:GetWidth() / 2
    ns.db.y = y * scale - UIParent:GetHeight() / 2
end

function ns.StopDrag()
    if not moving then return end
    if ns.MacroLocked() then ns.placePending = true; return end
    moving = false
    frame:StopMovingOrSizing()
    S.SnapToGrid(frame)
    savePosition()
end

function ns.Place()
    if ns.MacroLocked() then ns.placePending = true; return end
    ns.placePending = nil
    ns.CloseCopy()
    ns.StopDrag()
    picker:Hide()
    frame:SetScale(ns.db.scale)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", ns.db.x / ns.db.scale, ns.db.y / ns.db.scale)
end

function ns.ShowPicker(open)
    if open then ns.CloseCopy() end
    if not open or not ns.key then picker:Hide(); return end
    local map = ns.maps[ns.key]
    local cols = map.columns
    local stride = (WIDTH - 12) / cols
    local height = 12 + 28 * math.ceil(#map.choices / cols)
    picker:SetSize(WIDTH, height)
    picker:ClearAllPoints()
    if (frame:GetBottom() or 0) >= height + 4 then
        picker:SetPoint("TOP", frame, "BOTTOM", 0, -4)
    else
        picker:SetPoint("BOTTOM", frame, "TOP", 0, 4)
    end
    for i, b in ipairs(picker.buttons) do
        local point = map.choices[i]
        if point then
            b:SetWidth(stride - 4)
            b:SetPoint("TOPLEFT", picker, "TOPLEFT", 8 + ((i - 1) % cols) * stride,
                -8 - math.floor((i - 1) / cols) * 28)
            b:SetText(point)
            S.SetButtonKind(b, (ns.picked or "自动") == point and "primary" or "default")
            b:Show()
        else
            b:Hide()
        end
    end
    picker:Show()
end

function ns.RenderNearby()
    local label = ns.preview and "演示敌方  3 人" or ns.scanIssue
        or ("附近敌方  " .. (ns.nearby or "—") .. " 人")
    local pending = ns.watch and ns.watch.pending
    local kind = pending and "primary" or "selected"
    if frame.near.styleKind ~= kind then S.SetButtonKind(frame.near, kind) end
    if ns.MacroLocked() and not ns.preview and not ns.scanIssue and ns.nearby and ns.nearby > 0 then
        local _, actual = ns.Observe()
        if ns.picked and actual ~= ns.picked then
            label = "手选点 · 请核对"
        else
            label = ns.nearby .. " 人 · 点 " .. (ns.nearby > 5 and "5+" or ns.nearby)
        end
    elseif pending then
        label = (ns.macroButtons and "副本报 " or "复制 ") .. pending .. " 人"
    end
    if label ~= frame.near:GetText() then frame.near:SetText(label) end
    local toggle = not ns.watch and "守点  关" or ns.watch.confirm and (ns.macroButtons and "守点  手动报" or "守点  仅提醒") or "自动报点  开"
    if toggle ~= frame.watch:GetText() then
        frame.watch:SetText(toggle)
        S.SetButtonKind(frame.watch, ns.watch and "primary" or "default")
    end
end

function ns.Render()
    if not ns.key or ns.hidden then
        if not ns.MacroLocked() then frame:Hide() end
        return
    end
    local map = ns.maps[ns.key]
    local title = ns.preview and ("预览 · " .. (ns.key == "ab" and "阿拉希" or "战歌")) or map.name
    mapName:SetText(title)
    mapName:SetTextColor(S.Color(ns.preview and "warning" or "secondary"))
    local mode = ns.picked and S.Paint("warning", "手选") or S.Paint("accent", "自动")
    pointName:SetText(ns.point and (mode .. "  " .. ns.point) or S.Paint("warning", "请选择防守点"))
    pickButton:SetText(ns.point and "换点" or "选点")
    S.SetButtonKind(pickButton, ns.point and "selected" or "primary")
    ns.RenderNearby()
    if not ns.MacroLocked() then frame:Show() end
end

-- Text written by addons into the native chat edit box can still be
-- rejected on Enter. Keep the entire /i line in our own short-lived field.
-- The player controls the clipboard, native chat and final send.
function ns.CloseCopy()
    if not ns.copy then return end
    ns.copy = nil
    local panel = frame.copyPanel
    panel.edit:ClearFocus()
    panel.edit:SetText("")
    panel:Hide()
end

function ns.CheckCopy(count, issue)
    local copy = ns.copy
    if not copy then return end
    if GetTime() >= copy.expires or copy.key ~= ns.key or copy.point ~= ns.point
        or (copy.count and (issue or count ~= copy.count or ns.Read(UnitIsDeadOrGhost, "player") ~= false))
        or not ns.Route(copy.count ~= nil, false) then
        ns.CloseCopy()
    end
end

local function createCopyPanel()
    local panel = CreateFrame("Frame", nil, frame)
    frame.copyPanel = panel
    panel:Hide()
    panel:SetSize(WIDTH, 58)
    panel:EnableMouse(true)
    S.Panel(panel, "hud")
    local hint = S.Text(panel, "secondary", WIDTH - 32, "复制整行 · Esc 关闭 · 粘贴到原生聊天框")
    hint:SetPoint("TOPLEFT", panel, "TOPLEFT", 9, -6)
    local close = S.CloseButton(panel, ns.CloseCopy)
    close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -3, -2)
    local edit, holder = S.Input(panel, WIDTH - 14, 26)
    panel.edit = edit
    holder:SetPoint("BOTTOM", panel, "BOTTOM", 0, 6)
    S.SetType(edit, "secondary", "text")
    edit:SetScript("OnEscapePressed", ns.CloseCopy)
    edit:SetScript("OnEnterPressed", ns.CloseCopy)
    edit:HookScript("OnEditFocusLost", ns.CloseCopy)
    edit:SetScript("OnTextChanged", function(_, byPlayer)
        if byPlayer then ns.CloseCopy() end
    end)
end

function ns.ShowCopy(message, nearby)
    local allowed, reason = ns.Route(nearby, false)
    if not allowed then return false, reason end
    local panel = frame.copyPanel
    local focus = ns.Read(GetCurrentKeyBoardFocus)
    if (focus and focus ~= panel.edit) or ns.Read(ChatFrameUtil and ChatFrameUtil.GetActiveWindow) then
        return false, "请先结束当前输入，再点报数按钮。"
    end
    ns.CloseCopy()
    ns.ShowPicker(false)
    panel:ClearAllPoints()
    if (frame:GetTop() or 0) + 62 <= UIParent:GetHeight() / frame:GetScale() then
        panel:SetPoint("BOTTOM", frame, "TOP", 0, 4)
    else
        panel:SetPoint("TOP", frame, "BOTTOM", 0, -4)
    end
    ns.copy = { key = ns.key, point = ns.point, count = nearby and ns.nearby or nil, expires = GetTime() + 12 }
    panel:Show()
    panel.edit:SetText("/i " .. message)
    panel.edit:SetFocus()
    panel.edit:HighlightText()
    return true
end

function ns.CreateUI()
    frame = CreateFrame("Frame", "MyForeverBGDefenderFrame", UIParent)
    ns.frame = frame
    frame:Hide()
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetDontSavePosition(true)
    S.Panel(frame, "hud")
    S.layerAddons.bgdefender = "战场防御者"
    S.ApplyLayer(frame, "bgdefender")
    S.RegisterLayout(frame, "战场防御者", {
        save = savePosition, reset = ns.Reset,
        scale = { get = function() return ns.db.scale end, set = ns.Scale, min = 0.7, max = 2, step = 0.1 },
    })

    local bar = CreateFrame("Frame", nil, frame)
    frame.bar = bar
    bar:SetSize(178, 32)
    bar:SetPoint("TOPLEFT")
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function()
        if ns.db.locked or ns.MacroLocked() then return end
        ns.ShowPicker(false)
        S.BeginDrag(frame)
        moving = true
        frame:StartMoving()
    end)
    bar:SetScript("OnDragStop", ns.StopDrag)
    mapName = S.Text(bar, "secondary", 76)
    mapName:SetPoint("LEFT", bar, "LEFT", 10, 0)
    pointName = S.Text(bar, "body", 94)
    pointName:SetPoint("RIGHT", bar, "RIGHT", -1, 0)
    pointName:SetJustifyH("CENTER")
    frame.pointName = pointName

    pickButton = S.Button(frame, "选点", 42, 22, function()
        ns.ShowPicker(not picker:IsShown())
    end, "selected")
    frame.pickButton = pickButton
    pickButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 180, -5)
    frame.close = S.CloseButton(frame, ns.Close)
    frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -5)

    frame.calls = {}
    for i, action in ipairs(ns.actions) do
        local count = i <= 6
        local b = S.Button(frame, action[1], count and 36 or 116, count and 32 or 28,
            function(_, button) ns.Report(i, button == "RightButton") end)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        frame.calls[i] = b
        if count then
            b:SetPoint("TOPLEFT", frame, "TOPLEFT", 8 + (i - 1) * 40, -32)
            S.SetType(b.label, "value", i == 6 and "warning" or "text")
        else
            b:SetPoint("TOPLEFT", frame, "TOPLEFT", 8 + (i - 7) * 120, -68)
            S.SetType(b.label, "body", i == 7 and "danger" or "success")
        end
    end

    frame.near = S.Button(frame, "", 116, 24, ns.ReportNearby, "selected")
    frame.near:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame.near:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -100)
    frame.watch = S.Button(frame, "", 116, 24, ns.ToggleWatch)
    frame.watch:SetPoint("TOPLEFT", frame, "TOPLEFT", 128, -100)
    frame:SetScript("OnUpdate", ns.UpdateNearby)

    picker = CreateFrame("Frame", nil, frame)
    frame.picker = picker
    picker:Hide()
    picker:EnableMouse(true)
    S.Round(picker, "outer", 0.97, 10)
    picker.buttons = {}
    local total = math.max(#ns.maps.ab.choices, #ns.maps.wsg.choices)
    for i = 1, total do
        picker.buttons[i] = S.Button(picker, "", 76, 24, function() ns.Choose(i) end)
    end
    createCopyPanel()
    frame:SetScript("OnHide", function() ns.CloseCopy(); ns.StopDrag(); picker:Hide() end)
    ns.Place()
end
