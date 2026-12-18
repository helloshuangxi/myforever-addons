-- Record every attempted chat call before any assertion. Production pcall must
-- never swallow an assertion about the destination or conceal a second send.
local W = dofile("tools/ui_preview/wow_mock.lua")
W.install(1280, 720)
local addon, ns = "MyForeverBGDefender", {}
local base = "_forever_/Interface/AddOns/" .. addon .. "/"
local checks = 0
local function eq(actual, expected, label)
    assert(actual == expected, ("%s: got %s, expected %s"):format(label, tostring(actual), tostring(expected)))
    checks = checks + 1
end
local secret = setmetatable({}, { __tostring = function() error("secret text") end })
issecretvalue = function(v) return rawequal(v, secret) end
local inside, kind, name, id, point = true, "pvp", "阿拉希盆地", 529, "伐木场"
local inBG, group, raid, locked, dead = true, true, false, false, false
local winner, mini, sendError
local plates, data, enabled, scans = {}, {}, "1", 0
local attempted, legacy, badCategory = {}, 0, 0
local function record(...)
    attempted[#attempted + 1] = { n = select("#", ...), ... }
    if sendError then error("blocked") end
end
C_ChatInfo = { SendChatMessage = record, InChatMessagingLockdown = function() return locked end }
SendChatMessage = function(...) legacy = legacy + 1; record(...) end
IsInInstance = function() return inside, kind end
GetInstanceInfo = function() return name, kind, 0, "", 15, nil, nil, id end
GetSubZoneText = function() return point end
GetMinimapZoneText = function() return mini end
GetBattlefieldWinner = function() return winner end
C_PvP = { IsBattleground = function() return inBG end }
LE_PARTY_CATEGORY_INSTANCE = 2
local function category(k, value)
    if k ~= LE_PARTY_CATEGORY_INSTANCE then badCategory = badCategory + 1; return true end
    return value
end
IsInGroup = function(k) return category(k, group) end
IsInRaid = function(k) return category(k, raid) end
C_CVar = { GetCVar = function() return enabled end }
C_NamePlate = { GetNamePlates = function() scans = scans + 1; return plates end }
UnitExists = function(u) return data[u] ~= nil end
UnitIsPlayer = function(u) return data[u].player end
UnitIsEnemy = function(from, u) assert(from == "player"); return data[u].enemy end
UnitIsDeadOrGhost = function(u) if u == "player" then return dead end; return data[u].dead end
UnitGUID = function(u) return data[u].guid end
local function add(n, guid)
    local unit = "nameplate" .. n
    local plate = { GetUnit = function() return unit end }
    plates[#plates + 1] = plate
    data[unit] = { player = true, enemy = true, dead = false, guid = guid or ("Player-" .. n) }
    return data[unit]
end
local function populate(n)
    plates, data = {}, {}
    for i = 1, n do add(i) end
end
for line in io.lines(base .. addon .. ".toc") do
    if line:match("%.lua$") then assert(loadfile(base .. line))(addon, ns) end
end
W.fire("ADDON_LOADED", addon)
W.fire("PLAYER_ENTERING_WORLD")
local f, cmd = ns.frame, SlashCmdList.MYFOREVERBGD
local function advance(n)
    for _ = 1, n * 2 do
        W.advance(0.5)
        if f:IsVisible() then f:GetScript("OnUpdate")(f, 0.5) end
    end
end
local function sent() return #attempted end
local function arm()
    cmd("announce on")
    eq(ns.watch and ns.watch.point, point == "银翼要塞" and "联盟基地" or point, "arm current point")
end
populate(3)
add(4).player = false
add(5).enemy = false
add(6).dead = true
add(7, "Player-1")
data.nameplate3.guid = secret
plates[#plates + 1] = plates[3]
advance(5)
eq(ns.nearby, 3, "unique visible alive enemy players")
eq(sent(), 0, "default is count only")
f.watch:Click()
eq(ns.watch.point, point, "button arms current point")
advance(1.5)
eq(sent(), 0, "debounce")
advance(0.5)
eq(sent(), 1, "one automatic call")
eq(attempted[1][1], "伐木场附近发现3名敌方玩家！", "actual visible count")
advance(14)
eq(sent(), 1, "stable group is not repeated")
populate(1); advance(2)
populate(3); advance(2)
eq(sent(), 1, "no repeat on falling and recovering count")
populate(7); advance(2)
eq(attempted[2][1], "伐木场附近发现7名敌方玩家！", "true count can exceed five")
populate(8); advance(2)
eq(sent(), 2, "global cooldown")
populate(0); advance(13)
eq(sent(), 2, "never announce all clear")
populate(1); advance(2)
eq(sent(), 3, "new wave after six seconds empty")
populate(0); advance(2)
populate(1); advance(13)
eq(sent(), 3, "brief loss of sight does not reset wave")
point = "农场"; advance(1)
eq(ns.watch, nil, "moving cancels the watch without event")
eq(ns.point, "农场", "location follows movement")
advance(16)
eq(sent(), 3, "no auto reporting at next point")
arm()
ns.Choose(2); advance(3)
eq(ns.watch, nil, "manual choice cancels watch")
cmd("announce on")
f.near:Click()
eq(ns.watch, nil, "no automatic detection for a remote base")
eq(sent(), 3, "no local count sent for a remote base")
cmd("auto")
populate(4); advance(1)
f.near:Click()
eq(attempted[4][1], "农场附近发现4名敌方玩家！", "click to send observed number")
arm()
cmd("preview wsg")
f.watch:Click(); f.near:Click(); advance(15)
eq(sent(), 4, "live to preview no transmission")
eq(ns.watch, nil, "preview never arms")
cmd("preview off")
populate(2)
arm()
data.nameplate1.enemy = secret
advance(4)
eq(sent(), 4, "partial data blocks automatic calls")
eq(ns.scanIssue, "部分数据受限", "partial data indicated")
f.near:Click()
eq(sent(), 4, "no count click when restricted")
populate(3)
plates[1].IsForbidden = function() return true end
advance(2)
eq(sent(), 4, "forbidden plate blocks count")
plates = secret; advance(2)
eq(ns.nearby, nil, "restricted list never reuses last count")
enabled = "0"; advance(2)
eq(ns.scanIssue, "敌方姓名板已关", "no cvar edits")
enabled = "1"; populate(3); advance(1)
eq(sent(), 4, "fresh stable sample required")
dead = true; advance(2)
eq(ns.watch, nil, "death disarms")
dead = false
arm(); f.close:Click()
local before = scans
advance(5)
eq(scans, before, "hidden HUD doesn't scan")
eq(ns.watch, nil, "close disarms")
cmd("show")
arm(); locked = true; advance(3)
eq(ns.watch.confirm, true, "lockdown switches to local reminders")
eq(ns.watch.pending, 3, "lockdown leaves fresh count")
eq(f.near:GetText(), "复制 3 人", "prompt explains copy")
eq(f.watch:GetText(), "守点  仅提醒", "visible confirmation mode")
eq(sent(), 4, "lockdown no auto call")
locked = false
local lines = #W.chat
advance(17)
eq(sent(), 4, "unlock does not flush old call")
eq(#W.chat, lines, "steady wave does not spam local reminders")
cmd("announce off")
arm(); winner = 0; advance(3)
f.calls[1]:Click()
eq(ns.watch, nil, "winner zero still means over")
eq(sent(), 4, "ended match cannot send")
winner = nil
arm(); group = false; advance(4)
f.calls[1]:Click()
eq(ns.watch, nil, "lost group disarms")
eq(sent(), 4, "never use existing home party or raid")
group = secret; raid = secret
f.calls[2]:Click()
eq(sent(), 4, "restricted group is not a group")
group, raid = false, true
arm(); inBG = false; advance(2)
f.calls[3]:Click()
eq(sent(), 4, "contradictory battleground state")
inBG = true
arm(); mini = "伐木场"; advance(3)
f.calls[3]:Click()
eq(sent(), 4, "contradictory point data")
mini = nil; W.fire("ZONE_CHANGED")
arm(); kind = "party"; advance(3)
f.calls[3]:Click()
eq(sent(), 4, "ordinary instance also using INSTANCE_CHAT cannot send")
kind = "pvp"; W.fire("PLAYER_ENTERING_WORLD")
arm(); inside = false
f.near:Click(); advance(3)
eq(sent(), 4, "out of instance even before leave event")
inside, name, id, point = true, "战歌峡谷", 489, "银翼要塞"
W.fire("PLAYER_ENTERING_WORLD")
arm(); sendError = true; advance(16)
eq(sent(), 5, "blocked chat not retried")
eq(ns.watch.confirm, true, "failed attempt switches to confirmation")
eq(ns.watch.pending, 3, "blocked attempt still informs player")
eq(attempted[5][1], "联盟基地附近发现3名敌方玩家！", "WSG base")
sendError = false
f.calls[7]:Click()
eq(sent(), 5, "direct sending remains disabled in this match")
eq(f.copyPanel.edit:GetText(), "/i 联盟基地需要支援！", "local copy available without native API")
W.fire("PLAYER_ENTERING_WORLD")
f.calls[7]:Click()
eq(attempted[6][1], "联盟基地需要支援！", "new match allows manual again")
arm()
W.fire("PLAYER_LEAVING_WORLD"); advance(10)
eq(sent(), 6, "no send during loading")
eq(ns.watch, nil, "no cross-match watch")
-- A native draft may look right and still be rejected by the game on Enter.
-- No code path in copy mode may touch the native editor or submit a message.
local focus, active, touches = nil, nil, 0
local function forbidden()
    touches = touches + 1
    error("attempt to change native chat")
end
local native = { text = "existing draft", channel = "GUILD", SetChatType = forbidden, SetText = forbidden }
GetCurrentKeyBoardFocus = function() return focus end
ChatFrameUtil = { ChooseBoxForSend = forbidden, GetActiveWindow = function() return active end,
    OpenChat = forbidden, ActivateChat = forbidden, SendText = forbidden }
local panel, box = f.copyPanel, f.copyPanel.edit
local function cancel()
    box:GetScript("OnEscapePressed")(box)
    eq(panel:IsShown(), false, "closed copy panel")
    eq(box:HasFocus(), false, "released keyboard")
    eq(box:GetText(), "", "empty after closing")
end
local function line(body)
    eq(panel:IsVisible(), true, "local text visible")
    eq(box:GetText(), "/i " .. body, "one complete instance line")
    eq(box:HasFocus(), true, "player can copy")
    eq(touches, 0, "stock editor untouched")
end
locked = true
populate(3)
MyForeverBGD_Nearby()
eq(panel:IsShown(), false, "binding ignored on loading screen")
W.fire("PLAYER_ENTERING_WORLD")
arm(); advance(2)
eq(ns.watch.pending, 3, "already locked at activation")
eq(box:HasFocus(), false, "no edit box focus stolen by scanner")
eq(sent(), 6, "no attempt while locked")
populate(4)
f.near:Click()
eq(panel:IsShown(), false, "count changed since prompt, wait for confirmation")
advance(2)
eq(ns.watch.pending, 4, "new stable number")
f.near:Click()
line("联盟基地附近发现4名敌方玩家！")
eq(sent(), 6, "no programmatic submit while restricted")
box:GetScript("OnEnterPressed")(box)
eq(panel:IsShown(), false, "return only closes")
eq(sent(), 6, "return cannot send")
local expected = { "1人来袭！", "2人来袭！", "3人来袭！", "4人来袭！",
    "5人来袭！", "超过5人来袭！", "需要支援！", "已安全。" }
for i, body in ipairs(expected) do
    f.calls[i]:Click("RightButton")
    line("联盟基地" .. body)
    cancel()
end
f.calls[1]:Click()
line("联盟基地1人来袭！")
cancel()
locked = false
advance(14)
eq(sent(), 6, "unlock does not resume watch")
MyForeverBGD_Nearby()
line("联盟基地附近发现4名敌方玩家！")
cancel()
cmd("announce off")
active = native
f.calls[7]:Click("RightButton")
eq(panel:IsShown(), false, "active native input protected")
eq(native.text, "existing draft", "preserve previous input")
eq(native.channel, "GUILD", "preserve previous channel")
active, focus = nil, {}
f.calls[7]:Click("RightButton")
eq(panel:IsShown(), false, "other focused field protected")
focus = nil
f.calls[7]:Click("RightButton")
line("联盟基地需要支援！")
advance(12)
eq(panel:IsShown(), false, "expire copy and release controls")
eq(box:HasFocus(), false, "no focus after expiry")
cmd("i")
eq(panel:IsShown(), false, "wait for slash command to close")
W.advance(0)
line("联盟基地附近发现4名敌方玩家！")
populate(2); advance(0.5)
eq(panel:IsShown(), false, "drop outdated visible number")
populate(4)
f.near:Click("RightButton")
raid = false; advance(0.5)
eq(panel:IsShown(), false, "lost instance group closes copy")
raid = true
cmd("i")
W.fire("PLAYER_LEAVING_WORLD")
W.fire("PLAYER_ENTERING_WORLD")
W.advance(0)
eq(panel:IsShown(), false, "old command cannot offer copy across matches")
cmd("i")
kind = "party"
W.advance(0)
eq(panel:IsShown(), false, "no report in a dungeon")
kind = "pvp"
W.fire("PLAYER_ENTERING_WORLD")
eq(sent(), 6, "no copies sent from addon")
locked = secret
arm(); advance(2)
eq(ns.watch.confirm, true, "unreadable lock is local only")
eq(sent(), 6, "secret restriction never submitted")
cmd("announce off")
local originalLock = C_ChatInfo.InChatMessagingLockdown
C_ChatInfo.InChatMessagingLockdown = nil
f.calls[8]:Click()
line("联盟基地已安全。")
cancel()
C_ChatInfo.InChatMessagingLockdown = function() error("unavailable") end
MyForeverBGD_Nearby()
line("联盟基地附近发现4名敌方玩家！")
cancel()
C_ChatInfo.InChatMessagingLockdown = originalLock
locked = false
MyForeverBGD_Nearby()
eq(attempted[7][1], "联盟基地附近发现4名敌方玩家！", "one direct keyboard report when available")
W.fire("PLAYER_ENTERING_WORLD")
C_ChatInfo.SendChatMessage = function(...)
    record(...)
    W.fire("ADDON_ACTION_BLOCKED", addon, "SendChatMessage()")
end
arm(); advance(24)
eq(sent(), 8, "blocked event without exception stops retry")
eq(ns.watch.confirm, true, "blocked event latches confirmation")
eq(active, nil, "automatic denial never opens native box")
f.calls[8]:Click()
line("联盟基地已安全。")
eq(sent(), 8, "manual does not hit the blocked API again")
cancel()
W.fire("PLAYER_ENTERING_WORLD")
C_ChatInfo.SendChatMessage = function(...)
    record(...)
    W.fire("ADDON_ACTION_FORBIDDEN", "AnotherAddon", "SendChatMessage()")
end
arm(); advance(2)
eq(ns.watch.peak, 4, "unrelated block ignored")
eq(sent(), 9, "new match is independent")
-- Observed in live Arathi: selected and actual location were both Stables.
name, id, point, locked = "阿拉希盆地", 529, "兽栏", true
W.fire("PLAYER_ENTERING_WORLD")
ns.Choose(2)
arm(); advance(2)
eq(ns.watch.pending, 4, "same pin as observed Stables is valid")
f.near:Click()
line("兽栏附近发现4名敌方玩家！")
point = "农场"; advance(0.5)
eq(panel:IsShown(), false, "leaving actual point invalidates count copy")
eq(ns.watch, nil, "pin cannot keep a remote watch alive")
f.near:Click()
eq(panel:IsShown(), false, "pinned remote count not offered")
f.calls[2]:Click()
line("兽栏2人来袭！")
W.fire("PLAYER_LEAVING_WORLD")
eq(panel:IsShown(), false, "load releases copy panel")
eq(touches, 0, "no activation, write or change to native box")
eq(sent(), 9, "locked calls never transmit")
eq(legacy, 0, "never retry with another API")
eq(badCategory, 0, "never inspect home party as recipient")
for i, call in ipairs(attempted) do
    eq(call[1]:find("【", 1, true) or call[1]:find("】", 1, true) or call[1]:find("[%[%]]"), nil,
        "no square brackets on attempt " .. i)
    eq(call[2], "INSTANCE_CHAT", "only battleground channel for attempt " .. i)
    eq(call.n, 2, "no alternate target for attempt " .. i)
end
print(("MyForeverBGDefender nearby: %d checks passed (simulated battleground channel)"):format(checks))
