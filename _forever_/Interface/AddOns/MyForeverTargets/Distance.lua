local _, NS = ...

-- Read exact measurements only when the client explicitly validates them. These
-- APIs can be unavailable for enemies/non-group players and in restricted areas.
function NS.Distance(unit)
    if not NS.ValidToken(unit) or NS.Read(UnitExists,unit)~=true then return nil end
    if unit=="player" or NS.Read(UnitIsUnit,unit,"player")==true then return 0 end
    local squared,checked=NS.Read(UnitDistanceSquared,unit)
    if checked==true and NS.Number(squared) and squared>=0 then return math.sqrt(squared) end
    local x,y,z,instance=NS.Read(UnitPosition,unit)
    local px,py,pz,playerInstance=NS.Read(UnitPosition,"player")
    if not NS.Number(x) or not NS.Number(y) or not NS.Number(z) or not NS.Number(instance)
        or not NS.Number(px) or not NS.Number(py) or not NS.Number(pz) or not NS.Number(playerInstance)
        or instance~=playerInstance then return nil end
    local distanceSquared=(x-px)^2+(y-py)^2+(z-pz)^2
    if NS.Number(distanceSquared) then return math.sqrt(distanceSquared) end
end

local function rangeLibrary()
    if NS.RangeCheck then return NS.RangeCheck end
    if type(LibStub)=="table" and type(LibStub.GetLibrary)=="function" then
        NS.RangeCheck=NS.Read(LibStub.GetLibrary,LibStub,"LibRangeCheck-3.0",true)
    end
    return NS.RangeCheck
end

function NS.MeasureDistance(unit)
    local exact=NS.Distance(unit)
    if exact~=nil then return {min=exact,max=exact,exact=true} end
    if not NS.ValidToken(unit) or NS.Read(UnitExists,unit)~=true then return nil end
    local library=rangeLibrary()
    if not library then return nil end
    local minimum,maximum=NS.Read(library.GetRange,library,unit,true,false,0.1)
    -- Range checks are intervals, not coordinates. An unbounded result can also
    -- mean no successful usable checker; leave it unknown instead of guessing.
    if not NS.Number(minimum) or not NS.Number(maximum) or minimum<0 or maximum<minimum then return nil end
    return {min=minimum,max=maximum,exact=false}
end

local function number(value)
    return (string.format("%.1f",value):gsub("%.0$",""))
end

function NS.DistanceText(range)
    if type(range)~="table" or not NS.Number(range.min) or not NS.Number(range.max) then return "距离未知" end
    if range.exact then return number(range.max).."码" end
    return number(range.min).."–"..number(range.max).."码（估计）"
end

-- Friendly 40-yard spells by class, rank-1 IDs (later ranks share the range).
-- "Can I cast on this unit" is answered most honestly by the client's own spell
-- range check; it also covers non-group players and PvP instances where
-- UnitInRange/UnitPosition are unavailable or restricted.
local FRIENDLY_RANGE_SPELLS={
    PALADIN={635,19750},          -- 圣光术、圣光闪现
    PRIEST={2050,2061,17,139},    -- 次级治疗术、快速治疗、真言术：盾、恢复
    DRUID={5185,774,8936},        -- 治疗之触、回春术、愈合
    SHAMAN={331,8004},            -- 治疗波、次级治疗波
}
NS.FriendlyRangeSpells=FRIENDLY_RANGE_SPELLS
local rangeSpell,rangeSpellName,rangeSpellReady=nil,nil,false

local function spellName(id)
    local name=C_Spell and type(C_Spell.GetSpellName)=="function" and NS.Read(C_Spell.GetSpellName,id) or nil
    if not (NS.Public(name) and type(name)=="string" and name~="") then name=NS.Read(GetSpellInfo,id) end
    return NS.Public(name) and type(name)=="string" and name~="" and name or nil
end

local function knownSpell(id)
    if NS.Read(IsPlayerSpell,id)==true or NS.Read(IsSpellKnown,id)==true then return true end
    -- Clients that keep only the highest rank in the spellbook still resolve by name.
    local name=spellName(id)
    if name and type(GetSpellBookItemInfo)=="function" then
        local ok,kind=pcall(GetSpellBookItemInfo,name)
        if ok and NS.Public(kind) and kind~=nil then return true end
    end
    return false
end

function NS.FriendlyRangeSpell()
    if rangeSpellReady then return rangeSpell,rangeSpellName end
    rangeSpellReady=true;rangeSpell,rangeSpellName=nil,nil
    local _,class=NS.Read(UnitClass,"player")
    local list=NS.Public(class) and FRIENDLY_RANGE_SPELLS[class] or nil
    for _,id in ipairs(list or {}) do
        if knownSpell(id) then rangeSpell,rangeSpellName=id,spellName(id);break end
    end
    return rangeSpell,rangeSpellName
end

function NS.ResetFriendlyRangeSpell() rangeSpellReady=false end

-- Returns value,checked. checked=true means the client answered; value is then
-- true/false, or a secret boolean that only C++ sinks (SetAlphaFromBoolean) may use.
function NS.SpellRangeCheck(unit)
    if not NS.ValidToken(unit) then return nil,false end
    local id,name=NS.FriendlyRangeSpell()
    if not id then return nil,false end
    local modern=C_Spell and C_Spell.IsSpellInRange
    if type(modern)=="function" then
        local ok,value=pcall(modern,id,unit)
        if ok then
            if not NS.Public(value) then return value,true end
            if type(value)=="boolean" then return value,true end
        end
    end
    if name and type(IsSpellInRange)=="function" then
        local ok,value=pcall(IsSpellInRange,name,unit)
        if ok and NS.Public(value) then
            if value==1 or value==true then return true,true end
            if value==0 or value==false then return false,true end
        end
    end
    return nil,false
end

if type(CreateFrame)=="function" then
    local spellWatcher=CreateFrame("Frame")
    for _,event in ipairs({"SPELLS_CHANGED","LEARNED_SPELL_IN_TAB","PLAYER_TALENT_UPDATE","PLAYER_ENTERING_WORLD"}) do
        pcall(spellWatcher.RegisterEvent,spellWatcher,event)
    end
    spellWatcher:SetScript("OnEvent",function() rangeSpellReady=false end)
end
