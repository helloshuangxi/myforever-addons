-- Phase 1 Raid Helper simulation: range fade, role/leader/subgroup badges,
-- ready-check & incoming rez states, 40-man compact layout, raid sorting,
-- group-transition auto-tab, leader actions, OOC raid audit, and drawer UI.
-- Real WoW client APIs and pixel rendering remain in-game checks.
dofile("_forever_/Interface/AddOns/MyForeverTargets/MyForeverStyle.lua")

local checks = 0
local function eq(actual, expected, why)
    checks = checks + 1
    assert(actual == expected, why .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function yes(value, why) eq(not not value, true, why) end

local secret = setmetatable({}, {
    __tostring = function() error("secret value stringified") end,
    __eq = function() error("secret value compared") end,
})
issecretvalue = function(v) return rawequal(v, secret) end

local combat, now = false, 100
local inRaid, inGroup = false, false
local units, roster, readyStatuses, inRangeMap, aurasByUnit, distances = {}, {}, {}, {}, {}, {}
local readyCheckCalls, countdownCalls, chatMessages, prints = 0, {}, {}, {}

InCombatLockdown = function() return combat end
GetTime = function() return now end
IsInRaid = function() return inRaid end
IsInGroup = function() return inGroup or inRaid end
UnitExists = function(u) return units[u] ~= nil end
UnitGUID = function(u) return units[u] and units[u].guid end
UnitName = function(u) return units[u] and units[u].name end
UnitFullName = function(u) return units[u] and units[u].name, nil end
UnitClass = function(u)
    local d = units[u]
    if d then return d.className or "牧师", d.classToken or "PRIEST" end
end
UnitIsPlayer = function(u) return units[u] and units[u].player == true or false end
UnitIsFriend = function(_, u) return units[u] and units[u].friend == true or false end
UnitCanAssist = UnitIsFriend
UnitCanAttack = function(_, u) return units[u] and units[u].attack == true or false end
UnitIsVisible = function(u) return units[u] and units[u].visible ~= false or false end
UnitIsConnected = function(u) return units[u] and units[u].connected ~= false or false end
UnitIsDeadOrGhost = function(u) return units[u] and units[u].dead == true or false end
UnitHealth = function(u) return units[u] and (units[u].hp or 100) end
UnitHealthMax = function(u) return units[u] and (units[u].maxhp or 100) end
UnitPowerType = function(u)
    local d = units[u]
    if d then return d.powerType or 0, d.powerToken or "MANA" end
end
UnitPower = function(u) return units[u] and (units[u].power or 80) end
UnitPowerMax = function(u) return units[u] and (units[u].maxpower or 100) end
UnitIsUnit = function(a, b) return units[a] ~= nil and units[b] ~= nil and units[a].guid == units[b].guid end
GetRaidTargetIndex = function(u) return units[u] and units[u].marker end
UnitGroupRolesAssigned = function(u) return units[u] and units[u].role or "NONE" end
UnitIsGroupLeader = function(u) return units[u] and units[u].leader == true or false end
UnitIsGroupAssistant = function(u) return units[u] and units[u].assistant == true or false end
UnitHasIncomingResurrection = function(u) return units[u] and units[u].incomingRes or false end
GetReadyCheckStatus = function(u) return readyStatuses[u] end
GetRaidRosterInfo = function(index)
    local r = roster[index]
    if not r then return nil end
    return r.name, r.rank or 0, r.subgroup, 60, "牧师", "PRIEST", "", true, false, r.raidRole
end
UnitInRange = function(u)
    local entry = inRangeMap[u]
    if entry == nil then return false, false end
    return entry[1], entry[2]
end
DoReadyCheck = function() readyCheckCalls = readyCheckCalls + 1 end
C_PartyInfo = {
    DoCountdown = function(sec) countdownCalls[#countdownCalls + 1] = sec end,
}
C_ChatInfo = {
    SendChatMessage = function(msg, channel) chatMessages[#chatMessages + 1] = { msg = msg, channel = channel } end,
}
C_UnitAuras = {
    GetAuraDataByIndex = function(u, index, filter)
        local list = aurasByUnit[u]
        if type(list) == "function" then return list(index, filter) end
        return list and list[index] or nil
    end,
}
C_NamePlate = { GetNamePlates = function() return {} end, GetNamePlateForUnit = function() return nil end }
DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) prints[#prints + 1] = msg end }
SlashCmdList = {}
IsAltKeyDown = function() return true end
IsControlKeyDown = function() return false end
GetMouseFoci = function() return {} end
SecureActionButton_OnClick = function() end
SecureHandlerSetFrameRef = function(frame, key, ref) frame.refs[key] = ref end
SecureHandlerWrapScript = function() end
RegisterStateDriver = function() end
ClearOverrideBindings = function() end
GetBindingAction = function() return nil end

local methods = {}
local function newFrame(kind, name, parent, template)
    local f = setmetatable({
        kind = kind, name = name, parent = parent, template = template or "",
        shown = true, width = 0, height = 0, scale = 1, alpha = 1, level = 1,
        scripts = {}, hooks = {}, attrs = {}, refs = {},
    }, { __index = methods })
    if name then _G[name] = f end
    if f.template:find("Secure", 1, true) then
        f.protected = true
        local p = parent
        while p and p ~= UIParent do p.protected = true; p = p.parent end
    end
    if f.template:find("SecureActionButtonTemplate", 1, true) then
        f.scripts.OnClick = SecureActionButton_OnClick
    end
    return f
end
local function guard(self, op)
    assert(not (combat and self.protected), "Protected " .. op .. " in combat on " .. tostring(self.name))
end
CreateFrame = newFrame
function methods:GetName() return self.name end
function methods:GetParent() return self.parent end
function methods:IsProtected() return self.protected or false end
function methods:IsForbidden() return false end
function methods:SetAttribute(k, v) guard(self, "SetAttribute"); self.attrs[k] = v end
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
function methods:SetPoint(...) guard(self, "SetPoint"); self.point = { ... } end
function methods:GetPoint() return unpack(self.point or { "CENTER", UIParent, "CENTER", 0, 0 }) end
function methods:ClearAllPoints() guard(self, "ClearAllPoints"); self.point = nil end
function methods:SetAllPoints(a) guard(self, "SetAllPoints"); self.allPoints = a end
function methods:SetSize(w, h) guard(self, "SetSize"); self.width, self.height = w, h end
function methods:SetWidth(w) guard(self, "SetWidth"); self.width = w end
function methods:SetHeight(h) guard(self, "SetHeight"); self.height = h end
function methods:GetWidth() return self.width end
function methods:GetHeight() return self.height end
function methods:SetScale(s) guard(self, "SetScale"); self.scale = s end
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
function methods:StartMoving() self.moving = true end
function methods:StopMovingOrSizing() self.moving = false end
function methods:Show()
    guard(self, "Show")
    local old = self.shown; self.shown = true
    if not old and self.scripts.OnShow then self.scripts.OnShow(self) end
    if not old and self.hooks.OnShow then self.hooks.OnShow(self) end
end
function methods:Hide()
    guard(self, "Hide")
    local old = self.shown; self.shown = false
    if old and self.scripts.OnHide then self.scripts.OnHide(self) end
    if old and self.hooks.OnHide then self.hooks.OnHide(self) end
end
function methods:SetShown(v) if v then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end
function methods:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function methods:SetAlpha(a) self.alpha = a end
function methods:GetAlpha() return self.alpha end
function methods:SetAlphaFromBoolean(flag, whenTrue, whenFalse)
    self.alphaSinkCalls = (self.alphaSinkCalls or 0) + 1
    self.alphaSinkArgs = { flag, whenTrue, whenFalse }
    self.alpha = whenFalse
end
function methods:SetText(t) self.text = t end
function methods:GetText() return self.text end
function methods:SetTextColor(...) self.textColor = { ... } end
function methods:SetVertexColor(...) self.vertexColor = { ... } end
function methods:SetTexture(t) self.texture = t end
function methods:SetColorTexture(...) self.vertexColor = { ... } end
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
function methods:SetStatusBarTexture(t) self.statusTexture = t end
function methods:SetStatusBarColor(...) self.statusColor = { ... } end
function methods:SetOrientation(o) self.orientation = o end
function methods:SetMinMaxValues(a, b) self.minV, self.maxV = a, b end
function methods:SetValue(v) self.val = v end
function methods:GetLeft() return 100 end
function methods:GetRight() return 100 + self.width end
function methods:GetTop() return 900 end
function methods:GetBottom() return 900 - self.height end

UIParent = newFrame("Frame", "UIParent"); UIParent:SetSize(1920, 1080)
GameTooltip = newFrame("GameTooltip", "GameTooltip", UIParent)
function GameTooltip:SetOwner(o) self.owner = o; self.lines = {} end
function GameTooltip:SetText(t) self.title = t end
function GameTooltip:AddLine(t) self.lines = self.lines or {}; self.lines[#self.lines + 1] = t end
function GameTooltip:ClearLines() self.lines = {} end
function GameTooltip:GetOwner() return self.owner end
function GameTooltip:SetUnit(u) self.unit = u; return true end

local NS = {}
local root = "_forever_/Interface/AddOns/MyForeverTargets/"
for _, file in ipairs({ "Core.lua", "Distance.lua", "Detection.lua", "Units.lua", "Hover.lua", "EnemyTargetHover.lua", "RaidTools.lua", "UI.lua", "Main.lua" }) do
    assert(loadfile(root .. file))("MyForeverTargets", NS)
end
NS.MeasureDistance = function(u) return distances[u] end

local function addFriend(token, guid, name, opts)
    opts = opts or {}
    units[token] = {
        guid = guid, name = name, player = true, friend = true, attack = false,
        hp = opts.hp or 100, maxhp = opts.maxhp or 100,
        power = opts.power or 80, maxpower = opts.maxpower or 100, powerToken = opts.powerToken or "MANA",
        dead = opts.dead, offline = opts.offline,
        role = opts.role, leader = opts.leader, assistant = opts.assistant,
        incomingRes = opts.incomingRes,
    }
end

-- Initialize via ADDON_LOADED -> PLAYER_ENTERING_WORLD
NS.HandleEvent("ADDON_LOADED", "MyForeverTargets")
yes(type(NS.VERSION) == "string" and NS.VERSION:match("^0%.3%.%d+$") ~= nil, "version is 0.3.x")
eq(NS.DB.raidLimit, 20, "default raidLimit remains 20 for backwards compatibility")
eq(NS.DB.raidSort, "group", "default raidSort is group")
eq(NS.DB.autoSwitchGroup, true, "default autoSwitchGroup is enabled")
eq(NS.DB.rangeFade, true, "default rangeFade is enabled")
eq(#NS.UI.friendly.tiles, 40, "friendly panel allocates 40 tiles")
yes(NS.UI.friendly.raidTools ~= nil, "friendly header includes Raid Tools button")

-- 1. Auto-switch group tab only on actual transitions
inRaid, inGroup = false, false
NS.HandleEvent("PLAYER_ENTERING_WORLD")
eq(NS.RaidTools.lastGroupKind, "solo", "initial group kind recorded without overriding saved tab")
eq(NS.DB.friendlyTab, "raid", "initial world entry preserves saved friendlyTab")

inGroup = true
addFriend("player", "Player-self", "自己", { role = "HEALER", leader = true })
addFriend("party1", "Player-p1", "坦克甲", { role = "TANK" })
addFriend("party2", "Player-p2", "输出乙", { role = "DAMAGER" })
NS.HandleEvent("GROUP_ROSTER_UPDATE")
eq(NS.DB.friendlyTab, "party", "solo -> party transition switches friendly tab to party")

-- Manual tab override sticks while still in party
NS.ApplySetting("friendlyTab", "nearby")
NS.HandleEvent("GROUP_ROSTER_UPDATE")
eq(NS.DB.friendlyTab, "nearby", "manual tab choice is not overridden while group kind stays party")

-- Party -> Raid transition switches to raid
inRaid = true
for i = 1, 40 do
    local sub = ((i - 1) % 8) + 1 -- interleaved subgroups to verify sorting
    local role = i == 30 and "TANK" or (i == 25 and "HEALER" or "DAMAGER")
    addFriend("raid" .. i, "Player-r" .. i, "团员" .. i, {
        role = role,
        leader = i == 1,
        assistant = i == 2,
        power = i == 25 and 25 or 85,
    })
    roster[i] = { name = "团员" .. i, subgroup = sub, rank = i == 1 and 2 or (i == 2 and 1 or 0) }
end
NS.HandleEvent("GROUP_ROSTER_UPDATE")
eq(NS.DB.friendlyTab, "raid", "party -> raid transition switches friendly tab to raid")

-- 2. 40-man raid capacity, compact height, and subgroup/role sorting
NS.HandleCommand("raid 40")
eq(NS.DB.raidLimit, 40, "/mytargets raid 40 sets raidLimit to 40")
eq(NS.UI.friendly.limit, 40, "friendly section expands to 40 slots")
eq(NS.UI.friendly.tiles[1]:GetHeight(), 38, "40-man mode switches friendly tiles to 38px compact height")
eq(NS.UI.friendly.tiles[40]:IsShown(), true, "40th raid tile is shown in 40-man mode")
eq(NS.UI.friendly.frame:GetHeight(), 343, "40-man panel height tightly fits 8 compact rows (28 + 8*39 - 1 + 4)")

-- Verify subgroup sort: first 5 tiles are all subgroup 1
for i = 1, 5 do
    local u = NS.UI.friendly.tiles[i].unit
    local idx = tonumber(u:match("^raid(%d+)$"))
    eq(roster[idx].subgroup, 1, "group sort places subgroup 1 members into row 1 slot " .. i)
end
eq(NS.UI.friendly.tiles[1].groupTag:IsShown(), true, "raid mode shows subgroup tag")
eq(NS.UI.friendly.tiles[1].groupTag:GetText(), "1", "subgroup tag displays subgroup number")
eq(NS.UI.friendly.tiles[1].leaderBadge:IsShown(), true, "raid leader badge is shown")
eq(NS.UI.friendly.tiles[1].leaderBadge:GetText(), "长", "raid leader badge shows 长")

-- Verify role sort: TANK first, HEALER second
NS.HandleCommand("sort role")
eq(NS.DB.raidSort, "role", "/mytargets sort role updates raidSort")
eq(NS.UI.friendly.tiles[1].unit, "raid30", "role sort places TANK first")
eq(NS.UI.friendly.tiles[1].roleBadge:IsShown(), true, "tank tile shows role badge")
eq(NS.UI.friendly.tiles[1].roleBadge.label:GetText(), "坦", "tank badge shows 坦")
eq(NS.UI.friendly.tiles[2].unit, "raid25", "role sort places HEALER second")
eq(NS.UI.friendly.tiles[2].roleBadge:IsShown(), true, "healer tile shows role badge")
eq(NS.UI.friendly.tiles[2].roleBadge.label:GetText(), "治", "healer badge shows 治")
eq(NS.UI.friendly.tiles[3].roleBadge:IsShown(), false, "damager tile keeps badge clean/hidden")

-- Return to 20-man mode restores standard 58px card height
NS.HandleCommand("raid 20")
eq(NS.UI.friendly.limit, 20, "raid 20 restores 20 slots")
eq(NS.UI.friendly.tiles[1]:GetHeight(), 58, "20-man mode restores standard 58px card height")
eq(NS.UI.friendly.tiles[21]:IsShown(), false, "slots 21..40 hide in 20-man mode")

-- 3. Range Fade (public boolean, secret boolean sink, distance fallback, self & toggle)
inRaid, inGroup = false, true
NS.HandleEvent("GROUP_ROSTER_UPDATE")
eq(NS.DB.friendlyTab, "party", "raid -> party transition switches back to party")
NS.HandleCommand("sort roster")
NS.RequestRefresh()
local selfTile = NS.UI.friendly.tiles[1]
local p1Tile = NS.UI.friendly.tiles[2]
local p2Tile = NS.UI.friendly.tiles[3]

inRangeMap.party1 = { false, true }
inRangeMap.party2 = { true, true }
NS.RefreshTiles()
eq(selfTile:GetAlpha(), 1, "player self tile never dims")
eq(p1Tile:GetAlpha(), 0.48, "out-of-range teammate dims to 0.48 alpha")
eq(p2Tile:GetAlpha(), 1, "in-range teammate stays at full alpha")

-- Secret boolean from UnitInRange routes directly to native SetAlphaFromBoolean sink
inRangeMap.party1 = { secret, true }
p1Tile.alphaSinkCalls = 0
NS.RefreshTiles()
eq(p1Tile.alphaSinkCalls, 1, "secret UnitInRange boolean uses native SetAlphaFromBoolean sink without Lua branching")

-- Unchecked UnitInRange falls back to NS.MeasureDistance
inRangeMap.party1 = { false, false }
distances.party1 = { min = 45, max = 50, exact = false }
NS.RefreshTiles()
eq(p1Tile:GetAlpha(), 0.48, "unchecked UnitInRange falls back to distance > 40y dimming")
distances.party1 = { min = 15, max = 15, exact = true }
NS.RefreshTiles()
eq(p1Tile:GetAlpha(), 1, "distance <= 40y restores full alpha")

-- Disabling rangeFade keeps all tiles bright
NS.HandleCommand("rangefade off")
inRangeMap.party1 = { false, true }
NS.RefreshTiles()
eq(p1Tile:GetAlpha(), 1, "disabling rangeFade keeps out-of-range tiles at full alpha")
NS.HandleCommand("rangefade on")

-- 3b. PvP fix: a known 40-yard friendly spell decides castability first.
local spellRange, spellCalls = {}, {}
IsPlayerSpell = function(id) return id == 2061 end -- priest knows 快速治疗 only
C_Spell = C_Spell or {}
C_Spell.IsSpellInRange = function(id, u) spellCalls[#spellCalls + 1] = id; return spellRange[u] end
NS.ResetFriendlyRangeSpell()
eq(NS.FriendlyRangeSpell(), 2061, "priest range spell resolves to the first known 40-yard heal")
inRangeMap.party1 = { true, true } -- UnitInRange wrongly reports in range (PvP symptom)
spellRange.party1 = false
NS.RefreshTiles()
eq(p1Tile:GetAlpha(), 0.48, "spell range check dims a far teammate even when UnitInRange says in range")
eq(p1Tile.outOfRange, true, "spell out-of-range marks tile out of range")
eq(spellCalls[#spellCalls], 2061, "range check uses the known spell ID")
spellRange.party1 = true
NS.RefreshTiles()
eq(p1Tile:GetAlpha(), 1, "spell in range keeps full alpha")
spellRange.party1 = secret
p1Tile.alphaSinkCalls = 0
NS.RefreshTiles()
eq(p1Tile.alphaSinkCalls, 1, "secret spell-range answer goes to the native alpha sink")
spellRange.party1 = nil
inRangeMap.party1 = { false, true }
NS.RefreshTiles()
eq(p1Tile:GetAlpha(), 0.48, "no spell answer falls back to UnitInRange")
-- Client no longer loads the teammate (far away): dim without asking anything else.
inRangeMap.party1 = { true, true }
units.party1.visible = false
NS.RefreshTiles()
eq(p1Tile:GetAlpha(), 0.48, "unloaded far teammate dims even if other checks would say in range")
units.party1.visible = nil
-- PvP instance hides even UnitInRange's checked flag: group slots still sink.
inRangeMap.party1 = { secret, secret }
p1Tile.alphaSinkCalls = 0
NS.RefreshTiles()
eq(p1Tile.alphaSinkCalls, 1, "secret checked flag on a group slot still uses the native sink")
-- Classes without a friendly 40-yard spell keep the old behaviour.
IsPlayerSpell = function() return false end
NS.ResetFriendlyRangeSpell()
eq(NS.FriendlyRangeSpell(), nil, "no known heal leaves spell check unavailable")
inRangeMap.party1 = { false, true }
spellRange.party1 = true
NS.RefreshTiles()
eq(p1Tile:GetAlpha(), 0.48, "without a known spell, UnitInRange still decides")
IsPlayerSpell = nil
C_Spell.IsSpellInRange = nil
NS.ResetFriendlyRangeSpell()
inRangeMap.party1 = { true, true }
NS.RefreshTiles()

-- 4. Incoming Resurrection on dead teammate
units.party1.dead = true
units.party1.incomingRes = true
NS.RefreshTiles()
eq(p1Tile.statusText:GetText(), "复活中", "dead teammate with incoming rez displays 复活中")
eq(p1Tile:GetAlpha(), 1, "dead teammate is not double-dimmed by range fade")
units.party1.incomingRes = false
NS.RefreshTiles()
eq(p1Tile.statusText:GetText(), "死亡", "dead teammate without incoming rez displays 死亡")
units.party1.dead = false

-- 5. Ready Check lifecycle & linger expiry
readyStatuses.player = "ready"
readyStatuses.party1 = "notready"
readyStatuses.party2 = "waiting"
NS.HandleEvent("READY_CHECK")
NS.RefreshTiles()
eq(selfTile.readyBadge:IsShown(), true, "ready check shows badge on player")
eq(selfTile.readyBadge.label:GetText(), "就绪", "ready player shows 就绪")
eq(p1Tile.readyBadge.label:GetText(), "未备", "notready player shows 未备")
eq(p2Tile.readyBadge.label:GetText(), "待定", "waiting player shows 待定")

NS.HandleEvent("READY_CHECK_FINISHED")
readyStatuses = {} -- native API clears immediately on finish; cache lingers 6s
NS.RefreshTiles()
eq(p1Tile.readyBadge:IsShown(), true, "ready check status lingers briefly after READY_CHECK_FINISHED")
now = now + 7
NS.RefreshTiles()
eq(p1Tile.readyBadge:IsShown(), false, "ready check badge clears after linger window expires")

-- 6. Leader Actions & OOC Raid Audit
units.player.leader = true
NS.HandleCommand("ready")
eq(readyCheckCalls, 1, "leader /mytargets ready triggers DoReadyCheck")
NS.HandleCommand("pull 8")
eq(countdownCalls[#countdownCalls], 8, "leader /mytargets pull 8 triggers C_PartyInfo.DoCountdown(8)")

units.player.leader = false
local okNoPerm, errNoPerm = NS.RaidTools.StartReadyCheck()
eq(okNoPerm, false, "non-leader cannot trigger ready check")
eq(errNoPerm, "no_permission", "non-leader receives no_permission reason")
units.player.leader = true

-- Audit with dead, low-mana healer, and public buff coverage
units.player.role = "HEALER"; units.player.power = 30; units.player.maxpower = 100
units.party1.dead = true
units.party2.offline = false
aurasByUnit.player = { { name = "真言术：韧" } }
aurasByUnit.party2 = {}
local audit = NS.RaidTools.BuildAudit()
yes(audit ~= nil, "party audit returns structured summary")
eq(audit.total, 3, "audit counts all 3 party members")
eq(#audit.dead, 1, "audit records dead member")
eq(audit.healerManaAvg, 30, "audit computes healer mana average")
eq(#audit.lowManaHealers, 1, "audit flags healer below 40% mana")
local summary = NS.RaidTools.FormatAuditSummary(audit)
yes(summary:find("死亡1", 1, true) ~= nil, "summary includes dead count")
yes(summary:find("治疗均蓝30%", 1, true) ~= nil, "summary includes healer mana")
yes(summary:find("缺耐力", 1, true) ~= nil, "summary reports missing buff family when at least one member has it")

-- Secret aura fails closed (does not falsely report missing buffs)
aurasByUnit.party2 = { secret }
local secretAudit = NS.RaidTools.BuildAudit()
eq(secretAudit.buffScanAvailable, false, "secret aura disables buff coverage instead of false-positive missing report")
local secretSummary = NS.RaidTools.FormatAuditSummary(secretAudit)
eq(secretSummary:find("缺耐力", 1, true), nil, "secret aura summary omits buff gap claim")

-- Explicit announce sends to PARTY channel; blocked in combat
local okAnnounce = NS.RaidTools.AnnounceAudit()
eq(okAnnounce, true, "explicit OOC announce succeeds")
eq(chatMessages[#chatMessages].channel, "PARTY", "party audit announces to PARTY channel")
combat = true
local okCombatAnnounce, combatReason = NS.RaidTools.AnnounceAudit()
eq(okCombatAnnounce, false, "combat blocks chat announce")
eq(combatReason, "in_combat", "combat announce returns in_combat")
combat = false

-- 7. Raid Tools Drawer UI & autoSwitchGroup disable
local opened = NS.RaidTools.ToggleDrawer(NS.UI.friendly.raidTools)
eq(opened, true, "ToggleDrawer opens unprotected raid drawer")
eq(NS.RaidTools.drawer:IsProtected(), false, "raid drawer remains unprotected")
NS.RaidTools.drawer.pullBtn:GetScript("OnClick")(NS.RaidTools.drawer.pullBtn, "RightButton")
eq(countdownCalls[#countdownCalls], 10, "right-clicking pull button triggers 10s countdown")
NS.SetPanelShown("friendly", false)
eq(NS.RaidTools.drawer:IsShown(), false, "hiding friendly panel automatically closes raid drawer")
NS.SetPanelShown("friendly", true)

-- Leaving group returns to nearby when autoSwitchGroup is on
inRaid, inGroup = false, false
NS.HandleEvent("GROUP_ROSTER_UPDATE")
eq(NS.DB.friendlyTab, "nearby", "leaving group automatically returns to nearby tab")

-- Disabling autoSwitchGroup prevents auto-switching
NS.HandleCommand("autotab off")
inGroup = true
NS.HandleEvent("GROUP_ROSTER_UPDATE")
eq(NS.DB.friendlyTab, "nearby", "autoSwitchGroup off keeps current friendly tab on group join")

print("Targets Phase-1 raid-tools simulated checks: " .. checks .. "; live client APIs and pixel layout remain in-game checks")
