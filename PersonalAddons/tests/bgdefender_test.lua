-- No client, real chat, player configuration or third-party addons.
local W = dofile("tools/ui_preview/wow_mock.lua")
W.install(1280, 720)
local addon, ns = "MyForeverBGDefender", {}
local path = "_forever_/Interface/AddOns/" .. addon .. "/"
local checks = 0
local function eq(actual, expected, label)
    assert(actual == expected, ("%s: %s, expected %s"):format(label, tostring(actual), tostring(expected)))
    checks = checks + 1
end
local function contains(value, part, label)
    eq((value or ""):find(part, 1, true) ~= nil, true, label)
end
local function localLine() return W.plain(W.chat[#W.chat]) end

local id, kind, name, sub, mini, uiMap, real, zone = 1, "none", "卡利姆多", "农场"
local inside, group, raid = false, false, false
local secret = setmetatable({}, { __tostring = function() error("read a secret") end })
issecretvalue = function(v) return rawequal(v, secret) end
IsInInstance = function() return inside, kind end
GetInstanceInfo = function() return name, kind, 0, "", 10, nil, nil, id end
GetRealZoneText = function() return real end
GetZoneText = function() return zone end
GetSubZoneText = function() return sub end
GetMinimapZoneText = function() return mini end
C_Map = { GetBestMapForUnit = function(unit) assert(unit == "player"); return uiMap end }
LE_PARTY_CATEGORY_INSTANCE = 2
IsInGroup = function(category) assert(category == 2); return group end
IsInRaid = function(category) assert(category == 2); return raid end
local sent, legacy, badRoute = {}, 0, 0
local function submit(text, channel, language, target)
    sent[#sent + 1] = text
    if channel ~= "INSTANCE_CHAT" or language or target or #text > 255 then badRoute = badRoute + 1 end
end
C_ChatInfo = { SendChatMessage = submit, InChatMessagingLockdown = function() return false end }
SendChatMessage = function(...) legacy = legacy + 1; submit(...) end
MyForeverBGDefenderDB = { scale = 999, x = "bad", y = 159, locked = "1", picked = "农场" }
for line in io.lines(path .. addon .. ".toc") do
    if line:match("%.lua$") then assert(loadfile(path .. line))(addon, ns) end
end
W.fire("ADDON_LOADED", "Other")
eq(ns.frame, nil, "wait for own saved variables")
W.fire("ADDON_LOADED", addon)
W.fire("PLAYER_LOGIN")
W.fire("PLAYER_ENTERING_WORLD")
local f, cmd = ns.frame, SlashCmdList.MYFOREVERBGD
local function click(i) f.calls[i]:Click() end
local function choose(i)
    if not f.picker:IsShown() then f.pickButton:Click() end
    assert(f.picker.buttons[i]:IsVisible())
    f.picker.buttons[i]:Click()
    assert(not f.picker:IsShown())
end
eq(f:IsShown(), false, "outside hidden")
eq(f:GetScale(), 1, "invalid saved scale")
eq(ns.db.x, 0, "invalid offset")
eq(ns.db.y, 159, "valid offset")
eq(ns.db.locked, false, "invalid lock")
eq(ns.db.picked, nil, "no persistent point")
eq(SLASH_MYFOREVERBGD2, "/bgd", "legacy command")
eq(SLASH_MYFOREVERBGD1, "/mfbg", "unique command")
MyForeverBGD_Report(3)
cmd("")
eq(ns.preview, "ab", "outside opens local preview")
click(3)
contains(localLine(), "伐木场3人来袭！", "local count")
choose(3)
click(7)
contains(localLine(), "矿洞需要支援！", "local help")
cmd("preview wsg")
eq(ns.point, "联盟基地", "preview changes map and clears selection")
choose(8)
MyForeverBGD_Report(8)
contains(localLine(), "部落隧道已安全。", "local binding")
cmd("preview off")
eq(f:IsShown(), false, "preview off")
eq(#sent, 0, "preview has no outbound calls")

-- Real UI glue and mouse actions in the battlefield mock.
inside, kind, id, name, group = true, "pvp", 529, nil, true
W.fire("PLAYER_ENTERING_WORLD")
eq(f:IsVisible(), true, "instance ID alone identifies AB")
eq(ns.key, "ab", "AB")
for _, point in ipairs({ "兽栏", "矿洞", "伐木场", "铁匠铺", "农场" }) do
    sub = point
    W.fire("ZONE_CHANGED")
    eq(ns.point, point, "auto " .. point)
    contains(W.plain(f.pointName:GetText()), point, "title " .. point)
end
W.advance(1)
eq(#sent, 0, "events and timers never report")
sub = "伐木场" -- Deliberately no event before the click.
local expected = { "1人来袭！", "2人来袭！", "3人来袭！", "4人来袭！", "5人来袭！",
    "超过5人来袭！", "需要支援！", "已安全。" }
for i, suffix in ipairs(expected) do
    click(i)
    eq(sent[i], "伐木场" .. suffix, "call " .. i)
end
eq(legacy, 0, "prefer modern interface")
click(8)
eq(#sent, 8, "duplicate suppressed")
W.advance(2)
click(8)
eq(#sent, 9, "repeat allowed later")
sub, mini = "", "Gold Mine"
click(1)
eq(sent[10], "矿洞1人来袭！", "minimap fallback")
sub, mini = "托尔贝恩大厅", "阿拉希盆地"
click(2)
eq(#sent, 10, "unknown location blocked")
eq(f.picker:IsVisible(), true, "prompts selection")
eq(f.picker.buttons[7]:IsVisible(), false, "no WSG choices in AB")
choose(5)
eq(#sent, 10, "picking does not send queued call")
click(3)
eq(sent[11], "铁匠铺3人来袭！", "manual AB")
sub = "农场"
W.fire("ZONE_CHANGED_INDOORS")
eq(ns.point, "铁匠铺", "pin stays visible")
cmd("auto")
eq(ns.point, "农场", "auto restored")
choose(2)
f.close:Click()
W.fire("UPDATE_BATTLEFIELD_STATUS")
eq(f:IsShown(), false, "close lasts this match")
MyForeverBGD_Report(8)
eq(#sent, 11, "closed HUD cannot send via key")
cmd("show")
eq(ns.point, "农场", "close removes pin")
choose(2)
id, sub = 489, "战歌伐木场"
click(3)
eq(#sent, 11, "old click cannot cross maps")
eq(ns.key, "wsg", "instance ID alone identifies WSG")
eq(ns.point, "部落基地", "WSG is not AB lumber mill")
for label, point in pairs({ ["银翼要塞"] = "联盟基地", ["Warsong Lumber Mill"] = "部落基地",
        ["银翼军旗室"] = "联盟旗房", ["Warsong Flag Room"] = "部落旗房" }) do
    sub = label
    W.fire("ZONE_CHANGED")
    eq(ns.point, point, "WSG " .. label)
end
sub, mini = "战歌峡谷", ""
W.fire("ZONE_CHANGED")
eq(ns.point, nil, "map alone is not midfield")
InCombatLockdown = function() return true end
for i = 2, #ns.maps.wsg.choices do
    choose(i)
    click(7)
    eq(sent[#sent], ns.maps.wsg.choices[i] .. "需要支援！", "WSG manual " .. i)
end
choose(1)
eq(ns.point, nil, "auto has no stale label")
InCombatLockdown = function() return false end

-- Bindings.xml is loaded implicitly by the client, not through the TOC.
sub = "银翼要塞"
local file = assert(io.open(path .. "Bindings.xml"))
local xml = file:read("*a")
file:close()
local bindings = 0
for binding, code in xml:gmatch('<Binding name="([^"]+)"[^>]*>(.-)</Binding>') do
    bindings = bindings + 1
    assert(_G["BINDING_NAME_" .. binding])
    local n = #sent
    assert(loadstring(code))()
    if binding == "MYFOREVERBGD_NEARBY" then
        eq(#sent, n, "no nearby binding transmission without scan")
    else
        eq(sent[#sent], "联盟基地" .. expected[bindings], binding)
    end
end
eq(bindings, 9, "nine optional keys")
local count = #sent
cmd("preview ab")
click(6)
eq(#sent, count, "preview is local even if already grouped in a BG")
cmd("preview off")
eq(ns.point, "联盟基地", "return to current map")
sub, mini, zone = secret, secret, secret
click(2)
cmd("status")
eq(#sent, count, "restricted location never sent")
eq(ns.point, nil, "no stale point after restriction")
GetSubZoneText = function() error("unavailable") end
mini = "战歌伐木场"
click(2)
eq(sent[#sent], "部落基地2人来袭！", "recover with public minimap")
GetSubZoneText = function() return sub end
sub, mini = "未知|Hbad|h文本|h", nil
click(1)
eq(#sent, count + 1, "unknown text never reflected")
sub, group, raid = "银翼要塞", false, secret
click(1)
eq(#sent, count + 1, "home group not used")
raid = true
C_ChatInfo.SendChatMessage = function() error("cannot send") end
click(1)
eq(legacy, 0, "no retry on exception")
contains(localLine(), "未重试", "blocked call explains manual option")
W.fire("PLAYER_ENTERING_WORLD")
C_ChatInfo.SendChatMessage = function() return false end
click(1)
contains(localLine(), "未接受直接报点", "report explicit failure locally")
W.fire("PLAYER_ENTERING_WORLD")
C_ChatInfo = nil
click(1)
eq(legacy, 0, "no direct call without a lock signal")
C_ChatInfo = { InChatMessagingLockdown = function() return false end }
click(1)
eq(legacy, 1, "legacy API only when modern missing and explicitly unlocked")
eq(sent[#sent], "联盟基地1人来袭！", "failure doesn't consume duplicate guard")
C_ChatInfo = { SendChatMessage = submit, InChatMessagingLockdown = function() return false end }

-- Explicit map/type checks and loading boundaries take priority over UI state.
count = #sent
id, name, uiMap, real = 30, "奥特兰克山谷", 1461, "阿拉希盆地"
click(7)
eq(f:IsShown(), false, "other PvP map ignores old minimap")
kind, id, name = "arena", 489, "战歌峡谷"
W.fire("ZONE_CHANGED_NEW_AREA")
eq(f:IsShown(), false, "arena veto")
kind, id, name, real, zone, sub = "pvp", secret, nil, nil, nil, "Stables"
W.fire("ZONE_CHANGED_NEW_AREA")
eq(ns.point, "兽栏", "UI map fallback")
name, uiMap, sub = "战歌峡谷（冬季）", nil, "银翼要塞"
W.fire("ZONE_CHANGED_NEW_AREA")
eq(ns.point, "联盟基地", "winter variant by name")
choose(6)
W.fire("PLAYER_LEAVING_WORLD")
W.fire("ZONE_CHANGED")
W.advance(2)
MyForeverBGD_Report(8)
eq(f:IsVisible(), false, "loading state stays closed")
W.fire("PLAYER_ENTERING_WORLD")
eq(ns.point, "联盟基地", "same map re-entry clears pin")
inside = false
click(1)
eq(#sent, count, "no cross-zone send")
eq(f:IsShown(), false, "leave without event")

cmd("preview ab")
inside, kind, id, name, sub = true, "pvp", 529, "阿拉希盆地", "农场"
click(1)
eq(#sent, count, "preview click never turns live")
eq(ns.preview, nil, "auto exit preview on entry")
eq(ns.point, "农场", "real location on entry")
cmd("lock")
f.bar:GetScript("OnDragStart")()
eq(MyForeverStyle.layout.drag, nil, "lock prevents drag")
cmd("unlock")
f.bar:GetScript("OnDragStart")()
f:ClearAllPoints()
f:SetPoint("CENTER", UIParent, "CENTER", 38, -230)
f.bar:GetScript("OnDragStop")()
eq(MyForeverStyle.layout.drag, nil, "drag ends cleanly")
local x, y = ns.db.x, ns.db.y
assert(x ~= 0 and y < -200)
cmd("scale 1.5")
eq(f:GetScale(), 1.5, "scale")
local cx, cy = f:GetCenter()
assert(math.abs(cx*1.5 - 640 - x) < 0.001 and math.abs(cy*1.5 - 360 - y) < 0.001)
f.pickButton:Click()
eq(f.picker:GetPoint(), "BOTTOM", "menu flips up near lower edge")
cmd("scale 9")
eq(f:GetScale(), 1.5, "bad scale ignored")
cmd("reset")
eq(f:GetScale(), 1, "scale reset")
eq(ns.db.x, 0, "x reset")
eq(ns.db.y, 176, "y reset")
eq(#sent, count, "layout actions never send")
eq(badRoute, 0, "all manual calls used only INSTANCE_CHAT")
print(("MyForeverBGDefender: %d checks passed (Lua 5.1, simulated chat only)"):format(checks))
