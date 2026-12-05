-- Friendly alert animation simulation:
-- 1. Low-health pulse (critical/warning thresholds, dead/offline/secret guards)
-- 2. OT / high-threat alarm (non-tank OT vs tank normal/losing aggro, secret guard)
-- 3. Dispellable debuff animation (Magic/Curse/Disease/Poison/fallback, secret guard)
-- 4. Helpful buff fade animation (baseline, fade, re-apply cancel, 5s expiry,
--    dead/offline/world-transition/secret-scan/tracking exclusions)
-- 5. Shared OnUpdate animation pulse, combat safety, multi-alert layering,
--    tooltip lines, Raid drawer toggles, and 8s live preview mode.
-- Real WoW 1.60.1 client APIs and pixel rendering remain in-game checks.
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
local inRaid, inGroup = false, true
local units, threatMap, harmfulRaidAuras, helpfulPlayerAuras, prints = {}, {}, {}, {}, {}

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
UnitHealth = function(u) return units[u] and units[u].hp end
UnitHealthMax = function(u) return units[u] and units[u].maxhp end
UnitPowerType = function() return 0, "MANA" end
UnitPower = function() return 80 end
UnitPowerMax = function() return 100 end
UnitIsUnit = function(a, b) return units[a] ~= nil and units[b] ~= nil and units[a].guid == units[b].guid end
GetRaidTargetIndex = function() return nil end
UnitGroupRolesAssigned = function(u) return units[u] and units[u].role or "NONE" end
UnitIsGroupLeader = function(u) return units[u] and units[u].leader == true or false end
UnitIsGroupAssistant = function() return false end
UnitHasIncomingResurrection = function() return false end
GetReadyCheckStatus = function() return nil end
UnitInRange = function() return true, true end
UnitThreatSituation = function(u) return threatMap[u] end
C_UnitAuras = {
    GetAuraDataByIndex = function(u, index, filter)
        local store = filter == "HARMFUL|RAID" and harmfulRaidAuras or helpfulPlayerAuras
        local list = store[u]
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
function methods:SetScript(k, fn) self.scripts[k] = fn end
function methods:GetScript(k) return self.scripts[k] end
function methods:HookScript(k, fn)
    local prev = self.hooks[k]
    self.hooks[k] = prev and function(...) prev(...); fn(...) end or fn
end
function methods:RegisterEvent(e) self.events = self.events or {}; self.events[e] = true end
function methods:UnregisterEvent(e) if self.events then self.events[e] = nil end end
function methods:SetAttribute(k, v) guard(self, "SetAttribute"); self.attrs[k] = v end
function methods:GetAttribute(k) return self.attrs[k] end
function methods:RegisterForClicks(...) guard(self, "RegisterForClicks"); self.clicks = { ... } end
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
function methods:SetFrameLevel(l) guard(self, "SetFrameLevel"); self.level = l end
function methods:GetFrameLevel() return self.level end
function methods:SetFrameStrata(s) guard(self, "SetFrameStrata"); self.strata = s end
function methods:EnableMouse(v) guard(self, "EnableMouse"); self.mouse = v end
function methods:EnableMouseWheel(v) guard(self, "EnableMouseWheel"); self.wheel = v end
function methods:SetMovable(v) guard(self, "SetMovable"); self.movable = v end
function methods:SetClampedToScreen(v) self.clamped = v end
function methods:RegisterForDrag(...) self.drag = { ... } end
function methods:StartMoving() self.moving = true end
function methods:StopMovingOrSizing() self.moving = false end
function methods:Show() guard(self, "Show"); self.shown = true end
function methods:Hide() guard(self, "Hide"); self.shown = false end
function methods:IsShown() return self.shown end
function methods:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function methods:SetAlpha(a) self.alpha = a end
function methods:GetAlpha() return self.alpha end
function methods:SetText(t) self.text = t end
function methods:GetText() return self.text end
function methods:SetTextColor(...) self.color = { ... } end
function methods:SetVertexColor(...) self.color = { ... } end
function methods:SetColorTexture(...) self.color = { ... } end
function methods:SetBlendMode(m) self.blendMode = m end
function methods:SetTexture(t) self.texture = t end
function methods:SetTexCoord(...) self.texcoord = { ... } end
function methods:SetFont(...) self.font = { ... }; return true end
function methods:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
function methods:SetJustifyH(j) self.justifyH = j end
function methods:SetWordWrap(w) self.wordWrap = w end
function methods:SetShadowColor(...) self.shadowColor = { ... } end
function methods:SetShadowOffset(...) self.shadowOffset = { ... } end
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
for _, file in ipairs({ "Core.lua", "Distance.lua", "Detection.lua", "Units.lua", "Hover.lua", "EnemyTargetHover.lua", "RaidTools.lua", "SocialMenu.lua", "Alerts.lua", "UI.lua", "Main.lua" }) do
    assert(loadfile(root .. file))("MyForeverTargets", NS)
end

local function addFriend(token, guid, name, opts)
    opts = opts or {}
    units[token] = {
        guid = guid, name = name, player = true, friend = true, attack = false,
        hp = opts.hp or 100, maxhp = opts.maxhp or 100,
        dead = opts.dead, connected = opts.connected,
        role = opts.role, leader = opts.leader,
    }
end

addFriend("player", "Player-1-0001", "玩家甲", { role = "HEALER", leader = true })
addFriend("party1", "Player-1-0002", "坦克乙", { role = "TANK" })
addFriend("party2", "Player-1-0003", "法师丙", { role = "DAMAGER" })
addFriend("party3", "Player-1-0004", "猎人丁", { role = "DAMAGER" })

NS.HandleEvent("ADDON_LOADED", "MyForeverTargets")
NS.HandleEvent("PLAYER_ENTERING_WORLD")
now = now + 3 -- past 2s post-loading grace window
NS.ApplySetting("friendlyTab", "party")
NS.RequestRefresh()

local selfRow = NS.UI.friendly.tiles[1]
local tankRow = NS.UI.friendly.tiles[2]
local mageRow = NS.UI.friendly.tiles[3]
local hunterRow = NS.UI.friendly.tiles[4]

-- 0. Layer safety: unprotected & click-through, and no OT text badge
yes(selfRow.alertLayer ~= nil, "friendly tile attaches alert overlay layer")
eq(selfRow.alertLayer:IsProtected(), false, "alert overlay layer is unprotected")
eq(selfRow.alertLayer.mouse, false, "alert overlay layer is click-through")
eq(selfRow.alertLayer.otBadge, nil, "OT alert does not create an OT text badge box")
yes(selfRow.alertLayer.threatCorners and #selfRow.alertLayer.threatCorners == 8, "OT alert attaches 4 corner brackets (8 segments)")
eq(selfRow.alertLayer.dispelBadge:IsProtected(), false, "dispel badge is unprotected")
eq(selfRow.alertLayer.buffBadge:IsProtected(), false, "buff badge is unprotected")
eq(NS.EventFrame.events.UNIT_THREAT_SITUATION_UPDATE, true, "Main registers UNIT_THREAT_SITUATION_UPDATE")
eq(NS.EventFrame.events.UNIT_THREAT_LIST_UPDATE, true, "Main registers UNIT_THREAT_LIST_UPDATE")

-- 1. Low-health alert (interior crimson heartbeat wash + bottom strip; NO outer red frame!)
units.party2.hp = 34; units.party2.maxhp = 100
NS.RefreshTiles()
yes(mageRow.alertState and mageRow.alertState.lowHealth ~= nil, "34% health triggers low-health alert")
eq(mageRow.alertState.lowHealth.level, "low", "34% is warning level at 35% threshold")
eq(mageRow.alertLayer.hpStrip:IsShown(), true, "low health shows bottom urgency strip")
eq(mageRow.alertLayer.wash:IsShown(), true, "low health shows interior heartbeat wash")
eq(mageRow.alertLayer.edges.top:IsShown(), false, "low health does NOT use outer red border (reserved for OT/targeted)")
eq(mageRow.alertLayer.threatCorners[1]:IsShown(), false, "low health does NOT show threat corner brackets")

units.party2.hp = 20
NS.RefreshTiles()
eq(mageRow.alertState.lowHealth.level, "critical", "20% triggers critical low-health pulse")

-- Dead / offline units never flash low-health alarm
units.party2.dead = true
NS.RefreshTiles()
eq(mageRow.alertState, nil, "dead unit suppresses low-health alert")
eq(mageRow.alertLayer.hpStrip:IsShown(), false, "dead unit hides urgency strip")
units.party2.dead = false
units.party2.connected = false
NS.RefreshTiles()
eq(mageRow.alertState, nil, "offline unit suppresses low-health alert")
units.party2.connected = true

-- Secret health fails closed without error
units.party2.hp = secret
NS.RefreshTiles()
eq(mageRow.alertState, nil, "secret health fails closed without triggering false low-HP alert")
units.party2.hp = 45
NS.HandleCommand("alerts hp 50")
eq(NS.DB.lowHealthThreshold, 0.50, "/mytargets alerts hp 50 raises threshold to 50%")
NS.RefreshTiles()
yes(mageRow.alertState and mageRow.alertState.lowHealth ~= nil, "45% triggers low-health alert at 50% threshold")
NS.HandleCommand("alerts hp 35")
units.party2.hp = 100
NS.RefreshTiles()
eq(mageRow.alertState, nil, "restoring full HP clears low-health alert")

-- 2. Targeted / OT alert (flashing red border + 4 corner brackets; NO OT badge, NO interior wash)
threatMap.party1 = 3 -- TANK holding aggro securely
threatMap.party2 = 3 -- DAMAGER targeted / pulled full aggro (OT!)
threatMap.party3 = 2 -- DAMAGER high threat / insecure aggro
NS.RefreshTiles()
eq(tankRow.alertState, nil, "TANK with threat 3 does not falsely trigger OT alarm")
yes(mageRow.alertState and mageRow.alertState.threat ~= nil, "DAMAGER with threat 3 triggers OT alarm")
eq(mageRow.alertState.threat.level, "ot", "DAMAGER threat 3 level is ot")
eq(mageRow.alertLayer.edges.top:IsShown(), true, "targeted/OT teammate flashes red frame border")
eq(mageRow.alertLayer.threatCorners[1]:IsShown(), true, "targeted/OT teammate flashes 4 tactical corner brackets")
eq(mageRow.alertLayer.wash:IsShown(), false, "targeted/OT does NOT fill interior red wash (kept distinct from low HP)")
yes(hunterRow.alertState and hunterRow.alertState.threat ~= nil, "DAMAGER with threat 2 triggers high-threat warning")
eq(hunterRow.alertState.threat.level, "ot_high", "DAMAGER threat 2 level is ot_high")

-- Tank losing aggro (status 2) warns with amber border & corners
threatMap.party1 = 2
NS.RefreshTiles()
yes(tankRow.alertState and tankRow.alertState.threat ~= nil, "TANK losing aggro (threat 2) warns")
eq(tankRow.alertLayer.edges.top:IsShown(), true, "TANK losing aggro shows warning border")
eq(tankRow.alertLayer.threatCorners[1]:IsShown(), true, "TANK losing aggro shows warning corner brackets")

-- Secret threat fails closed
threatMap.party1 = secret
threatMap.party2 = nil
threatMap.party3 = nil
NS.RefreshTiles()
eq(tankRow.alertState, nil, "secret threat fails closed with zero errors")
threatMap.party1 = nil

-- 3. Dispellable debuff alert animation (dispel-type colored + fallback + secret guard)
harmfulRaidAuras.party2 = { { name = "变形术", dispelName = "Magic" } }
harmfulRaidAuras.party3 = { { name = "暗影诅咒", dispelName = "Curse" } }
NS.RefreshTiles()
yes(mageRow.alertState and mageRow.alertState.dispel ~= nil, "Magic dispellable debuff triggers dispel animation")
eq(mageRow.alertLayer.dispelBadge:IsShown(), true, "dispel badge is shown")
eq(mageRow.alertLayer.dispelBadge.label:GetText(), "魔", "Magic debuff shows 魔 badge")
eq(hunterRow.alertLayer.dispelBadge.label:GetText(), "咒", "Curse debuff shows 咒 badge")

harmfulRaidAuras.party2 = { { name = "致命毒药", dispelName = "Poison" } }
harmfulRaidAuras.party3 = { { name = "瘟疫", dispelName = "Disease" } }
NS.RefreshTiles()
eq(mageRow.alertLayer.dispelBadge.label:GetText(), "毒", "Poison debuff shows 毒 badge")
eq(hunterRow.alertLayer.dispelBadge.label:GetText(), "病", "Disease debuff shows 病 badge")

-- Public aura table with secret dispelName still detects dispellable debuff via fallback 驱
harmfulRaidAuras.party2 = { { name = secret, dispelName = secret } }
NS.RefreshTiles()
eq(mageRow.alertLayer.dispelBadge:IsShown(), true, "public HARMFUL|RAID table with secret fields still shows fallback dispel cue")
eq(mageRow.alertLayer.dispelBadge.label:GetText(), "驱", "fallback dispel label is 驱")

-- Secret aura object fails closed
harmfulRaidAuras.party2 = { secret }
harmfulRaidAuras.party3 = nil
NS.RefreshTiles()
eq(mageRow.alertLayer.dispelBadge:IsShown(), false, "secret HARMFUL|RAID aura fails closed")
harmfulRaidAuras.party2 = nil

-- 4. Helpful buff final-3-second pre-expiry animation (triggers at <=3s remaining,
--    clean borderless big icon with no yellow box gliding smoothly via per-frame SetScale + cosine fade,
--    stops immediately if refreshed, and ignores >3s, permanent, or tracking buffs)
helpfulPlayerAuras.party1 = {
    { spellId = 1243, name = "真言术：韧", icon = 135987, duration = 1800, expirationTime = now + 10 },
    { spellId = 2580, name = "寻找矿物", icon = 136025, duration = 10, expirationTime = now + 1.5 }, -- tracking excluded
    { spellId = 1459, name = "奥术智慧", icon = 135932, duration = 0, expirationTime = 0 }, -- permanent excluded
}
NS.RefreshTiles()
eq(tankRow.alertLayer.buffBadge:IsShown(), false, "buff with >3s remaining (plus tracking & permanent buffs) does not flash")

-- Advance time so 真言术：韧 enters its final 3 seconds (2.8s remaining)
now = now + 7.2
NS.RefreshTiles()
yes(tankRow.alertState and tankRow.alertState.buffFade ~= nil, "buff entering final 3 seconds triggers pre-expiry flash")
eq(tankRow.alertLayer.buffBadge:IsShown(), true, "buff-fade big icon is displayed")
eq(tankRow.alertLayer.buffBadge.backdrop, nil, "buff-fade icon has no border box")
eq(tankRow.alertLayer.buffBadge.label, nil, "buff-fade icon has no skill-name text")
eq(tankRow.alertLayer.buffBadge.halo, nil, "buff-fade icon has NO yellow halo box")
eq(tankRow.alertLayer.buffBadge.shadow, nil, "buff-fade icon has NO dark border shadow box")
eq(tankRow.alertLayer.buffBadge.icon.texture, 135987, "buff-fade big icon uses the expiring buff spell texture")
yes(tankRow.alertLayer.buffBadge:GetWidth() >= 64, "buff-fade icon uses enlarged 68x68 base size slightly overflowing 58px tile height")
yes(tankRow.alertLayer.buffBadge:GetFrameLevel() >= tankRow.alertLayer:GetFrameLevel() + 15, "buff-fade icon uses elevated frame level so overflow draws cleanly above adjacent tiles")
eq(tankRow.alertLayer.wash:IsShown(), true, "flashing cyan wash is active during final 3 seconds")

-- Refreshing / re-applying the buff immediately stops the effect!
helpfulPlayerAuras.party1 = {
    { spellId = 1243, name = "真言术：韧", icon = 135987, duration = 1800, expirationTime = now + 1800 },
}
NS.RefreshTiles()
eq(tankRow.alertLayer.buffBadge:IsShown(), false, "re-applying buff immediately stops big icon")
eq(tankRow.alertLayer.wash:IsShown(), false, "re-applying buff immediately stops flashing glow")

-- Let a second buff enter its final 3 seconds and count all the way down smoothly at 60 FPS
helpfulPlayerAuras.party1 = {
    { spellId = 139, name = "恢复", icon = 135953, duration = 15, expirationTime = now + 3.0 },
}
NS.RefreshTiles()
eq(tankRow.alertLayer.buffBadge:IsShown(), true, "second buff starts flashing at exactly 3.0s remaining")
local phaseBefore = NS.Alerts.phase
NS.Alerts.Animate(0.016) -- single 60 FPS frame
yes(NS.Alerts.phase > phaseBefore, "Animate advances smoothly every single 60 FPS frame without 30 Hz stepping")
local alphaStart = tankRow.alertLayer.buffBadge:GetAlpha()
local scaleStart = tankRow.alertLayer.buffBadge:GetScale()
now = now + 2.4 -- 0.6s left (in smooth cosine fade-out tail)
NS.Alerts.Animate(0.016)
local alphaTail = tankRow.alertLayer.buffBadge:GetAlpha()
local scaleTail = tankRow.alertLayer.buffBadge:GetScale()
yes(alphaTail < alphaStart, "Animate smoothly fades out buff icon alpha over final 3s")
yes(scaleTail < scaleStart, "Animate smoothly scales down buff icon via continuous SetScale over final 3s")
now = now + 0.65 -- buff just expired!
NS.Alerts.Animate(0.016)
eq(tankRow.alertLayer.buffBadge:IsShown(), false, "buff-fade animation finishes cleanly right as buff expires")
eq(tankRow.alertLayer.buffBadge:GetScale(), 1, "buffBadge resets scale to 1 when hidden")
eq(tankRow.alertLayer.wash:IsShown(), false, "flashing glow stops cleanly right as buff expires")

-- 4b. Combat secret-duration buff path (Forever 1.60.1 GetAuraDuration + C_CurveUtil.CreateCurve -> SetAlpha sink)
-- First verify fail-closed when GetAuraDuration / CreateCurve are absent:
helpfulPlayerAuras.party1 = { { spellId = secret, name = secret, duration = secret, expirationTime = secret, auraInstanceID = 77 } }
NS.RefreshTiles()
eq(tankRow.alertLayer.buffBadge:IsShown(), false, "secret helpful aura fails closed when native duration curve APIs are absent")

-- Now enable Forever 1.60.1 native C_CurveUtil.CreateCurve + C_UnitAuras.GetAuraDuration + GetUnitAuras:
Enum = Enum or {}
Enum.LuaCurveType = { Linear = 0, Step = 1 }
Enum.UnitAuraSortRule = { ExpirationOnly = 4 }
Enum.UnitAuraSortDirection = { Normal = 0 }
C_CurveUtil = {
    CreateCurve = function()
        local pts = {}
        local curve = {}
        function curve:SetType(t) self.curveType = t end
        function curve:AddPoint(x, y)
            pts[#pts + 1] = { x = x, y = y }
            table.sort(pts, function(a, b) return a.x < b.x end)
        end
        function curve:Evaluate(x)
            if #pts == 0 then return 0 end
            if x <= pts[1].x then return pts[1].y end
            for i = 2, #pts do
                if x <= pts[i].x then
                    local a, b = pts[i - 1], pts[i]
                    local span = b.x - a.x
                    if span <= 0 then return b.y end
                    return a.y + (b.y - a.y) * ((x - a.x) / span)
                end
            end
            return pts[#pts].y
        end
        return curve
    end,
}
local combatRemaining = 12.0
C_UnitAuras.GetAuraDuration = function(u, instID)
    if u == "party1" and instID == 77 then
        return {
            HasSecretValues = function() return true end,
            EvaluateRemainingDuration = function(_, c)
                return c:Evaluate(combatRemaining)
            end,
        }
    end
end
combat = true
helpfulPlayerAuras.party1 = {
    { spellId = secret, name = secret, icon = 135953, duration = secret, expirationTime = secret, auraInstanceID = 77 },
}
NS.RefreshTiles()
local secretSlot = tankRow.alertLayer.secretBuffSlots and tankRow.alertLayer.secretBuffSlots[1]
yes(secretSlot ~= nil and secretSlot:IsShown(), "combat secret-duration buff binds native DurationObject slot")
eq(secretSlot:IsProtected(), false, "combat secret buff slot remains unprotected")
eq(secretSlot.icon.texture, 135953, "combat secret buff slot binds spell icon texture")
eq(secretSlot:GetAlpha(), 0, "combat buff with 12s remaining evaluates curve alpha to 0 (invisible)")

-- Buff enters final 3 seconds (2.5s remaining) -> bright & visible in combat!
combatRemaining = 2.5
NS.Alerts.Animate(0.05)
yes(secretSlot:GetAlpha() >= 0.90, "combat buff at 2.5s remaining lights up brightly (>0.9 alpha)")
local secretPulse1 = secretSlot.pulse:GetAlpha()
NS.Alerts.Animate(0.10)
local secretPulse2 = secretSlot.pulse:GetAlpha()
yes(secretPulse1 ~= secretPulse2, "combat buff slot child flashes smoothly via Animate")

-- Final second (0.5s remaining) -> fades down smoothly
combatRemaining = 0.5
NS.Alerts.Animate(0.05)
yes(secretSlot:GetAlpha() > 0.2 and secretSlot:GetAlpha() < 0.7, "combat buff at 0.5s remaining fades smoothly")

-- Re-applied in combat (15s remaining) -> immediately returns to alpha 0!
combatRemaining = 15.0
NS.Alerts.Animate(0.05)
eq(secretSlot:GetAlpha(), 0, "re-applying buff in combat immediately drops slot alpha back to 0")

-- Expired (0s remaining) -> alpha 0
combatRemaining = 0.0
NS.Alerts.Animate(0.05)
eq(secretSlot:GetAlpha(), 0, "expired buff in combat evaluates curve alpha to 0")

combat = false
helpfulPlayerAuras.party1 = {}
NS.RefreshTiles()
eq(secretSlot:IsShown(), false, "clearing buff hides combat secret slot")

-- 4c. Native Forever 1.60.1 CustomAuraContainer combat slots (when C_UnitAuras is completely sealed in combat)
-- Simulate a fresh tile attached with full Blizzard AuraContainer / CustomAuraButton APIs:
AuraContainerSortMethod = { Default = 0, UnitFrameDebuff = 2, ExpirationOnly = 4 }
AuraContainerSortDirection = { Normal = 0, Reverse = 1 }
Enum.NumericRuleFormatRounding = { Up = 0, Down = 1 }
Enum.DurationTextBindingProperty = { RemainingDuration = 1 }
Enum.CustomAuraButtonDispelTypeTextureStyle = { PreserveAsset = 3 }
CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
C_StringUtil = {
    CreateNumericRuleFormatter = function()
        local f = { breakpoints = nil }
        function f:SetBreakpoints(bp) self.breakpoints = bp end
        return f
    end,
}
C_CurveUtil.CreateColorCurve = function()
    local c = { points = {} }
    function c:SetType(t) self.curveType = t end
    function c:AddPoint(x, color) self.points[#self.points + 1] = { x = x, color = color } end
    return c
end
local nativeCombatCalls = { setUnitInCombat = 0, setEnabledInCombat = 0 }
local origCreateFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
    local f = origCreateFrame(kind, name, parent, template)
    if kind == "AuraContainer" and template == "CustomAuraContainerTemplate" then
        f.slots = {}
        function f:SetUnit(u)
            if combat then nativeCombatCalls.setUnitInCombat = nativeCombatCalls.setUnitInCombat + 1 end
            self.boundUnit = u
        end
        function f:SetEnabled(e)
            if combat then nativeCombatCalls.setEnabledInCombat = nativeCombatCalls.setEnabledInCombat + 1 end
            self.enabled = e
        end
        function f:AddAuraSlot(key, filter, opts)
            local btn = origCreateFrame("Frame", nil, self)
            btn.pandemicRegions = {}
            btn.pandemicAnims = {}
            btn.shownAnims = {}
            btn.dispelTextures = {}
            function btn:SetMouseClickEnabled(v) self.mouseClick = v end
            function btn:SetMouseMotionEnabled(v) self.mouseMotion = v end
            function btn:SetIcon(tex) self.boundIcon = tex end
            function btn:AddPandemicRegion(reg) self.pandemicRegions[#self.pandemicRegions + 1] = reg end
            function btn:AddPandemicActiveAnimation(ag) self.pandemicAnims[#self.pandemicAnims + 1] = ag end
            function btn:AddAuraShownAnimation(ag) self.shownAnims[#self.shownAnims + 1] = ag end
            function btn:SetDurationText(fs, o) self.durationText = fs; self.durationTextOpts = o end
            function btn:AddDispelTypeTexture(tex, o) self.dispelTextures[#self.dispelTextures + 1] = { tex = tex, opts = o } end
            function btn:SetDispelTypeText(fs, o) self.dispelText = fs; self.dispelTextOpts = o end
            function btn:CreateAnimationGroup()
                local ag = { anims = {} }
                function ag:SetLooping(m) self.looping = m end
                function ag:CreateAnimation(t)
                    local a = { animType = t }
                    function a:SetTarget(tgt) self.target = tgt end
                    function a:SetFromAlpha(v) self.fromA = v end
                    function a:SetToAlpha(v) self.toA = v end
                    function a:SetDuration(d) self.dur = d end
                    ag.anims[#ag.anims + 1] = a
                    return a
                end
                return ag
            end
            if opts and type(opts.initializeFrame) == "function" then opts.initializeFrame(btn) end
            self.slots[key] = { filter = filter, opts = opts, button = btn }
            return btn
        end
    end
    return f
end

local nativeRow = origCreateFrame("Button", "MyForeverTargetsFriendlyNativeTest", UIParent)
nativeRow.side = "friendly"
nativeRow.labels = origCreateFrame("Frame", nil, nativeRow)
nativeRow.unit = "party1"
NS.Alerts.Attach(nativeRow)
CreateFrame = origCreateFrame

local nLayer = nativeRow.alertLayer
yes(nLayer.nativeBuffContainer ~= nil, "Attach creates native CustomAuraContainer for combat buff alerts")
yes(nLayer.nativeDispelContainer ~= nil, "Attach creates native CustomAuraContainer for combat dispel alerts")
local nBuffSlot = nLayer.nativeBuffContainer.slots.expiringBuff
yes(nBuffSlot ~= nil and nBuffSlot.filter == "HELPFUL|PLAYER", "native buff slot filters HELPFUL|PLAYER")
eq(nBuffSlot.opts.candidateFilters.maxDuration, math.huge, "native buff slot excludes permanent buffs via maxDuration=math.huge")
yes(nBuffSlot.button.boundIcon ~= nil, "native buff slot binds SetIcon on big icon texture")
yes(#nBuffSlot.button.pandemicRegions >= 6, "native buff slot registers clean borderless icon, wash, and 4 border edges with AddPandemicRegion")
eq(#nBuffSlot.button.pandemicAnims, 1, "native buff slot registers looping flash AnimationGroup with AddPandemicActiveAnimation")
yes(nBuffSlot.button.durationText ~= nil and nBuffSlot.button.durationTextOpts.textFormatter ~= nil, "native buff slot binds 3s SetDurationText fallback")
local nDispelSlot = nLayer.nativeDispelContainer.slots.dispelAlert
yes(nDispelSlot ~= nil and nDispelSlot.filter == "HARMFUL|RAID", "native dispel slot filters HARMFUL|RAID")
yes(#nDispelSlot.button.dispelTextures >= 6, "native dispel slot registers wash, 4 edges, and badge bg via AddDispelTypeTexture")
yes(nDispelSlot.button.dispelText ~= nil and nDispelSlot.button.dispelTextOpts.customDispelTextMap.Magic == "魔", "native dispel slot binds custom Chinese dispel labels")
eq(#nDispelSlot.button.shownAnims, 1, "native dispel slot registers looping breathing animation")

-- Out of combat: Bind sets unit & enables container, Refresh keeps alpha=0 so OOC Lua path owns display
local liveTankData = NS.ReadUnit("party1", "friendly")
NS.Alerts.Refresh(nativeRow, "party1", liveTankData)
eq(nLayer.nativeBuffContainer.boundUnit, "party1", "OOC Refresh binds native buff container to party1")
eq(nLayer.nativeBuffContainer.enabled, true, "OOC Refresh enables native buff container")
eq(nLayer.nativeBuffContainer:GetAlpha(), 0, "OOC keeps native buff container alpha at 0")
eq(nLayer.nativeDispelContainer:GetAlpha(), 0, "OOC keeps native dispel container alpha at 0")

-- Enter combat with C_UnitAuras completely empty (Forever 1.60.1 RequiresUnitAuraAccess denial):
combat = true
helpfulPlayerAuras.party1 = {}
harmfulRaidAuras.party1 = {}
NS.Alerts.Refresh(nativeRow, "party1", liveTankData)
eq(nativeCombatCalls.setUnitInCombat, 0, "combat NEVER calls SetUnit on AuraContainer")
eq(nativeCombatCalls.setEnabledInCombat, 0, "combat NEVER calls SetEnabled on AuraContainer")
eq(nLayer.nativeBuffContainer:GetAlpha(), 1, "combat hands buff expiring display to native AuraContainer (alpha=1)")
eq(nLayer.nativeDispelContainer:GetAlpha(), 1, "combat hands dispellable debuff display to native AuraContainer (alpha=1)")

-- Dead unit in combat hides both native containers cleanly via alpha=0
liveTankData.dead = true
NS.Alerts.Refresh(nativeRow, "party1", liveTankData)
eq(nLayer.nativeBuffContainer:GetAlpha(), 0, "dead unit hides native buff container")
eq(nLayer.nativeDispelContainer:GetAlpha(), 0, "dead unit hides native dispel container")
combat = false
NS.Alerts.rows[nativeRow] = nil

-- 4d. Combat buff carry-over + UNIT_SPELLCAST_SENT/SUCCEEDED tracking (Forever 1.60.1 combat C_UnitAuras denial!)
-- Reproduce exact live Paladin scenario: 命令圣印 (30s) seen OOC with 4.5s left -> enter combat where C_UnitAuras throws!
local origByIndex = C_UnitAuras.GetAuraDataByIndex
local auraAccessDenied = false
C_UnitAuras.GetAuraDataByIndex = function(u, index, filter)
    if auraAccessDenied then error("GetAuraDataByIndex(): Auras cannot be accessed when secret") end
    return origByIndex(u, index, filter)
end
C_Spell = {
    GetSpellInfo = function(id)
        if id == 20375 then return { name = "命令圣印", iconID = 132347 } end
        if id == 20424 then return { name = "命令圣印", iconID = 132347 } end -- melee proc sharing exact name!
        if id == 20154 then return { name = "正义圣印", iconID = 132325 } end
        if id == 20271 then return { name = "审判", iconID = 135959 } end
        if id == 139 then return { name = "恢复", iconID = 135953 } end
    end,
}

-- Out of combat: player has 命令圣印 with 4.5s remaining -> cached & learned!
combat = false
auraAccessDenied = false
helpfulPlayerAuras.player = {
    { spellId = 20375, name = "命令圣印", icon = 132347, duration = 30, expirationTime = now + 4.5 },
}
NS.RefreshTiles()
eq(selfRow.alertLayer.buffBadge:IsShown(), false, "命令圣印 with 4.5s left OOC does not flash yet")
yes(NS.DB.learnedBuffs[20375] and NS.DB.learnedBuffs[20375].dur == 30, "OOC scan auto-learns 命令圣印 30s duration")

-- Enter combat: Forever 1.60.1 blocks C_UnitAuras.* completely!
combat = true
auraAccessDenied = true
NS.HandleEvent("PLAYER_REGEN_DISABLED")
now = now + 1.6 -- 2.9s left on 命令圣印!
NS.RefreshTiles()
yes(selfRow.alertState and selfRow.alertState.buffFade ~= nil, "carried-over 命令圣印 triggers 3s countdown INSIDE combat despite C_UnitAuras block")
eq(selfRow.alertLayer.buffBadge:IsShown(), true, "prominent big 命令圣印 icon shows in combat during final 3s")
eq(selfRow.alertLayer.buffBadge.icon.texture, 132347, "combat icon displays 命令圣印 spell texture")

-- Re-casting 命令圣印 in combat immediately stops the flashing & resets timer to 30s!
NS.HandleEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 20375)
NS.HandleEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 20375)
NS.RefreshTiles()
eq(selfRow.alertLayer.buffBadge:IsShown(), false, "re-casting 命令圣印 in combat immediately stops flashing animation")

-- Passive combat melee procs (e.g. 命令圣印 proc spellID 20424, which fires UNIT_SPELLCAST_SUCCEEDED
-- WITHOUT UNIT_SPELLCAST_SENT!) must NEVER reset the active 30s timer!
now = now + 20.0 -- 10s left on 命令圣印
NS.HandleEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-Proc-1", 20424)
NS.RefreshTiles()
eq(selfRow.alertLayer.buffBadge:IsShown(), false, "命令圣印 with 10s left does not flash yet after proc")

-- 7.5s later (27.5s since real cast, 2.5s remaining) -> flashes right on schedule!
now = now + 7.5
NS.RefreshTiles()
eq(selfRow.alertLayer.buffBadge:IsShown(), true, "re-cast 命令圣印 flashes right on schedule in its final 3 seconds despite melee procs")

-- Casting 审判 (Judgement) in Forever 1.60.1 does NOT consume Paladin seals -> seal continues flashing!
NS.HandleEvent("UNIT_SPELLCAST_SENT", "player", "Enemy", "Cast-2", 20271)
NS.HandleEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 20271)
NS.RefreshTiles()
eq(selfRow.alertLayer.buffBadge:IsShown(), true, "casting 审判 does NOT wipe active Paladin seal in Forever 1.60.1")

-- Switching to a different Seal (正义圣印) replaces 命令圣印 and stops the expiring flash!
NS.HandleEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-2b", 20154)
NS.HandleEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2b", 20154)
NS.RefreshTiles()
eq(selfRow.alertLayer.buffBadge:IsShown(), false, "switching to 正义圣印 replaces 命令圣印 and stops expiring flash")

-- Casting a targeted HoT (恢复 15s) on party1 (坦克乙) in combat counts down on tankRow!
NS.HandleEvent("UNIT_SPELLCAST_SENT", "player", "坦克乙", "Cast-3", 139)
NS.HandleEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 139)
NS.RefreshTiles()
eq(tankRow.alertLayer.buffBadge:IsShown(), false, "fresh 恢复 (15s) on party1 does not flash yet")
now = now + 12.5 -- 2.5s left on 恢复!
NS.RefreshTiles()
eq(tankRow.alertLayer.buffBadge:IsShown(), true, "恢复 cast in combat flashes on teammate tile in its final 3 seconds")
eq(tankRow.alertLayer.buffBadge.icon.texture, 135953, "teammate combat buff icon shows 恢复 spell texture")

-- Restore clean OOC state
combat = false
auraAccessDenied = false
helpfulPlayerAuras.player = {}
helpfulPlayerAuras.party1 = {}
C_UnitAuras.GetAuraDataByIndex = origByIndex
NS.RefreshTiles()
eq(tankRow.alertLayer.buffBadge:IsShown(), false, "leaving combat resyncs to live C_UnitAuras immediately")

-- 5. Simultaneous multi-alert layering + Tooltip lines + Combat safety
units.party2.hp = 20
threatMap.party2 = 3
harmfulRaidAuras.party2 = { { name = "变形术", dispelName = "Magic" } }
combat = true
NS.RefreshTiles()
local washMin, washMax = 1, 0
local edgeMin, edgeMax = 1, 0
for _ = 1, 15 do
    NS.Alerts.Animate(0.06)
    local wa = mageRow.alertLayer.wash.color[4]
    local ea = mageRow.alertLayer.edges.top.color[4]
    if wa < washMin then washMin = wa end
    if wa > washMax then washMax = wa end
    if ea < edgeMin then edgeMin = ea end
    if ea > edgeMax then edgeMax = ea end
end
yes(washMax > washMin + 0.1, "in-combat Animate pulses low-HP heartbeat wash without protected errors")
yes(edgeMax > edgeMin + 0.1, "in-combat Animate strobes OT red border independently")
eq(mageRow.alertLayer.hpStrip:IsShown(), true, "simultaneous low-HP keeps bottom urgency strip visible")
eq(mageRow.alertLayer.threatCorners[1]:IsShown(), true, "simultaneous OT keeps red corner brackets visible")
eq(mageRow.alertLayer.dispelBadge:IsShown(), true, "simultaneous dispel keeps dispel badge visible")

local tipLines = NS.Alerts.TooltipLines(mageRow)
yes(tipLines and #tipLines == 3, "TooltipLines reports all 3 simultaneous active alerts")
yes(tipLines[1]:find("血量危急", 1, true) ~= nil, "tooltip line 1 reports critical low HP")
yes(tipLines[2]:find("OT", 1, true) ~= nil, "tooltip line 2 reports OT")
yes(tipLines[3]:find("魔法", 1, true) ~= nil and tipLines[3]:find("变形术", 1, true) ~= nil, "tooltip line 3 reports dispellable debuff")

combat = false
units.party2.hp = 100; threatMap.party2 = nil; harmfulRaidAuras.party2 = nil
NS.RefreshTiles()

-- 6. Master toggle & Raid Tools drawer controls & 8s Live Preview
NS.RaidTools.ToggleDrawer(NS.UI.friendly.raidTools)
local drawer = NS.RaidTools.drawer
yes(drawer.alertsBtn ~= nil and drawer.previewAlertsBtn ~= nil, "Raid Tools drawer includes Alert toggle and Preview buttons")
drawer.alertsBtn:GetScript("OnClick")(drawer.alertsBtn, "LeftButton")
eq(NS.DB.alertsEnabled, false, "clicking drawer alerts button disables alerts")
units.party2.hp = 18
NS.RefreshTiles()
eq(mageRow.alertState, nil, "disabled alertsEnabled suppresses low-health animation")
drawer.alertsBtn:GetScript("OnClick")(drawer.alertsBtn, "RightButton")
eq(NS.DB.lowHealthThreshold, 0.50, "right-clicking drawer alerts button cycles low-HP threshold 35% -> 50%")
drawer.alertsBtn:GetScript("OnClick")(drawer.alertsBtn, "LeftButton")
eq(NS.DB.alertsEnabled, true, "left-clicking drawer alerts button re-enables alerts")
units.party2.hp = 100
NS.RefreshTiles()

-- Live preview mode across 4 visible party tiles simultaneously
drawer.previewAlertsBtn:GetScript("OnClick")(drawer.previewAlertsBtn, "LeftButton")
eq(NS.Alerts.IsPreviewActive(), true, "preview button activates 8s live preview")
yes(selfRow.alertState and selfRow.alertState.lowHealth ~= nil, "preview tile 1 demonstrates low-health alert")
yes(tankRow.alertState and tankRow.alertState.threat ~= nil, "preview tile 2 demonstrates OT alert")
yes(mageRow.alertState and mageRow.alertState.dispel ~= nil, "preview tile 3 demonstrates dispellable debuff alert")
yes(hunterRow.alertState and hunterRow.alertState.buffFade ~= nil, "preview tile 4 demonstrates buff-fade alert")

now = now + 13
NS.Alerts.Animate(0.05)
eq(NS.Alerts.IsPreviewActive(), false, "preview automatically stops after 12 seconds")
eq(selfRow.alertState, nil, "preview cleans up tile 1 alert after finishing")

-- 7. Diagnostic logger (/mytargets alerts log on / debug / secret safety)
MyForeverTargetsLogDB = {}
NS.HandleCommand("alerts log on")
eq(NS.Alerts.logEnabled, true, "/mytargets alerts log on enables diagnostic logging")
yes(type(MyForeverTargetsLogDB.alertLog) == "table" and #MyForeverTargetsLogDB.alertLog >= 1, "log on writes initial snapshot to MyForeverTargetsLogDB.alertLog")
combat = true
helpfulPlayerAuras.party1 = { { spellId = secret, name = secret, icon = secret, duration = secret, expirationTime = secret, auraInstanceID = 77 } }
NS.HandleEvent("PLAYER_REGEN_DISABLED")
NS.Alerts.TickLog(1.1)
NS.HandleCommand("alerts debug")
combat = false
NS.HandleEvent("PLAYER_REGEN_ENABLED")
NS.HandleCommand("alerts log off")
eq(NS.Alerts.logEnabled, false, "/mytargets alerts log off stops logging")
yes(#MyForeverTargetsLogDB.alertLog >= 4, "logger records start, combat_enter, combat_tick, debug, and combat_leave snapshots safely")
helpfulPlayerAuras.party1 = {}
NS.RefreshTiles()

print("Targets alerts animation simulated checks: " .. checks .. "; live client APIs and pixel rendering remain in-game checks")
