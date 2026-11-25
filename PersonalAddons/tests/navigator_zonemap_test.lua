-- Lua 5.1 simulation tests for MyForeverNavigator ZoneMap:
-- semi-transparent mini world map, compact 16x16 player arrow, quest objective/turn-in pins,
-- wheel/button map zoom, aspect-locked window resize, and route drawing.
local checks = 0
local function eq(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, (label or "eq") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function near(actual, expected, label)
    checks = checks + 1
    assert(type(actual) == "number" and math.abs(actual - expected) < 0.001,
        (label or "near") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local methods = {}
local function makeObject(kind, name, parent)
    local o = setmetatable({
        kind = kind, name = name, parent = parent, scripts = {}, shown = true, enabled = true,
        width = 0, height = 0, alpha = 1, scale = 1, text = "", texCoord = {0, 1, 0, 1},
    }, {__index = methods})
    if name then _G[name] = o end
    return o
end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:SetWidth(w) self.width = w end
function methods:SetHeight(h) self.height = h end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
function methods:SetScale(s) self.scale = s end
function methods:GetScale() return self.scale end
function methods:GetEffectiveScale() return self.scale end
function methods:SetAlpha(a) self.alpha = a end
function methods:GetAlpha() return self.alpha end
function methods:SetPoint(...) self.point = {...} end
function methods:GetPoint() return unpack(self.point or {"TOPRIGHT", UIParent, "TOPRIGHT", -238, -66}) end
function methods:ClearAllPoints() self.point = nil end
function methods:SetAllPoints(p) self.allPoints = p or self.parent end
function methods:Show() self.shown = true end
function methods:Hide() self.shown = false end
function methods:SetShown(v) self.shown = not not v end
function methods:IsShown() return self.shown end
function methods:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function methods:SetScript(k, fn) self.scripts[k] = fn end
function methods:HookScript(k, fn)
    local prev = self.scripts[k]
    assert(type(prev) == "function", "Frame:HookScript(): Doesn't have a \"" .. tostring(k) .. "\" script")
    self.scripts[k] = function(...)
        prev(...)
        fn(...)
    end
end
function methods:Click(btn)
    if self.enabled and self.scripts.OnClick then self.scripts.OnClick(self, btn or "LeftButton") end
end
function methods:ClearFocus()
    self.focused = false
    if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
end
function methods:SetFontObject(f)
    assert(f ~= nil, "SetFontObject requires font name or object")
    self.fontSet = true
end
function methods:SetFont(face, size)
    assert(type(face) == "string" and type(size) == "number", "SetFont requires face and size")
    self.fontSet = true
end
function methods:GetFont()
    if self.kind == "EditBox" and not self.fontSet then
        error("EditBox:GetFont(): Font not set")
    end
    return "Fonts\\ARKai_T.ttf", 12, ""
end
function methods:CreateTexture(_, layer, _, sub)
    local t = makeObject("Texture", nil, self)
    t.layer, t.subLevel = layer, sub
    return t
end
function methods:CreateFontString(_, layer, template)
    local fs = makeObject("FontString", nil, self)
    fs.layer, fs.template = layer, template
    return fs
end
function methods:CreateLine(_, layer, _, sub)
    local ln = makeObject("Line", nil, self)
    ln.layer, ln.subLevel = layer, sub
    return ln
end
function methods:SetStartPoint(pt, rel, x, y) self.startPt = {pt, rel, x, y} end
function methods:SetEndPoint(pt, rel, x, y) self.endPt = {pt, rel, x, y} end
function methods:SetThickness(w) self.thickness = w end
function methods:SetColorTexture(r, g, b, a) self.color = {r, g, b, a} end
function methods:SetTexture(tex) self.texture = tex end
function methods:SetTexCoord(a, b, c, d) self.texCoord = {a, b, c, d} end
function methods:SetRotation(r) self.rotation = r end
function methods:SetText(s) self.text = s end
function methods:GetText() return self.text end
function methods:EnableMouse(v) self.mouse = v end
function methods:EnableMouseWheel(v) self.mouseWheel = v end
function methods:SetClipsChildren(v) self.clips = v end
function methods:GetFrameLevel() return self.level or 1 end
function methods:SetFrameLevel(l) self.level = l end
for _, k in ipairs({
    "SetFrameStrata", "SetClampedToScreen", "SetMovable", "SetBackdrop", "SetBackdropColor",
    "SetBackdropBorderColor", "RegisterForDrag", "RegisterForClicks", "SetJustifyH", "SetJustifyV",
    "SetWordWrap", "SetTextColor", "SetVertexColor", "SetDrawLayer", "SetSnapToPixelGrid",
    "SetTexelSnappingBias", "StartMoving", "StopMovingOrSizing", "SetNormalTexture",
    "SetHighlightTexture", "SetMouseClickEnabled", "SetPassThroughButtons",
    "SetAutoFocus", "SetMaxLetters", "SetFontObject", "SetFont",
}) do
    if not methods[k] then methods[k] = function() end end
end

CreateFrame = function(kind, name, parent) return makeObject(kind, name, parent) end
UIParent = makeObject("Frame", "UIParent")
UIParent:SetSize(1920, 1080)
Minimap = makeObject("Frame", "Minimap", UIParent)
Minimap:SetSize(180, 180)
UISpecialFrames = {}

local function vector(x, y) return {x = x, y = y, GetXY = function(self) return self.x, self.y end} end
CreateVector2D = vector

local currentMap, px, py, facing, inInstance = 1429, 0.40, 0.50, 1.25, false
local cursorX = 1000
GetCursorPosition = function() return cursorX, 500 end

local maps = {
    [100] = {name = "东部王国", mapType = 2, parentMapID = 1},
    [1429] = {name = "艾尔文森林", mapType = 3, parentMapID = 100},
    [1436] = {name = "西部荒野", mapType = 3, parentMapID = 100},
    [1453] = {name = "暴风城", mapType = 3, parentMapID = 1429},
    [7777] = {name = "矿洞底层", mapType = 4, parentMapID = 1429},
}
local artFiles = {101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112}
C_Map = {
    GetBestMapForUnit = function() return currentMap end,
    GetMapInfo = function(id) return maps[id] end,
    GetPlayerMapPosition = function(id)
        if inInstance then return nil end
        if id == currentMap or (currentMap == 7777 and id == 1429) then return vector(px, py) end
    end,
    GetMapWorldSize = function() return 1000, 668 end,
    GetWorldPosFromMapPos = function(id, pos)
        if id == 1429 then return 0, vector(-pos.y * 668, -pos.x * 1000) end
        if id == 1436 then return 0, vector(-pos.y * 668, -(pos.x - 1.0) * 1000) end
        if id == 1453 then return 0, vector(-(0.2 + pos.y * 0.2) * 668, -(0.2 + pos.x * 0.2) * 1000) end
    end,
    GetMapRectOnMap = function(id, parent)
        if id == 1453 and parent == 1429 then return 0.2, 0.4, 0.2, 0.4 end
    end,
    GetMapArtLayers = function(id)
        if id == 1429 or id == 1436 or id == 1453 then
            return {{layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256}}
        end
    end,
    GetMapArtLayerTextures = function(id, layerIndex)
        if layerIndex == 1 and (id == 1429 or id == 1436 or id == 1453) then return artFiles end
    end,
    CanSetUserWaypointOnMap = function() return false end,
}
C_MapExplorationInfo = {
    GetExploredMapTextures = function(id)
        if id == 1429 then
            return {
                {textureWidth = 300, textureHeight = 200, offsetX = 120, offsetY = 80, fileDataIDs = {201, 202}},
                {textureWidth = 128, textureHeight = 128, offsetX = 0, offsetY = 0, fileDataIDs = {299}, isShownByMouseOver = true},
            }
        end
        return {}
    end,
}
C_QuestLog = {
    GetNumQuestLogEntries = function() return 3 end,
    GetInfo = function(i)
        if i == 1 then return {isHeader = true, title = "艾尔文森林"} end
        if i == 2 then return {questID = 33, title = "林中的群狼"} end
        if i == 3 then return {questID = 60, title = "狗头人的蜡烛"} end
    end,
    GetTitleForQuestID = function(id)
        return id == 33 and "林中的群狼" or (id == 60 and "狗头人的蜡烛" or nil)
    end,
    IsOnQuest = function(id) return id == 33 or id == 60 end,
    ReadyForTurnIn = function(id) return id == 60 end,
    IsComplete = function(id) return id == 60 end,
    GetQuestObjectives = function(id)
        if id == 33 then return {{text = "0/8 硬狼肉", type = "item", finished = false}} end
        return {}
    end,
}
GetPlayerFacing = function() return facing end
IsInInstance = function() return inInstance end
UnitFactionGroup = function() return "Alliance" end

local NS = {}
local root = "_forever_/Interface/AddOns/MyForeverNavigator/"
dofile(root .. "MyForeverStyle.lua")
for _, file in ipairs({
    "Core.lua", "Data.lua", "DungeonEntrances.lua", "Navigation.lua", "QuestData.lua",
    "QuestNavigation.lua", "ZoneMap.lua", "RoutePhrases.lua", "FuzzySearch.lua",
    "RouteData.lua", "Routes.lua", "ItemSearch.lua",
}) do
    assert(loadfile(root .. file))("MyForeverNavigator", NS)
end
NS.Points = {
    {id = "goldshire", name = "闪金镇旅店", service = "旅店老板", mapID = 1429, x = 0.44, y = 0.66, zone = "艾尔文森林", faction = "Alliance"},
    {id = "eastvale", name = "东谷伐木场", service = "卫兵", mapID = 1429, x = 0.84, y = 0.69, zone = "艾尔文森林", faction = "Alliance"},
    {id = "sentinel", name = "哨兵岭", service = "飞行管理员", mapID = 1436, x = 0.56, y = 0.52, zone = "西部荒野", faction = "Alliance"},
    {id = "sw-bank", name = "暴风城银行", service = "银行职员", mapID = 1453, x = 0.50, y = 0.50, zone = "暴风城", faction = "Alliance"},
    {id = "dungeon-vc", name = "死亡矿井", english = "The Deadmines", category = "dungeons", service = "五人副本", tags = "副本 入口 VC", mapID = 1436, x = 0.425, y = 0.717, zone = "西部荒野", faction = "Neutral"},
}
NS.Initialize(nil)
local zm = NS.CreateZoneMap()
local ctl = zm.controls

-- 1. Size ~ system minimap with 3:2 world map aspect, semi-transparent, click-through + wheel zoomable.
eq(zm:IsShown(), true, "zone map visible by default")
eq(ctl.viewport.mouse, false, "map viewport is click-through for camera/world")
eq(ctl.viewport.mouseWheel, true, "map viewport accepts mouse wheel zoom")
eq(ctl.header.mouse, true, "top bar accepts drag and button clicks")
eq(ctl.viewport.clips, true, "viewport clips zoomed map and route lines")
eq(ctl.viewport.width, 221, "3:2 width matches ~180x180 minimap footprint")
eq(ctl.viewport.height, 147, "3:2 height fits 1002x668 world map without bars")
local vw, vh = ctl.viewport.width, ctl.viewport.height
near(ctl.artHolder:GetAlpha(), 0.68, "map art layer is translucent by default")
eq(ctl.state.visibleBaseTiles, 12, "all 4x3 world map base tiles rendered")
eq(ctl.state.visibleOverlayTiles, 2, "explored subzone overlay rendered while mouseover-only skipped")
near(ctl.baseTiles[4].texCoord[2], (1002 - 768) / 256, "right edge base tile UV cropped to 234/256")
near(ctl.overlayTiles[2].texCoord[2], (300 - 256) / 64, "explored overlay edge tile UV uses Pow2 denominator")

-- 2. Compact 16x16 player arrow position & facing rotation.
eq(ctl.playerArrow:IsShown(), true, "player arrow shown on outdoor map")
eq(ctl.playerArrow.width, 16, "player arrow width is compact 16px")
eq(ctl.playerArrow.height, 16, "player arrow height is compact 16px")
near(ctl.playerArrow.rotation, 1.25, "player arrow matches GetPlayerFacing()")
near(ctl.playerArrow.point[4], 0.40 * vw, "player arrow X matches normalized map X")
near(ctl.playerArrow.point[5], -0.50 * vh, "player arrow Y matches normalized map Y")
facing = 2.75
px, py = 0.55, 0.35
NS.UpdateZoneMap()
near(ctl.playerArrow.rotation, 2.75, "player arrow updates rotation smoothly")
near(ctl.playerArrow.point[4], 0.55 * vw, "player arrow updates X as player moves")

-- 3. Active quest markers rendered (both incomplete objectives & turn-in '?'), click starts navigation!
eq(ctl.state.visibleQuestPins >= 2, true, "active zone quests (objective + turnin) marked on map")
local turninPin, objPin
for i = 1, ctl.state.visibleQuestPins do
    local p = ctl.questPins[i]
    if p.cluster.kind == "turnin" then turninPin = p else objPin = p end
end
eq(turninPin ~= nil, true, "ready-to-turn-in quest marked with '?' pin")
eq(objPin ~= nil, true, "in-progress quest objective marked on map")
turninPin:Click("LeftButton")
eq(NS.DB.activeID ~= nil and NS.DB.activeID:match("^quest:60:") ~= nil, true, "clicking quest pin starts quest navigation")
eq(ctl.state.visibleSegments, 1, "clicking quest pin immediately draws route line to quest")
NS.Stop()

-- 4. Single-point & multi-step navigation route drawing.
eq(ctl.state.visibleSegments or 0, 0, "no route drawn after stop")
assert(NS.Start("goldshire"))
eq(ctl.state.visibleSegments, 1, "active single-point navigation draws one route segment")
eq(ctl.state.visiblePins, 1, "destination pin rendered")
eq(ctl.lineCores[1]:IsShown(), true, "route core line shown")
near(ctl.lineCores[1].startPt[3], 0.55 * vw, "route line starts at player X")
near(ctl.lineCores[1].endPt[3], 0.44 * vw, "route line ends at destination X")

local plan = {
    index = 1, destinationID = "eastvale", note = "",
    steps = {
        {id = "goldshire", mode = "walk", label = "前往闪金镇旅店"},
        {id = "eastvale", mode = "walk", label = "前往东谷伐木场"},
    },
}
assert(NS.StartRoute(plan))
eq(ctl.state.visibleSegments, 2, "two-step same-map route draws both legs")
eq(ctl.state.visiblePins, 2, "intermediate waypoint + final destination pins rendered")

-- 5. Child city destination projects onto parent zone map; adjacent zone clips to border.
assert(NS.Start("sw-bank"))
local cityRoute = NS.BuildZoneMapRoute(1429, px, py)
eq(#cityRoute.segments, 1, "child city point projects inside parent zone")
near(cityRoute.pins[1].u, 0.30, "Stormwind 0.5 projects to Elwynn 0.3")
eq(cityRoute.pins[1].kind, "destination", "projected child point is inside [0,1]")

assert(NS.Start("sentinel"))
local crossRoute = NS.BuildZoneMapRoute(1429, px, py)
eq(#crossRoute.segments, 1, "adjacent-zone route drawn to current map border")
eq(crossRoute.segments[1].clippedEnd, true, "adjacent-zone segment clipped at border")
near(crossRoute.segments[1].u2, 0.0, "Westfall west of Elwynn clips at left edge u=0")
eq(crossRoute.pins[1].kind, "edge", "border exit marker placed at clipped edge")

NS.Stop()
eq(ctl.state.visibleSegments, 0, "stop hides all route segments")

-- 6. Mouse-wheel & button map zoom + bottom-right drag window resize.
ctl.viewport.scripts.OnMouseWheel(ctl.viewport, 1)
near(NS.DB.zoneMap.zoom, 1.25, "mouse wheel up zooms map in to 1.25x")
ctl.zoomInBtn:Click("LeftButton")
near(NS.DB.zoneMap.zoom, 1.50, "+ button steps zoom to 1.50x")
ctl.zoomOutBtn:Click("LeftButton")
near(NS.DB.zoneMap.zoom, 1.25, "- button steps zoom back to 1.25x")
ctl.zoomBtn:Click("RightButton")
near(NS.DB.zoneMap.zoom, 1.0, "right-click resets zoom to full zone map (1.0x)")

ctl.resizeGrip.scripts.OnDragStart(ctl.resizeGrip)
cursorX = 1090
NS.UpdateZoneMap()
ctl.resizeGrip.scripts.OnDragStop(ctl.resizeGrip)
eq(ctl.viewport.width, 311, "dragging bottom-right grip expands viewport width")
eq(ctl.viewport.height, math.floor(311 / 1.5 + 0.5), "window resize preserves 3:2 world map aspect ratio")
ctl.resizeGrip:Click("RightButton")
eq(ctl.viewport.width, 221, "right-clicking grip restores default minimap-matched size")

-- 7. Sub-area fallback, opacity & close/reopen.
currentMap = 7777
NS.RefreshZoneMap(true)
eq(ctl.state.mapID, 1429, "sub-area without art resolves to parent zone map")
currentMap = 1429

local prevAlpha = NS.DB.zoneMap.alpha
ctl.alphaBtn:Click("LeftButton")
eq(NS.DB.zoneMap.alpha ~= prevAlpha, true, "opacity button cycles map transparency")
near(ctl.artHolder:GetAlpha(), NS.DB.zoneMap.alpha, "artHolder reflects new transparency")

ctl.closeBtn:Click("LeftButton")
eq(zm:IsShown(), false, "close button hides zone map")
NS.ToggleZoneMap()
eq(zm:IsShown(), true, "ToggleZoneMap reopens zone map")

-- 8. Collapse / expand ("收" / "展") + downstream route leg visibility when step 1 is outside map.
eq(ctl.collapseBtn.label.text, "收", "expanded zone map shows 收 button")
ctl.collapseBtn:Click("LeftButton")
eq(NS.DB.zoneMap.collapsed, true, "clicking 收 collapses zone map")
eq(ctl.collapseBtn.label.text, "展", "collapsed zone map switches button to 展")
eq(ctl.viewport:IsShown(), false, "collapsed zone map hides viewport")
eq(zm.height, 22, "collapsed zone map shrinks to compact header height")
ctl.collapseBtn:Click("LeftButton")
eq(NS.DB.zoneMap.collapsed, false, "clicking 展 expands zone map")
eq(ctl.viewport:IsShown(), true, "expanded zone map restores viewport")

local crossBackPlan = {
    index = 1, destinationID = "eastvale", note = "",
    steps = {
        {id = "sentinel", mode = "walk", label = "前往哨兵岭", mustVisit = true},
        {id = "eastvale", mode = "walk", label = "前往东谷伐木场", mustVisit = true},
    },
}
assert(NS.StartRoute(crossBackPlan))
local returnRoute = NS.BuildZoneMapRoute(1429, px, py)
eq(#returnRoute.segments, 2, "out-of-map step 1 still preserves return leg onto current zone map")
eq(returnRoute.pins[#returnRoute.pins].kind, "destination", "final destination on current map still marked when step 1 is outside")
NS.Stop()

-- 9. Quick Search Bar: NPC, place/zone/dungeon, item drilldown, quest, coordinates & collapse sync.
local sui = ctl.searchBar and ctl.searchBar.controls
eq(sui ~= nil, true, "quick search bar attached to ZoneMap")
eq(sui.bar:IsShown(), true, "search bar visible when expanded")
local function typeSearch(q)
    sui.box:SetText(q)
    sui.box.scripts.OnTextChanged(sui.box, false)
end

-- NPC search & click to navigate:
typeSearch("闪金镇旅店")
eq(sui.popup:IsShown(), true, "typing query opens quick search popup")
eq(sui.results[1].point.id, "goldshire", "NPC match ranked at #1")
sui.rows[1]:Click("LeftButton")
eq(NS.DB.activeID, "goldshire", "clicking NPC search result starts navigation")
eq(sui.popup:IsShown(), false, "selecting result hides popup")
NS.Stop()

-- Place / zone / dungeon search ("暴风城", "VC"):
typeSearch("暴风城")
local foundCity = false
for _, r in ipairs(sui.results) do
    if r.tag == "地名" and r.point and r.point.zone == "暴风城" then foundCity = true end
end
eq(foundCity, true, "searching zone/city name surfaces 地名 hub entries")

typeSearch("VC")
eq(sui.results[1].tag, "副本", "searching dungeon alias surfaces 副本 entry")
eq(sui.results[1].point.id, "dungeon-vc", "VC matches 死亡矿井")

-- Offline quest item search & source drilldown ("硬狼肉"):
typeSearch("硬狼肉")
local itemIdx
for idx, r in ipairs(sui.results) do
    if r.kind == "item" and r.title == "硬狼肉" then itemIdx = idx; break end
end
eq(itemIdx ~= nil, true, "quick search finds quest item 硬狼肉")
NS.SelectZoneMapSearchResult(itemIdx, "LeftButton")
if sui.popup:IsShown() then
    eq(sui.results[1].kind, "back", "multi-source item expands into source picker with back row")
    eq(sui.results[2].tag, "来源", "item source row tagged 来源")
    sui.rows[2]:Click("LeftButton")
end
eq(NS.DB.activeID ~= nil, true, "selecting item source starts navigation to drop/vendor location")
NS.Stop()

-- Coordinate quick input ("48.5 62.0 集合点") + Enter key:
typeSearch("48.5 62.0 集合点")
eq(sui.results[1].kind, "coord", "coordinate input recognized at top of quick search")
sui.box.scripts.OnEnterPressed(sui.box)
eq(NS.DB.activeID ~= nil and NS.GetPoint(NS.DB.activeID).name == "集合点", true, "pressing Enter on coordinate navigates to custom point")
NS.Stop()

-- Collapse hides search bar & popup; clear button resets:
typeSearch("暴风城")
eq(sui.popup:IsShown(), true, "popup shown before collapse")
ctl.collapseBtn:Click("LeftButton")
eq(sui.bar:IsShown(), false, "collapsing ZoneMap hides quick search bar")
eq(sui.popup:IsShown(), false, "collapsing ZoneMap closes search popup")
ctl.collapseBtn:Click("LeftButton")
eq(sui.bar:IsShown(), true, "expanding ZoneMap restores quick search bar")
sui.clearBtn:Click("LeftButton")
eq(sui.box:GetText(), "", "clear button empties search input")
eq(sui.hint:IsShown(), true, "placeholder hint restored when cleared")

print("Navigator zone map: " .. checks .. " checks passed (simulated)")
