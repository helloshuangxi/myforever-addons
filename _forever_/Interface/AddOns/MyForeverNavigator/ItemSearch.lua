local _, NS = ...
-- 物品查询：任务物品使用离线任务资料（QuestData.lua）；Questie/QuestieDB 就绪后
-- 扩展到普通物品，来源为 NPC 掉落、物体容器和商人。来源只是参考位置，
-- 不保证必定掉落、当前有货或可交互。
local sourceLabels = {drop="掉落", container="容器", vendor="商人"}
local MAX_SOURCES, BATCH = 80, 400
local index = {status="idle", entries={}, cursor=1}

local function provider()
    local db = LibQuestieDB
    if type(db) ~= "table" or type(Questie) ~= "table" or type(Questie.API) ~= "table" or Questie.API.isReady ~= true then return nil end
    local item = db.Item
    if type(item) ~= "table" or type(item.GetAllIds) ~= "function" or type(item.GetAll) ~= "function" or type(item.Get) ~= "function" then return nil end
    local loader = QuestieLoader
    local zones = loader and type(loader.ImportModule) == "function" and NS.Call(loader.ImportModule, loader, "ZoneDB")
    if not zones or type(zones.GetUiMapIdByAreaId) ~= "function" then return nil end
    return db, zones
end

-- The ID list is walked in short slices from OnUpdate; never blocks a frame.
function NS.UpdateItemIndex(elapsed)
    local db = provider()
    if not db then
        if index.status == "ready" or index.status == "building" then index = {status="idle", entries={}, cursor=1} end
        return
    end
    if index.db ~= db then index = {status="building", entries={}, cursor=1, db=db, ids=db.Item.GetAllIds()} end
    if index.status == "ready" or type(index.ids) ~= "table" then return end
    local stop = math.min(#index.ids, index.cursor + BATCH - 1)
    for i = index.cursor, stop do
        local id = index.ids[i]
        local row = NS.Number(id) and NS.Call(db.Item.GetAll, id, {"name"})
        local name = type(row) == "table" and NS.CleanText(row[1], 90) or ""
        if name ~= "" then index.entries[#index.entries + 1] = {id=id, name=name, lower=name:lower()} end
    end
    index.cursor = stop + 1
    if index.cursor > #index.ids then
        index.status = "ready"
        if NS.OnItemIndexReady then NS.OnItemIndexReady() elseif NS.RefreshItems then NS.RefreshItems() end
    end
end

function NS.ItemIndexStatus()
    if not provider() then return "offline" end
    return index.status == "ready" and "ready" or "building"
end

local function rank(lower, query)
    if lower == query then return 0 end
    if lower:sub(1, #query) == query then return 1 end
    return lower:find(query, 1, true) and 2 or nil
end

function NS.SearchItems(query, limit)
    limit = limit or 60
    query = type(query) == "string" and query or ""
    local link = query:match("|Hitem:(%d+)")
    if link then query = link end
    query = query:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if query == "" then return {} end
    local result, seen = {}, {}
    local function add(record)
        if record and not seen[record.id] then
            seen[record.id] = true
            record.isQuest = record.questCount ~= nil and record.questCount > 0
            result[#result + 1] = record
        end
    end
    local numeric = tonumber(query)
    if numeric then add(NS.GetItemRecord(numeric)) end
    local offline = NS.SearchQuestItems and NS.SearchQuestItems(query, limit) or {}
    for _, record in ipairs(offline) do add(record) end
    if index.status == "ready" then
        local matches = {}
        local terms = {}
        for term in query:gmatch("[^ ]+") do terms[#terms + 1] = term end
        for _, entry in ipairs(index.entries) do
            if not seen[entry.id] then
                local ok = true
                for _, term in ipairs(terms) do if not entry.lower:find(term, 1, true) then ok = false; break end end
                if ok then matches[#matches + 1] = {entry=entry, rank=rank(entry.lower, query) or 3} end
            end
        end
        table.sort(matches, function(a, b)
            if a.rank ~= b.rank then return a.rank < b.rank end
            if #a.entry.name ~= #b.entry.name then return #a.entry.name < #b.entry.name end
            return a.entry.id < b.entry.id
        end)
        for _, match in ipairs(matches) do
            if #result >= limit then break end
            add({id=match.entry.id, name=match.entry.name, english="", quests={}, questCount=0})
        end
    end
    -- Offline quest items first only when they are better name matches.
    table.sort(result, function(a, b)
        local ra, rb = rank(a.name:lower(), query) or 3, rank(b.name:lower(), query) or 3
        if ra ~= rb then return ra < rb end
        if a.isQuest ~= b.isQuest then return a.isQuest end
        if #a.name ~= #b.name then return #a.name < #b.name end
        return a.id < b.id
    end)
    while #result > limit do result[#result] = nil end
    return result
end

-- Basic record for one item ID: offline quest data first, then the Questie name.
function NS.GetItemRecord(itemID)
    itemID = tonumber(itemID)
    if not itemID then return nil end
    local offline = NS.GetQuestItemInfo and NS.GetQuestItemInfo(itemID)
    if offline then return {id=offline.id, name=offline.name, english=offline.english, quests=offline.quests,
        questCount=offline.questCount, offlineSources=offline.sources} end
    local db = provider()
    if not db then return nil end
    local row = NS.Call(db.Item.GetAll, itemID, {"name"})
    local name = type(row) == "table" and NS.CleanText(row[1], 90) or ""
    if name == "" then return nil end
    return {id=itemID, name=name, english="", quests={}, questCount=0}
end

local function entityPoints(db, zones, itemID, itemName, kind, entityKind, entityID)
    local source = entityKind == "object" and db.Object or db.Npc
    if type(source) ~= "table" or type(source.Get) ~= "function" then return {} end
    local spawns = NS.Call(source.Get, entityID, "spawns")
    if type(spawns) ~= "table" then return {} end
    local name = NS.CleanText(NS.Call(source.Get, entityID, "name"), 90)
    if name == "" then name = (entityKind == "object" and "物体 " or "NPC ") .. entityID end
    local byMap, order = {}, {}
    for areaID, locations in pairs(spawns) do
        local mapID = NS.Call(zones.GetUiMapIdByAreaId, zones, areaID)
        if NS.Number(mapID) and mapID > 0 and type(locations) == "table" then
            for _, loc in ipairs(locations) do
                if type(loc) == "table" and NS.Number(loc[1]) and NS.Number(loc[2]) then
                    local q = {mapID=mapID, x=loc[1] / 100, y=loc[2] / 100}
                    if NS.ValidPoint(q) then
                        local group = byMap[mapID]
                        if not group then group = {sx=0, sy=0, list={}}; byMap[mapID] = group; order[#order + 1] = mapID end
                        group.sx, group.sy, group.list[#group.list + 1] = group.sx + q.x, group.sy + q.y, q
                    end
                end
            end
        end
    end
    table.sort(order)
    local points = {}
    for _, mapID in ipairs(order) do
        local group = byMap[mapID]
        local mx, my, best, bestDistance = group.sx / #group.list, group.sy / #group.list
        for _, q in ipairs(group.list) do
            local d = (q.x - mx) ^ 2 + (q.y - my) ^ 2
            if not best or d < bestDistance then best, bestDistance = q, d end
        end
        local label = sourceLabels[kind] or "来源"
        local info = NS.Call(C_Map and C_Map.GetMapInfo, mapID)
        points[#points + 1] = {
            id=string.format("item:%d:%s:%s:%d:%d", itemID, kind, entityKind, entityID, mapID),
            name=name, mapID=mapID, x=best.x, y=best.y, zone=type(info) == "table" and NS.CleanText(info.name, 60) or nil,
            faction="Neutral", category="items", source="questie", sourceKind=kind, sourceID=entityID, sourceEntity=entityKind,
            sourceLabel=label, itemID=itemID, itemName=itemName, spawnCount=#group.list, areaReference=true,
            service=label .. " · " .. itemName,
            note="Questie 数据库参考；" .. label .. "不保证必定掉落、当前有货或可交互；坐标是该地图上的参考点（共 " .. #group.list .. " 个刷新点）。",
        }
    end
    return points
end

local function questieSources(itemID, itemName, only)
    local db, zones = provider()
    if not db then return {} end
    local row = NS.Call(db.Item.GetAll, itemID, {"npcDrops", "objectDrops", "vendors"})
    if type(row) ~= "table" then return {} end
    local sources = {}
    local function collect(list, kind, entityKind)
        if type(list) ~= "table" then return end
        for _, entityID in ipairs(list) do
            if #sources >= MAX_SOURCES then return end
            if NS.Number(entityID) and (not only or (only.kind == kind and only.entityKind == entityKind and only.entityID == entityID)) then
                for _, point in ipairs(entityPoints(db, zones, itemID, itemName, kind, entityKind, entityID)) do
                    if #sources < MAX_SOURCES then sources[#sources + 1] = point end
                end
            end
        end
    end
    collect(row[1], "drop", "npc")
    collect(row[2], "container", "object")
    collect(row[3], "vendor", "npc")
    return sources
end

function NS.GetItemInfo(itemID)
    local record = NS.GetItemRecord(itemID)
    if not record then return nil end
    local sources = questieSources(record.id, record.name)
    if #sources == 0 and record.offlineSources then sources = record.offlineSources end
    record.offlineSources = nil
    record.sources = sources
    record.isQuest = record.questCount ~= nil and record.questCount > 0
    return record
end

function NS.GetItemSourcePoint(id)
    local item, kind, entityKind, entityID, mapID = tostring(id):match("^item:(%d+):(%a+):(%a+):(%d+):(%d+)$")
    item, entityID, mapID = tonumber(item), tonumber(entityID), tonumber(mapID)
    if not item then return nil end
    local record = NS.GetItemRecord(item)
    if not record then return nil end
    for _, point in ipairs(questieSources(item, record.name, {kind=kind, entityKind=entityKind, entityID=entityID})) do
        if point.mapID == mapID then return point end
    end
end
