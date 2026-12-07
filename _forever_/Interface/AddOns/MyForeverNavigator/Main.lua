local addonName, NS = ...
-- 界面层级：跟随「我的无限」的层级设置（默认低，不挡背包和系统菜单）。
local function applyLayer(frame, opts)
    local Style = rawget(_G, "MyForeverStyle")
    if type(Style) == "table" and Style.ApplyLayer then return Style.ApplyLayer(frame, "navigator", opts) end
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
-- Shared layout hooks (grid while dragging, snap on release, /myui tags).
local function mfLayout(name, ...)
    local S = rawget(_G, "MyForeverStyle")
    local fn = type(S) == "table" and rawget(S, name)
    if type(fn) == "function" then
        local ok, result = pcall(fn, ...)
        return ok and result or nil
    end
end
local initialized, tick, mapTick, zoneMapTick = false, 0, 0, 0

function NS.HandleCommand(message)
    local command, rest = (message or ""):match("^[ \t]*([^ \t]*)[ \t]*(.-)[ \t]*$")
    command = string.lower(command)
    if command == "route" then NS.OpenRoutePlanner(rest); return end
    if command == "item" or command == "items" then NS.OpenItems(rest); return end
    if command == "map" or command == "minimap" then
        local arg = string.lower(rest or "")
        if arg == "reset" then
            if NS.ResetZoneMap then NS.ResetZoneMap() end
            NS.Print("已重置导航小地图位置与设置。")
        elseif arg == "on" or arg == "show" then
            if NS.ToggleZoneMap then NS.ToggleZoneMap(true) end
        elseif arg == "off" or arg == "hide" then
            if NS.ToggleZoneMap then NS.ToggleZoneMap(false) end
        elseif arg == "collapse" or arg == "fold" then
            if NS.ToggleZoneMapCollapse then NS.ToggleZoneMapCollapse() end
        elseif NS.ToggleZoneMap then
            local shown = NS.ToggleZoneMap()
            NS.Print(shown and "已显示导航小地图。" or "已隐藏导航小地图。")
        end
        return
    end
    if command == "dungeon" or command == "dungeons" then
        NS.ToggleUI(true)
        if NS.UI and NS.UI.workspaceTabs and NS.UI.workspaceTabs.dungeons then
            NS.UI.workspaceTabs.dungeons:Click()
            if rest ~= "" and NS.UI.dungeonBrowser then NS.UI.dungeonBrowser.search:SetText(rest) end
        end
        return
    end
    if command == "stop" then NS.Stop(); return end
    if command == "reset" then
        NS.DB.panel, NS.DB.hud = {x=0,y=0}, {x=0,y=0}
        if NS.Panel then NS.Panel:ClearAllPoints(); NS.Panel:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end
        if NS.HUD then NS.HUD:ClearAllPoints(); NS.HUD:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end
        NS.DB.launcher = {point="TOPRIGHT",relativePoint="TOPRIGHT",x=-30,y=-287}
        if NS.Launcher then
            NS.Launcher:ClearAllPoints()
            NS.Launcher:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-30,-287)
        end
        if NS.ResetZoneMap then NS.ResetZoneMap() end
        NS.ToggleUI(true)
        NS.Print("已重置窗口位置。")
        return
    end
    if command == "help" then
        NS.Print("/mynav map [on|off|reset] 开关或重置导航小地图；/mynav route 地点 查找路线；双击原生任务列表可导航任务目标；/mynav quest [任务ID]；/mynav item 物品名 查物品来源；/mynav dungeon 查副本入口；/mynav 打开目录或搜索；/mynav way X Y 名称；/mynav way #地图ID X Y 名称；/mynav go 地图ID X Y 名称；/mynav pin；/mynav save 名称；/mynav stop。坐标填 0–100。")
        return
    end
    if command == "quest" then
        local questID
        if rest ~= "" then questID = tonumber(rest)
        else questID = NS.Call(C_QuestLog and C_QuestLog.GetSelectedQuest) end
        if not NS.Number(questID) or questID <= 0 or questID % 1 ~= 0 then
            NS.Print("请先选择任务，或输入 /mynav quest 任务ID。")
        elseif NS.OpenQuestNavigation then NS.OpenQuestNavigation(questID) end
        return
    end
    if command == "way" or command == "/way" then
        local input, err = NS.ParseCoordinateInput(rest)
        local p
        if input then p, err = NS.AddCustom(input.name, input.mapID, input.x, input.y) end
        if p then
            local ok, reason = NS.Start(p)
            if not ok then NS.Print(reason) end
            NS.RefreshUI()
        else NS.Print(err) end
        return
    end
    if command == "pin" then
        local p, err = NS.Call(NS.ImportWaypoint, rest ~= "" and rest or nil)
        if p then
            local ok, reason = NS.Start(p)
            if not ok then NS.Print(reason) end
            NS.RefreshUI()
        else NS.Print(err or "当前没有可用的地图标记。") end
        return
    end
    if command == "save" then
        local p, err = NS.SaveCurrent(rest)
        NS.Print(p and ("已保存当前位置：" .. p.name) or err)
        NS.RefreshUI()
        return
    end
    if command == "go" then
        local map, x, y, label = rest:match("^(%d+)%s+([%d%.]+)%s+([%d%.]+)%s*(.-)$")
        map, x, y = tonumber(map), tonumber(x), tonumber(y)
        local p, err = NS.AddCustom(label and label ~= "" and label or "坐标目标", map, x and x/100, y and y/100)
        if p then NS.Start(p); NS.RefreshUI() else NS.Print(err) end
        return
    end
    NS.ToggleUI(command ~= "" and true or nil)
    if command ~= "" then
        if NS.SetSearch then NS.SetSearch(message) end
    end
end

local function makeLauncher()
    if not UIParent then return end
    local b = CreateFrame("Button", "MyForeverNavigatorLauncher", UIParent, "BackdropTemplate")
    b:SetSize(42, 42)
    b:SetScale(1)
    applyLayer(b)
    b:SetClampedToScreen(true)
    b:SetMovable(true)
    b:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize=8,insets={left=3,right=3,top=3,bottom=3}})
    b:SetBackdropColor(0.42,0.82,0.58,0.98)
    b:SetBackdropBorderColor(0.42,0.82,0.58,0.98)
    b.label=b:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    local font=b.label:GetFont()
    if font then b.label:SetFont(font,12,"") end
    b.label:SetPoint("CENTER")
    b.label:SetJustifyH("CENTER")
    b.label:SetTextColor(0.06,0.16,0.10,1)
    b.label:SetText("导")
    local saved=NS.DB.launcher
    b:SetPoint(saved.point,UIParent,saved.relativePoint,saved.x,saved.y)
    b:EnableMouse(true)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    mfLayout("RegisterLayout", b, "世界向导 · 图标", {
        save = function(frame)
            local point,_,relativePoint,x,y=frame:GetPoint()
            NS.DB.launcher={point=point,relativePoint=relativePoint,x=x,y=y}
        end,
        reset = function()
            NS.DB.launcher={point="TOPRIGHT",relativePoint="TOPRIGHT",x=-30,y=-287}
            b:ClearAllPoints();b:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-30,-287)
        end,
    })
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then NS.Stop()
        elseif IsShiftKeyDown and IsShiftKeyDown() and NS.ToggleZoneMap then NS.ToggleZoneMap()
        else NS.ToggleUI() end
    end)
    b:SetScript("OnDragStart", function(self)
        self:StartMoving()
        mfLayout("BeginDrag", self)
    end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        mfLayout("SnapToGrid", self)
        local point,_,relativePoint,x,y=self:GetPoint()
        NS.DB.launcher={point=point,relativePoint=relativePoint,x=x,y=y}
    end)
    b:SetScript("OnEnter", function(self)
        self:SetAlpha(0.82)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("我的无限 · 世界向导")
        GameTooltip:AddLine("左键打开 · 右键停止导航 · Shift+左键小地图", 1, 0.9, 0.7)
        GameTooltip:AddLine("按住左键拖动 · /mynav", 0.85, 0.88, 0.9)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) self:SetAlpha(1); if GameTooltip then GameTooltip:Hide() end end)
    NS.Launcher=b
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:RegisterEvent("ZONE_CHANGED")
frame:RegisterEvent("ZONE_CHANGED_INDOORS")
frame:RegisterEvent("MAP_EXPLORATION_UPDATED")
frame:RegisterEvent("QUEST_LOG_UPDATE")
frame:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name == addonName and not initialized then
        MyForeverNavigatorDB = NS.Initialize(MyForeverNavigatorDB)
        initialized = true
        NS.CreateUI()
        if NS.InitializeQuestUI then NS.InitializeQuestUI() end
        makeLauncher()
        SLASH_MYFOREVERNAVIGATOR1 = "/mynav"
        SlashCmdList.MYFOREVERNAVIGATOR = NS.HandleCommand
        NS.Print("世界向导 "..NS.VERSION.." 试用版已加载，点击绿色「导」或 /mynav 打开。Questie 就绪后扩展 NPC 目录，坐标是参考位置。")
    elseif initialized and event ~= "ADDON_LOADED" then
        if event == "QUEST_LOG_UPDATE" then
            if NS.RefreshQuestSession then NS.RefreshQuestSession() end
            if NS.OnZoneMapQuestsUpdated then NS.OnZoneMapQuestsUpdated() end
        end
        if event == "MAP_EXPLORATION_UPDATED" then
            if NS.OnZoneMapExplorationUpdated then NS.OnZoneMapExplorationUpdated() end
        elseif NS.RefreshZoneMap then
            NS.RefreshZoneMap(event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA")
        end
        NS.RefreshHUD()
        if not NS.Panel or NS.Panel:IsShown() then NS.RefreshUI() end
        if NS.UpdateMapPin then NS.UpdateMapPin() end
    end
end)
frame:SetScript("OnUpdate", function(_, elapsed)
    if not initialized then return end
    if NS.UpdateQuestieCatalog then NS.UpdateQuestieCatalog(elapsed) end
    if NS.UpdateItemIndex then NS.UpdateItemIndex(elapsed) end
    tick, mapTick, zoneMapTick = tick + elapsed, mapTick + elapsed, zoneMapTick + elapsed
    if zoneMapTick >= 0.05 then
        zoneMapTick = 0
        if NS.UpdateZoneMap then NS.UpdateZoneMap() end
    end
    if tick >= 0.2 then
        tick = 0
        if NS.UpdateRouteProgress then NS.UpdateRouteProgress() end
        if NS.DB.activeID then NS.RefreshHUD() end
    end
    if mapTick >= 0.2 then
        mapTick = 0
        if NS.UpdateMapPin then NS.UpdateMapPin() end
    end
end)
