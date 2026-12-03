-- Phase 2 MyForeverTargets SocialMenu (Shift+Right-Click) & MyForeverChat unread badge simulation.
dofile("_forever_/Interface/AddOns/MyForeverTargets/MyForeverStyle.lua")

local checks = 0
local function eq(actual, expected, why)
    checks = checks + 1
    assert(actual == expected, why .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function yes(value, why) eq(not not value, true, why) end

local combat, shiftDown, ctrlDown = false, false, false
local inRaid, isLeader = false, false
local units = {}
local calls = { whisper = {}, tell = {}, trade = {}, follow = {}, inspect = {}, invite = {}, promote = {}, assist = {}, demote = {}, uninvite = {} }
local chatUnread = {}
local interactInRange = true

InCombatLockdown = function() return combat end
IsShiftKeyDown = function() return shiftDown end
IsControlKeyDown = function() return ctrlDown end
IsAltKeyDown = function() return true end
GetTime = function() return 50 end
IsInRaid = function() return inRaid end
IsInGroup = function() return true end
UnitExists = function(u) return units[u] ~= nil end
UnitGUID = function(u) return units[u] and units[u].guid end
UnitName = function(u) return units[u] and units[u].name end
NameUtil = { GetUnmodifiedUnitFullName = function(u) return units[u] and units[u].targetName end }
UnitClass = function() return "法师", "MAGE" end
UnitIsPlayer = function(u) return units[u] and units[u].player == true or false end
UnitIsFriend = function(_, u) return units[u] and units[u].friend == true or false end
UnitCanAssist = UnitIsFriend
UnitCanAttack = function() return false end
UnitIsVisible = function() return true end
UnitIsConnected = function() return true end
UnitIsDeadOrGhost = function() return false end
UnitHealth = function() return 100 end
UnitHealthMax = function() return 100 end
UnitPowerType = function() return 0, "MANA" end
UnitPower = function() return 100 end
UnitPowerMax = function() return 100 end
UnitIsUnit = function(a, b) return units[a] and units[b] and units[a].guid == units[b].guid or false end
UnitIsGroupLeader = function(u) return u == "player" and isLeader or false end
UnitIsGroupAssistant = function(u) return units[u] and units[u].assistant == true or false end
UnitInParty = function(u) return type(u) == "string" and u:match("^party%d+$") ~= nil end
UnitInRaid = function(u) return type(u) == "string" and tonumber(u:match("^raid(%d+)$")) or nil end
CheckInteractDistance = function() return interactInRange end
InitiateTrade = function(u) calls.trade[#calls.trade + 1] = u end
FollowUnit = function(u) calls.follow[#calls.follow + 1] = u end
InspectUnit = function(u) calls.inspect[#calls.inspect + 1] = u end
C_PartyInfo = { InviteUnit = function(n) calls.invite[#calls.invite + 1] = n end }
PromoteToLeader = function(u) calls.promote[#calls.promote + 1] = u end
PromoteToAssistant = function(u) calls.assist[#calls.assist + 1] = u end
DemoteAssistant = function(u) calls.demote[#calls.demote + 1] = u end
UninviteUnit = function(n) calls.uninvite[#calls.uninvite + 1] = n end
ChatFrame_SendTell = function(n) calls.tell[#calls.tell + 1] = n end
C_NamePlate = { GetNamePlates = function() return {} end, GetNamePlateForUnit = function() return nil end }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
SlashCmdList = {}
GetMouseFoci = function() return {} end
SecureActionButton_OnClick = function() end
SecureHandlerSetFrameRef = function(f, k, r) f.refs[k] = r end
SecureHandlerWrapScript = function() end
RegisterStateDriver = function() end
ClearOverrideBindings = function() end
GetBindingAction = function() return nil end
ATTRIBUTE_NOOP = "attributeNoOp"

MyForeverChatAPI = {
    OpenWhisper = function(name, opts)
        calls.whisper[#calls.whisper + 1] = { name = name, opts = opts }
        chatUnread[name] = 0
        return true, "whisper:" .. name
    end,
    GetUnreadWhisperCount = function(name) return chatUnread[name] or 0 end,
    HasUnreadWhisper = function(name) return (chatUnread[name] or 0) > 0 end,
}

local methods = {}
local function newFrame(kind, name, parent, template)
    local f = setmetatable({
        kind = kind, name = name, parent = parent, template = template or "",
        shown = true, width = 0, height = 0, scale = 1, alpha = 1, level = 1,
        scripts = {}, hooks = {}, attrs = {}, refs = {},
    }, { __index = methods })
    if name then _G[name] = f end
    if f.template:find("SecureActionButtonTemplate", 1, true) then f.scripts.OnClick = SecureActionButton_OnClick end
    return f
end
CreateFrame = newFrame
function methods:GetName() return self.name end
function methods:GetParent() return self.parent end
function methods:IsProtected() return self.template:find("Secure", 1, true) ~= nil end
function methods:IsForbidden() return false end
function methods:SetAttribute(k, v) self.attrs[k] = v end
function methods:GetAttribute(k) return self.attrs[k] end
function methods:RegisterForClicks(...) self.clicks = { ... } end
function methods:SetScript(k, fn) self.scripts[k] = fn end
function methods:GetScript(k) return self.scripts[k] end
function methods:HookScript(k, fn)
    local prev = self.hooks[k]
    self.hooks[k] = prev and function(...) prev(...); fn(...) end or fn
end
function methods:RegisterEvent(e) self.events = self.events or {}; self.events[e] = true end
function methods:UnregisterEvent(e) if self.events then self.events[e] = nil end end
function methods:SetPoint(...) self.point = { ... } end
function methods:GetPoint() return unpack(self.point or { "CENTER", UIParent, "CENTER", 0, 0 }) end
function methods:ClearAllPoints() self.point = nil end
function methods:SetAllPoints(a) self.allPoints = a end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:SetWidth(w) self.width = w end
function methods:SetHeight(h) self.height = h end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
function methods:SetScale(s) self.scale = s end
function methods:GetScale() return self.scale end
function methods:GetEffectiveScale() return self.scale end
function methods:SetFrameLevel(l) self.level = l end
function methods:GetFrameLevel() return self.level end
function methods:SetFrameStrata(s) self.strata = s end
function methods:EnableMouse(v) self.mouse = v end
function methods:EnableMouseWheel(v) self.wheel = v end
function methods:SetMovable(v) self.movable = v end
function methods:SetClampedToScreen(v) self.clamped = v end
function methods:RegisterForDrag(...) self.drag = { ... } end
function methods:StartMoving() end
function methods:StopMovingOrSizing() end
function methods:Show() self.shown = true end
function methods:Hide()
    local old = self.shown; self.shown = false
    if old and self.scripts.OnHide then self.scripts.OnHide(self) end
    if old and self.hooks.OnHide then self.hooks.OnHide(self) end
end
function methods:SetShown(v) if v then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function methods:SetAlpha(a) self.alpha = a end
function methods:GetAlpha() return self.alpha end
function methods:SetText(t) self.text = t end
function methods:GetText() return self.text end
function methods:SetTextColor(...) self.textColor = { ... } end
function methods:SetVertexColor(...) self.vertexColor = { ... } end
function methods:SetTexture(t) self.texture = t end
function methods:SetFont(...) self.font = { ... } end
function methods:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
function methods:SetJustifyH(j) self.justifyH = j end
function methods:SetWordWrap(w) self.wordWrap = w end
function methods:SetShadowColor(...) end
function methods:SetShadowOffset(...) end
function methods:SetBackdrop(b) self.backdrop = b end
function methods:SetBackdropColor(...) self.backdropColor = { ... } end
function methods:SetBackdropBorderColor(...) self.borderColor = { ... } end
function methods:SetEnabled(e) self.enabled = e end
function methods:IsEnabled() return self.enabled ~= false end
function methods:CreateTexture() return newFrame("Texture", nil, self) end
function methods:CreateFontString() return newFrame("FontString", nil, self) end
function methods:SetStatusBarTexture() end
function methods:SetStatusBarColor() end
function methods:SetOrientation() end
function methods:SetMinMaxValues() end
function methods:SetValue() end
function methods:SetAutoFocus() end
function methods:SetFocus() self.focused = true end
function methods:HighlightText() self.highlighted = true end
function methods:GetLeft() return 100 end
function methods:GetRight() return 100 + self.width end
function methods:GetTop() return 900 end
function methods:GetBottom() return 900 - self.height end

UIParent = newFrame("Frame", "UIParent"); UIParent:SetSize(1920, 1080)
GameTooltip = newFrame("GameTooltip", "GameTooltip", UIParent)
function GameTooltip:SetOwner(o) self.owner = o; self.lines = {} end
function GameTooltip:SetText(t) self.title = t end
function GameTooltip:AddLine(t) self.lines = self.lines or {}; self.lines[#self.lines + 1] = t end
function GameTooltip:GetOwner() return self.owner end
function GameTooltip:SetUnit(u) self.unit = u; return true end

local NS = {}
local root = "_forever_/Interface/AddOns/MyForeverTargets/"
for _, file in ipairs({ "Core.lua", "Distance.lua", "Detection.lua", "Units.lua", "Hover.lua", "EnemyTargetHover.lua", "RaidTools.lua", "SocialMenu.lua", "UI.lua", "Main.lua" }) do
    assert(loadfile(root .. file))("MyForeverTargets", NS)
end

units.player = { guid = "Player-self", name = "自己", targetName = "自己-艾尔文", player = true, friend = true }
units.party1 = { guid = "Player-p1", name = "苏晚青", targetName = "苏氏集团-苏晚青", player = true, friend = true }
units.nameplate2 = { guid = "Player-stranger", name = "路人甲", targetName = "风行者-路人甲", player = true, friend = true }

NS.HandleEvent("ADDON_LOADED", "MyForeverTargets")
NS.ApplySetting("friendlyTab", "party")
local selfRow = NS.UI.friendly.tiles[1]
local mateRow = NS.UI.friendly.tiles[2]

-- 1. Secure click attributes: friendly plain Right opens unified menu, Ctrl+Right keeps combat marker; enemy stays focus
eq(mateRow:GetAttribute("*type2"), "attributeNoOp", "friendly plain right-click suppresses auto-focus to open unified menu")
eq(mateRow:GetAttribute("ctrl-type2"), "click", "Ctrl+Right keeps combat marker menu")
eq(NS.UI.enemy.tiles[1]:GetAttribute("*type2"), "focus", "enemy tiles retain direct right-click focus")

-- 2. Unread whisper jade badge on friendly portrait
chatUnread["苏氏集团-苏晚青"] = 2
NS.RefreshTiles()
eq(selfRow.unreadDot:IsShown(), false, "self tile never shows unread whisper badge")
eq(mateRow.unreadDot:IsShown(), true, "friendly tile shows jade unread dot when MyForeverChat has unread whispers")

-- 3. Plain Right-Click (no Shift needed!) opens unified menu & clicking Whisper opens MyForeverChat quick reply
shiftDown, ctrlDown = false, false
mateRow.hooks.PostClick(mateRow, "RightButton", false)
local menu = NS.SocialMenu.menu
yes(menu and menu:IsShown(), "plain Right-Click opens unified friendly menu")
yes(menu.combatGuard ~= nil, "menu installs secure combat auto-hide state driver")

local function findMenuButton(key)
    for _, b in ipairs(menu.buttons) do
        if b:IsShown() and b.actionKey == key then return b end
    end
end
local whisperBtn = findMenuButton("whisper")
yes(whisperBtn and whisperBtn.label:GetText():find("2条未读", 1, true) ~= nil, "whisper button surfaces unread count")
whisperBtn:GetScript("OnClick")(whisperBtn)
eq(#calls.whisper, 1, "whisper button invokes MyForeverChatAPI.OpenWhisper")
eq(calls.whisper[1].name, "苏氏集团-苏晚青", "whisper passes canonical full name")
eq(calls.whisper[1].opts.quick, true, "whisper requests quick reply popup")
NS.RefreshTiles()
eq(mateRow.unreadDot:IsShown(), false, "opening whisper clears unread dot on friendly tile")

-- 3b. Native secure Focus / ClearFocus & inline 9 raid-target markers inside menu
mateRow.hooks.PostClick(mateRow, "RightButton", false)
local focusBtn = menu.focusBtn
eq(focusBtn:GetScript("OnClick"), SecureActionButton_OnClick, "menu focus button retains XML native OnClick")
eq(focusBtn.label:GetText(), "设置焦点", "unfocused teammate shows 设置焦点")
focusBtn.hooks.PreClick(focusBtn, "LeftButton", false)
eq(focusBtn:GetAttribute("*type1"), "focus", "stable party unit uses native focus attribute")
eq(focusBtn:GetAttribute("unit"), "party1", "stable party focus binds party1")
focusBtn.hooks.PostClick(focusBtn, "LeftButton", false)
eq(menu:IsShown(), false, "clicking focus button closes menu")

-- Already focused teammate switches to 取消焦点 (/clearfocus)
units.focus = { guid = "Player-p1" }
mateRow.hooks.PostClick(mateRow, "RightButton", false)
eq(focusBtn.label:GetText(), "取消焦点", "already-focused teammate shows 取消焦点")
focusBtn.hooks.PreClick(focusBtn, "LeftButton", false)
eq(focusBtn:GetAttribute("*type1"), "macro", "clear focus uses macro")
eq(focusBtn:GetAttribute("*macrotext1"), "/clearfocus", "clear focus macro clears focus")
units.focus = nil

-- Inline raid-target markers: Clear + 1..8
local skull = menu.markers[8]
local clearMark = menu.markers[0]
eq(skull:GetScript("OnClick"), SecureActionButton_OnClick, "inline raid marker retains XML native OnClick")
eq(skull:GetAttribute("*marker1"), 8, "skull marker index is 8")
eq(skull:GetAttribute("*action1"), "set", "skull marker action is set")
eq(clearMark:GetAttribute("*action1"), "clear", "clear marker action is clear")
skull.hooks.PreClick(skull, "LeftButton", false)
eq(skull:GetAttribute("*type1"), "raidtarget", "verified live GUID arms native raidtarget")
eq(skull:GetAttribute("unit"), "party1", "inline marker targets party1")
-- Reused GUID disarms marker before native click runs
units.party1.guid = "Player-reused"
skull.hooks.PreClick(skull, "LeftButton", false)
eq(skull:GetAttribute("*type1"), nil, "changed GUID disarms inline raid marker safely")
units.party1.guid = "Player-p1"
skull.hooks.PostClick(skull, "LeftButton", false)
eq(menu:IsShown(), false, "clicking inline marker closes menu")

-- Fallback to native ChatFrame_SendTell when MyForeverChat is not installed
local savedChatAPI = MyForeverChatAPI
MyForeverChatAPI = nil
mateRow.hooks.PostClick(mateRow, "RightButton", false)
findMenuButton("whisper"):GetScript("OnClick")(findMenuButton("whisper"))
eq(calls.tell[#calls.tell], "苏氏集团-苏晚青", "falls back to native ChatFrame_SendTell without MyForeverChat")
MyForeverChatAPI = savedChatAPI

-- 4. Trade, Follow, Inspect, Copy & live-GUID safety guard
mateRow.hooks.PostClick(mateRow, "RightButton", false)
interactInRange = false
findMenuButton("trade"):GetScript("OnClick")(findMenuButton("trade"))
eq(#calls.trade, 0, "out-of-range trade is guarded before calling InitiateTrade")
interactInRange = true
mateRow.hooks.PostClick(mateRow, "RightButton", false)
findMenuButton("trade"):GetScript("OnClick")(findMenuButton("trade"))
eq(calls.trade[#calls.trade], "party1", "in-range trade invokes InitiateTrade on verified unit")

-- Reused unit GUID while menu is open blocks action
mateRow.hooks.PostClick(mateRow, "RightButton", false)
units.party1.guid = "Player-different"
findMenuButton("follow"):GetScript("OnClick")(findMenuButton("follow"))
eq(#calls.follow, 0, "changed GUID blocks FollowUnit safely")
units.party1.guid = "Player-p1"
mateRow.hooks.PostClick(mateRow, "RightButton", false)
findMenuButton("follow"):GetScript("OnClick")(findMenuButton("follow"))
eq(calls.follow[#calls.follow], "party1", "verified GUID allows FollowUnit")

mateRow.hooks.PostClick(mateRow, "RightButton", false)
findMenuButton("inspect"):GetScript("OnClick")(findMenuButton("inspect"))
eq(calls.inspect[#calls.inspect], "party1", "verified GUID allows InspectUnit")

mateRow.hooks.PostClick(mateRow, "RightButton", false)
findMenuButton("copy"):GetScript("OnClick")(findMenuButton("copy"))
yes(NS.SocialMenu.copyFrame and NS.SocialMenu.copyFrame:IsShown(), "copy button opens copy popup")
eq(NS.SocialMenu.copyFrame.edit:GetText(), "苏氏集团-苏晚青", "copy box pre-fills canonical full name")

-- 5. Dynamic group management & nearby nameplate focus macro
NS.ApplySetting("friendlyTab", "nearby")
local strangerRow
for _, r in ipairs(NS.UI.friendly.tiles) do if r.unit == "nameplate2" then strangerRow = r; break end end
yes(strangerRow ~= nil, "nearby stranger bound to friendly panel")
strangerRow.hooks.PostClick(strangerRow, "RightButton", false)
yes(findMenuButton("invite") ~= nil, "nearby non-teammate shows Invite button")
eq(findMenuButton("promote"), nil, "nearby non-teammate does not show Promote")
focusBtn.hooks.PreClick(focusBtn, "LeftButton", false)
eq(focusBtn:GetAttribute("*type1"), "macro", "nearby nameplate focus uses OOC exact-name macro")
yes(focusBtn:GetAttribute("*macrotext1"):find("/targetexact [nocombat] 风行者-路人甲", 1, true) ~= nil, "nearby focus macro targets canonical name")
findMenuButton("invite"):GetScript("OnClick")(findMenuButton("invite"))
eq(calls.invite[#calls.invite], "风行者-路人甲", "invite passes canonical targetName")

inRaid, isLeader = true, true
units.raid2 = { guid = "Player-p1", name = "苏晚青", targetName = "苏氏集团-苏晚青", player = true, friend = true, assistant = false }
NS.ApplySetting("friendlyTab", "raid")
local raidRow = NS.UI.friendly.tiles[1]
raidRow.hooks.PostClick(raidRow, "RightButton", false)
yes(findMenuButton("assistant") ~= nil, "raid leader sees Assistant toggle")
yes(findMenuButton("promote") ~= nil, "raid leader sees Promote button")
yes(findMenuButton("uninvite") ~= nil, "raid leader sees Remove button")
findMenuButton("assistant"):GetScript("OnClick")(findMenuButton("assistant"))
eq(calls.assist[#calls.assist], "raid2", "clicking assistant promotes teammate")

-- 6. Combat refuses opening menu and leaves protected menu untouched from insecure lua
combat = true
eq(NS.SocialMenu.Open(raidRow), false, "combat refuses opening social menu")
eq(pcall(NS.SocialMenu.Close), true, "Close during combat never throws on protected menu")

print("targets_social_menu_test: " .. checks .. " checks passed")
