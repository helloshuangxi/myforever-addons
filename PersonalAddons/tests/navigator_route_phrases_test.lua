-- Local route lookup that remains after removing the client-AI question bridge.
local NS = {}
local function load(name) assert(loadfile("_forever_/Interface/AddOns/MyForeverNavigator/" .. name .. ".lua"))("MyForeverNavigator", NS) end
UnitFactionGroup = function() return "Alliance" end
GetLocale = function() return "zhCN" end
C_Map = {GetBestMapForUnit = function() return 1453 end, GetMapInfo = function(id) return {name = "地图" .. id} end}
load("Core"); load("Data"); load("RouteData"); load("Routes"); load("FuzzySearch"); load("RoutePlanner"); load("QuestData")
load("GameBridge")
NS.Initialize({})
assert(NS.SubmitClientQuestion == nil and NS.ExportClientQuestion == nil and NS.ImportClientReply == nil
    and NS.ReadClientAnswer == nil and NS.CancelClientQuestion == nil, "AI bridge API is gone")
assert(NS.KnownPlaceRoute("我要去铁炉堡") ~= nil, "known city resolves locally")
assert(NS.KnownPlaceRoute("不知道这个任务怎么做") == nil, "unknown phrases do not call any client")
assert(NS.KnownPlaceRoute("最近的银行") == nil, "relative questions are never cached or guessed")
assert(NS.DB.clientAI == nil, "no client AI saved state")
print("Navigator local route phrases: all checks passed (simulated)")
