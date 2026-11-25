-- Lua 5.1 simulated checks for GatherRoute, GatherRouteHUD, and secondary skill lines.
-- Mechanical simulation only; not in-game verification.
local checks = 0
local function eq(actual, expected, label)
    checks = checks + 1
    assert(actual == expected, (label or "assertion") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function near(actual, expected, eps, label)
    checks = checks + 1
    assert(type(actual) == "number" and math.abs(actual - expected) <= (eps or 0.001),
        (label or "near") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function contains(value, needle, label)
    checks = checks + 1
    assert(type(value) == "string" and value:find(needle, 1, true),
        (label or "contains") .. ": missing '" .. tostring(needle) .. "' in '" .. tostring(value) .. "'")
end

-- Minimal WoW frame/API sandbox.
local methods = {}
local function frame(kind, name, parent)
    local created = setmetatable({
        kind = kind, name = name, parent = parent, children = {}, scripts = {}, events = {},
        shown = true, width = 0, height = 0, scale = 1, alpha = 1, rotation = 0,
    }, { __index = methods })
    if parent then parent.children[#parent.children + 1] = created end
    if name then _G[name] = created end
    return created
end
function methods:SetScript(key, fn) self.scripts[key] = fn end
function methods:RegisterEvent(ev) self.events[ev] = true end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:SetWidth(w) self.width = w end
function methods:SetHeight(h) self.height = h end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
function methods:SetPoint(point, rel, relPoint, x, y)
    if rel == nil or type(rel) == "number" then
        x, y, rel, relPoint = rel or 0, relPoint or 0, self.parent or UIParent, point
    elseif type(relPoint) == "number" then
        x, y, relPoint = relPoint, x or 0, point
    end
    self.point = { point, rel, relPoint or point, x or 0, y or 0 }
end
function methods:GetPoint() return unpack(self.point or { "CENTER", UIParent, "CENTER", 0, 96 }) end
function methods:ClearAllPoints() self.point = nil end
function methods:SetText(v) self.text = v end
function methods:GetText() return self.text end
function methods:SetFont() end
function methods:GetFont() return "mock-font", 12 end
function methods:GetStringHeight() return 14 end
function methods:CreateFontString() return frame("FontString", nil, self) end
function methods:CreateTexture() return frame("Texture", nil, self) end
function methods:SetHighlightTexture() self.highlight = frame("Texture", nil, self) end
function methods:GetHighlightTexture() return self.highlight end
function methods:SetTexture(v) self.texture = v end
function methods:SetAtlas(v) self.atlas = v; return true end
function methods:SetRotation(v) self.rotation = v end
function methods:SetAlpha(v) self.alpha = v end
function methods:SetScale(v) self.scale = v end
function methods:GetScale() return self.scale or 1 end
function methods:GetEffectiveScale() return (self.scale or 1) * (self.parent and self.parent:GetEffectiveScale() or 1) end
function methods:Show() self.shown = true end
function methods:Hide()
    self.shown = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:SetShown(v) if v then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:IsVisible() return self.shown end
function methods:StartMoving() self.moving = true end
function methods:StopMovingOrSizing() self.moving = false end
for _, m in ipairs({ "SetAllPoints", "SetTexCoord", "SetJustifyH", "SetJustifyV", "SetWordWrap",
    "SetSpacing", "SetTextColor", "SetVertexColor", "SetColorTexture", "SetMovable", "EnableMouse",
    "EnableMouseWheel", "SetFrameStrata", "SetClampedToScreen", "SetBackdrop", "SetBackdropColor",
    "SetBackdropBorderColor", "RegisterForDrag", "RegisterForClicks", "SetEnabled", "SetNormalTexture",
    "SetThumbTexture", "SetVerticalScroll", "SetScrollChild", "SetMinMaxValues", "SetValue",
    "SetOrientation", "SetValueStep" }) do
    methods[m] = function() end
end

UIParent = frame("Frame")
UIParent:SetSize(1920, 1080)
CreateFrame = frame
IsAltKeyDown = function() return true end
IsMouseButtonDown = function() return false end
local now = 100
GetTime = function() return now end
issecretvalue = function(v) return type(v) == "table" and v.secret == true end
local inInstance = false
IsInInstance = function() return inInstance end
local playerMapID, playerX, playerY, playerFacing = 1426, 0.20, 0.20, 0
GetPlayerFacing = function() return playerFacing end
local mapSizes = { [1426] = {3000, 2000}, [1429] = {2400, 1600} }
local mapNames = { [1426] = "丹莫罗", [1429] = "艾尔文森林" }
C_Map = {
    GetBestMapForUnit = function(u) return u == "player" and playerMapID or nil end,
    GetPlayerMapPosition = function(id, u)
        if u ~= "player" or id ~= playerMapID or not playerX then return nil end
        return { x = playerX, y = playerY, GetXY = function(self) return self.x, self.y end }
    end,
    GetMapWorldSize = function(id)
        local s = mapSizes[id]
        if s then return s[1], s[2] end
    end,
    GetMapInfo = function(id)
        return mapNames[id] and { name = mapNames[id], mapType = 3 } or nil
    end,
}
C_Spell = {
    GetSpellInfo = function(id)
        if id == 2575 or id == 2576 or id == 99999 then return { name = "采矿", iconID = 136248 } end
        if id == 2656 then return { name = "熔炼", iconID = 135811 } end
        return { name = "技能 " .. tostring(id), iconID = 134400 }
    end,
}
C_Texture = { GetAtlasInfo = function(name) return name == "MinimapArrow" and { file = 1 } or nil end }
GameTooltip = {
    SetOwner = function(self, owner) self.owner = owner end,
    IsOwned = function(self, owner) return self.owner == owner end,
    SetText = function(self, text) self.title = text; self.lines = {} end,
    AddLine = function(self, text) self.lines = self.lines or {}; self.lines[#self.lines + 1] = text end,
    Show = function(self) self.shown = true end,
    Hide = function(self) self.shown = false; self.owner = nil end,
}

-- Mock softinteract for auto-recording fallback.
local softObj, softName = false, nil
UnitIsGameObject = function(u) return u == "softinteract" and softObj or false end
UnitName = function(u) return u == "softinteract" and softName or nil end

-- Mock HereBeDragons-Pins-2.0 to verify World Map pins without touching Minimap.
local mapPinsByOwner = {}
local mockHbdPins = {
    AddWorldMapIconMap = function(_, owner, icon, mapID, x, y)
        mapPinsByOwner[owner] = mapPinsByOwner[owner] or {}
        mapPinsByOwner[owner][#mapPinsByOwner[owner] + 1] = { icon = icon, mapID = mapID, x = x, y = y }
    end,
    RemoveAllWorldMapIcons = function(_, owner)
        mapPinsByOwner[owner] = {}
    end,
}
LibStub = {
    GetLibrary = function(_, name)
        if name == "HereBeDragons-Pins-2.0" then return mockHbdPins end
    end,
}

-- Sentinel Minimap to guarantee GatherRoute/HUD NEVER touches native Minimap.
Minimap = setmetatable({}, {
    __index = function(_, key) error("GatherRoute must never read Minimap." .. tostring(key)) end,
    __newindex = function(_, key) error("GatherRoute must never write Minimap." .. tostring(key)) end,
})

-- Mock QuestieDB (Forever 1.60.1 Object.Get schema).
local mockSpawns = {
    [1731] = { -- Copper Vein (req 1, gray 100)
        [1] = {
            {20.0, 20.0}, -- near player start
            {20.1, 20.1}, -- within cluster radius of (20, 20) -> should merge
            {80.0, 20.0}, -- East
            {80.0, 80.0}, -- South-East
            {20.0, 80.0}, -- South
        },
    },
    [1732] = { -- Tin Vein (req 65, gray 165)
        [1] = {
            {80.0, 20.0}, -- shares spot with Copper -> merges into "铜矿 / 锡矿"
            {50.0, 50.0}, -- center Tin only
        },
    },
    [1735] = { -- Iron Deposit (req 125, gray 225)
        [1] = {
            {50.0, 85.0},
        },
        [12] = {
            {40.0, 40.0},
        },
    },
}
local areaToMap = { [1] = 1426, [12] = 1429 }
Questie = { API = { isReady = true } }
QuestieLoader = {
    ImportModule = function(_, name)
        if name == "ZoneDB" then
            return { GetUiMapIdByAreaId = function(_, areaID) return areaToMap[areaID] end }
        end
    end,
}
LibQuestieDB = {
    Object = {
        Get = function(id, field)
            if field == "spawns" then return mockSpawns[id] end
        end,
    },
}

-- Load modules cleanly.
local prefix = "_forever_/Interface/AddOns/MyForeverProfessions/"
local ns = {}
local messages = {}
ns.Print = function(msg) messages[#messages + 1] = msg end
dofile(prefix .. "MyForeverStyle.lua")
assert(loadfile(prefix .. "Core.lua"))("MyForeverProfessions", ns)
assert(loadfile(prefix .. "API.lua"))("MyForeverProfessions", ns)
assert(loadfile(prefix .. "GatherResources.lua"))("MyForeverProfessions", ns)
assert(loadfile(prefix .. "GatherRoute.lua"))("MyForeverProfessions", ns)
assert(loadfile(prefix .. "GatherRouteHUD.lua"))("MyForeverProfessions", ns)

-- 1) Core.NormalizeDB route fields & recorded nodes sanitization.
local db = ns.NormalizeDB(nil)
eq(db.routeActive, false, "route defaults inactive")
eq(db.routeFilter, "eligible", "route filter defaults eligible")
eq(db.routePins, true, "route pins default enabled")
eq(db.routeY, 96, "default route HUD Y")
eq(type(db.gatherRecordedNodes), "table", "recorded nodes initialized")

local sanitized = ns.NormalizeDB({
    routeActive = true,
    routeFilter = "skillup",
    routePins = false,
    routePoint = "BAD",
    routeScale = 9,
    gatherRecordedNodes = {
        [1426] = {
            { x = 0.456789, y = 0.512345, name = "铜矿", req = 1 },
            { x = 2.5, y = 0.5, name = "越界" },
            { x = 0/0, y = 0.5, name = "NaN" },
            { x = 0.3, y = 0.3, name = "", req = -5 },
        },
        [-1] = { { x = 0.5, y = 0.5, name = "坏地图" } },
    },
})
eq(sanitized.routeActive, true, "routeActive persists")
eq(sanitized.routeFilter, "skillup", "routeFilter persists")
eq(sanitized.routePins, false, "routePins persists")
eq(sanitized.routePoint, "CENTER", "bad route anchor repaired")
eq(sanitized.routeScale, 1.3, "route scale clamped")
eq(#sanitized.gatherRecordedNodes[1426], 2, "invalid recorded nodes stripped")
eq(sanitized.gatherRecordedNodes[1426][1].x, 0.4568, "recorded x rounded cleanly")
eq(sanitized.gatherRecordedNodes[1426][2].name, "未知矿脉", "empty recorded name repaired")
eq(sanitized.gatherRecordedNodes[-1], nil, "invalid mapID stripped")

-- 2) API.lua secondary gathering skill line fallback (2946 -> 186 Mining, 2944 -> 182 Herbalism).
GetProfessions = nil
GetProfessionInfo = nil
C_SkillInfo = {
    GetSkillLineInfoByID = function(id)
        if id == 2946 then return { name = "采矿", rank = 80, maxRank = 150, modifier = 5 } end
        if id == 2944 then return { name = "草药学", rank = 45, maxRank = 75, modifier = 0 } end
        if id == 393 then return { secret = true } end -- secret must NOT trigger fallback or crash
        return nil
    end,
    GetNumSkillLines = function() return 4 end,
}
local profs, ready = ns.ReadProfessions()
eq(ready, true, "secondary skill line read ready")
eq(#profs, 2, "both secondary lines detected")
eq(profs[1].id, 182, "2944 normalized to 182 Herbalism")
eq(profs[2].id, 186, "2946 normalized to 186 Mining")
eq(profs[2].rank, 80, "secondary mining rank preserved")
eq(profs[2].modifier, 5, "secondary mining modifier preserved")

-- 3) GatherRoute clustering, filtering, and 2-opt loop ordering.
ns.db = ns.NormalizeDB(nil)
ns.professions = { { id = 186, name = "采矿", rank = 40, maxRank = 75, modifier = 0, kind = "gathering" } }
ns.detectReady = true

local R = ns.GatherRoute
-- Bowtie / crossing test for BuildLoop: (0.1,0.1) -> (0.9,0.9) -> (0.9,0.1) -> (0.1,0.9)
local bowtie = {
    { x = 0.1, y = 0.1, label = "A" },
    { x = 0.9, y = 0.9, label = "C" },
    { x = 0.9, y = 0.1, label = "B" },
    { x = 0.1, y = 0.9, label = "D" },
}
local loop = R.BuildLoop(bowtie, 0.1, 0.2, 1000, 1000)
eq(#loop, 4, "loop keeps all 4 points")
local function loopLength(pts)
    local total = 0
    for i = 1, #pts do
        local a, b = pts[i], pts[(i % #pts) + 1]
        total = total + math.sqrt(((a.x - b.x) * 1000)^2 + ((a.y - b.y) * 1000)^2)
    end
    return total
end
near(loopLength(loop), 3200, 1, "2-opt untangles bowtie into optimal 3200-yard square loop")

-- Start route at mining rank 40 (eligible = Copper only -> 4 clustered points).
-- Player stands at (0.20, 0.20), right on top of the first Copper node, so route rotates to start at the next node!
local st = R.Start("eligible")
eq(st.active, true, "route started")
eq(st.total, 4, "mining 40 sees 4 clustered copper spots (duplicate 20.0/20.1 merged)")
eq(st.mode, "direction", "direction mode active")
eq(st.target.label == "铜矿" or st.target.label == "铜矿 / 锡矿", true, "target has copper label")
-- Verify point at (0.20, 0.20) is NOT index 1 because player is already standing on it.
eq(st.yards > 28, true, "rotates past node already underfoot")

-- Check exact arrow rotation math: player at (0.2, 0.2), facing North (0), target East at (0.8, 0.2) -> angle = -pi/2.
playerX, playerY, playerFacing = 0.20, 0.20, 0
-- Find the (0.8, 0.2) point and jump to it.
local pts = R.GetRoutePoints()
local eastIdx
for i, p in ipairs(pts) do
    if math.abs(p.x - 0.80) < 0.01 and math.abs(p.y - 0.20) < 0.01 then eastIdx = i end
end
eq(eastIdx ~= nil, true, "merged copper+tin node at (80, 20) found")
eq(pts[eastIdx].label, "铜矿 / 锡矿", "overlapping Copper + Tin merged into combined label")
R.JumpTo(eastIdx)
st = R.Update(true)
near(st.angle, -math.pi / 2, 0.01, "facing north with target due east rotates arrow right (-pi/2)")
near(st.yards, 1800, 1, "east distance in yards (0.6 * 3000)")
near(st.metres, 1800 * 0.9144, 1, "distance converted to metres")

-- Turn player to face East (3*pi/2) -> arrow points straight up (0 mod 2pi).
playerFacing = 3 * math.pi / 2
st = R.Update(true)
near(math.sin(st.angle), 0, 0.01, "facing east toward east target points straight ahead (sin=0)")
near(math.cos(st.angle), 1, 0.01, "facing east toward east target points straight ahead (cos=1)")

-- Missing facing falls back to compass text.
playerFacing = nil
st = R.Update(true)
eq(st.mode, "compass", "nil facing degrades to compass mode")
eq(st.compass, "东", "compass direction east")
playerFacing = 0

-- Auto-advance on arrival within 28 yards.
local beforeIdx = st.index
playerX, playerY = pts[beforeIdx].x, pts[beforeIdx].y
now = now + 2
st = R.Update(false)
eq(st.advanced, true, "arriving within 28 yards auto-advances")
eq(st.index, (beforeIdx % st.total) + 1, "advanced to next waypoint in cycle")
eq(st.visitedCount, 1, "visited counter incremented")

-- Skill filter: level mining to 120 -> Copper (gray 100) hidden in 'skillup', Tin kept!
ns.professions[1].rank = 120
R.SetFilter("skillup")
st = R.Update(false)
eq(st.total, 2, "skillup filter at 120 keeps 2 Tin nodes and skips gray-only Copper")
R.SetFilter("all")
st = R.Update(false)
eq(st.total, 6, "all filter shows all 6 clustered spots (4 copper/tin + 1 center tin + 1 iron)")

-- Wrap-around navigation with Next / Prev.
R.JumpTo(6)
R.Next()
eq(R.GetState().index, 1, "Next wraps from last back to 1")
R.Prev()
eq(R.GetState().index, 6, "Prev wraps from 1 back to last")

-- 4) Self-learning ore recorder via spellcast events.
playerX, playerY = 0.62, 0.35
R.OnSpellCastSent("player", "秘银矿", "cast-1", 2575)
local okRec, outcome, entry = R.OnSpellCastSucceeded("player", "cast-1", 2575)
eq(okRec, true, "mining cast records new node")
eq(outcome, "added", "first mine adds node")
eq(entry.name, "秘银矿", "recorded ore name")
eq(entry.req, 175, "recorded ore min skill from GatherResources")
-- Mining same spot again deduplicates instead of creating duplicate.
playerX, playerY = 0.621, 0.351
R.OnSpellCastSent("player", "秘银矿", "cast-2", 2575)
okRec, outcome = R.OnSpellCastSucceeded("player", "cast-2", 2575)
eq(outcome, "updated", "nearby duplicate mine updates instead of duplicating")
eq(#ns.db.gatherRecordedNodes[1426], 1, "only 1 recorded node stored for same spot")

-- Smelting (2656) must NOT record a mining node!
playerX, playerY = 0.11, 0.11
R.OnSpellCastSent("player", "铜锭", "cast-smelt", 2656)
okRec = R.OnSpellCastSucceeded("player", "cast-smelt", 2656)
eq(okRec, false, "smelting spell ignored by mining recorder")
eq(#ns.db.gatherRecordedNodes[1426], 1, "smelting added nothing")

-- Fallback to softinteract when cast target is secret!
playerX, playerY = 0.33, 0.44
softObj, softName = true, "Copper Vein"
R.OnSpellCastSent("player", { secret = true }, "cast-secret", 99999) -- localized name "采矿"
okRec, outcome, entry = R.OnSpellCastSucceeded("player", "cast-secret", 99999)
eq(okRec, true, "localized mining spell with secret target falls back to softinteract")
eq(entry.name, "铜矿", "English Copper Vein normalized to canonical 铜矿")

-- Mining near current waypoint advances route immediately.
R.SetFilter("all")
R.Rebuild(1426)
pts = R.GetRoutePoints()
R.JumpTo(1)
playerX, playerY = pts[1].x, pts[1].y
now = now + 2
R.OnSpellCastSent("player", "铜矿", "cast-adv", 2575)
R.OnSpellCastSucceeded("player", "cast-adv", 2575)
eq(R.GetState().index, 2, "completing mining near current waypoint immediately advances to #2")

-- Instance pause & resume.
inInstance = true
st = R.Update(false)
eq(st.mode, "instance", "instance pauses route navigation")
inInstance = false
-- Zone change auto-rebuilds for Elwynn Forest (1429).
playerMapID, playerX, playerY = 1429, 0.30, 0.30
st = R.Update(false)
eq(st.mapID, 1429, "zone change rebuilds route for new map")
eq(st.total, 1, "Elwynn Forest has 1 Iron reference node")

-- 5) HUD, World Map pins, and Slash Commands.
playerMapID, playerX, playerY = 1426, 0.20, 0.20
local hud = ns.CreateGatherRouteHUD()
eq(hud ~= nil, true, "HUD created")
ns.RouteCommand("start")
eq(hud.shown, true, "HUD visible after start")
eq(hud.arrow.shown, true, "arrow visible in direction mode")

-- Verify World Map pins were created and clicking a pin jumps to it.
local activeOwner, activePinList
for owner, list in pairs(mapPinsByOwner) do
    if #list > 0 then activeOwner, activePinList = owner, list end
end
eq(activeOwner ~= nil, true, "HBD world map pins placed")
eq(#activePinList, R.GetState().total, "one world map pin per route waypoint")
-- Click pin #3 directly.
activePinList[3].icon.scripts.OnClick(activePinList[3].icon)
eq(R.GetState().index, 3, "clicking world map pin jumps route to that waypoint")

-- HUD buttons: next, prev, filter, pins, stop.
hud.controls.next.scripts.OnClick(hud.controls.next)
eq(R.GetState().index, 4, "HUD skip button advances")
hud.controls.prev.scripts.OnClick(hud.controls.prev)
eq(R.GetState().index, 3, "HUD prev button goes back")
hud.controls.filter.scripts.OnClick(hud.controls.filter)
eq(R.GetFilter(), "eligible", "HUD filter button cycles all -> eligible")
ns.RouteCommand("pins off")
eq(#mapPinsByOwner[activeOwner], 0, "pins off clears world map pins")
ns.RouteCommand("pins on")
eq(#mapPinsByOwner[activeOwner] > 0, true, "pins on restores world map pins")
ns.RouteCommand("add 富瑟银矿")
eq(#ns.db.gatherRecordedNodes[1426] >= 3, true, "manual /myprof route add records node")
ns.RouteCommand("clear")
eq(ns.db.gatherRecordedNodes[1426], nil, "/myprof route clear wipes recorded nodes on current map")
hud.controls.stop.scripts.OnClick(hud.controls.stop)
eq(hud.shown, false, "stop button hides HUD")
eq(#mapPinsByOwner[activeOwner], 0, "stop clears world map pins")

-- QuestieDB absent fallback: self-recorded nodes still drive full loop!
LibQuestieDB = nil
R.InvalidateReferenceCache()
R.RecordNode("铜矿", 1426, 0.30, 0.30)
R.RecordNode("铜矿", 1426, 0.50, 0.50)
ns.RouteCommand("start")
st = R.GetState()
eq(st.hasProvider, false, "detects missing QuestieDB cleanly")
eq(st.total, 2, "runs route purely from self-recorded nodes without QuestieDB")
ns.RouteCommand("stop")

print("professions_gather_route_test: " .. checks .. " simulated checks passed (not in-game verification)")
