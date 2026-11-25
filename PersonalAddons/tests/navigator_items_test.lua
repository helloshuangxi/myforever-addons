local NS = {}
local root = "_forever_/Interface/AddOns/MyForeverNavigator/"
for _, file in ipairs({"Core.lua", "Data.lua", "QuestData.lua", "ItemSearch.lua"}) do
    assert(loadfile(root .. file))("MyForeverNavigator", NS)
end
UnitFactionGroup = function() return "Alliance" end
NS.Initialize(nil)

-- Without Questie only offline quest items exist.
assert(NS.ItemIndexStatus() == "offline")
assert(#NS.SearchItems("硬狼肉") >= 1 and NS.SearchItems("硬狼肉")[1].isQuest, "quest items work offline")
assert(#NS.SearchItems("测试亚麻布") == 0, "ordinary items need Questie")

-- Simulated Questie/QuestieDB: ordinary items with drops, a container and a vendor.
local items = {
    [900001] = {"测试亚麻布", {100, 101}, {500}, {200}},
    [900002] = {"测试毛料", {100}, {}, {}},
    [900003] = {"测试亚麻布长袍", {}, {}, {200}},
}
local npcs = {
    [100] = {"狗头人矿工", {[12] = {{40, 50}, {42, 52}, {44, 54}}, [1] = {{10, 10}}}},
    [101] = {"迪菲亚强盗", {[40] = {{30, 30}}}},
    [200] = {"布料商人", {[12] = {{20, 20}}}},
}
local objects = {[500] = {"破烂的箱子", {[12] = {{60, 60}}}}}
local ids = {}
for id in pairs(items) do ids[#ids + 1] = id end
table.sort(ids)
local function entity(map, fields)
    return {
        Get = function(id, key) local row = map[id]; if row then return row[key == "name" and 1 or 2] end end,
    }
end
LibQuestieDB = {
    Item = {
        GetAllIds = function() return ids end,
        Get = function(id, key) local r = items[id]; return r and key == "name" and r[1] end,
        GetAll = function(id, keys)
            local r = items[id]
            if not r then return nil end
            local out = {}
            for i, key in ipairs(keys) do
                out[i] = ({name = r[1], npcDrops = r[2], objectDrops = r[3], vendors = r[4]})[key]
            end
            return out
        end,
    },
    Npc = entity(npcs),
    Object = entity(objects),
}
Questie = {API = {isReady = true}}
local areaMap = {[12] = 1429, [1] = 1426, [40] = 1436}
QuestieLoader = {ImportModule = function() return {GetUiMapIdByAreaId = function(_, area) return areaMap[area] end} end}
C_Map = {GetMapInfo = function(id) return {name = "地图" .. id} end}

assert(NS.ItemIndexStatus() == "building", "index starts building once Questie is ready")
NS.UpdateItemIndex(0)
assert(NS.ItemIndexStatus() == "ready", "small database indexes in one slice")
local linen = NS.SearchItems("测试亚麻布")
assert(#linen == 2 and linen[1].name == "测试亚麻布" and not linen[1].isQuest, "exact name first, ordinary items found")
assert(NS.SearchItems("|cffffffff|Hitem:900002::::::::1:|h[测试毛料]|h|r")[1].id == 900002, "item link search")
assert(NS.SearchItems("900001")[1].id == 900001, "numeric ID search")
assert(#NS.SearchItems("测试毛料 长袍") == 0 and #NS.SearchItems("测试 亚麻 长袍") == 1, "all terms must match")

local info = assert(NS.GetItemInfo(900001))
assert(info.name == "测试亚麻布" and not info.isQuest and #info.quests == 0)
local labels, byID = {}, {}
for _, p in ipairs(info.sources) do
    assert(NS.ValidPoint(p), "valid point")
    assert(not byID[p.id], "unique id"); byID[p.id] = p
    labels[p.sourceLabel] = (labels[p.sourceLabel] or 0) + 1
    local again = assert(NS.GetPoint(p.id), "resolves " .. p.id)
    assert(again.mapID == p.mapID and again.x == p.x and again.y == p.y)
end
assert(labels["掉落"] == 3 and labels["容器"] == 1 and labels["商人"] == 1, "per-map source points by kind")
-- The three Durotar-style spawns collapse to the one nearest their centre.
for _, p in ipairs(info.sources) do
    if p.sourceID == 100 and p.mapID == 1429 then assert(p.spawnCount == 3 and p.x == 0.42) end
end
assert(NS.GetPoint("item:900001:drop:npc:100:99999") == nil and NS.GetPoint("item:1:drop:npc:1:1") == nil, "unknown ids")
assert(NS.GetItemInfo(424242) == nil, "unknown item")

-- Quest items keep quest metadata and prefer Questie coordinates when it has sources.
local wolf = NS.SearchItems("硬狼肉")[1]
local wolfInfo = assert(NS.GetItemInfo(wolf.id))
assert(wolfInfo.isQuest and #wolfInfo.quests > 0 and #wolfInfo.sources > 0, "quest item falls back to offline sources")
print("Navigator items: all checks passed (simulated)")
