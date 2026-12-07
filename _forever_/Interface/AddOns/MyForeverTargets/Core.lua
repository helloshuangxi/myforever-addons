local _, NS = ...
NS.VERSION = "0.3.3"
-- This client read back 512x256 after the requested native expansion. Keep the
-- incompatible trial unavailable until a separately verified implementation.
NS.NativeTrialUnavailable = "native_size_clamped_512x256"
-- User-owned @mouseover macros run on their original action buttons. This is
-- a startup policy: changing it requires a full UI reload, not a hot switch.
NS.NativeMacroOnly = true
-- Explicit user authorization: all target tiles may use the old out-of-combat
-- name bridge for ordinary spells. Existing user macros remain untouched.
NS.LegacyNameBridge = true
-- Legacy combat/GUID controllers stay disabled. The separately authorized
-- out-of-combat bridge restores the pre-cast target after a temporary switch.
NS.PreserveCastTarget = true
-- 2026-11-14 user authorization: the name bridge continues into combat for
-- units whose name was confirmed unique before combat. Keys are armed out of
-- combat; in combat the frozen name is used (/targetexact, cast, restore).
-- Ordinary spells only; user macros and items keep their original behavior.
NS.CombatNameBridge = true
NS.Nameplates = {}

function NS.Public(value)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return false end
    end
    return true
end

function NS.Number(value)
    return NS.Public(value) and type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

function NS.Read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    if not NS.Public(a) then a = nil end
    if not NS.Public(b) then b = nil end
    if not NS.Public(c) then c = nil end
    if not NS.Public(d) then d = nil end
    return a, b, c, d
end

function NS.InCombat()
    return NS.Read(InCombatLockdown) == true
end

function NS.Text(value)
    if not NS.Public(value) or type(value) ~= "string" then return "" end
    return value:gsub("|", ""):gsub("[%z\1-\31\127]", "")
end

local anchors = {CENTER=true,TOP=true,BOTTOM=true,LEFT=true,RIGHT=true,
    TOPLEFT=true,TOPRIGHT=true,BOTTOMLEFT=true,BOTTOMRIGHT=true}
local function position(old, x, defaults)
    old = type(old) == "table" and old or {}
    defaults=defaults or {point="CENTER",relativePoint="CENTER",x=x,y=160}
    return {point=anchors[old.point] and old.point or defaults.point,
        relativePoint=anchors[old.relativePoint] and old.relativePoint or defaults.relativePoint,
        x=NS.Number(old.x) and math.max(-3000,math.min(3000,old.x)) or defaults.x,
        y=NS.Number(old.y) and math.max(-2000,math.min(2000,old.y)) or defaults.y,
        manual=NS.Public(old.manual) and old.manual==true}
end

-- Leave room for the unscaled 42px launcher even at the 0.7 panel scale.
local friendlyDefault={point="LEFT",relativePoint="LEFT",x=120,y=80}

function NS.NormalizeDB(value)
    local old = type(value) == "table" and value or {}
    local function panelShown(key)
        if NS.Public(old[key]) and type(old[key])=="boolean" then return old[key] end
        return old.shown~=false
    end
    local friendlyShown,enemyShown=panelShown("friendlyShown"),panelShown("enemyShown")
    local launcherPosition=position(old.launcherPosition,0)
    local oldLauncherDefault=not launcherPosition.manual and launcherPosition.point=="TOPRIGHT"
        and launcherPosition.relativePoint=="TOPRIGHT" and launcherPosition.x==-280 and launcherPosition.y==-60
    if type(old.launcherPosition)~="table" or oldLauncherDefault then
        launcherPosition={point="LEFT",relativePoint="LEFT",x=24,y=0,manual=false}
    end
    local friendlyPosition=position(old.friendlyPosition,120,friendlyDefault)
    -- Migrate only the previous untouched default. A saved drag remains the
    -- player's placement, even when it overlaps action bars at a new ratio.
    if not friendlyPosition.manual and friendlyPosition.point=="CENTER"
        and friendlyPosition.relativePoint=="CENTER" and friendlyPosition.x==-225 and friendlyPosition.y==160 then
        friendlyPosition=position(nil,120,friendlyDefault)
    end
    local tabs, limits = {raid=true,party=true,nearby=true}, {[5]=true,[10]=true,[20]=true}
    local raidLimits, raidSorts = {[20]=true,[40]=true}, {group=true,role=true,roster=true}
    local hpThresholds = {[0.25]=true,[0.35]=true,[0.50]=true}
    local backup
    local plateBackup={}
    if type(old.nameplateBackup)=="table" then
        for _,name in ipairs({"nameplateShowFriendlyPlayers","nameplateShowFriends","nameplateShowEnemies","nameplateShowAll"}) do
            local saved=old.nameplateBackup[name]
            if saved=="0" or saved=="1" then plateBackup[name]=saved end
        end
    end
    if type(old.mouseoverBackup)=="table" then
        local saved=old.mouseoverBackup
        backup={enabled=type(saved.enabled)=="string" and saved.enabled or nil,modifiers={},pendingSaves={}}
        if saved.autoSelfCast=="0" or saved.autoSelfCast=="1" then backup.autoSelfCast=saved.autoSelfCast end
        for i=1,2 do
            if type(saved.modifiers)=="table" and type(saved.modifiers[i])=="string" then backup.modifiers[i]=saved.modifiers[i] end
            if type(saved.pendingSaves)=="table" and saved.pendingSaves[i]==true then backup.pendingSaves[i]=true end
        end
        if type(saved.key)=="string" and (saved.bindingSet==1 or saved.bindingSet==2) then
            backup.key,backup.bindingSet=saved.key,saved.bindingSet
            if not backup.modifiers[saved.bindingSet] then backup.modifiers[saved.bindingSet]=saved.key end
        end
    end
    local learnedBuffs = {}
    if type(old.learnedBuffs) == "table" then
        local count = 0
        for id, info in pairs(old.learnedBuffs) do
            if count < 120 and NS.Number(id) and id > 0 and id % 1 == 0 and type(info) == "table"
                and NS.Number(info.dur) and info.dur >= 2 and info.dur <= 7200 then
                local cleanName = NS.Text(info.name)
                local validIcon = (NS.Number(info.icon) or (NS.Public(info.icon) and type(info.icon) == "string" and info.icon ~= "")) and info.icon or nil
                learnedBuffs[id] = { dur = info.dur, name = cleanName ~= "" and cleanName or nil, icon = validIcon }
                count = count + 1
            end
        end
    end
    return {version=1, friendlyTab=tabs[old.friendlyTab] and old.friendlyTab or "raid",
        nearbyLimit=limits[old.nearbyLimit] and old.nearbyLimit or 20,
        enemyLimit=limits[old.enemyLimit] and old.enemyLimit or 20,
        raidLimit=raidLimits[old.raidLimit] and old.raidLimit or 20,
        raidSort=raidSorts[old.raidSort] and old.raidSort or "group",
        autoSwitchGroup=old.autoSwitchGroup ~= false,
        rangeFade=old.rangeFade ~= false,
        alertsEnabled=old.alertsEnabled ~= false,
        lowHealthAlert=old.lowHealthAlert ~= false,
        lowHealthThreshold=hpThresholds[old.lowHealthThreshold] and old.lowHealthThreshold or 0.35,
        otAlert=old.otAlert ~= false,
        dispelAlert=old.dispelAlert ~= false,
        buffFadeAlert=old.buffFadeAlert ~= false,
        learnedBuffs=learnedBuffs,
        shown=friendlyShown or enemyShown, friendlyShown=friendlyShown,enemyShown=enemyShown,
        launcherPosition=launcherPosition, locked=old.locked == true,
        scale=NS.Number(old.scale) and math.max(0.7,math.min(1.4,old.scale)) or 1,
        friendlyPosition=friendlyPosition,
        enemyPosition=position(old.enemyPosition,225),
        mouseoverRequested=old.mouseoverRequested ~= false,
        legacyNameBridgeEnabled=old.legacyNameBridgeEnabled ~= false,
        detectionRequested=old.detectionRequested~=false,nameplateBackup=plateBackup,
        lastArrowCheck=type(old.lastArrowCheck)=="table" and old.lastArrowCheck or nil,
        mouseoverBackup=backup}
end

function NS.IsPanelShown(side)
    return (side=="friendly" or side=="enemy") and NS.DB~=nil
        and NS.DB.shown~=false and NS.DB[side.."Shown"]~=false
end

function NS.Initialize(value)
    NS.DB = NS.NormalizeDB(value)
    return NS.DB
end

function NS.Print(message)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage((MyForeverStyle and MyForeverStyle.Prefix("目标选择") or "目标选择") .. " " .. tostring(message))
    end
end

-- Feedback next to the panel the player just used (the chat line stays as the
-- record). Prefers a shown enemy panel, then friendly, then the launcher.
function NS.Notify(message, short, kind)
    NS.Print(message)
    local S = rawget(_G, "MyForeverStyle")
    if type(S) ~= "table" or type(S.Toast) ~= "function" then return end
    local anchor
    for _, side in ipairs({ "enemy", "friendly" }) do
        local section = NS.UI and NS.UI[side]
        local frame = section and section.frame
        if not anchor and frame and frame.IsVisible and frame:IsVisible() then anchor = frame end
    end
    pcall(S.Toast, anchor or NS.Launcher, short or message, kind)
end

function NS.ValidToken(unit)
    if not NS.Public(unit) or type(unit) ~= "string" then return false end
    if unit == "player" or unit == "target" or unit == "focus"
        or unit == "targettarget" or unit == "focustarget" then return true end
    local number = tonumber(unit:match("^party(%d+)$"))
    if number then return number >= 1 and number <= 4 end
    number = tonumber(unit:match("^raid(%d+)$"))
    if number then return number >= 1 and number <= 40 end
    number = tonumber(unit:match("^party(%d+)target$"))
    if number then return number >= 1 and number <= 4 end
    number = tonumber(unit:match("^raid(%d+)target$"))
    if number then return number >= 1 and number <= 40 end
    number = tonumber(unit:match("^boss(%d+)$"))
    if number then return number >= 1 and number <= 8 end
    number = tonumber(unit:match("^arena(%d+)$"))
    if number then return number >= 1 and number <= 5 end
    number = tonumber(unit:match("^nameplate(%d+)$"))
    return number ~= nil and number >= 1 and number <= 1000
end
