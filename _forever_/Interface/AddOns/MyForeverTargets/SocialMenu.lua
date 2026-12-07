local _, NS = ...
-- 界面层级：跟随「我的无限」的层级设置（默认低，不挡背包和系统菜单）。
local function applyLayer(frame, opts)
    local Style = rawget(_G, "MyForeverStyle")
    if type(Style) == "table" and Style.ApplyLayer then return Style.ApplyLayer(frame, "targets", opts) end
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
-- Out-of-combat unified friendly Right-Click menu: WeChat whisper, trade,
-- follow, inspect, group management, copy full name, secure Set/Clear Focus,
-- and an inline row of 9 native SecureActionButtonTemplate raid-target marks.
-- The container itself stays unprotected so it can be cleanly closed when
-- combat begins; secure child buttons retain their XML-installed native OnClick.
local S = {}
NS.SocialMenu = S

local WHITE = "Interface\\Buttons\\WHITE8X8"
local BACKDROP = { bgFile = WHITE, edgeFile = WHITE, edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 } }
local MENU_WIDTH = 224
local MARK_NAMES = { "星星", "圆圈", "菱形", "三角", "月亮", "方块", "十字", "骷髅" }

local function styleColor(name, alpha)
    if MyForeverStyle and type(MyForeverStyle.Color) == "function" then
        return MyForeverStyle.Color(name, alpha)
    end
    if name == "accent" then return 0.42, 0.82, 0.58, alpha or 1 end
    if name == "accentSoft" then return 0.14, 0.28, 0.22, alpha or 1 end
    if name == "surface" then return 0.10, 0.12, 0.16, alpha or 1 end
    if name == "secondary" then return 0.72, 0.76, 0.82, alpha or 1 end
    if name == "line" then return 0.22, 0.26, 0.34, alpha or 1 end
    return 0.06, 0.08, 0.11, alpha or 0.98
end

local function notify(msg, short, kind)
    if type(NS.Notify) == "function" then NS.Notify(msg, short, kind)
    elseif type(NS.Print) == "function" then NS.Print(msg) end
end

local function chatAPI()
    local api = rawget(_G, "MyForeverChatAPI")
    return type(api) == "table" and api or nil
end

local function safeFocusName(value)
    if not NS.Public(value) or type(value) ~= "string" or value == "" or #value > 255
        or value:find("[%z\1-\31\127%[%]|;/\\]")
        or value:match("^%s") or value:match("%s$") then return nil end
    return value
end

local function setMarkTexture(texture, index)
    if SetRaidTargetIconTexture then
        texture:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
        SetRaidTargetIconTexture(texture, index)
    else
        texture:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. index)
    end
end

function S.UnreadCount(targetName)
    if not NS.Public(targetName) or type(targetName) ~= "string" or targetName == "" then return 0 end
    local api = chatAPI()
    if not api or type(api.GetUnreadWhisperCount) ~= "function" then return 0 end
    local ok, count = pcall(api.GetUnreadWhisperCount, targetName)
    if not ok or not NS.Number(count) or count <= 0 then return 0 end
    return math.floor(count)
end

local function verifyLiveUnit(snap)
    if NS.InCombat() then
        notify("战斗中暂不可执行此操作。", "战斗中暂停", "pending")
        return false
    end
    if not snap or not NS.ValidToken(snap.unit) or not snap.guid then
        notify("目标信息已失效，请重新右键。", "目标已失效", "pending")
        return false
    end
    if NS.Read(UnitGUID, snap.unit) ~= snap.guid then
        notify("该格单位身份已变化，未执行操作；请重新右键。", "目标已变化", "pending")
        return false
    end
    return true
end

function S.OpenWhisper(snap)
    if not snap or type(snap.targetName) ~= "string" or snap.targetName == "" then return false end
    local api = chatAPI()
    if api and type(api.OpenWhisper) == "function" then
        local ok, opened, err = pcall(api.OpenWhisper, snap.targetName, { quick = true })
        if ok and opened then return true end
        if ok and type(err) == "string" and err ~= "" then
            notify(err, "无法私聊", "pending")
            return false
        end
    end
    if type(ChatFrame_SendTell) == "function" then
        local ok = pcall(ChatFrame_SendTell, snap.targetName)
        return ok
    end
    notify("当前未检测到可用的私聊入口。", "无法私聊", "pending")
    return false
end

function S.StartTrade(snap)
    if not verifyLiveUnit(snap) then return false end
    if snap.isSelf then return false end
    if type(CheckInteractDistance) == "function" and NS.Read(CheckInteractDistance, snap.unit, 2) == false then
        notify("距离过远，无法发起交易；可先点「跟随」靠近后再试。", "超出交易距离", "pending")
        return false
    end
    if type(InitiateTrade) ~= "function" then
        notify("当前客户端交易接口不可用。", "接口不可用", "pending")
        return false
    end
    local ok = pcall(InitiateTrade, snap.unit)
    if not ok then
        notify("发起交易失败，请确认对方在线且在交易范围内。", "交易失败", "pending")
        return false
    end
    return true
end

function S.Follow(snap)
    if not verifyLiveUnit(snap) or snap.isSelf then return false end
    if type(FollowUnit) ~= "function" then return false end
    return pcall(FollowUnit, snap.unit)
end

function S.Inspect(snap)
    if not verifyLiveUnit(snap) or snap.isSelf then return false end
    if type(InspectUnit) ~= "function" then return false end
    return pcall(InspectUnit, snap.unit)
end

function S.Invite(snap)
    if NS.InCombat() then
        notify("战斗中暂不可发送组队邀请。", "战斗中暂停", "pending")
        return false
    end
    if not snap or snap.isSelf or type(snap.targetName) ~= "string" or snap.targetName == "" then return false end
    local inviteFn = C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit
    if type(inviteFn) ~= "function" then return false end
    local ok = pcall(inviteFn, snap.targetName)
    if ok then notify("已向 " .. snap.name .. " 发送入队邀请。", "已发送邀请", "success") end
    return ok
end

function S.ToggleAssistant(snap)
    if not verifyLiveUnit(snap) or snap.isSelf then return false end
    local fn = snap.targetIsAssistant and DemoteAssistant or PromoteToAssistant
    if type(fn) ~= "function" then return false end
    return pcall(fn, snap.unit)
end

function S.PromoteLeader(snap)
    if not verifyLiveUnit(snap) or snap.isSelf then return false end
    if type(PromoteToLeader) ~= "function" then return false end
    return pcall(PromoteToLeader, snap.unit)
end

function S.RemoveMember(snap)
    if NS.InCombat() then
        notify("战斗中暂不可移除队员。", "战斗中暂停", "pending")
        return false
    end
    if not snap or snap.isSelf or type(snap.targetName) ~= "string" or snap.targetName == "" then return false end
    if type(UninviteUnit) ~= "function" then return false end
    return pcall(UninviteUnit, snap.targetName)
end

function S.ShowCopyBox(targetName)
    if not NS.Public(targetName) or type(targetName) ~= "string" or targetName == "" then return false end
    if not S.copyFrame then
        local box = CreateFrame("Frame", "MyForeverTargetsCopyName", UIParent, "BackdropTemplate")
        box:SetSize(244, 68)
        box:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
        applyLayer(box)
        box:SetFrameLevel(50)
        box:SetClampedToScreen(true)
        box:EnableMouse(true)
        box:SetBackdrop(BACKDROP)
        box:SetBackdropColor(styleColor("outer", 0.98))
        box:SetBackdropBorderColor(styleColor("accent"))
        if MyForeverStyle and type(MyForeverStyle.Round) == "function" then
            pcall(MyForeverStyle.Round, box, "outer", 0.98, 8)
        end
        if type(UISpecialFrames) == "table" then
            UISpecialFrames[#UISpecialFrames + 1] = "MyForeverTargetsCopyName"
        end
        local title = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        local font = title:GetFont()
        if font then title:SetFont(font, 11, "OUTLINE") end
        title:SetPoint("TOPLEFT", 10, -8)
        title:SetTextColor(styleColor("text"))
        title:SetText("按 Ctrl+C 复制角色全名")

        local close = CreateFrame("Button", nil, box)
        close:SetSize(18, 18)
        close:SetPoint("TOPRIGHT", -6, -5)
        close.label = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        if font then close.label:SetFont(font, 13, "OUTLINE") end
        close.label:SetPoint("CENTER")
        close.label:SetText("×")
        close:SetScript("OnClick", function() box:Hide() end)

        local edit = CreateFrame("EditBox", nil, box, "BackdropTemplate")
        edit:SetSize(224, 24)
        edit:SetPoint("BOTTOMLEFT", 10, 10)
        edit:SetAutoFocus(false)
        edit:SetBackdrop(BACKDROP)
        edit:SetBackdropColor(styleColor("surface"))
        edit:SetBackdropBorderColor(styleColor("line"))
        if font then edit:SetFont(font, 12, "") end
        edit:SetTextColor(styleColor("text"))
        edit:SetScript("OnEscapePressed", function() box:Hide() end)
        edit:SetScript("OnEnterPressed", function() box:Hide() end)
        box.edit = edit
        S.copyFrame = box
    end
    S.copyFrame.edit:SetText(targetName)
    S.copyFrame:Show()
    if S.copyFrame.edit.SetFocus then S.copyFrame.edit:SetFocus() end
    if S.copyFrame.edit.HighlightText then S.copyFrame.edit:HighlightText() end
    return true
end

-- Configure the secure Focus button before hardware click (OOC only).
-- Stable tokens use native *type1="focus"; nameplateN uses the verified exact-
-- name OOC macro restoring the prior target.
local function prepareFocusButton(btn, snap)
    if NS.InCombat() then return false end
    btn:SetAttribute("*type1", nil)
    btn:SetAttribute("*macrotext1", nil)
    btn:SetAttribute("unit", nil)
    if not snap or not NS.ValidToken(snap.unit) or not snap.guid then return false end
    if NS.Read(UnitGUID, snap.unit) ~= snap.guid then
        notify("该格单位身份已变化，未更改焦点；请重新右键。", "目标已变化", "pending")
        return false
    end
    local currentFocus = NS.Read(UnitGUID, "focus")
    if type(currentFocus) == "string" and currentFocus == snap.guid then
        btn:SetAttribute("*type1", "macro")
        btn:SetAttribute("*macrotext1", "/clearfocus")
        return true
    end
    if not snap.unit:match("^nameplate%d+$") then
        btn:SetAttribute("unit", snap.unit)
        btn:SetAttribute("*type1", "focus")
        return true
    end
    local targetGUID = NS.Read(UnitGUID, "target")
    if type(targetGUID) == "string" and targetGUID == snap.guid then
        btn:SetAttribute("*type1", "macro")
        btn:SetAttribute("*macrotext1", "/stopmacro [combat]\n/focus [@target,exists]")
        return true
    end
    local name = safeFocusName(snap.targetName)
    if not name then
        notify("目标全名暂不可读取，无法设为焦点。", "无法设焦点", "pending")
        return false
    end
    local hasTarget = NS.Read(UnitExists, "target") == true
    local macro = table.concat({
        "/stopmacro [combat]",
        "/cleartarget [nocombat]",
        "/targetexact [nocombat] " .. name,
        "/focus [@target,exists]",
        hasTarget and "/targetlasttarget" or "/cleartarget",
    }, "\n")
    if #macro > 1023 then return false end
    btn:SetAttribute("*type1", "macro")
    btn:SetAttribute("*macrotext1", macro)
    return true
end

local function prepareMarkerButton(markBtn, snap)
    if NS.InCombat() then return false end
    markBtn:SetAttribute("*type1", nil)
    markBtn:SetAttribute("unit", nil)
    if not snap or not NS.ValidToken(snap.unit) or not snap.guid then return false end
    if NS.Read(UnitGUID, snap.unit) ~= snap.guid then
        notify("该格单位身份已变化，未修改标记；请重新右键。", "目标已变化", "pending")
        return false
    end
    markBtn:SetAttribute("unit", snap.unit)
    markBtn:SetAttribute("*type1", "raidtarget")
    return true
end

local function ensureMenu()
    if S.menu then return S.menu end
    local m = CreateFrame("Frame", "MyForeverTargetsSocialMenu", UIParent, "BackdropTemplate")
    m:SetSize(MENU_WIDTH, 160)
    applyLayer(m)
    m:SetFrameLevel(45)
    m:SetClampedToScreen(true)
    m:EnableMouse(true)
    m:SetBackdrop(BACKDROP)
    m:SetBackdropColor(styleColor("outer", 0.98))
    m:SetBackdropBorderColor(styleColor("line"))
    if MyForeverStyle and type(MyForeverStyle.Round) == "function" then
        pcall(MyForeverStyle.Round, m, "outer", 0.98, 8)
    end
    if type(UISpecialFrames) == "table" then
        UISpecialFrames[#UISpecialFrames + 1] = "MyForeverTargetsSocialMenu"
    end

    m.title = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local font = m.title:GetFont()
    if font then m.title:SetFont(font, 11, "OUTLINE") end
    m.title:SetPoint("TOPLEFT", 10, -8)
    m.title:SetPoint("TOPRIGHT", -24, -8)
    m.title:SetJustifyH("LEFT")
    m.title:SetWordWrap(false)
    m.title:SetTextColor(styleColor("text"))

    local close = CreateFrame("Button", nil, m)
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", -5, -4)
    close.label = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if font then close.label:SetFont(font, 13, "OUTLINE") end
    close.label:SetPoint("CENTER")
    close.label:SetText("×")
    close:SetScript("OnClick", function() m:Hide() end)
    m.close = close

    -- Ordinary OOC social / group action buttons
    m.buttons = {}
    for i = 1, 9 do
        local b = CreateFrame("Button", nil, m, "BackdropTemplate")
        b:SetSize(MENU_WIDTH - 16, 22)
        b:SetBackdrop(BACKDROP)
        b:SetBackdropColor(styleColor("surface"))
        b:SetBackdropBorderColor(styleColor("line"))
        b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        if font then b.label:SetFont(font, 11, "OUTLINE") end
        b.label:SetPoint("LEFT", 8, 0)
        b.label:SetPoint("RIGHT", -8, 0)
        b.label:SetJustifyH("LEFT")
        b.label:SetTextColor(styleColor("text"))
        b:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(styleColor("accent")) end)
        b:SetScript("OnLeave", function(self) self:SetBackdropBorderColor(styleColor(self.highlight and "accent" or "line")) end)
        b:SetScript("OnClick", function(self)
            local handler = self.handler
            local snap = m.snapshot
            m:Hide()
            if type(handler) == "function" then handler(snap) end
        end)
        b:Hide()
        m.buttons[i] = b
    end

    -- Native secure Focus / ClearFocus button (leaves XML OnClick untouched)
    local focusBtn = CreateFrame("Button", "MyForeverTargetsSocialFocus", m, "SecureActionButtonTemplate,BackdropTemplate")
    focusBtn.nativeClick = focusBtn:GetScript("OnClick")
    focusBtn:SetSize(MENU_WIDTH - 16, 22)
    focusBtn:RegisterForClicks("AnyUp")
    focusBtn:SetAttribute("useOnKeyDown", false)
    focusBtn:SetBackdrop(BACKDROP)
    focusBtn:SetBackdropColor(styleColor("surface"))
    focusBtn:SetBackdropBorderColor(styleColor("line"))
    focusBtn.label = focusBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if font then focusBtn.label:SetFont(font, 11, "OUTLINE") end
    focusBtn.label:SetPoint("LEFT", 8, 0)
    focusBtn.label:SetPoint("RIGHT", -8, 0)
    focusBtn.label:SetJustifyH("LEFT")
    focusBtn.label:SetTextColor(1, 0.86, 0.40, 1)
    focusBtn.label:SetText("设为焦点")
    focusBtn:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(1, 0.80, 0.25, 1) end)
    focusBtn:SetScript("OnLeave", function(self) self:SetBackdropBorderColor(styleColor("line")) end)
    focusBtn:HookScript("PreClick", function(self) prepareFocusButton(self, m.snapshot) end)
    focusBtn:HookScript("PostClick", function()
        if not NS.InCombat() then m:Hide() end
    end)
    m.focusBtn = focusBtn

    -- Inline row of 9 native secure raid-target buttons (Clear + 1..8)
    m.markLabel = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if font then m.markLabel:SetFont(font, 10, "OUTLINE") end
    m.markLabel:SetTextColor(styleColor("secondary"))
    m.markLabel:SetText("团队标记（不切目标）")

    m.markers = {}
    for i = 0, 8 do
        local mark = CreateFrame("Button", "MyForeverTargetsSocialMark" .. i, m, "SecureActionButtonTemplate,BackdropTemplate")
        mark.nativeClick = mark:GetScript("OnClick")
        mark:SetSize(21, 21)
        mark:RegisterForClicks("AnyUp")
        mark:SetAttribute("useOnKeyDown", false)
        mark:SetAttribute("*type1", nil)
        mark:SetAttribute("*marker1", i)
        mark:SetAttribute("*action1", i == 0 and "clear" or "set")
        mark:SetBackdrop(BACKDROP)
        mark:SetBackdropColor(styleColor("surface"))
        mark:SetBackdropBorderColor(styleColor("line"))
        if i == 0 then
            mark.label = mark:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if font then mark.label:SetFont(font, 10, "OUTLINE") end
            mark.label:SetPoint("CENTER")
            mark.label:SetTextColor(styleColor("secondary"))
            mark.label:SetText("清")
        else
            mark.icon = mark:CreateTexture(nil, "ARTWORK")
            mark.icon:SetSize(16, 16)
            mark.icon:SetPoint("CENTER")
            setMarkTexture(mark.icon, i)
        end
        local markName = i == 0 and "清除标记" or MARK_NAMES[i]
        mark:SetScript("OnEnter", function(self)
            self:SetBackdropBorderColor(styleColor("accent"))
            if GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(markName)
                GameTooltip:AddLine("直接为该目标打标记，不切换当前目标。", 0.82, 0.85, 0.9, true)
                GameTooltip:Show()
            end
        end)
        mark:SetScript("OnLeave", function(self)
            self:SetBackdropBorderColor(styleColor("line"))
            if GameTooltip then GameTooltip:Hide() end
        end)
        mark:HookScript("PreClick", function(self) prepareMarkerButton(self, m.snapshot) end)
        mark:HookScript("PostClick", function()
            if not NS.InCombat() then m:Hide() end
        end)
        m.markers[i] = mark
    end

    m:SetScript("OnHide", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    -- Securely hide the menu when combat starts since its Focus/Mark children
    -- are SecureActionButtonTemplate frames.
    if type(RegisterStateDriver) == "function" and type(SecureHandlerSetFrameRef) == "function" then
        local guard = CreateFrame("Frame", "MyForeverTargetsSocialCombatGuard", UIParent, "SecureHandlerStateTemplate")
        SecureHandlerSetFrameRef(guard, "menu", m)
        guard:SetAttribute("_onstate-combat", [[
            if newstate == "combat" then
                local menu = self:GetFrameRef("menu")
                if menu and menu:IsShown() then menu:Hide() end
            end
        ]])
        RegisterStateDriver(guard, "combat", "[combat] combat; idle")
        m.combatGuard = guard
    end

    m:Hide()
    S.menu = m
    return m
end

local function isUnitInMyGroup(unit, isSelf)
    if isSelf then return true end
    if type(unit) == "string" and (unit:match("^party%d+$") or unit:match("^raid%d+$")) then return true end
    if NS.Read(UnitInParty, unit) == true or NS.Read(UnitInRaid, unit) ~= nil then return true end
    return false
end

function S.BuildActions(snap)
    local actions = {}
    if not snap.isSelf then
        local unread = S.UnreadCount(snap.targetName)
        local hasChat = chatAPI() ~= nil
        local whisperLabel = unread > 0 and ("微信私聊（" .. unread .. "条未读）")
            or (hasChat and "微信私聊" or "私聊")
        actions[#actions + 1] = { key = "whisper", label = whisperLabel, highlight = unread > 0, handler = S.OpenWhisper }
        actions[#actions + 1] = { key = "trade", label = "发起交易", handler = S.StartTrade }
        actions[#actions + 1] = { key = "follow", label = "跟随", handler = S.Follow }
        actions[#actions + 1] = { key = "inspect", label = "观察装备", handler = S.Inspect }
        if not snap.isTeammate then
            actions[#actions + 1] = { key = "invite", label = "邀请入队", handler = S.Invite }
        elseif snap.playerIsLeader then
            if snap.inRaid then
                actions[#actions + 1] = {
                    key = "assistant",
                    label = snap.targetIsAssistant and "取消团队助理" or "设为团队助理",
                    handler = S.ToggleAssistant,
                }
            end
            actions[#actions + 1] = { key = "promote", label = snap.inRaid and "移交团长" or "移交队长", handler = S.PromoteLeader }
            actions[#actions + 1] = { key = "uninvite", label = snap.inRaid and "移出团队" or "移出队伍", handler = S.RemoveMember }
        end
    end
    actions[#actions + 1] = {
        key = "copy",
        label = "复制全名",
        handler = function(item) S.ShowCopyBox(item.targetName) end,
    }
    return actions
end

function S.Open(row)
    if NS.InCombat() then
        notify("战斗中暂不可打开右键菜单；Ctrl+右键可快速标记。", "战斗中暂停", "pending")
        return false
    end
    if not row or row.side ~= "friendly" or not NS.ValidToken(row.unit) then return false end
    local data = NS.ReadUnit and NS.ReadUnit(row.unit, "friendly")
    if not data or not data.guid or data.guid ~= row.expectedGUID then return false end

    local isSelf = row.unit == "player" or NS.Read(UnitIsUnit, row.unit, "player") == true
    local inRaid = NS.Read(IsInRaid) == true
    local focusGUID = NS.Read(UnitGUID, "focus")
    local isFocused = type(focusGUID) == "string" and focusGUID == data.guid
    local snap = {
        unit = row.unit,
        guid = data.guid,
        name = data.name,
        targetName = data.targetName or data.name,
        isSelf = isSelf,
        isFocused = isFocused,
        inRaid = inRaid,
        isTeammate = isUnitInMyGroup(row.unit, isSelf),
        playerIsLeader = NS.Read(UnitIsGroupLeader, "player") == true,
        targetIsAssistant = data.assistant == true or NS.Read(UnitIsGroupAssistant, row.unit) == true,
    }

    local m = ensureMenu()
    m.snapshot = snap
    m.title:SetText(data.name)

    local y = -28
    local actions = S.BuildActions(snap)
    for i, b in ipairs(m.buttons) do
        local item = actions[i]
        if item then
            b.actionKey = item.key
            b.handler = item.handler
            b.highlight = item.highlight == true
            b.label:SetText(item.label)
            b.label:SetTextColor(styleColor(b.highlight and "accent" or "text"))
            b:SetBackdropColor(styleColor(b.highlight and "accentSoft" or "surface"))
            b:SetBackdropBorderColor(styleColor(b.highlight and "accent" or "line"))
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 8, y)
            b:Show()
            y = y - 25
        else
            b.actionKey, b.handler = nil, nil
            b:Hide()
        end
    end

    -- Secure Focus / ClearFocus row
    m.focusBtn.label:SetText(isFocused and "取消焦点" or "设置焦点")
    prepareFocusButton(m.focusBtn, snap)
    m.focusBtn:ClearAllPoints()
    m.focusBtn:SetPoint("TOPLEFT", 8, y - 3)
    m.focusBtn:Show()
    y = y - 30

    -- Inline secure raid-target icons row
    m.markLabel:ClearAllPoints()
    m.markLabel:SetPoint("TOPLEFT", 10, y - 2)
    y = y - 16
    for i = 0, 8 do
        local mark = m.markers[i]
        mark:SetAttribute("unit", snap.unit)
        mark:SetAttribute("*type1", "raidtarget")
        mark:ClearAllPoints()
        mark:SetPoint("TOPLEFT", 9 + i * 23, y)
        mark:Show()
    end
    y = y - 28

    m:SetHeight(-y)
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", row, "TOPRIGHT", 6, 0)
    m:Show()
    return true
end

function S.Close()
    if S.menu and not NS.InCombat() then S.menu:Hide() end
    if S.copyFrame then S.copyFrame:Hide() end
end
