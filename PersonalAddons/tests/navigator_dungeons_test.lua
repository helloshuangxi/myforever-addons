local NS = {}
local root = "_forever_/Interface/AddOns/MyForeverNavigator/"
for _, file in ipairs({"Core.lua", "Data.lua", "DungeonEntrances.lua", "Classification.lua"}) do
    assert(loadfile(root .. file))("MyForeverNavigator", NS)
end
UnitFactionGroup = function() return "Horde" end
C_Map = {GetBestMapForUnit = function() return 1454 end}
NS.Initialize(nil)

for _, c in ipairs(NS.Categories) do assert(c.id ~= "dungeons", "dungeons live in their own tab, not the NPC categories") end

local found, ids = NS.Search("", {category = "dungeons", faction = "all"}), {}
assert(#found >= 25, "dungeon entrances present")
for _, p in ipairs(found) do
    assert(NS.ValidPoint(p), p.id .. " has a valid map point")
    assert(p.faction == "Neutral" and not ids[p.id], p.id .. " is neutral and unique")
    ids[p.id] = true
end
-- Both factions can find every entrance (neutral).
UnitFactionGroup = function() return "Alliance" end
assert(#NS.Search("", {category = "dungeons"}) == #found)

assert(#NS.Search("死亡矿井") == 1 and NS.Search("deadmines")[1].mapID == 1436, "Deadmines in Westfall")
assert(#NS.Search("熔火之心") == 2, "Molten Core reachable from both Blackrock Mountain entrances")
assert(#NS.Search("Blackwing") == 2)
assert(#NS.Search("奥达曼") == 2, "Uldaman has two entrances")
assert(#NS.Search("厄运之槌") == 3, "Dire Maul wings")
assert(NS.Search("纳克萨玛斯")[1].service == "团队副本")

local groups = {}
for _, g in ipairs(NS.GetSubcategories("dungeons")) do groups[g.id or g[1]] = true end
assert(groups["dungeons:dungeon"] and groups["dungeons:raid"], "dungeon and raid subcategories")
local raid = NS.Search("", {category = "dungeons", subcategory = "dungeons:raid"})
assert(#raid >= 4, "raid subcategory populated")
for _, p in ipairs(raid) do assert(p.service == "团队副本" or p.service == "副本入口") end
print("Navigator dungeon entrances: all checks passed (simulated)")
