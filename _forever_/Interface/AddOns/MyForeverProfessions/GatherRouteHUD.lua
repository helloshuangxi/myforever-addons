local _, ns = ...
-- 界面层级：跟随「我的无限」的层级设置（默认低，不挡背包和系统菜单）。
local function applyLayer(frame, opts)
    local Style = rawget(_G, "MyForeverStyle")
    if type(Style) == "table" and Style.ApplyLayer then return Style.ApplyLayer(frame, "professions", opts) end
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

-- Compact 星辉-styled HUD arrow and optional World Map pins for GatherRoute.
-- Independent of GatherAlerts and TrainerPins; never touches the native Minimap.
local call = ns.SafeCall
local route = ns.GatherRoute

local function mfLayout(name, ...)
    local S = rawget(_G, "MyForeverStyle")
    local fn = type(S) == "table" and rawget(S, name)
    if type(fn) == "function" then
        local ok, result = pcall(fn, ...)
        return ok and result or nil
    end
end

local function styleColor(name, alpha)
    local S = rawget(_G, "MyForeverStyle")
    if type(S) == "table" and type(S.Color) == "function" then
        local ok, r, g, b, a = pcall(S.Color, name, alpha)
        if ok and type(r) == "number" then return r, g, b, a end
    end
    local fallback = {
        accent = {0.92, 0.76, 0.42},
        text = {0.94, 0.94, 0.96},
        secondary = {0.74, 0.78, 0.84},
        muted = {0.56, 0.60, 0.66},
        warning = {0.95, 0.62, 0.25},
        success = {0.42, 0.84, 0.56},
    }
    local c = fallback[name] or fallback.text
    return c[1], c[2], c[3], alpha or 1
end

local HUD_WIDTH, HUD_HEIGHT = 282, 76
local POLL_INTERVAL = 0.06
local ARROW_FALLBACK = "Interface\\Minimap\\MinimapArrow"
local MINING_ICON = "Interface\\Icons\\Trade_Mining"

local hud, arrow, title, progress, detail, filterBtn, pinsBtn
local ticker, moving = nil, false
local pinOwner, pinPool, activePins = {}, {}, {}
local activePinLib, pinSignature

local function number(value)
    return not (issecretvalue and issecretvalue(value)) and type(value) == "number"
        and value == value and math.abs(value) < math.huge
end

local function sourceTag(source)
    if source == "both" then return "参考+自记" end
    if source == "recorded" then return "自记点" end
    return "参考点"
end

local function pinLibrary()
    if not LibStub or type(LibStub.GetLibrary) ~= "function" then return nil end
    for _, name in ipairs({"HereBeDragons-Pins-2.0", "HereBeDragonsQuestie-Pins-2.0"}) do
        local lib = call(LibStub.GetLibrary, LibStub, name, true)
        if lib and type(lib.AddWorldMapIconMap) == "function"
            and type(lib.RemoveAllWorldMapIcons) == "function" then
            return lib
        end
    end
end

local function miningTexture()
    local info = call(C_Spell and C_Spell.GetSpellInfo, 2575)
    if type(info) == "table" and number(info.iconID) and info.iconID > 0 then
        return info.iconID
    end
    return MINING_ICON
end

local function hideTooltip(self)
    if GameTooltip and call(GameTooltip.IsOwned, GameTooltip, self) then
        call(GameTooltip.Hide, GameTooltip)
    end
end

local function clearRoutePins()
    if activePinLib then
        call(activePinLib.RemoveAllWorldMapIcons, activePinLib, pinOwner)
    end
    for _, pin in ipairs(activePins) do pin:Hide() end
    activePins, pinSignature = {}, nil
end

local function getPin(index)
    if pinPool[index] then return pinPool[index] end
    local pin = CreateFrame("Button", nil, UIParent)
    pin:EnableMouse(true)
    pin:RegisterForClicks("LeftButtonUp")
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints(pin)
    pin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pin:SetScript("OnEnter", function(self)
        local pt = self.point
        if not pt or not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(string.format("巡矿 #%d/%d · %s", self.routeIndex or 0, self.routeTotal or 0, pt.label or "矿脉"))
        GameTooltip:AddLine(string.format("坐标：%.1f, %.1f · %s", pt.x * 100, pt.y * 100, sourceTag(pt.source)), 0.95, 0.84, 0.52)
        GameTooltip:AddLine("点击设为当前导航目标（参考刷新点，不保证此刻已刷出）", 0.75, 0.79, 0.82, true)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", hideTooltip)
    pin:SetScript("OnHide", hideTooltip)
    pin:SetScript("OnClick", function(self)
        if route and self.routeIndex then
            route.JumpTo(self.routeIndex)
            ns.RefreshGatherRoute()
        end
    end)
    pin:Hide()
    pinPool[index] = pin
    return pin
end

local function syncRoutePins(state)
    if not state or not state.active or not ns.db or ns.db.routePins == false
        or not number(state.mapID) or state.total == 0 or state.mode == "instance" then
        clearRoutePins()
        return
    end
    local lib = pinLibrary()
    if not lib then
        clearRoutePins()
        return
    end
    local points, currentIndex, mapID = route.GetRoutePoints()
    if type(points) ~= "table" or #points == 0 or not number(mapID) then
        clearRoutePins()
        return
    end
    local sig = table.concat({tostring(mapID), tostring(#points), tostring(currentIndex),
        tostring(state.filter), tostring(state.recordedCount)}, ":")
    if activePinLib == lib and pinSignature == sig then return end

    clearRoutePins()
    activePinLib = lib
    local tex = miningTexture()
    for i, pt in ipairs(points) do
        local pin = getPin(i)
        local isCurrent = (i == currentIndex)
        pin.point, pin.routeIndex, pin.routeTotal = pt, i, #points
        pin:SetSize(isCurrent and 22 or 14, isCurrent and 22 or 14)
        pin.icon:SetTexture(tex)
        if isCurrent then
            pin.icon:SetVertexColor(1, 0.92, 0.48)
            pin:SetAlpha(1)
        elseif pt.source == "recorded" or pt.source == "both" then
            pin.icon:SetVertexColor(0.68, 0.96, 0.72)
            pin:SetAlpha(0.92)
        else
            pin.icon:SetVertexColor(0.92, 0.78, 0.45)
            pin:SetAlpha(0.78)
        end
        pin:Show()
        call(lib.AddWorldMapIconMap, lib, pinOwner, pin, mapID, pt.x, pt.y, 1)
        activePins[#activePins + 1] = pin
    end
    pinSignature = sig
end

local function restorePlacement()
    if not hud or not ns.db then return end
    local scale = number(ns.db.routeScale) and ns.db.routeScale or 1
    hud:SetScale(scale)
    hud:ClearAllPoints()
    hud:SetPoint(ns.db.routePoint or "CENTER", UIParent, ns.db.routeRelativePoint or "CENTER",
        (ns.db.routeX or 0) / scale, (ns.db.routeY or 96) / scale)
end

local function savePlacement()
    if not hud or not ns.db then return end
    local point, _, relativePoint, x, y = hud:GetPoint()
    if type(point) == "string" and type(relativePoint) == "string" and number(x) and number(y) then
        local scale = number(ns.db.routeScale) and ns.db.routeScale or 1
        ns.db.routePoint, ns.db.routeRelativePoint = point, relativePoint
        ns.db.routeX, ns.db.routeY = x * scale, y * scale
    end
end

local function stopMoving()
    if not moving then return end
    moving = false
    hud:StopMovingOrSizing()
    mfLayout("SnapToGrid", hud)
    savePlacement()
end

local function makeSmallButton(parent, caption, width, onClick, tipTitle, tipDesc)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 18)
    b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
    b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.12)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.label:SetPoint("CENTER")
    b.label:SetText(caption)
    b.label:SetTextColor(styleColor("secondary"))
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        self.label:SetTextColor(styleColor("text"))
        if not GameTooltip or not tipTitle then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tipTitle)
        if tipDesc then GameTooltip:AddLine(tipDesc, 0.75, 0.79, 0.82, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        self.label:SetTextColor(styleColor(self.restColor or "secondary"))
        hideTooltip(self)
    end)
    b:SetScript("OnHide", hideTooltip)
    return b
end

local function applyArrowTexture(tex)
    if type(tex.SetAtlas) == "function" and C_Texture and type(C_Texture.GetAtlasInfo) == "function" then
        local info = call(C_Texture.GetAtlasInfo, "MinimapArrow")
        if info and pcall(tex.SetAtlas, tex, "MinimapArrow", false) then return end
    end
    tex:SetTexture(ARROW_FALLBACK)
end

local function renderHUD(state)
    if not hud then return end
    if not state or not state.active then
        hud:Hide()
        clearRoutePins()
        return
    end
    hud:Show()
    if filterBtn then
        filterBtn.label:SetText(state.filterLabel or "可采")
    end
    if pinsBtn then
        local on = not ns.db or ns.db.routePins ~= false
        pinsBtn.restColor = on and "accent" or "muted"
        pinsBtn.label:SetTextColor(styleColor(pinsBtn.restColor))
    end

    if state.mode == "direction" and state.target then
        arrow:Show()
        arrow:SetRotation(state.angle or 0)
        arrow:SetVertexColor(styleColor("accent"))
        title:SetText(state.target.label or "矿脉")
        title:SetTextColor(styleColor("accent"))
        progress:SetText(string.format("%d/%d", state.index, state.total))
        local distText = number(state.metres) and string.format("%d 米", math.floor(state.metres + 0.5)) or "直线参考"
        detail:SetText(string.format("%s · %.1f, %.1f · %s", distText,
            state.target.x * 100, state.target.y * 100, sourceTag(state.target.source)))
    elseif state.mode == "compass" and state.target then
        arrow:Hide()
        title:SetText((state.target.label or "矿脉") .. " · " .. (state.compass or "北") .. "侧")
        title:SetTextColor(styleColor("accent"))
        progress:SetText(string.format("%d/%d", state.index, state.total))
        local distText = number(state.metres) and string.format("%d 米", math.floor(state.metres + 0.5)) or ""
        detail:SetText(string.format("%s · %.1f, %.1f · %s", distText ~= "" and distText or "朝向暂不可用",
            state.target.x * 100, state.target.y * 100, sourceTag(state.target.source)))
    elseif state.mode == "arrived" and state.target then
        arrow:Hide()
        title:SetText(state.target.label or "矿脉")
        title:SetTextColor(styleColor("success"))
        progress:SetText(string.format("%d/%d", state.index, state.total))
        detail:SetText(string.format("已到矿点附近 · %.1f, %.1f", state.target.x * 100, state.target.y * 100))
    else
        arrow:Hide()
        title:SetText(state.status or "巡矿导航")
        title:SetTextColor(styleColor(state.mode == "empty" and "warning" or "secondary"))
        progress:SetText(state.total and state.total > 0 and string.format("%d/%d", state.index, state.total) or "")
        detail:SetText(state.detail or "")
    end
    syncRoutePins(state)
end

function ns.RefreshGatherRoute()
    if not route then return end
    local state = route.Update(false)
    renderHUD(state)
    if ns.RenderUI and ns.frame then ns.RenderUI() end
    return state
end

function ns.CreateGatherRouteHUD()
    if hud then return hud end
    hud = CreateFrame("Frame", "MyForeverProfessionsRouteHUD", UIParent, "BackdropTemplate")
    ns.routeHUD = hud
    hud:SetSize(HUD_WIDTH, HUD_HEIGHT)
    restorePlacement()
    applyLayer(hud)
    hud:SetClampedToScreen(true)
    hud:SetMovable(true)
    hud:EnableMouse(true)
    hud:RegisterForDrag("LeftButton")
    hud:SetScript("OnDragStart", function()
        hud:StartMoving()
        moving = true
        mfLayout("BeginDrag", hud)
    end)
    hud:SetScript("OnDragStop", stopMoving)
    hud:SetScript("OnMouseUp", function(_, btn)
        if btn == "LeftButton" then stopMoving() end
    end)
    hud:SetScript("OnHide", stopMoving)

    local S = rawget(_G, "MyForeverStyle")
    if type(S) == "table" and type(S.Panel) == "function" then
        pcall(S.Panel, hud, "hud")
    else
        hud:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        hud:SetBackdropColor(0.05, 0.07, 0.09, 0.94)
        hud:SetBackdropBorderColor(0.48, 0.39, 0.24, 0.95)
    end

    mfLayout("RegisterLayout", hud, "商业技能 · 巡矿导航", {
        save = savePlacement,
        reset = function()
            if not ns.db then return end
            ns.db.routePoint, ns.db.routeRelativePoint, ns.db.routeX, ns.db.routeY, ns.db.routeScale = "CENTER", "CENTER", 0, 96, 1
            restorePlacement()
        end,
        scale = {
            get = function() return ns.db and ns.db.routeScale or 1 end,
            set = function(value)
                if ns.db then ns.db.routeScale = value; restorePlacement() end
            end,
            min = 0.7, max = 1.3, step = 0.05,
        },
    })

    hud:SetScript("OnEnter", function(self)
        if not GameTooltip or not route then return end
        local st = route.GetState()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("巡矿路线自动导航")
        GameTooltip:AddLine(string.format("当前地图：%s · 筛选：%s", st.mapName or "未知", st.filterLabel or "可采"), 0.95, 0.85, 0.55)
        GameTooltip:AddLine(string.format("本图路线：%d 处（参考源 %d · 自记 %d）", st.total or 0, st.refCount or 0, st.recordedCount or 0), 0.78, 0.82, 0.86)
        GameTooltip:AddLine("参考刷新点坐标，不保证此刻已刷出；靠近约 26 米或挖完自动切下一点。", 0.72, 0.76, 0.80, true)
        GameTooltip:AddLine("挖矿成功时会自动记录新点；按住左键可拖动窗口。", 0.72, 0.76, 0.80, true)
        GameTooltip:Show()
    end)
    hud:SetScript("OnLeave", hideTooltip)

    arrow = hud:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(40, 40)
    arrow:SetPoint("LEFT", hud, "LEFT", 10, 4)
    applyArrowTexture(arrow)
    arrow:SetVertexColor(styleColor("accent"))

    progress = hud:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    progress:SetPoint("TOPRIGHT", hud, "TOPRIGHT", -10, -10)
    progress:SetJustifyH("RIGHT")
    progress:SetTextColor(styleColor("muted"))

    title = hud:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", hud, "TOPLEFT", 58, -9)
    title:SetPoint("RIGHT", progress, "LEFT", -6, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)

    detail = hud:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detail:SetPoint("TOPLEFT", hud, "TOPLEFT", 58, -28)
    detail:SetWidth(HUD_WIDTH - 68)
    detail:SetJustifyH("LEFT")
    detail:SetWordWrap(false)
    detail:SetTextColor(styleColor("secondary"))

    -- Compact action row along the bottom of the HUD.
    local prevBtn = makeSmallButton(hud, "<", 22, function()
        route.Prev()
        ns.RefreshGatherRoute()
    end, "上一个矿点", "退回巡矿路线中的上一个点位。")
    prevBtn:SetPoint("BOTTOMLEFT", hud, "BOTTOMLEFT", 56, 6)

    local nextBtn = makeSmallButton(hud, "跳过", 36, function()
        route.Next()
        ns.RefreshGatherRoute()
    end, "跳过当前矿点", "切到巡矿路线中的下一个点位。")
    nextBtn:SetPoint("LEFT", prevBtn, "RIGHT", 4, 0)

    local nearBtn = makeSmallButton(hud, "最近", 36, function()
        route.Nearest()
        ns.RefreshGatherRoute()
    end, "重定最近矿点", "将当前目标设为离你最近的巡矿点。")
    nearBtn:SetPoint("LEFT", nextBtn, "RIGHT", 4, 0)

    filterBtn = makeSmallButton(hud, route.GetFilterLabel(), 38, function()
        local mode = route.CycleFilter()
        ns.RefreshGatherRoute()
        if ns.Print then ns.Print("巡矿筛选已切换为：" .. route.GetFilterLabel(mode)) end
    end, "切换矿脉筛选", "在「可采」「涨点」「全部」之间循环切换。")
    filterBtn:SetPoint("LEFT", nearBtn, "RIGHT", 4, 0)

    pinsBtn = makeSmallButton(hud, "图标", 36, function()
        if ns.db then ns.db.routePins = not (ns.db.routePins ~= false) end
        ns.RefreshGatherRoute()
        if ns.Print then ns.Print("世界地图巡矿图标已" .. ((not ns.db or ns.db.routePins ~= false) and "开启" or "关闭") .. "。") end
    end, "世界地图矿点图标", "开启或关闭世界地图上的巡矿路线点位；点击地图上的矿点可直接跳转。")
    pinsBtn:SetPoint("LEFT", filterBtn, "RIGHT", 4, 0)

    local stopBtn = makeSmallButton(hud, "停", 24, function()
        route.Stop()
        renderHUD(route.GetState())
        if ns.RenderUI and ns.frame then ns.RenderUI() end
    end, "停止巡矿导航", "关闭巡矿方向浮窗与地图图标。")
    stopBtn:SetPoint("BOTTOMRIGHT", hud, "BOTTOMRIGHT", -8, 6)

    hud.controls = { prev = prevBtn, next = nextBtn, nearest = nearBtn, filter = filterBtn, pins = pinsBtn, stop = stopBtn }
    hud.arrow, hud.title, hud.progress, hud.detail = arrow, title, progress, detail
    hud:Hide()

    ticker = CreateFrame("Frame", nil, UIParent)
    for _, event in ipairs({
        "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "SKILL_LINES_CHANGED",
        "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED",
    }) do
        pcall(ticker.RegisterEvent, ticker, event)
    end
    ticker:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
        if event == "UNIT_SPELLCAST_SENT" then
            route.OnSpellCastSent(a1, a2, a3, a4)
            return
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            local ok, outcome, entry = route.OnSpellCastSucceeded(a1, a2, a3)
            if ok and outcome == "added" and entry and ns.Print then
                ns.Print(string.format("已自动记录新矿点：%s（%.1f, %.1f）",
                    entry.name or "矿脉", entry.x * 100, entry.y * 100))
            end
            if route.IsActive() then renderHUD(route.Update(false)) end
            return
        end
        if route.IsActive() then
            if event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" then
                route.Rebuild()
            end
            renderHUD(route.Update(false))
        end
    end)

    local elapsedSincePoll = 0
    ticker:SetScript("OnUpdate", function(_, elapsed)
        if moving and call(IsMouseButtonDown, "LeftButton") == false then stopMoving() end
        if not route.IsActive() then return end
        elapsedSincePoll = elapsedSincePoll + elapsed
        if elapsedSincePoll < POLL_INTERVAL then return end
        elapsedSincePoll = 0
        renderHUD(route.Update(false))
    end)

    if ns.db and ns.db.routeActive == true then
        route.Start(ns.db.routeFilter)
        renderHUD(route.Update(false))
    end
    return hud
end

local FILTER_ALIASES = {
    eligible = "eligible", ["可采"] = "eligible",
    skillup = "skillup", ["涨点"] = "skillup",
    all = "all", ["全部"] = "all",
}

function ns.RouteCommand(argument)
    if not route then return end
    if not hud then ns.CreateGatherRouteHUD() end
    local sub, rest = (argument or ""):match("^%s*(%S*)%s*(.-)%s*$")
    sub = sub:lower()

    if sub == "" or sub == "toggle" then
        local st = route.Toggle()
        renderHUD(st)
        if ns.RenderUI and ns.frame then ns.RenderUI() end
        if st.active then
            ns.Print(string.format("巡矿导航已开启：%s，本图 %d 处点位（筛选：%s）。",
                st.mapName or "当前区域", st.total or 0, st.filterLabel or "可采"))
        else
            ns.Print("巡矿导航已关闭。")
        end
        return
    elseif sub == "start" or sub == "on" then
        local st = route.Start()
        renderHUD(st)
        if ns.RenderUI and ns.frame then ns.RenderUI() end
        ns.Print(string.format("巡矿导航已开启：%s，本图 %d 处点位（筛选：%s）。",
            st.mapName or "当前区域", st.total or 0, st.filterLabel or "可采"))
        return
    elseif sub == "stop" or sub == "off" then
        local st = route.Stop()
        renderHUD(st)
        if ns.RenderUI and ns.frame then ns.RenderUI() end
        ns.Print("巡矿导航已关闭。")
        return
    elseif sub == "next" or sub == "skip" then
        if not route.IsActive() then route.Start() else route.Next() end
        renderHUD(route.Update(false))
        return
    elseif sub == "prev" then
        if not route.IsActive() then route.Start() else route.Prev() end
        renderHUD(route.Update(false))
        return
    elseif sub == "nearest" then
        if not route.IsActive() then route.Start() else route.Nearest() end
        renderHUD(route.Update(false))
        return
    elseif sub == "filter" then
        local mode = FILTER_ALIASES[rest:lower()] or FILTER_ALIASES[rest]
        if not mode then
            ns.Print("/myprof route filter eligible(可采) / skillup(涨点) / all(全部)")
            return
        end
        route.SetFilter(mode)
        renderHUD(route.Update(false))
        ns.Print("巡矿筛选已设为：" .. route.GetFilterLabel(mode) .. "。")
        return
    elseif sub == "pins" then
        local arg = rest:lower()
        if arg == "on" or arg == "off" then
            if ns.db then ns.db.routePins = (arg == "on") end
            renderHUD(route.Update(false))
            ns.Print("世界地图巡矿图标已" .. (arg == "on" and "开启" or "关闭") .. "。")
            return
        end
        ns.Print("/myprof route pins on / off")
        return
    elseif sub == "add" then
        local ok, outcome, entry = route.RecordNode(rest ~= "" and rest or nil)
        if ok and entry then
            if route.IsActive() then route.Rebuild(); renderHUD(route.Update(false)) end
            ns.Print(string.format("%s矿点：%s（%.1f, %.1f）",
                outcome == "updated" and "已更新附近" or "已记录新",
                entry.name or "矿脉", entry.x * 100, entry.y * 100))
        else
            ns.Print("记录矿点失败：" .. tostring(outcome or "当前位置不可用") .. "。")
        end
        return
    elseif sub == "clear" then
        local removed = route.ClearRecordedMap()
        renderHUD(route.Update(false))
        ns.Print("已清除当前地图自记矿点 " .. tostring(removed) .. " 处（不影响参考库）。")
        return
    elseif sub == "reset" then
        if ns.db then
            ns.db.routePoint, ns.db.routeRelativePoint, ns.db.routeX, ns.db.routeY, ns.db.routeScale = "CENTER", "CENTER", 0, 96, 1
            restorePlacement()
        end
        ns.Print("巡矿导航浮窗位置与比例已复位。")
        return
    end

    local st = route.GetState()
    ns.Print("巡矿导航：" .. (st.active and "运行中" or "已关闭")
        .. " · 筛选：" .. (st.filterLabel or "可采")
        .. " · 本图点位：" .. tostring(st.total or 0)
        .. "（参考 " .. tostring(st.refCount or 0) .. " / 自记 " .. tostring(st.recordedCount or 0) .. "）")
    ns.Print("/myprof route 开关 · start/stop · next/prev/nearest · filter 可采|涨点|全部 · add 矿名 · clear · pins on/off · reset")
end
