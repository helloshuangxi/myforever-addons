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
-- Phase 1 Raid Helper utilities: ready-check state, incoming resurrection,
-- role/leader/subgroup metadata, group-transition auto-tab, leader actions,
-- out-of-combat raid audit, and an unprotected collapsible drawer.
local R = {
    readyActive = false,
    readyExpiresAt = 0,
    readyCache = {},
    lastGroupKind = nil,
}
NS.RaidTools = R

local READY_LINGER_SECONDS = 6
local ROLE_ORDER = { TANK = 1, HEALER = 2, DAMAGER = 3 }
local VALID_ROLES = { TANK = true, HEALER = true, DAMAGER = true }
local VALID_READY = { ready = true, notready = true, waiting = true }

-- Classic permanent group-buff families inspected only when aura data is public.
local GROUP_BUFF_FAMILIES = {
    { label = "耐力", keywords = { "真言术：韧", "坚韧祷言", "Fortitude" } },
    { label = "智力", keywords = { "奥术智慧", "奥术光辉", "Intellect", "Brilliance" } },
    { label = "爪子", keywords = { "野性印记", "野性赐福", "Mark of the Wild", "Gift of the Wild" } },
    { label = "祝福", keywords = { "王者祝福", "强效王者祝福", "力量祝福", "强效力量祝福", "智慧祝福", "强效智慧祝福", "拯救祝福", "庇护祝福", "Blessing of" } },
}

local function nowTime()
    local t = NS.Read(GetTime)
    return NS.Number(t) and t or 0
end

local function publicGUID(unit)
    local value = NS.Read(UnitGUID, unit)
    return type(value) == "string" and value ~= "" and value or nil
end

local function readRaidRoster(index)
    if not NS.Number(index) or index < 1 or index > 40 or index % 1 ~= 0 then return nil end
    if type(GetRaidRosterInfo) ~= "function" then return nil end
    local ok, name, rank, subgroup, _, _, _, _, _, _, role = pcall(GetRaidRosterInfo, index)
    if not ok then return nil end
    local out = {}
    if NS.Public(name) and type(name) == "string" and name ~= "" then out.name = name end
    if NS.Public(rank) and NS.Number(rank) then out.rank = rank end
    if NS.Public(subgroup) and NS.Number(subgroup) and subgroup >= 1 and subgroup <= 8 and subgroup % 1 == 0 then
        out.subgroup = subgroup
    end
    if NS.Public(role) and type(role) == "string" and role ~= "" then out.raidRole = role end
    return out
end

function R.GroupKind()
    if NS.Read(IsInRaid) == true then return "raid" end
    if NS.Read(IsInGroup) == true then return "party" end
    return "solo"
end

function R.ReadGroupMeta(unit)
    if not NS.ValidToken(unit) then return {} end
    local role = NS.Read(UnitGroupRolesAssigned, unit)
    if not (type(role) == "string" and VALID_ROLES[role]) then role = nil end
    local leader = NS.Read(UnitIsGroupLeader, unit) == true
    local assistant = not leader and NS.Read(UnitIsGroupAssistant, unit) == true
    local subgroup
    local raidIndex = tonumber(unit:match("^raid(%d+)$"))
    if raidIndex then
        local info = readRaidRoster(raidIndex)
        if info then
            subgroup = info.subgroup
            if not role and info.raidRole == "MAINTANK" then role = "TANK" end
            if not leader and info.rank == 2 then leader = true; assistant = false
            elseif not leader and not assistant and info.rank == 1 then assistant = true end
        end
    end
    return {
        role = role,
        roleOrder = role and ROLE_ORDER[role] or 4,
        leader = leader,
        assistant = assistant,
        subgroup = subgroup,
    }
end

function R.HasIncomingRes(unit)
    if not NS.ValidToken(unit) then return false end
    return NS.Read(UnitHasIncomingResurrection, unit) == true
end

local function groupTokens()
    local kind = R.GroupKind()
    local tokens = {}
    if kind == "raid" then
        for i = 1, 40 do
            local unit = "raid" .. i
            if NS.Read(UnitExists, unit) == true then tokens[#tokens + 1] = unit end
        end
    elseif kind == "party" then
        tokens[#tokens + 1] = "player"
        for i = 1, 4 do
            local unit = "party" .. i
            if NS.Read(UnitExists, unit) == true then tokens[#tokens + 1] = unit end
        end
    end
    return tokens, kind
end

local function snapshotReadyStatuses()
    local tokens = groupTokens()
    for _, unit in ipairs(tokens) do
        local status = NS.Read(GetReadyCheckStatus, unit)
        local guid = publicGUID(unit)
        if guid and type(status) == "string" and VALID_READY[status] then
            R.readyCache[guid] = status
        end
    end
end

function R.ClearReadyCheck()
    R.readyActive = false
    R.readyExpiresAt = 0
    R.readyCache = {}
end

function R.GetReadyStatus(unit, guid)
    if not NS.ValidToken(unit) then return nil end
    local now = nowTime()
    if not R.readyActive and (R.readyExpiresAt <= 0 or now >= R.readyExpiresAt) then
        if R.readyExpiresAt > 0 then R.ClearReadyCheck() end
        return nil
    end
    local live = NS.Read(GetReadyCheckStatus, unit)
    if type(live) == "string" and VALID_READY[live] then
        local resolvedGUID = guid or publicGUID(unit)
        if resolvedGUID then R.readyCache[resolvedGUID] = live end
        return live
    end
    local resolvedGUID = guid or publicGUID(unit)
    return resolvedGUID and R.readyCache[resolvedGUID] or nil
end

function R.OnEvent(event)
    if event == "READY_CHECK" then
        R.readyActive = true
        R.readyExpiresAt = 0
        R.readyCache = {}
        snapshotReadyStatuses()
    elseif event == "READY_CHECK_CONFIRM" then
        if R.readyActive then snapshotReadyStatuses() end
    elseif event == "READY_CHECK_FINISHED" then
        snapshotReadyStatuses()
        R.readyActive = false
        R.readyExpiresAt = nowTime() + READY_LINGER_SECONDS
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        if R.GroupKind() == "solo" then R.ClearReadyCheck() end
        R.SyncAutoTab(event == "PLAYER_ENTERING_WORLD" and R.lastGroupKind == nil)
    end
    if R.RefreshDrawer then R.RefreshDrawer() end
end

function R.SyncAutoTab(initOnly)
    local kind = R.GroupKind()
    local previous = R.lastGroupKind
    R.lastGroupKind = kind
    if initOnly or previous == nil or previous == kind then return false end
    if not NS.DB or NS.DB.autoSwitchGroup == false then return false end
    local desired = kind == "raid" and "raid" or kind == "party" and "party" or "nearby"
    if NS.DB.friendlyTab == desired then return false end
    if type(NS.ApplySetting) == "function" then
        NS.ApplySetting("friendlyTab", desired)
        return true
    end
    return false
end

function R.CanManageGroup()
    local kind = R.GroupKind()
    if kind == "raid" then
        return NS.Read(UnitIsGroupLeader, "player") == true
            or NS.Read(UnitIsGroupAssistant, "player") == true
    elseif kind == "party" then
        return NS.Read(UnitIsGroupLeader, "player") == true
    end
    return false
end

function R.StartReadyCheck()
    local kind = R.GroupKind()
    if kind == "solo" then
        (NS.Notify or NS.Print)("当前未在小队或团队中，无法发起就位确认。", "未在队伍中", "pending")
        return false, "not_in_group"
    end
    if not R.CanManageGroup() then
        (NS.Notify or NS.Print)("需要队长、团长或助理权限才能发起就位确认。", "权限不足", "pending")
        return false, "no_permission"
    end
    if type(DoReadyCheck) ~= "function" then
        (NS.Notify or NS.Print)("当前客户端未开放就位确认接口。", "接口不可用", "pending")
        return false, "unavailable"
    end
    local ok = pcall(DoReadyCheck)
    if not ok then
        (NS.Notify or NS.Print)("发起就位确认失败，请稍后重试。", "就位确认失败", "pending")
        return false, "api_error"
    end
    return true
end

function R.StartCountdown(seconds)
    local kind = R.GroupKind()
    if kind == "solo" then
        (NS.Notify or NS.Print)("当前未在小队或团队中，无法发起开怪倒计时。", "未在队伍中", "pending")
        return false, "not_in_group"
    end
    if not R.CanManageGroup() then
        (NS.Notify or NS.Print)("需要队长、团长或助理权限才能发起开怪倒计时。", "权限不足", "pending")
        return false, "no_permission"
    end
    local duration = NS.Number(seconds) and math.floor(seconds) or 5
    duration = math.max(3, math.min(30, duration))
    local fn = C_PartyInfo and C_PartyInfo.DoCountdown
    if type(fn) ~= "function" then
        (NS.Notify or NS.Print)("当前客户端未开放开怪倒计时接口。", "接口不可用", "pending")
        return false, "unavailable"
    end
    local ok = pcall(fn, duration)
    if not ok then
        (NS.Notify or NS.Print)("发起倒计时失败，请稍后重试。", "倒计时失败", "pending")
        return false, "api_error"
    end
    return true, duration
end

local function inspectUnitBuffs(unit)
    if not (C_UnitAuras and type(C_UnitAuras.GetAuraDataByIndex) == "function") then
        return nil, false
    end
    local present = {}
    for index = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, "HELPFUL")
        if not ok then return nil, false end
        if not NS.Public(aura) then return nil, false end
        if aura == nil then break end
        if type(aura) ~= "table" then return nil, false end
        local nameOK, name = pcall(function() return aura.name end)
        if not nameOK or not NS.Public(name) then return nil, false end
        if type(name) == "string" and name ~= "" then
            for _, family in ipairs(GROUP_BUFF_FAMILIES) do
                if not present[family.label] then
                    for _, keyword in ipairs(family.keywords) do
                        if name:find(keyword, 1, true) then
                            present[family.label] = true
                            break
                        end
                    end
                end
            end
        end
    end
    return present, true
end

function R.BuildAudit()
    local tokens, kind = groupTokens()
    if kind == "solo" or #tokens == 0 then
        return nil, "当前未在小队或团队中。"
    end
    local audit = {
        kind = kind,
        total = 0,
        alive = 0,
        dead = {},
        offline = {},
        healerCount = 0,
        healerManaTotal = 0,
        healerManaReadable = 0,
        lowManaHealers = {},
        ready = 0,
        notReady = {},
        waiting = {},
        hasReadyData = R.readyActive or (R.readyExpiresAt > 0 and nowTime() < R.readyExpiresAt),
        buffScanAvailable = not NS.InCombat(),
        buffCoverage = {},
        missingBuffs = {},
    }
    for _, family in ipairs(GROUP_BUFF_FAMILIES) do
        audit.buffCoverage[family.label] = 0
        audit.missingBuffs[family.label] = {}
    end
    local seen = {}
    for _, unit in ipairs(tokens) do
        local data = NS.ReadUnit and NS.ReadUnit(unit, "friendly")
        if data and data.guid and not seen[data.guid] then
            seen[data.guid] = true
            audit.total = audit.total + 1
            local meta = R.ReadGroupMeta(unit)
            if data.offline then
                audit.offline[#audit.offline + 1] = data.name
            elseif data.dead then
                audit.dead[#audit.dead + 1] = data.name
            else
                audit.alive = audit.alive + 1
                if meta.role == "HEALER" then
                    audit.healerCount = audit.healerCount + 1
                    if data.powerToken == "MANA" and NS.Number(data.powerRatio) then
                        local pct = math.floor(data.powerRatio * 100 + 0.5)
                        audit.healerManaTotal = audit.healerManaTotal + pct
                        audit.healerManaReadable = audit.healerManaReadable + 1
                        if pct < 40 then
                            audit.lowManaHealers[#audit.lowManaHealers + 1] = data.name .. "(" .. pct .. "%)"
                        end
                    end
                end
                if audit.buffScanAvailable then
                    local present, readable = inspectUnitBuffs(unit)
                    if not readable then
                        audit.buffScanAvailable = false
                    else
                        for _, family in ipairs(GROUP_BUFF_FAMILIES) do
                            if present[family.label] then
                                audit.buffCoverage[family.label] = audit.buffCoverage[family.label] + 1
                            else
                                audit.missingBuffs[family.label][#audit.missingBuffs[family.label] + 1] = data.name
                            end
                        end
                    end
                end
            end
            if audit.hasReadyData then
                local status = R.GetReadyStatus(unit, data.guid)
                if status == "ready" then audit.ready = audit.ready + 1
                elseif status == "notready" then audit.notReady[#audit.notReady + 1] = data.name
                elseif status == "waiting" then audit.waiting[#audit.waiting + 1] = data.name end
            end
        end
    end
    if audit.healerManaReadable > 0 then
        audit.healerManaAvg = math.floor(audit.healerManaTotal / audit.healerManaReadable + 0.5)
    end
    return audit
end

local function joinNames(list, limit)
    limit = limit or 4
    if #list == 0 then return "" end
    if #list <= limit then return table.concat(list, "、") end
    local head = {}
    for i = 1, limit do head[i] = list[i] end
    return table.concat(head, "、") .. " 等" .. #list .. "人"
end

function R.FormatAuditSummary(audit)
    if type(audit) ~= "table" then return "" end
    local label = audit.kind == "raid" and "团队" or "小队"
    local parts = {
        label .. "巡检(" .. audit.total .. "人)：存活" .. audit.alive
            .. (#audit.dead > 0 and ("，死亡" .. #audit.dead .. "(" .. joinNames(audit.dead) .. ")") or "")
            .. (#audit.offline > 0 and ("，离线" .. #audit.offline .. "(" .. joinNames(audit.offline) .. ")") or ""),
    }
    if audit.healerManaAvg ~= nil then
        local mana = "治疗均蓝" .. audit.healerManaAvg .. "%"
        if #audit.lowManaHealers > 0 then
            mana = mana .. "，低蓝：" .. joinNames(audit.lowManaHealers)
        end
        parts[#parts + 1] = mana
    end
    if audit.hasReadyData then
        local readyParts = { "就绪" .. audit.ready }
        if #audit.notReady > 0 then readyParts[#readyParts + 1] = "未就绪：" .. joinNames(audit.notReady) end
        if #audit.waiting > 0 then readyParts[#readyParts + 1] = "待定：" .. joinNames(audit.waiting) end
        parts[#parts + 1] = table.concat(readyParts, "，")
    end
    if audit.buffScanAvailable and audit.alive > 1 then
        local missingSummary = {}
        for _, family in ipairs(GROUP_BUFF_FAMILIES) do
            -- Report a missing buff family only when at least one alive member
            -- already has it (proving the group has that class/buff available).
            local have = audit.buffCoverage[family.label] or 0
            local missing = audit.missingBuffs[family.label] or {}
            if have > 0 and #missing > 0 then
                missingSummary[#missingSummary + 1] = "缺" .. family.label .. "(" .. joinNames(missing, 3) .. ")"
            end
        end
        if #missingSummary > 0 then
            parts[#parts + 1] = table.concat(missingSummary, "；")
        end
    end
    return table.concat(parts, "｜")
end

function R.PrintAudit()
    local audit, reason = R.BuildAudit()
    if not audit then
        (NS.Notify or NS.Print)(reason or "无法执行巡检。", "未在队伍中", "pending")
        return false, reason
    end
    local summary = R.FormatAuditSummary(audit)
    if NS.Notify then NS.Notify(summary, "巡检结果已输出到聊天框", "success")
    elseif NS.Print then NS.Print(summary) end
    return true, summary
end

function R.AnnounceAudit()
    if NS.InCombat() then
        (NS.Notify or NS.Print)("战斗中暂不自动向频道播报巡检，脱战后再试。", "脱战后播报", "pending")
        return false, "in_combat"
    end
    local audit, reason = R.BuildAudit()
    if not audit then
        (NS.Notify or NS.Print)(reason or "无法执行巡检。", "未在队伍中", "pending")
        return false, reason
    end
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    if type(send) ~= "function" then
        (NS.Notify or NS.Print)("当前客户端聊天发送接口不可用。", "无法发送", "pending")
        return false, "unavailable"
    end
    local channel = audit.kind == "raid" and "RAID" or "PARTY"
    local summary = R.FormatAuditSummary(audit)
    local ok = pcall(send, summary, channel)
    if not ok then
        (NS.Notify or NS.Print)("巡检播报发送失败，请稍后重试。", "发送失败", "pending")
        return false, "api_error"
    end
    return true, summary
end

-- Unprotected collapsible Raid Tools drawer anchored below the friendly header.
local WHITE = "Interface\\Buttons\\WHITE8X8"
local BACKDROP = { bgFile = WHITE, edgeFile = WHITE, edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 } }
local SORT_LABELS = { group = "小队", role = "职责", roster = "原始" }
local SORT_NEXT = { group = "role", role = "roster", roster = "group" }

local function styleColor(name, alpha)
    if MyForeverStyle and type(MyForeverStyle.Color) == "function" then
        return MyForeverStyle.Color(name, alpha)
    end
    if name == "accent" then return 0.42, 0.82, 0.58, alpha or 1 end
    if name == "accentSoft" then return 0.14, 0.28, 0.22, alpha or 1 end
    if name == "surface" then return 0.10, 0.12, 0.16, alpha or 1 end
    if name == "secondary" then return 0.72, 0.76, 0.82, alpha or 1 end
    if name == "line" then return 0.22, 0.26, 0.34, alpha or 1 end
    return 0.06, 0.08, 0.11, alpha or 0.96
end

local function paintToggle(btn, isActive)
    btn.active = isActive == true
    btn:SetBackdropColor(styleColor(btn.active and "accentSoft" or "surface"))
    btn:SetBackdropBorderColor(styleColor(btn.active and "accent" or "line"))
    btn.label:SetTextColor(styleColor(btn.active and "accent" or "secondary"))
end

local function makeDrawerButton(parent, width, labelText, onClick)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width, 22)
    btn:SetBackdrop(BACKDROP)
    btn:SetBackdropColor(styleColor("surface"))
    btn:SetBackdropBorderColor(styleColor("line"))
    btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local font = btn.label:GetFont()
    if font then btn.label:SetFont(font, 11, "OUTLINE") end
    btn.label:SetPoint("CENTER")
    btn.label:SetTextColor(styleColor("text"))
    btn.label:SetText(labelText)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnClick", onClick)
    btn:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(styleColor("accent"))
        if self.tipTitle and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.tipTitle)
            local lines = type(self.tipLines) == "function" and self.tipLines() or self.tipLines
            for _, line in ipairs(lines or {}) do GameTooltip:AddLine(line, 0.82, 0.85, 0.9, true) end
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(styleColor(self.active and "accent" or "line"))
        if GameTooltip then GameTooltip:Hide() end
    end)
    return btn
end

function R.EnsureDrawer()
    if R.drawer then return R.drawer end
    local d = CreateFrame("Frame", "MyForeverTargetsRaidDrawer", UIParent, "BackdropTemplate")
    d:SetSize(256, 156)
    applyLayer(d)
    d:SetFrameLevel(40)
    d:SetClampedToScreen(true)
    d:EnableMouse(true)
    d:SetBackdrop(BACKDROP)
    d:SetBackdropColor(styleColor("outer", 0.98))
    d:SetBackdropBorderColor(styleColor("line"))
    if MyForeverStyle and type(MyForeverStyle.Round) == "function" then
        pcall(MyForeverStyle.Round, d, "outer", 0.98, 8)
    end

    d.title = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local font = d.title:GetFont()
    if font then d.title:SetFont(font, 11, "OUTLINE") end
    d.title:SetPoint("TOPLEFT", 10, -8)
    d.title:SetTextColor(styleColor("text"))
    d.title:SetText("团队助手")

    d.close = makeDrawerButton(d, 20, "×", function() d:Hide() end)
    d.close:SetSize(20, 18)
    d.close:SetPoint("TOPRIGHT", -6, -5)

    -- Row 1: Leader actions (Ready Check, Pull Timer, Local Audit, Announce Audit)
    d.readyBtn = makeDrawerButton(d, 56, "就位", function() R.StartReadyCheck() end)
    d.readyBtn:SetPoint("TOPLEFT", 10, -28)
    d.readyBtn.tipTitle = "发起就位确认"
    d.readyBtn.tipLines = { "需要队长、团长或助理权限。", "队友确认结果将实时显示在友方头像上。" }

    d.pullBtn = makeDrawerButton(d, 56, "倒数5s", function(_, mouseButton)
        R.StartCountdown(mouseButton == "RightButton" and 10 or 5)
    end)
    d.pullBtn:SetPoint("TOPLEFT", 70, -28)
    d.pullBtn.tipTitle = "开怪倒计时"
    d.pullBtn.tipLines = { "左键 5 秒倒计时，右键 10 秒倒计时。", "需要队长、团长或助理权限。" }

    d.auditBtn = makeDrawerButton(d, 56, "巡检", function() R.PrintAudit() end)
    d.auditBtn:SetPoint("TOPLEFT", 130, -28)
    d.auditBtn.tipTitle = "队伍状态巡检（仅自己可见）"
    d.auditBtn.tipLines = { "统计存活/死亡/离线、治疗平均蓝量与低蓝名单、就位结果。", "脱战且光环公开可读时附带常见常驻 Buff 缺失提示。" }

    d.announceBtn = makeDrawerButton(d, 56, "发频道", function() R.AnnounceAudit() end)
    d.announceBtn:SetPoint("TOPLEFT", 190, -28)
    d.announceBtn.tipTitle = "将巡检结果发到队／团频道"
    d.announceBtn.tipLines = { "仅在手动点击且脱战时发送一行精简汇总。", "平时巡检绝不自动刷屏。" }

    -- Row 2: Raid capacity & sorting
    d.raidCapBtn = makeDrawerButton(d, 116, "团队上限：20人", function()
        local nextLimit = NS.DB and NS.DB.raidLimit == 40 and 20 or 40
        NS.ApplySetting("raidLimit", nextLimit)
        R.RefreshDrawer()
    end)
    d.raidCapBtn:SetPoint("TOPLEFT", 10, -56)
    d.raidCapBtn.tipTitle = "切换 20 人／40 人团队模式"
    d.raidCapBtn.tipLines = { "40 人模式自动启用紧凑格高（5×8 网格），避免遮挡底部动作条。", "20 人模式保留完整双排光环显示。" }

    d.sortBtn = makeDrawerButton(d, 116, "排序：按小队", function()
        local current = NS.DB and NS.DB.raidSort or "group"
        NS.ApplySetting("raidSort", SORT_NEXT[current] or "group")
        R.RefreshDrawer()
    end)
    d.sortBtn:SetPoint("TOPLEFT", 130, -56)
    d.sortBtn.tipTitle = "团队排序方式"
    d.sortBtn.tipLines = { "点击循环切换：按小队（1–8队）→ 按职责（坦→奶→输出）→ 原始顺序。" }

    -- Row 3: Auto-switch tab & Range fade
    d.autoTabBtn = makeDrawerButton(d, 116, "进组切页：开", function()
        NS.ApplySetting("autoSwitchGroup", not (NS.DB and NS.DB.autoSwitchGroup ~= false))
        R.RefreshDrawer()
    end)
    d.autoTabBtn:SetPoint("TOPLEFT", 10, -84)
    d.autoTabBtn.tipTitle = "自动切换友方页签"
    d.autoTabBtn.tipLines = { "进小队自动切“小队”、进团队自动切“团队”、离队切回“附近”。", "仅在队伍状态真正变化时触发，不覆盖你的手动切换。" }

    d.rangeBtn = makeDrawerButton(d, 116, "超距变暗：开", function()
        NS.ApplySetting("rangeFade", not (NS.DB and NS.DB.rangeFade ~= false))
        R.RefreshDrawer()
    end)
    d.rangeBtn:SetPoint("TOPLEFT", 130, -84)
    d.rangeBtn.tipTitle = "友方超距半透明"
    d.rangeBtn.tipLines = { "超过施法射程（约 40 码）的友方格自动变暗，方便治疗一眼识别范围。",
        "优先用你会的 40 码治疗技能判断（圣骑士、牧师、德鲁伊、萨满）；客户端已不加载的远处队友直接变暗。" }

    -- Row 4: Alert animations toggle & live 8s preview
    local THRESHOLD_NEXT = { [0.35] = 0.50, [0.50] = 0.25, [0.25] = 0.35 }
    d.alertsBtn = makeDrawerButton(d, 116, "报警动画：开", function(_, mouseButton)
        if mouseButton == "RightButton" then
            local cur = NS.DB and NS.DB.lowHealthThreshold or 0.35
            local nextVal = THRESHOLD_NEXT[cur] or 0.35
            NS.ApplySetting("lowHealthThreshold", nextVal)
            NS.ApplySetting("lowHealthAlert", true)
        else
            NS.ApplySetting("alertsEnabled", not (NS.DB and NS.DB.alertsEnabled ~= false))
        end
        R.RefreshDrawer()
    end)
    d.alertsBtn:SetPoint("TOPLEFT", 10, -112)
    d.alertsBtn.tipTitle = "友方报警提示动画"
    d.alertsBtn.tipLines = {
        "包含：低血量红闪、OT 仇恨警报、可驱散 Debuff 边框、本人增益消失提示。",
        "左键：总开关；右键：切换低血量阈值（25%／35%／50%）。",
        "命令：/mytargets alerts 查看单项开关。",
    }

    d.previewAlertsBtn = makeDrawerButton(d, 116, "预览报警动画", function()
        if NS.Alerts and type(NS.Alerts.TogglePreview) == "function" then
            NS.Alerts.TogglePreview()
        end
        R.RefreshDrawer()
    end)
    d.previewAlertsBtn:SetPoint("TOPLEFT", 130, -112)
    d.previewAlertsBtn.tipTitle = "预览 4 种报警动画（12 秒）"
    d.previewAlertsBtn.tipLines = {
        "在当前友方头像上演示：低血量、被成为目标、可驱散、增益 3 秒倒计时。",
        "单人时按 3 秒轮播 4 种效果；队伍 4 人以上同时演示。",
    }

    d.statusLine = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if font then d.statusLine:SetFont(font, 10, "") end
    d.statusLine:SetPoint("BOTTOMLEFT", 10, 7)
    d.statusLine:SetPoint("BOTTOMRIGHT", -10, 7)
    d.statusLine:SetJustifyH("LEFT")
    d.statusLine:SetTextColor(styleColor("secondary"))
    d.statusLine:SetText("")

    d:Hide()
    R.drawer = d
    return d
end

function R.RefreshDrawer()
    local d = R.drawer
    if not d or not NS.DB then return end
    local raidLimit = NS.DB.raidLimit == 40 and 40 or 20
    d.raidCapBtn.label:SetText("团队上限：" .. raidLimit .. "人")
    paintToggle(d.raidCapBtn, raidLimit == 40)

    local sortMode = SORT_LABELS[NS.DB.raidSort] and NS.DB.raidSort or "group"
    d.sortBtn.label:SetText("排序：按" .. SORT_LABELS[sortMode])
    paintToggle(d.sortBtn, sortMode ~= "roster")

    local autoTab = NS.DB.autoSwitchGroup ~= false
    d.autoTabBtn.label:SetText("进组切页：" .. (autoTab and "开" or "关"))
    paintToggle(d.autoTabBtn, autoTab)

    local rangeFade = NS.DB.rangeFade ~= false
    d.rangeBtn.label:SetText("超距变暗：" .. (rangeFade and "开" or "关"))
    paintToggle(d.rangeBtn, rangeFade)

    if d.alertsBtn then
        local alertsOn = NS.DB.alertsEnabled ~= false
        local pct = math.floor(((NS.DB.lowHealthThreshold == 0.25 or NS.DB.lowHealthThreshold == 0.50) and NS.DB.lowHealthThreshold or 0.35) * 100 + 0.5)
        d.alertsBtn.label:SetText(alertsOn and ("报警：开(" .. pct .. "%)") or "报警动画：关")
        paintToggle(d.alertsBtn, alertsOn)
    end
    if d.previewAlertsBtn then
        local previewing = NS.Alerts and type(NS.Alerts.IsPreviewActive) == "function" and NS.Alerts.IsPreviewActive()
        d.previewAlertsBtn.label:SetText(previewing and "停止预览" or "预览报警动画")
        paintToggle(d.previewAlertsBtn, previewing)
    end

    local kind = R.GroupKind()
    local canManage = R.CanManageGroup()
    local status = kind == "solo" and "当前未组队 · 进组后可用就位与倒计时"
        or (canManage and "当前有团队管理权限 · 可发起就位与倒计时" or "当前为队员 · 可使用巡检与显示设置")
    d.statusLine:SetText(status)
end

function R.ToggleDrawer(anchor)
    local d = R.EnsureDrawer()
    if d:IsShown() then
        d:Hide()
        return false
    end
    R.RefreshDrawer()
    d:ClearAllPoints()
    if anchor then
        d:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
    else
        d:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    d:Show()
    return true
end

function R.HideDrawer()
    if R.drawer then R.drawer:Hide() end
end
