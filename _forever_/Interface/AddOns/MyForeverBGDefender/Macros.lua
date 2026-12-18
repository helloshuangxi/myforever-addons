local addon, ns = ...
local S = MyForeverStyle

-- Anonymous, mouse-only secure action buttons. The stock OnClick runs one
-- literal /i command. No saved macro slots, automatic clicks or chat edits.
local buttons, armedKey, armedPoint
local pending, blocked
local function locked()
    return InCombatLockdown and InCombatLockdown()
end

function ns.MacroLocked()
    return buttons and locked()
end

local function command(text)
    -- Check ASCII bytes explicitly. Locale-dependent %c can match UTF-8.
    if type(text) ~= "string" or text == "" or #text > 240 or text:find("[%z\1-\31\127/|]") then return nil end
    return "/i " .. text
end

-- Attribute changes are only allowed out of combat. The nine controls are
-- transparent children of their matching, labelled HUD buttons. The eight
-- fixed calls stay armed for the displayed point. The live count never does.
local function setLine(b, line)
    if b:GetAttribute("macrotext1") ~= line then b:SetAttribute("macrotext1", line) end
end

local function cover(text)
    local guard = ns.frame.macroGuard
    if text then
        guard.text:SetText(text)
        guard:Show()
    else
        guard:Hide()
    end
end

function ns.SyncMacros()
    if not buttons then return end
    local live = ns.key and ns.point and ns.Route(false, false)
    if locked() then
        -- A normal, opaque mouse-blocking notice replaces the calls on
        -- invalidation. Never move, hide or edit secure buttons in combat.
        if not live or ns.key ~= armedKey or ns.point ~= armedPoint or ns.macroExpired then
            cover("宏已暂停 · 脱战后更新")
        else
            cover(nil)
        end
        return
    end
    cover(nil)
    ns.macroExpired = nil
    armedKey, armedPoint = nil, nil
    if live then armedKey, armedPoint = ns.key, ns.point end
    for i = 1, #ns.actions do
        setLine(buttons[i], command(ns.Message(armedPoint, i)))
    end
    setLine(buttons.near, nil)
end

function ns.MacroStatus()
    if not buttons then return "宏按钮待就绪" end
    if ns.macroExpired or not armedKey or ns.frame.macroGuard:IsShown() then return "副本宏暂停" end
    return "副本宏 · " .. armedPoint .. (locked() and "（战斗锁定）" or "")
end

function ns.MacroBlocked(source)
    if pending and ns.Public(source) == addon then blocked = true end
end

-- PreClick prepares no more than one command. In combat the protected
-- action was set before combat, and PreClick is *not* a cancellation hook.
local function before(b, mouse)
    pending, blocked = nil, nil
    if mouse ~= "LeftButton" then return end
    if locked() then
        if b.index and armedPoint and not ns.frame.macroGuard:IsShown() then
            pending = ns.Message(armedPoint, b.index)
        end
        return
    end
    local key, point, demo = ns.key, ns.point, ns.preview
    ns.Refresh()
    setLine(b, nil)
    if not key or ns.hidden or key ~= ns.key or demo ~= ns.preview then return end
    if demo or (not point and b.index) then
        if b.index then ns.Report(b.index, true) else ns.ReportNearby(nil, "RightButton") end
        return
    end
    if point ~= ns.point then
        ns.Say("防守点已变化，请核对后再点。")
        return
    end
    local text
    if b.index then
        text = ns.Message(point, b.index)
    else
        text = ns.NearbyMessage()
    end
    if not text then return end
    local allowed, reason = ns.Route(not b.index, false)
    if not allowed then ns.Say(reason); return end
    if ns.IsDuplicate(text) then return end
    local line = command(text)
    if not line then return end
    ns.ShowPicker(false)
    ns.CloseCopy()
    pending = text
    setLine(b, line)
end

local function after(b, mouse)
    if mouse == "RightButton" then
        if b.index then ns.Report(b.index, true) else ns.ReportNearby(nil, mouse) end
        return
    end
    local text = pending
    pending = nil
    if not locked() then ns.SyncMacros() end
    if text then
        if blocked then
            ns.Say("游戏拦截了副本宏，未重试。右键可复制。")
        else
            ns.RecordReport(text, false)
        end
    elseif locked() and not b.index then
        ns.Say("战斗中请按实际人数点上排数字，超过 5 人点 5+。")
    end
end

function ns.InstallMacros()
    if buttons or locked() then return end
    local f = ns.frame
    local function attach(face, index)
        local b = CreateFrame("Button", nil, face, "SecureActionButtonTemplate")
        if not b:IsProtected() then b:Hide(); return end
        b.index = index
        b:SetAllPoints(face)
        b:EnableMouse(true)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetAttribute("useOnKeyDown", false)
        b:SetAttribute("type1", "macro")
        b:SetScript("PreClick", before)
        b:SetScript("PostClick", after)
        b:SetScript("OnEnter", function()
            if locked() then ns.SyncMacros() end
            S.HoverIn(face)
        end)
        b:SetScript("OnLeave", function() S.HoverOut(face) end)
        return b
    end
    local first = attach(f.calls[1], 1)
    if not first then return end
    buttons = { first }
    for i = 2, #ns.actions do buttons[i] = attach(f.calls[i], i) end
    buttons.near = attach(f.near)
    local guard = CreateFrame("Frame", nil, f)
    guard:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -30)
    guard:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
    guard:SetFrameLevel(first:GetFrameLevel() + 5)
    guard:EnableMouse(true)
    S.Round(guard, "outer", 1, 6)
    guard.text = S.Text(guard, "body")
    guard.text:SetPoint("CENTER")
    guard:Hide()
    f.macroGuard = guard
    ns.macroButtons = buttons
end
