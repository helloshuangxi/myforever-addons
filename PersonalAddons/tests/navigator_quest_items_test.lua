local NS = {}
local root = "_forever_/Interface/AddOns/MyForeverNavigator/"
for _, file in ipairs({"Core.lua", "Data.lua", "QuestData.lua"}) do
    assert(loadfile(root .. file))("MyForeverNavigator", NS)
end
UnitFactionGroup = function() return "Alliance" end
NS.Initialize(nil)

-- Item name, quest title, English name and numeric ID all find the item.
local byName = NS.SearchQuestItems("硬狼肉")
assert(#byName >= 1, "item name search")
local wolfMeat
for _, r in ipairs(byName) do if r.name == "硬狼肉" then wolfMeat = r end end
assert(wolfMeat and wolfMeat.id and #wolfMeat.quests >= 1 and wolfMeat.questCount >= 1, "wolf meat record")
local byQuest = NS.SearchQuestItems("林中的群狼")
local found = false
for _, r in ipairs(byQuest) do if r.id == wolfMeat.id then found = true end end
assert(found, "quest title finds its item")
assert(NS.SearchQuestItems(tostring(wolfMeat.id))[1].id == wolfMeat.id, "numeric item ID search")
assert(NS.SearchQuestItems(wolfMeat.english:lower())[1].id == wolfMeat.id or #NS.SearchQuestItems(wolfMeat.english) > 0, "english name search")
assert(#NS.SearchQuestItems("") == 0 and #NS.SearchQuestItems("完全不存在的物品名xyz") == 0, "empty and unknown queries")
assert(#NS.SearchQuestItems("狼", 3) <= 3, "result limit respected")

-- Details: every source is a valid, navigable point with a resolvable stable ID.
local info = assert(NS.GetQuestItemInfo(wolfMeat.id))
assert(info.name == "硬狼肉" and #info.sources > 0 and #info.quests > 0)
local ids = {}
for _, p in ipairs(info.sources) do
    assert(NS.ValidPoint(p), "source point valid")
    assert(p.category == "questitems" and p.itemID == wolfMeat.id and p.sourceLabel and p.zone, "source metadata")
    assert(not ids[p.id], "unique source id " .. p.id); ids[p.id] = true
    local again = NS.GetPoint(p.id)
    assert(again and again.id == p.id and again.mapID == p.mapID and again.x == p.x, "GetPoint resolves " .. p.id)
end
assert(NS.GetPoint("qitem:999999999:drop:npc:1:1411") == nil and NS.GetPoint("qitem:bad") == nil, "bad IDs resolve to nothing")
-- Returned tables are fresh copies; mutation must not corrupt later lookups.
info.sources[1].x = -1
assert(NS.GetQuestItemInfo(wolfMeat.id).sources[1].x ~= -1, "isolated copies")
-- Items outside any quest objective are not exposed.
assert(NS.GetQuestItemInfo(1) == nil or NS.GetQuestItemInfo(1).questCount > 0)
print("Navigator quest items: all checks passed (simulated)")
