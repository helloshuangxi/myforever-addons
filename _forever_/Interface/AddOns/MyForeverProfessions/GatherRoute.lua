local _, ns = ...

-- Full-zone mining loop route planner + self-learning node recorder.
-- Reads Forever 1.60.1 reference ore spawns from installed QuestieDB at runtime
-- (read-only, lazy per zone) and merges them with player-recorded mining spots.
-- Never touches or moves the native Minimap; unaffected by tooltip secret rules.
local route = {}
ns.GatherRoute = route

local call = ns.SafeCall
local YARDS_TO_METRES = 0.9144
local ARRIVAL_YARDS = 28
local MINE_ADVANCE_YARDS = 45
local CLUSTER_YARDS = 24
local CLUSTER_NORM = 0.009
local RECORD_MERGE_YARDS = 22
local RECORD_MERGE_NORM = 0.008
local MAX_RECORDED_PER_MAP = 300
local MAX_RECORDED_TOTAL = 2000
local MAX_TOUR_NODES = 260
local MAX_TWO_OPT_PASSES = 40

-- Verified Classic + Forever 1.60.1 mining object IDs (checked against
-- QuestieDB_Forever.toc). req = minimum mining skill; gray = reference Classic
-- gray threshold used only by the optional "skillup" filter (actual in-game
-- color always takes precedence).
local MINING_OBJECTS = {
    {id = 1731,   name = "铜矿",         req = 1,   gray = 100},
    {id = 2055,   name = "铜矿",         req = 1,   gray = 100},
    {id = 3763,   name = "铜矿",         req = 1,   gray = 100},
    {id = 103713, name = "铜矿",         req = 1,   gray = 100},
    {id = 562111, name = "低劣的铜矿脉", req = 1,   gray = 100},
    {id = 656332, name = "琥珀块",       req = 1,   gray = 100},
    {id = 656333, name = "大型琥珀块",   req = 1,   gray = 100},
    {id = 1732,   name = "锡矿",         req = 65,  gray = 165},
    {id = 2054,   name = "锡矿",         req = 65,  gray = 165},
    {id = 3764,   name = "锡矿",         req = 65,  gray = 165},
    {id = 103711, name = "锡矿",         req = 65,  gray = 165},
    {id = 1610,   name = "火岩矿脉",     req = 65,  gray = 165},
    {id = 1667,   name = "火岩矿脉",     req = 65,  gray = 165},
    {id = 1733,   name = "银矿",         req = 75,  gray = 175},
    {id = 105569, name = "银矿",         req = 75,  gray = 175},
    {id = 73940,  name = "被软泥覆盖的银矿脉", req = 75, gray = 175},
    {id = 2653,   name = "次级血石矿脉", req = 75,  gray = 175},
    {id = 1735,   name = "铁矿",         req = 125, gray = 225},
    {id = 439558, name = "冷铁矿",       req = 125, gray = 225},
    {id = 19903,  name = "精铁矿脉",     req = 150, gray = 250},
    {id = 1734,   name = "金矿",         req = 155, gray = 255},
    {id = 150080, name = "金矿",         req = 155, gray = 255},
    {id = 73941,  name = "被软泥覆盖的金矿脉", req = 155, gray = 255},
    {id = 2040,   name = "秘银矿",       req = 175, gray = 275},
    {id = 150079, name = "秘银矿",       req = 175, gray = 275},
    {id = 176645, name = "秘银矿",       req = 175, gray = 275},
    {id = 123310, name = "被软泥覆盖的秘银矿脉", req = 175, gray = 275},
    {id = 439628, name = "愚人金矿脉",   req = 175, gray = 275},
    {id = 2047,   name = "真银矿",       req = 230, gray = 310},
    {id = 150081, name = "真银矿",       req = 230, gray = 310},
    {id = 123309, name = "被软泥覆盖的真银矿脉", req = 230, gray = 310},
    {id = 165658, name = "黑铁矿",       req = 230, gray = 315},
    {id = 324,    name = "瑟银矿",       req = 245, gray = 315},
    {id = 150082, name = "瑟银矿",       req = 245, gray = 315},
    {id = 176643, name = "瑟银矿",       req = 245, gray = 315},
    {id = 123848, name = "被软泥覆盖的瑟银矿脉", req = 245, gray = 315},
    {id = 439778, name = "星银矿脉",     req = 245, gray = 315},
    {id = 439815, name = "大型月亮石矿脉", req = 245, gray = 315},
    {id = 175404, name = "富瑟银矿",     req = 275, gray = 330},
    {id = 177388, name = "被软泥覆盖的富瑟银矿脉", req = 275, gray = 330},
    {id = 180215, name = "哈卡莱瑟银矿脉", req = 275, gray = 330},
}

local ORE_GRAY_BY_NAME = {}
for _, entry in ipairs(MINING_OBJECTS) do
    ORE_GRAY_BY_NAME[entry.name] = entry.gray
end

-- Gathering spell IDs for Mining (excludes Smelting 2656).
local MINING_SPELLS = {
    [2575] = true, [2576] = true, [3564] = true, [10248] = true, [29354] = true,
}
local MINING_SPELL_NAMES = {
    ["采矿"] = true, ["Mining"] = true,
}

local VALID_FILTERS = { eligible = true, skillup = true, all = true }
local FILTER_ORDER = { "eligible", "skillup", "all" }
local FILTER_LABELS = { eligible = "可采", skillup = "涨点", all = "全部" }
local COMPASS_8 = { "北", "东北", "东", "东南", "南", "西南", "西", "西北" }

local refIndex, refProviderToken, refReadyToken, refZoneToken
local pendingCast
local activeState = {
    active = false,
    mapID = nil,
    filter = "eligible",
    points = {},
    index = 1,
    refCount = 0,
    recordedCount = 0,
    rawCount = 0,
    visitedCount = 0,
    lastAdvancedAt = 0,
    lastSkillRank = nil,
    lastMapID = nil,
}

local function public(value)
    return not (issecretvalue and issecretvalue(value))
end

local function plain(value, kind)
    return public(value) and type(value) == kind
end

local function number(value)
    return plain(value, "number") and value == value and math.abs(value) < math.huge
end

local function validCoord(x, y)
    return number(x) and number(y) and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

local function validMapID(id)
    return number(id) and id > 0 and id % 1 == 0
end

local function nowTime()
    local t = call(GetTime)
    return number(t) and t or 0
end

local function cleanName(text)
    if not plain(text, "string") then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        :gsub("|T.-|t", ""):gsub("|A.-|a", "")
        :gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" or #text > 80 then return nil end
    return text
end

local function vectorXY(vector)
    if not public(vector) or type(vector) ~= "table" then return nil end
    local x, y = call(vector.GetXY, vector)
    if not number(x) or not number(y) then x, y = vector.x, vector.y end
    if validCoord(x, y) then return x, y end
end

local function getPlayerPos()
    local mapID = call(C_Map and C_Map.GetBestMapForUnit, "player")
    if not validMapID(mapID) then return nil end
    local x, y = vectorXY(call(C_Map and C_Map.GetPlayerMapPosition, mapID, "player"))
    if not x then return mapID, nil, nil end
    return mapID, x, y
end

local function getMapSize(mapID)
    if not validMapID(mapID) then return nil, nil end
    local width, height = call(C_Map and C_Map.GetMapWorldSize, mapID)
    if number(width) and number(height) and width > 0 and height > 0 then
        return width, height
    end
    if LibStub and type(LibStub.GetLibrary) == "function" then
        for _, libName in ipairs({"HereBeDragons-2.0", "HereBeDragonsQuestie-2.0"}) do
            local hbd = call(LibStub.GetLibrary, LibStub, libName, true)
            if hbd and type(hbd.GetZoneSize) == "function" then
                width, height = call(hbd.GetZoneSize, hbd, mapID)
                if number(width) and number(height) and width > 0 and height > 0 then
                    return width, height
                end
            end
        end
    end
    return nil, nil
end

local function getMapName(mapID)
    if not validMapID(mapID) then return nil end
    local info = call(C_Map and C_Map.GetMapInfo, mapID)
    if plain(info, "table") and plain(info.name, "string") and info.name ~= "" then
        return info.name
    end
    return "地图 " .. tostring(mapID)
end

local function getMiningRank()
    if not plain(ns.professions, "table") then return nil end
    for _, profession in ipairs(ns.professions) do
        if plain(profession, "table") and profession.id == 186 and number(profession.rank) and profession.rank > 0 then
            local mod = number(profession.modifier) and profession.modifier or 0
            return profession.rank + mod
        end
    end
    return nil
end

local function oreMeta(name)
    local canonical = cleanName(name) or "未知矿脉"
    local req, gray = 1, 330
    if ns.GatherResource then
        local kind, required = ns.GatherResource(canonical)
        if kind == "mining" and number(required) then
            req = required
            local key = ns.GatherResourceKey and ns.GatherResourceKey(canonical) or canonical
            canonical = key
            gray = ORE_GRAY_BY_NAME[key] or math.min(330, req + 100)
        end
    end
    if ORE_GRAY_BY_NAME[canonical] then gray = ORE_GRAY_BY_NAME[canonical] end
    return canonical, req, gray
end

local function distanceBetween(ax, ay, bx, by, width, height)
    if width and height then
        local dx, dy = (bx - ax) * width, (by - ay) * height
        return math.sqrt(dx * dx + dy * dy), dx, (ay - by) * height
    end
    local dx, dy = bx - ax, by - ay
    return math.sqrt(dx * dx + dy * dy), dx, ay - by
end

-- Build a lazy, read-only per-map index of Forever 1.60.1 mining spawns from
-- the installed QuestieDB provider. Never copies the database to disk.
local function questieModule(name)
    return call(QuestieLoader and QuestieLoader.ImportModule, QuestieLoader, name)
end

function route.InvalidateReferenceCache()
    refIndex, refProviderToken, refReadyToken, refZoneToken = nil, nil, nil, nil
end

local function ensureReferenceIndex()
    local provider = rawget(_G, "LibQuestieDB")
    if not public(provider) or type(provider) ~= "table"
        or type(provider.Object) ~= "table" or type(provider.Object.Get) ~= "function" then
        return nil, false
    end
    local zones = questieModule("ZoneDB")
    local resolveMap = zones and type(zones.GetUiMapIdByAreaId) == "function"
        and function(areaID) return call(zones.GetUiMapIdByAreaId, zones, areaID) end
        or nil
    if not resolveMap and type(provider.AreaIdToUiMapId) == "table" then
        resolveMap = function(areaID) return provider.AreaIdToUiMapId[areaID] end
    end
    if not resolveMap then return nil, false end

    local ready = Questie and Questie.API and Questie.API.isReady
    if refIndex and refProviderToken == provider and refReadyToken == ready and refZoneToken == zones then
        return refIndex, true
    end

    local phasing = questieModule("Phasing")
    local index = {}
    local getObj = provider.Object.Get
    for _, def in ipairs(MINING_OBJECTS) do
        local spawns = call(getObj, def.id, "spawns")
        if plain(spawns, "table") then
            for areaID, locations in pairs(spawns) do
                local mapID = resolveMap(areaID)
                if validMapID(mapID) and plain(locations, "table") then
                    local list = index[mapID]
                    if not list then list = {}; index[mapID] = list end
                    for _, loc in ipairs(locations) do
                        if plain(loc, "table") and number(loc[1]) and number(loc[2]) then
                            local phase = loc[3]
                            local visible = phase == nil or not phasing or type(phasing.IsSpawnVisible) ~= "function"
                                or call(phasing.IsSpawnVisible, phase) == true
                            if visible then
                                local x, y = loc[1] / 100, loc[2] / 100
                                if validCoord(x, y) then
                                    list[#list + 1] = {
                                        mapID = mapID, x = x, y = y,
                                        name = def.name, req = def.req, gray = def.gray,
                                        source = "ref",
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    refIndex, refProviderToken, refReadyToken, refZoneToken = index, provider, ready, zones
    return refIndex, true
end

local function recordedStore()
    if not ns.db then return nil end
    if type(ns.db.gatherRecordedNodes) ~= "table" then ns.db.gatherRecordedNodes = {} end
    return ns.db.gatherRecordedNodes
end

local function totalRecordedCount(store)
    local total = 0
    for _, list in pairs(store) do
        if type(list) == "table" then total = total + #list end
    end
    return total
end

function route.GetRecordedNodes(mapID)
    local store = recordedStore()
    if not store or not validMapID(mapID) then return {} end
    local list = store[mapID]
    if type(list) ~= "table" then return {} end
    local out = {}
    for _, item in ipairs(list) do
        if type(item) == "table" and validCoord(item.x, item.y) then
            local canonical, req, gray = oreMeta(item.name)
            if number(item.req) and item.req >= 0 then req = item.req end
            out[#out + 1] = {
                mapID = mapID, x = item.x, y = item.y,
                name = canonical, req = req, gray = gray,
                source = "recorded",
            }
        end
    end
    return out
end

function route.RecordNode(name, mapID, x, y)
    local store = recordedStore()
    if not store then return false, "db-unavailable" end
    if not validMapID(mapID) or not validCoord(x, y) then
        local pm, px, py = getPlayerPos()
        mapID, x, y = mapID or pm, x or px, y or py
    end
    if not validMapID(mapID) or not validCoord(x, y) then
        return false, "position-unavailable"
    end
    if call(IsInInstance) == true then return false, "in-instance" end

    local canonical, req = oreMeta(name)
    local list = store[mapID]
    if type(list) ~= "table" then list = {}; store[mapID] = list end
    local width, height = getMapSize(mapID)
    local threshold = (width and height) and RECORD_MERGE_YARDS or RECORD_MERGE_NORM

    for _, existing in ipairs(list) do
        if type(existing) == "table" and validCoord(existing.x, existing.y) then
            local dist = distanceBetween(existing.x, existing.y, x, y, width, height)
            if dist <= threshold then
                if existing.name == "未知矿脉" and canonical ~= "未知矿脉" then
                    existing.name = canonical
                    existing.req = req
                end
                return true, "updated", existing
            end
        end
    end

    if #list >= MAX_RECORDED_PER_MAP or totalRecordedCount(store) >= MAX_RECORDED_TOTAL then
        return false, "capacity-limit"
    end
    local entry = {
        x = math.floor(x * 10000 + 0.5) / 10000,
        y = math.floor(y * 10000 + 0.5) / 10000,
        name = canonical,
        req = req,
    }
    list[#list + 1] = entry
    return true, "added", entry
end

function route.ClearRecordedMap(mapID)
    local store = recordedStore()
    if not store then return 0 end
    if not validMapID(mapID) then mapID = getPlayerPos() end
    if not validMapID(mapID) then return 0 end
    local list = store[mapID]
    local removed = type(list) == "table" and #list or 0
    store[mapID] = nil
    if activeState.active and activeState.mapID == mapID then
        route.Rebuild(mapID)
    end
    return removed
end

-- Merge nearby/overlapping spawn coordinates into single loop waypoints so the
-- player does not get routed repeatedly to the same rock with multiple ore IDs.
local function clusterNodes(nodes, width, height)
    local threshold = (width and height) and CLUSTER_YARDS or CLUSTER_NORM
    local clusters = {}
    for _, node in ipairs(nodes) do
        local matched
        for _, c in ipairs(clusters) do
            local dist = distanceBetween(c.x, c.y, node.x, node.y, width, height)
            if dist <= threshold then matched = c; break end
        end
        if not matched then
            matched = {
                mapID = node.mapID,
                sx = node.x, sy = node.y, count = 1,
                x = node.x, y = node.y,
                oreSet = {}, ores = {},
                minReq = node.req, maxGray = node.gray,
                hasRef = false, hasRecorded = false,
            }
            clusters[#clusters + 1] = matched
        else
            matched.sx = matched.sx + node.x
            matched.sy = matched.sy + node.y
            matched.count = matched.count + 1
            matched.x = matched.sx / matched.count
            matched.y = matched.sy / matched.count
            if node.req < matched.minReq then matched.minReq = node.req end
            if node.gray > matched.maxGray then matched.maxGray = node.gray end
        end
        if node.source == "recorded" then matched.hasRecorded = true else matched.hasRef = true end
        if not matched.oreSet[node.name] then
            matched.oreSet[node.name] = { name = node.name, req = node.req, gray = node.gray }
            matched.ores[#matched.ores + 1] = matched.oreSet[node.name]
        end
    end

    for _, c in ipairs(clusters) do
        table.sort(c.ores, function(a, b)
            if a.req ~= b.req then return a.req < b.req end
            return a.name < b.name
        end)
        local names = {}
        for i = 1, math.min(3, #c.ores) do names[i] = c.ores[i].name end
        if #c.ores > 3 then names[#names + 1] = "等" end
        c.label = table.concat(names, " / ")
        c.source = (c.hasRef and c.hasRecorded) and "both" or (c.hasRecorded and "recorded" or "ref")
    end
    return clusters
end

local function filterClusters(clusters, filterMode, miningRank)
    if filterMode == "all" or not number(miningRank) then
        local out = {}
        for i, c in ipairs(clusters) do out[i] = c end
        return out
    end
    local out = {}
    for _, c in ipairs(clusters) do
        local keep = false
        for _, ore in ipairs(c.ores) do
            if filterMode == "eligible" then
                if ore.req <= miningRank then keep = true; break end
            elseif filterMode == "skillup" then
                if ore.req <= miningRank and miningRank < ore.gray then keep = true; break end
            end
        end
        if keep then out[#out + 1] = c end
    end
    return out
end

-- Build a closed circular loop (Nearest Neighbor + bounded cyclic 2-opt) so
-- the player can follow the arrow continuously around the zone without crossings.
function route.BuildLoop(points, px, py, width, height)
    local n = #points
    if n <= 1 then
        local copy = {}
        for i = 1, n do copy[i] = points[i] end
        return copy
    end

    local pool = points
    if n > MAX_TOUR_NODES then
        -- Deterministic thinning if a custom map has extreme node density.
        pool = {}
        local step = n / MAX_TOUR_NODES
        for i = 0, MAX_TOUR_NODES - 1 do
            pool[#pool + 1] = points[math.floor(i * step) + 1]
        end
        n = #pool
    end

    local sx, sy = validCoord(px, py) and px or pool[1].x, validCoord(px, py) and py or pool[1].y
    local startIdx, bestStart = 1, math.huge
    for i = 1, n do
        local d = distanceBetween(sx, sy, pool[i].x, pool[i].y, width, height)
        if d < bestStart then bestStart, startIdx = d, i end
    end

    local visited = { [startIdx] = true }
    local order = { pool[startIdx] }
    local current = pool[startIdx]
    for _ = 2, n do
        local nextIdx, bestDist = nil, math.huge
        for i = 1, n do
            if not visited[i] then
                local d = distanceBetween(current.x, current.y, pool[i].x, pool[i].y, width, height)
                if d < bestDist then bestDist, nextIdx = d, i end
            end
        end
        if not nextIdx then break end
        visited[nextIdx] = true
        current = pool[nextIdx]
        order[#order + 1] = current
    end

    if #order >= 4 then
        local m = #order
        local function segDist(a, b)
            return distanceBetween(a.x, a.y, b.x, b.y, width, height)
        end
        local function reverseSlice(arr, lo, hi)
            while lo < hi do
                arr[lo], arr[hi] = arr[hi], arr[lo]
                lo, hi = lo + 1, hi - 1
            end
        end
        for _ = 1, MAX_TWO_OPT_PASSES do
            local improved = false
            for i = 1, m - 2 do
                local a, b = order[i], order[i + 1]
                local ab = segDist(a, b)
                for j = i + 2, m do
                    if not (i == 1 and j == m) then
                        local c = order[j]
                        local d = order[(j % m) + 1]
                        if segDist(a, c) + segDist(b, d) + 1e-6 < ab + segDist(c, d) then
                            reverseSlice(order, i + 1, j)
                            improved = true
                            b = order[i + 1]
                            ab = segDist(a, b)
                        end
                    end
                end
            end
            if not improved then break end
        end
    end

    -- Rotate the cycle so index 1 starts near the player (skipping a point
    -- directly underfoot if there are other points to walk toward).
    if validCoord(px, py) and #order > 1 then
        local nearestIdx, nearestDist = 1, math.huge
        for i = 1, #order do
            local d = distanceBetween(px, py, order[i].x, order[i].y, width, height)
            if d < nearestDist then nearestDist, nearestIdx = d, i end
        end
        local arrivalThreshold = (width and height) and ARRIVAL_YARDS or CLUSTER_NORM
        if nearestDist <= arrivalThreshold then
            nearestIdx = (nearestIdx % #order) + 1
        end
        if nearestIdx ~= 1 then
            local rotated = {}
            for i = 0, #order - 1 do
                rotated[i + 1] = order[((nearestIdx - 1 + i) % #order) + 1]
            end
            order = rotated
        end
    end
    return order
end

function route.GetZoneNodes(mapID, filterMode)
    if not validMapID(mapID) then return {}, 0, 0, false end
    local index, hasProvider = ensureReferenceIndex()
    local refRaw = (index and index[mapID]) or {}
    local recRaw = route.GetRecordedNodes(mapID)
    local combined = {}
    for _, item in ipairs(refRaw) do combined[#combined + 1] = item end
    for _, item in ipairs(recRaw) do combined[#combined + 1] = item end
    local width, height = getMapSize(mapID)
    local clustered = clusterNodes(combined, width, height)
    local miningRank = getMiningRank()
    local mode = VALID_FILTERS[filterMode] and filterMode or "eligible"
    local filtered = filterClusters(clustered, mode, miningRank)
    return filtered, #refRaw, #recRaw, hasProvider, #clustered, miningRank
end

function route.Rebuild(mapID)
    local pm, px, py = getPlayerPos()
    mapID = validMapID(mapID) and mapID or pm
    local filter = (ns.db and VALID_FILTERS[ns.db.routeFilter] and ns.db.routeFilter) or activeState.filter or "eligible"
    activeState.filter = filter
    activeState.mapID = mapID
    activeState.lastMapID = mapID
    activeState.lastSkillRank = getMiningRank()
    activeState.points = {}
    activeState.index = 1
    activeState.refCount = 0
    activeState.recordedCount = 0
    activeState.rawCount = 0
    activeState.hasProvider = false

    if not validMapID(mapID) or call(IsInInstance) == true then
        return activeState
    end
    local filtered, refCount, recCount, hasProvider, totalClustered = route.GetZoneNodes(mapID, filter)
    local width, height = getMapSize(mapID)
    activeState.points = route.BuildLoop(filtered, px, py, width, height)
    activeState.refCount = refCount
    activeState.recordedCount = recCount
    activeState.rawCount = totalClustered or #filtered
    activeState.hasProvider = hasProvider
    activeState.index = 1
    return activeState
end

function route.Start(filterMode)
    if filterMode and VALID_FILTERS[filterMode] then
        activeState.filter = filterMode
        if ns.db then ns.db.routeFilter = filterMode end
    elseif ns.db and VALID_FILTERS[ns.db.routeFilter] then
        activeState.filter = ns.db.routeFilter
    end
    activeState.active = true
    activeState.visitedCount = 0
    if ns.db then ns.db.routeActive = true end
    route.Rebuild()
    return route.Update()
end

function route.Stop()
    activeState.active = false
    if ns.db then ns.db.routeActive = false end
    return route.GetState()
end

function route.Toggle()
    if activeState.active then return route.Stop() end
    return route.Start()
end

function route.IsActive()
    return activeState.active == true
end

function route.GetFilter()
    if ns.db and VALID_FILTERS[ns.db.routeFilter] then return ns.db.routeFilter end
    return activeState.filter or "eligible"
end

function route.GetFilterLabel(filterMode)
    return FILTER_LABELS[filterMode or route.GetFilter()] or "可采"
end

function route.SetFilter(filterMode)
    if not VALID_FILTERS[filterMode] then return false end
    activeState.filter = filterMode
    if ns.db then ns.db.routeFilter = filterMode end
    if activeState.active then route.Rebuild(activeState.mapID) end
    return true
end

function route.CycleFilter()
    local current = route.GetFilter()
    for i, name in ipairs(FILTER_ORDER) do
        if name == current then
            local nextMode = FILTER_ORDER[(i % #FILTER_ORDER) + 1]
            route.SetFilter(nextMode)
            return nextMode
        end
    end
    route.SetFilter("eligible")
    return "eligible"
end

function route.Next()
    local n = #activeState.points
    if n <= 1 then return activeState.index end
    activeState.index = (activeState.index % n) + 1
    activeState.lastAdvancedAt = nowTime()
    return activeState.index
end

function route.Prev()
    local n = #activeState.points
    if n <= 1 then return activeState.index end
    activeState.index = ((activeState.index - 2) % n) + 1
    activeState.lastAdvancedAt = nowTime()
    return activeState.index
end

function route.JumpTo(index)
    local n = #activeState.points
    if not number(index) or index < 1 or index > n then return false end
    activeState.index = math.floor(index)
    activeState.lastAdvancedAt = nowTime()
    return true
end

function route.Nearest()
    local pm, px, py = getPlayerPos()
    if not validMapID(pm) then return false end
    if pm ~= activeState.mapID then
        route.Rebuild(pm)
        return #activeState.points > 0
    end
    if #activeState.points == 0 or not validCoord(px, py) then return false end
    local width, height = getMapSize(pm)
    local bestIdx, bestDist = 1, math.huge
    for i, pt in ipairs(activeState.points) do
        local d = distanceBetween(px, py, pt.x, pt.y, width, height)
        if d < bestDist then bestDist, bestIdx = d, i end
    end
    activeState.index = bestIdx
    return true
end

function route.GetRoutePoints()
    return activeState.points, activeState.index, activeState.mapID
end

function route.GetState()
    return route.Update(true)
end

-- Compute live navigation state (direction angle, distance, auto-advance on arrival).
function route.Update(readOnly)
    local filter = route.GetFilter()
    local miningRank = getMiningRank()
    local result = {
        active = activeState.active == true,
        mode = "idle",
        filter = filter,
        filterLabel = FILTER_LABELS[filter] or "可采",
        miningRank = miningRank,
        mapID = activeState.mapID,
        index = activeState.index,
        total = #activeState.points,
        refCount = activeState.refCount,
        recordedCount = activeState.recordedCount,
        rawCount = activeState.rawCount,
        hasProvider = activeState.hasProvider,
        visitedCount = activeState.visitedCount,
        advanced = false,
    }
    if not activeState.active then return result end

    if call(IsInInstance) == true then
        result.mode = "instance"
        result.status = "副本内暂停巡矿导航"
        result.detail = "离开副本后自动恢复当前地图巡矿"
        return result
    end

    local pm, px, py = getPlayerPos()
    if not validMapID(pm) then
        result.mode = "unavailable"
        result.status = "当前位置暂不可用"
        result.detail = "等待地图位置就绪"
        return result
    end

    if not readOnly and (pm ~= activeState.lastMapID or miningRank ~= activeState.lastSkillRank) then
        route.Rebuild(pm)
    end

    result.mapID = activeState.mapID or pm
    result.mapName = getMapName(result.mapID)
    result.total = #activeState.points
    result.index = activeState.index
    result.refCount = activeState.refCount
    result.recordedCount = activeState.recordedCount
    result.rawCount = activeState.rawCount
    result.hasProvider = activeState.hasProvider

    if result.total == 0 then
        result.mode = "empty"
        if result.rawCount > 0 and filter ~= "all" then
            result.status = result.mapName .. " 无符合「" .. result.filterLabel .. "」的矿点"
            result.detail = "可切「全部」查看本图 " .. tostring(result.rawCount) .. " 处矿点"
        elseif not result.hasProvider then
            result.status = result.mapName .. " 暂无自记矿点"
            result.detail = "启用 QuestieDB 可载入参考点，或挖矿自动记录"
        else
            result.status = result.mapName .. " 暂无已知矿点"
            result.detail = "挖矿时会自动记录新矿点"
        end
        return result
    end

    if not validCoord(px, py) then
        result.mode = "unavailable"
        result.target = activeState.points[activeState.index]
        result.status = "等待角色坐标"
        result.detail = result.mapName
        return result
    end

    local width, height = getMapSize(result.mapID)
    local hasYards = width ~= nil and height ~= nil
    local arrivalThreshold = hasYards and ARRIVAL_YARDS or CLUSTER_NORM
    local now = nowTime()

    -- Auto-advance when arriving near the current point (or running ahead onto
    -- the very next point), with a short guard so a single tick never skips multiple stops.
    if not readOnly and result.total > 1 and (now == 0 or now - activeState.lastAdvancedAt >= 0.6) then
        local currentTarget = activeState.points[activeState.index]
        local dCurr = distanceBetween(px, py, currentTarget.x, currentTarget.y, width, height)
        local nextIdx = (activeState.index % result.total) + 1
        local nextTarget = activeState.points[nextIdx]
        local dNext = distanceBetween(px, py, nextTarget.x, nextTarget.y, width, height)
        if dCurr <= arrivalThreshold then
            activeState.index = nextIdx
            activeState.visitedCount = activeState.visitedCount + 1
            activeState.lastAdvancedAt = now
            result.advanced = true
            result.index = activeState.index
            result.visitedCount = activeState.visitedCount
        elseif dNext <= arrivalThreshold and dNext < dCurr then
            activeState.index = (nextIdx % result.total) + 1
            activeState.visitedCount = activeState.visitedCount + 1
            activeState.lastAdvancedAt = now
            result.advanced = true
            result.index = activeState.index
            result.visitedCount = activeState.visitedCount
        end
    end

    local target = activeState.points[activeState.index]
    result.target = target
    local dist, east, north = distanceBetween(px, py, target.x, target.y, width, height)
    result.hasYards = hasYards
    result.yards = hasYards and dist or nil
    result.metres = hasYards and (dist * YARDS_TO_METRES) or nil
    result.east, result.north = east, north

    local compassIdx = math.floor(math.atan2(east, north) / (math.pi / 4) + 0.5) % 8 + 1
    result.compass = COMPASS_8[compassIdx] or "北"

    if hasYards and dist <= arrivalThreshold and result.total == 1 then
        result.mode = "arrived"
        result.status = "已到本图唯一矿点附近"
        return result
    end

    local facing = call(GetPlayerFacing)
    if number(facing) then
        local bearing = math.atan2(east, north)
        result.angle = -(bearing + facing)
        result.mode = "direction"
        result.status = target.label
    else
        result.mode = "compass"
        result.status = target.label .. " · " .. result.compass .. "侧"
    end
    return result
end

-- Mining spell detection for automatic self-learning node recording.
local function isMiningSpell(spellID)
    if not number(spellID) then return false end
    if MINING_SPELLS[spellID] then return true end
    local name
    if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
        local info = call(C_Spell.GetSpellInfo, spellID)
        name = plain(info, "table") and info.name or nil
    elseif type(GetSpellInfo) == "function" then
        name = call(GetSpellInfo, spellID)
    end
    return plain(name, "string") and MINING_SPELL_NAMES[name] == true
end

local function readSoftInteractOre()
    if type(UnitIsGameObject) ~= "function" or type(UnitName) ~= "function" then return nil end
    local isObj = call(UnitIsGameObject, "softinteract")
    if not plain(isObj, "boolean") or not isObj then return nil end
    local name = cleanName(call(UnitName, "softinteract"))
    if name and ns.GatherResource and ns.GatherResource(name) == "mining" then
        return name
    end
end

function route.OnSpellCastSent(unit, target, castGUID, spellID)
    if not plain(unit, "string") or unit ~= "player" then return end
    if not isMiningSpell(spellID) then return end
    local oreName = cleanName(target)
    if not oreName or (ns.GatherResource and ns.GatherResource(oreName) ~= "mining") then
        oreName = readSoftInteractOre() or oreName
    end
    pendingCast = {
        castGUID = plain(castGUID, "string") and castGUID or nil,
        spellID = spellID,
        name = oreName,
        at = nowTime(),
    }
end

function route.OnSpellCastSucceeded(unit, castGUID, spellID)
    if not plain(unit, "string") or unit ~= "player" then return false end
    if not isMiningSpell(spellID) then return false end
    local now = nowTime()
    local oreName
    if pendingCast and (now - pendingCast.at) <= 8
        and (not pendingCast.castGUID or not plain(castGUID, "string") or pendingCast.castGUID == castGUID) then
        oreName = pendingCast.name
    end
    pendingCast = nil
    if not oreName then oreName = readSoftInteractOre() end

    local pm, px, py = getPlayerPos()
    local ok, outcome, entry = route.RecordNode(oreName, pm, px, py)

    -- If active route is on this map, advance immediately if the player just
    -- mined near the current or next waypoint.
    if activeState.active and validMapID(pm) and pm == activeState.mapID
        and validCoord(px, py) and #activeState.points > 1 then
        local width, height = getMapSize(pm)
        local threshold = (width and height) and MINE_ADVANCE_YARDS or (CLUSTER_NORM * 1.6)
        local curr = activeState.points[activeState.index]
        local dCurr = distanceBetween(px, py, curr.x, curr.y, width, height)
        if dCurr <= threshold then
            activeState.index = (activeState.index % #activeState.points) + 1
            activeState.visitedCount = activeState.visitedCount + 1
            activeState.lastAdvancedAt = now
        end
    end

    -- Refresh route silently if a brand-new point was recorded on an active empty map.
    if ok and outcome == "added" and activeState.active and activeState.mapID == pm and #activeState.points == 0 then
        route.Rebuild(pm)
    end
    return ok, outcome, entry
end
