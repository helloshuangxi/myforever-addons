local addon, ns = ...

-- The first entry always restores automatic location. Only these local labels
-- can appear in outgoing chat, never arbitrary zone text or saved variables.
ns.maps = {
    ab = {
        name = "阿拉希盆地", demo = "伐木场", columns = 3,
        choices = { "自动", "兽栏", "矿洞", "伐木场", "铁匠铺", "农场" },
        aliases = {
            ["马厩"] = "兽栏", ["马场"] = "兽栏", ["金矿"] = "矿洞", ["矿坑"] = "矿洞",
            ["锯木厂"] = "伐木场", ["铁匠"] = "铁匠铺",
            ["Stables"] = "兽栏", ["Gold Mine"] = "矿洞", ["Mine"] = "矿洞",
            ["Lumber Mill"] = "伐木场", ["Blacksmith"] = "铁匠铺", ["Farm"] = "农场",
        },
    },
    wsg = {
        name = "战歌峡谷", demo = "联盟基地", columns = 2,
        choices = { "自动", "中场", "联盟基地", "部落基地", "联盟旗房", "部落旗房",
            "联盟隧道", "部落隧道", "联盟坡道", "部落坡道", "联盟墓地", "部落墓地" },
        aliases = {
            ["银翼要塞"] = "联盟基地", ["Silverwing Hold"] = "联盟基地",
            ["战歌伐木场"] = "部落基地", ["Warsong Lumber Mill"] = "部落基地",
            ["银翼军旗室"] = "联盟旗房", ["Silverwing Flag Room"] = "联盟旗房",
            ["战歌军旗室"] = "部落旗房", ["Warsong Flag Room"] = "部落旗房",
            ["Midfield"] = "中场",
        },
    },
}
for _, map in pairs(ns.maps) do
    for i = 2, #map.choices do
        local point = map.choices[i]
        map.aliases[point] = point
    end
end

local instances = { [529] = "ab", [489] = "wsg" }
local uiMaps = { [1461] = "ab", [1460] = "wsg" }
local zones = {
    ["阿拉希盆地"] = "ab", ["Arathi Basin"] = "ab",
    ["战歌峡谷"] = "wsg", ["Warsong Gulch"] = "wsg",
    ["战歌峡谷（冬季）"] = "wsg", ["Warsong Gulch (Winter)"] = "wsg",
}

-- Discard restricted values before comparison, indexing or formatting.
local function public(value)
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return nil end
    end
    return value
end

local function read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, _, _, _, _, _, id = pcall(fn, ...)
    if ok then return public(a), public(b), public(id) end
    return nil
end
ns.Public, ns.Read = public, read

local function zoneText(fn)
    local value = read(fn)
    if type(value) == "string" then return value:match("^%s*(.-)%s*$") end
end

function ns.Observe()
    local inside, kind = read(IsInInstance)
    local name, infoKind, id = read(GetInstanceInfo)
    if inside == false or (kind and kind ~= "pvp") or (infoKind and infoKind ~= "pvp")
        or (kind ~= "pvp" and infoKind ~= "pvp") then return nil end

    local key = instances[id] or zones[name]
    if id and id ~= 0 and instances[id] ~= key and name ~= "战歌峡谷（冬季）"
        and name ~= "Warsong Gulch (Winter)" then return nil end
    if zones[name] and zones[name] ~= key then return nil end
    if not key and (not id or id == 0) then
        key = zones[zoneText(GetRealZoneText)] or zones[zoneText(GetZoneText)]
            or uiMaps[read(C_Map and C_Map.GetBestMapForUnit, "player")]
    end
    if not key then return nil end
    local map = ns.maps[key]
    local sub, mini = zoneText(GetSubZoneText), zoneText(GetMinimapZoneText)
    local point = map.aliases[sub] or map.aliases[mini] or map.aliases[zoneText(GetZoneText)]
    if map.aliases[sub] and map.aliases[mini] and map.aliases[sub] ~= map.aliases[mini] then
        point = nil
    end
    return key, point, sub, mini
end

ns.actions = {
    { "1", "1人来袭！" }, { "2", "2人来袭！" }, { "3", "3人来袭！" },
    { "4", "4人来袭！" }, { "5", "5人来袭！" }, { "5+", "超过5人来袭！" },
    { "求援", "需要支援！" }, { "安全", "已安全。" },
}

function ns.Message(point, index)
    local action = ns.actions[index]
    if point and action then return point .. action[2] end
end

function ns.InInstanceGroup()
    local category = LE_PARTY_CATEGORY_INSTANCE or 2
    return read(IsInGroup, category) == true or read(IsInRaid, category) == true
end

-- Chat restrictions and location are independent. An unreadable lock
-- cannot authorize a direct send, but should never disable local alerts.
function ns.ChatLimit()
    if ns.directBlocked then return "本场直接发送受阻" end
    local locked = read(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown)
    if locked == false then return nil end
    if locked == true then return "游戏限制插件发言" end
    return "无法确认聊天限制状态"
end

-- INSTANCE_CHAT also exists in dungeons. Check before preparing macros and
-- before each direct send. Never fall back to another channel.
function ns.Route(nearby, direct)
    local inside, kind = read(IsInInstance)
    if not ns.inWorld or ns.preview or ns.hidden or not ns.key or not ns.point
        or not ns.frame:IsVisible() or inside ~= true or kind ~= "pvp"
        or (C_PvP and C_PvP.IsBattleground and read(C_PvP.IsBattleground) ~= true) then
        return false, "无法确认当前战场，未发送。"
    end
    local key, point = ns.Observe()
    if key ~= ns.key or ((nearby or not ns.picked) and point ~= ns.point) then
        return false, "防守点已变化，未发送。"
    end
    if not ns.InInstanceGroup() then return false, "尚未加入战场队伍，未发送。" end
    if type(read(GetBattlefieldWinner)) == "number" then return false, "战场已结束，未发送。" end
    if direct then
        local limit = ns.ChatLimit()
        if limit then return false, limit, "confirm" end
    end
    return true
end

-- Restricted API failures can be signalled synchronously without a Lua
-- exception. Observe only this addon's own call, never an unrelated block.
local sending, denied
function ns.ChatBlocked(source)
    if sending and public(source) == addon then denied = true end
end

-- Success means submission, not an acknowledgement from the server.
function ns.Submit(message, nearby)
    local allowed, reason, mode = ns.Route(nearby, true)
    if not allowed then return false, reason, mode end
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    if type(send) ~= "function" then return false, "聊天接口不可用", "confirm" end
    sending, denied = true, false
    local ok, result = pcall(send, message, "INSTANCE_CHAT")
    sending = false
    if denied or not ok or public(result) == false then
        ns.directBlocked = true
        return false, "游戏未接受直接报点", "confirm"
    end
    return true
end
