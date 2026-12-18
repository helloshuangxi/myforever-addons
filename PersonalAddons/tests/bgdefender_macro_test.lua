-- Exercise the actual macro attributes and scripts. Record the command that
-- would reach the native handler, not a claim about server permissions.
local W = dofile("tools/ui_preview/wow_mock.lua")
W.install(1280, 720)
local addon, ns = "MyForeverBGDefender", {}
local base = "_forever_/Interface/AddOns/" .. addon .. "/"
local checks, sends, blocked, badWrites = 0, 0, false, 0
local function eq(a, b, label)
    assert(a == b, ("%s: got %s, expected %s"):format(label, tostring(a), tostring(b)))
    checks = checks + 1
end
local combat, inside, grouped, winner, plateCount = false, false, true, nil, 3
local zone, id, kind, point = "阿拉希盆地", 529, "pvp", "兽栏"
local lines = {}
IsInInstance = function() return inside, kind end
InCombatLockdown = function() return combat end
IsInGroup = function(category) return category == 2 and grouped end
IsInRaid = function() return false end
GetBattlefieldWinner = function() return winner end
GetInstanceInfo = function() return zone, kind, 0, "", 15, nil, nil, id end
GetSubZoneText = function() return point end
C_PvP = { IsBattleground = function() return kind == "pvp" end }
local function forbidden() sends = sends + 1; error("not a macro") end
C_ChatInfo = { InChatMessagingLockdown = function() return true end, SendChatMessage = forbidden }
ChatFrameUtil = { OpenChat = forbidden }
SendChatMessage, RunMacro, RunMacroText, CreateMacro, EditMacro = forbidden, forbidden, forbidden, forbidden, forbidden
C_NamePlate = { GetNamePlates = function()
    local t = {}
    for i=1,plateCount do t[i] = { namePlateUnitToken = "nameplate"..i } end
    return t
end }
UnitExists = function() return true end
UnitIsPlayer = UnitExists
UnitIsEnemy = UnitExists
UnitIsDeadOrGhost = function() return false end
local function secureClick(b, mouse)
    local suffix = mouse == "LeftButton" and "1" or "2"
    local action = b:GetAttribute("type" .. suffix)
    local line = b:GetAttribute("macrotext" .. suffix)
    if action == "macro" and line then
        lines[#lines + 1] = line
        if blocked then W.fire("ADDON_ACTION_FORBIDDEN", addon, "UNKNOWN()") end
    end
end
local make = CreateFrame
CreateFrame = function(kind, name, parent, template)
    local frame = make(kind, name, parent, template)
    if template == "SecureActionButtonTemplate" then
        assert(not combat)
        frame.IsProtected = function() return true end
        frame:SetScript("OnClick", secureClick)
        frame.RegisterForClicks = function(self, a, b) self.left, self.right = a, b end
        local set = frame.SetAttribute
        frame.SetAttribute = function(self, key, value)
            if combat then badWrites = badWrites+1; error("protected write in combat") end
            set(self, key, value)
        end
    end
    return frame
end
for line in io.lines(base .. addon .. ".toc") do
    if line:match("%.lua$") then assert(loadfile(base .. line))(addon, ns) end
end
W.fire("ADDON_LOADED", addon)
W.fire("PLAYER_ENTERING_WORLD")
local f, cmd, buttons = ns.frame, SlashCmdList.MYFOREVERBGD, ns.macroButtons
local function click(i, mouse)
    local b = buttons[i]
    if f.macroGuard:IsVisible() or not b:IsVisible() then return end
    mouse = mouse or "LeftButton"
    for _, script in ipairs({"PreClick", "OnClick", "PostClick"}) do b:GetScript(script)(b, mouse, false) end
end
local function tick()
    W.advance(0.5)
    if f:IsVisible() then f:GetScript("OnUpdate")(f, 0.5) end
end
for i,b in pairs(buttons) do
    eq(b:GetScript("OnClick"), secureClick, "preserve native OnClick")
    eq(b:GetAttribute("type1"), "macro", "left click")
    eq(b:GetAttribute("type2"), nil, "no right-click action")
    eq(b:GetAttribute("macrotext1"), nil, "unarmed outside")
    eq(b:GetAttribute("useOnKeyDown"), false, "one phase")
    eq(b.left, "LeftButtonUp", "no double click phase")
    eq(b.right, "RightButtonUp", "optional copy")
    eq(b:GetName(), nil, "no global click proxy")
    eq(b:IsMouseEnabled(), true, "native handler receives mouse")
    b:GetScript("OnEnter")(b)
    b:GetScript("OnLeave")(b)
    eq(b:GetParent(), i == "near" and f.near or f.calls[i], "matching face")
end
cmd("preview ab"); click(1); click("near")
eq(#lines, 0, "preview never transmits")
cmd("preview off")
inside = true
W.fire("PLAYER_ENTERING_WORLD")
tick()
local expected = {"1人来袭！","2人来袭！","3人来袭！","4人来袭！","5人来袭！","超过5人来袭！","需要支援！","已安全。"}
for i, suffix in ipairs(expected) do
    click(i)
    eq(#lines, i, "one command per click")
    eq(lines[i], "/i 兽栏"..suffix, "stables instance report")
end
click(8)
eq(#lines, 8, "out-of-combat repeat throttled")
local message = ns.Message
for _, invalid in ipairs({"/say 测试", "123\n/i 456", "a\0b", "a|b", string.rep("a", 241)}) do
    ns.Message = function() return invalid end
    click(1)
    eq(#lines,8,"no embedded commands or unsafe bytes")
    eq(buttons[1]:GetAttribute("macrotext1"),nil,"invalid command disarmed")
end
ns.Message = message
ns.Refresh()
click(2, "RightButton")
eq(f.copyPanel.edit:GetText(), "/i 兽栏2人来袭！", "copy available")
eq(#lines, 8, "right-click never sends")
ns.CloseCopy()
plateCount = 4
click("near")
eq(lines[9], "/i 兽栏附近发现4名敌方玩家！", "fresh sample on click")
eq(buttons.near:GetAttribute("macrotext1"), nil, "no stale count after click")
plateCount = 0
click("near"); eq(#lines,9,"empty count does not send")
point = "矿洞"
click(1)
eq(#lines, 9, "point changed before event")
click(1)
eq(lines[10], "/i 矿洞1人来袭！", "second click uses visible point")
ns.Choose(5)
click(3)
eq(lines[11], "/i 铁匠铺3人来袭！", "manual point")
plateCount = 3
click("near")
eq(#lines,11,"no remote count")
cmd("auto")
cmd("announce on")
for i=1,28 do tick() end
eq(#lines,11,"watch never fires a macro")
eq(f.near:GetText(), "副本报 3 人", "one-click count hint")
plateCount = 5
click("near")
eq(#lines,11,"changed pending count not submitted")
for i=1,4 do tick() end
click("near")
eq(lines[12], "/i 矿洞附近发现5名敌方玩家！", "new count confirmed")
cmd("announce off")
for _, op in ipairs({"Show","Hide","SetScale","ClearAllPoints","SetPoint","StartMoving"}) do
    local old = f[op]
    f[op] = function(self, ...)
        if combat then badWrites = badWrites+1; error(op.." in combat") end
        return old(self, ...)
    end
end
combat = true
W.fire("PLAYER_REGEN_DISABLED")
plateCount = 7; tick()
eq(f.near:GetText(), "7 人 · 点 5+", "combat guidance")
click("near")
eq(#lines,12,"never use an old dynamic count")
click(6)
eq(lines[13], "/i 矿洞超过5人来袭！", "prearmed button works in combat")
cmd("scale 1.2")
eq(f:GetScale(),1,"protected layout deferred")
grouped = false
W.fire("GROUP_ROSTER_UPDATE"); click(1)
eq(#lines,13,"combat group loss")
grouped = true; W.fire("GROUP_ROSTER_UPDATE")
winner = 0; W.fire("UPDATE_BATTLEFIELD_STATUS"); click(1)
eq(#lines,13,"combat match ended")
winner = nil; W.fire("UPDATE_BATTLEFIELD_STATUS")
point = "农场"
buttons[1]:GetScript("OnEnter")(buttons[1])
eq(f.macroGuard:IsVisible(),true,"combat hover detects movement before zone event")
W.fire("ZONE_CHANGED")
eq(f.macroGuard:IsVisible(),true,"cover after change in combat")
eq(f.macroGuard:IsMouseEnabled(),true,"guard captures clicks")
eq(f.macroGuard:GetFrameLevel() > buttons[1]:GetFrameLevel(),true,"guard above secure actions")
click(2)
eq(#lines,13,"cannot click old macro after point change")
cmd("preview ab"); click(1); cmd("preview off")
cmd("hide"); click(2)
eq(#lines,13,"no preview or hidden combat calls")
cmd("show")
combat = false
W.fire("PLAYER_REGEN_ENABLED")
eq(f:GetScale(),1.2,"layout applied out of combat")
click(7)
eq(lines[14], "/i 农场需要支援！", "rearm new base")
grouped = false; W.fire("GROUP_ROSTER_UPDATE"); click(1)
eq(buttons[1]:GetAttribute("macrotext1"),nil,"no instance group")
grouped = true; winner = 0; W.fire("UPDATE_BATTLEFIELD_STATUS"); click(2)
eq(#lines,14,"no calls once over")
winner = nil
zone, id, kind, point = "战歌峡谷", 489, "pvp", "银翼要塞"
W.fire("PLAYER_ENTERING_WORLD")
click(1)
eq(lines[15], "/i 联盟基地1人来袭！", "Warsong location")
blocked = true
click(2)
eq(#lines,16,"blocked macro is not retried")
eq(W.plain(W.chat[#W.chat]):find("未重试",1,true) ~= nil,true,"blocked event visible")
blocked = false
combat = true
W.fire("PLAYER_REGEN_DISABLED")
W.fire("PLAYER_LEAVING_WORLD")
click(3)
kind = "party"
W.fire("PLAYER_ENTERING_WORLD"); click(4)
eq(#lines,16,"invalid across loading boundaries and dungeons")
combat = false; W.fire("PLAYER_REGEN_ENABLED")
eq(f:IsShown(),false,"deferred hide")
for _, b in pairs(buttons) do eq(b:GetAttribute("macrotext1"),nil,"removed out of scope") end
for _, line in ipairs(lines) do
    eq(line:sub(1,3), "/i ", "only instance")
    eq(line:sub(4):find("[%z\1-\31\127/|]"), nil, "one plain command")
end
eq(sends,0,"no synthetic execution, slot edits, chat filling or direct calls")
eq(badWrites,0,"no combat frame mutation")
print(("MyForeverBGDefender macros: %d checks passed (simulated native clicks)"):format(checks))
