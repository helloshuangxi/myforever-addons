local _, NS = ...
-- 界面层级：跟随「我的无限」的层级设置（默认低，不挡背包和系统菜单）。
local function applyLayer(frame, opts)
    local Style = rawget(_G, "MyForeverStyle")
    if type(Style) == "table" and Style.ApplyLayer then return Style.ApplyLayer(frame, "targets", opts) end
    local owner = type(opts) == "table" and (opts.above or opts.follow) or nil
    if frame and frame.SetFrameStrata then
        frame:SetFrameStrata(owner and owner.GetFrameStrata and owner:GetFrameStrata() or "LOW")
    end
    if frame and frame.SetFrameLevel and type(opts) == "table" then
        if owner and owner.GetFrameLevel then frame:SetFrameLevel((owner:GetFrameLevel() or 0) + (opts.raise or 10))
        elseif opts.level then frame:SetFrameLevel(opts.level) end
    end
    return frame
end
local indicator, hoverUnit, hoverSide, hoverGUID

local function makeIndicator()
    if indicator then return indicator end
    indicator=CreateFrame("Frame",nil,UIParent)
    indicator:SetSize(60,68)
    indicator:SetScale(0.75)
    applyLayer(indicator,{level=60})
    indicator:EnableMouse(false)
    -- Draw the chevron from the built-in solid white texture. This does not
    -- depend on optional minimap/particle texture files in a specific client.
    indicator.arrow=CreateFrame("Frame",nil,indicator)
    indicator.arrow:SetSize(60,56)
    indicator.arrow:EnableMouse(false)
    indicator.arrow:SetPoint("CENTER",0,4)
    indicator.arrow.strips={}
    for tier=1,2 do
        local y=tier==1 and 10 or -8
        for i=1,2 do
            local sign=i==1 and -1 or 1
            local shadow=indicator.arrow:CreateTexture(nil,"ARTWORK")
            shadow:SetTexture("Interface\\Buttons\\WHITE8X8")
            shadow:SetSize(38,10)
            shadow:SetPoint("CENTER",sign*11,y)
            shadow:SetRotation(sign*math.pi/4)
            shadow:SetVertexColor(.025,.012,0,.95)
            local strip=indicator.arrow:CreateTexture(nil,"OVERLAY")
            strip:SetTexture("Interface\\Buttons\\WHITE8X8")
            strip:SetSize(34,6)
            strip:SetPoint("CENTER",sign*11,y)
            strip:SetRotation(sign*math.pi/4)
            strip:SetVertexColor(1,.85,.22,1)
            indicator.arrow.strips[#indicator.arrow.strips+1]=strip
        end
    end
    indicator.glow=indicator:CreateTexture(nil,"ARTWORK")
    indicator.glow:SetTexture("Interface\\Buttons\\WHITE8X8")
    indicator.glow:SetBlendMode("ADD")
    indicator.glow:SetSize(40,5)
    indicator.glow:SetPoint("BOTTOM",0,1)
    indicator.glow:SetVertexColor(1,.77,.22,1)
    local elapsed=0
    indicator:SetScript("OnUpdate",function(self,delta)
        elapsed=elapsed+delta
        local wave=math.sin(elapsed*4.8)
        self.arrow:SetPoint("CENTER",0,4+wave*6)
        self.glow:SetAlpha(.65+.25*wave)
    end)
    indicator:Hide()
    NS.HoverIndicator=indicator
    return indicator
end

function NS.SetHoverUnit(unit,side)
    if not unit then NS.HoveredTile=nil end
    if unit and not side then
        side=NS.ReadUnit(unit,"friendly") and "friendly" or "enemy"
    end
    hoverUnit,hoverSide=unit,side
    local data=unit and NS.ReadUnit(unit,side) or nil
    hoverGUID=data and data.guid or nil
    if not data then
        if indicator then indicator:Hide() end
        return
    end
    makeIndicator()
    NS.UpdateHover()
end

local function member(object,key)
    return NS.Read(function() return object[key] end)
end

local function publicGUID(unit)
    local value=NS.Read(UnitGUID,unit)
    return type(value)=="string" and value~="" and value or nil
end

local function livePlate(plate)
    if not NS.Public(plate) or (type(plate)~="table" and type(plate)~="userdata") then return false end
    if NS.Read(member(plate,"IsForbidden"),plate)~=false then return false end
    return NS.Read(member(plate,"IsVisible") or member(plate,"IsShown"),plate)==true
end

local function plateAddressToken(token)
    return NS.ValidToken(token) and (token=="player" or token:match("^nameplate%d+$")~=nil)
end

local function declaredPlateToken(plate)
    local found
    for _,field in ipairs({"namePlateUnitToken","unitToken"}) do
        local ok,value=pcall(function() return plate[field] end)
        if not ok or not NS.Public(value) then return false,nil end
        if value~=nil then
            if not plateAddressToken(value) then return false,nil end
            if found and found~=value then return false,nil end
            found=value
        end
    end
    local gok,getterFn=pcall(function() return plate.GetUnit end)
    if not gok or not NS.Public(getterFn) then return false,nil end
    if type(getterFn)=="function" then
        local uok,value=pcall(getterFn,plate)
        if not uok or not NS.Public(value) then return false,nil end
        if value~=nil then
            if not plateAddressToken(value) then return false,nil end
            if found and found~=value then return false,nil end
            found=value
        end
    end
    return true,found
end

local function plateMatches(plate,token,expected,requireExists)
    if not plateAddressToken(token) or not livePlate(plate)
        or (requireExists and NS.Read(UnitExists,token)~=true)
        or publicGUID(token)~=expected
        or NS.Read(C_NamePlate and C_NamePlate.GetNamePlateForUnit,token)~=plate then return false end
    local ok,declared=declaredPlateToken(plate)
    if not ok then return false end
    -- A missing optional field is supported through the verified native reverse
    -- lookup above. A contradictory/reused declared token is never ignored.
    if declared~=nil and publicGUID(declared)~=expected then return false end
    return publicGUID(token)==expected
end

local function collectNameplateTokens(requireExists)
    local cachedTokens,seen={},{}
    local function add(token)
        if NS.ValidToken(token) and token:match("^nameplate%d+$") and not seen[token] then
            seen[token]=true;cachedTokens[#cachedTokens+1]=token
        end
    end
    local exposed=NS.Read(NS.NameplateTokens)
    if NS.Public(exposed) and type(exposed)=="table" then
        for _,token in ipairs(exposed) do add(token) end
    end
    if type(NS.Nameplates)=="table" then for token in pairs(NS.Nameplates) do add(token) end end
    -- Covers a missed Added event without depending on optional frame data.
    if #cachedTokens==0 then
        for i=1,40 do
            local token="nameplate"..i
            if (not requireExists and publicGUID(token)~=nil) or NS.Read(UnitExists,token)==true then add(token) end
        end
    end
    return cachedTokens
end

local function findWorldPlate(unit,expected,tokens,requireExists)
    local getForUnit=C_NamePlate and C_NamePlate.GetNamePlateForUnit
    if plateAddressToken(unit) then
        local direct=NS.Read(getForUnit,unit)
        if plateMatches(direct,unit,expected,requireExists) then return direct,unit end
    end
    if unit~="player" and publicGUID("player")==expected then
        local selfPlate=NS.Read(getForUnit,"player")
        if plateMatches(selfPlate,"player",expected,requireExists) then return selfPlate,"player" end
    end
    local candidate=NS.Read(getForUnit,unit) or NS.Read(NS.FindUnitNameplate,unit)
    if candidate and livePlate(candidate) then
        local ok,declared=declaredPlateToken(candidate)
        if ok and declared then
            if plateMatches(candidate,declared,expected,requireExists) then return candidate,declared end
            if not requireExists and publicGUID(declared)==expected and NS.Read(getForUnit,declared)==nil then
                return candidate,declared
            end
        end
    end
    for _,token in ipairs(tokens()) do
        if publicGUID(token)==expected then
            local plate=NS.Read(getForUnit,token)
            if plateMatches(plate,token,expected,requireExists) then return plate,token end
        end
    end
    return NS.ScanPlatesForGUID(expected,requireExists)
end

-- Some clients label a group member's plate with the group token (party1,
-- raid5) or only on its UnitFrame, which the nameplateN path above rejects.
-- Accept such a plate only when that declared unit carries the same GUID.
local function anyDeclaredUnit(plate)
    for _,field in ipairs({"namePlateUnitToken","unitToken"}) do
        local ok,value=pcall(function() return plate[field] end)
        if ok and NS.Public(value) and NS.ValidToken(value) then return value,field end
    end
    local gok,getter=pcall(function() return plate.GetUnit end)
    if gok and NS.Public(getter) and type(getter)=="function" then
        local ok,value=pcall(getter,plate)
        if ok and NS.Public(value) and NS.ValidToken(value) then return value,"GetUnit" end
    end
    local fok,unitFrame=pcall(function() return plate.UnitFrame end)
    if fok and NS.Public(unitFrame) and (type(unitFrame)=="table" or type(unitFrame)=="userdata") then
        for _,field in ipairs({"unit","displayedUnit"}) do
            local ok,value=pcall(function() return unitFrame[field] end)
            if ok and NS.Public(value) and NS.ValidToken(value) then return value,"UnitFrame."..field end
        end
    end
end
NS.PlateDeclaredUnit=anyDeclaredUnit

function NS.ScanPlatesForGUID(expected,requireExists)
    if type(expected)~="string" then return nil end
    local plates=NS.Read(C_NamePlate and C_NamePlate.GetNamePlates)
    if not NS.Public(plates) or type(plates)~="table" then return nil end
    for _,plate in ipairs(plates) do
        if livePlate(plate) then
            local unit=anyDeclaredUnit(plate)
            if unit and (not requireExists or NS.Read(UnitExists,unit)==true) and publicGUID(unit)==expected then
                return plate,unit
            end
        end
    end
end

function NS.UpdateHover()
    if not hoverUnit or not indicator then return end
    local data=NS.ReadUnit(hoverUnit,hoverSide)
    if not data or data.guid ~= hoverGUID then NS.HoverLastReason="identity_changed";indicator:Hide();return end
    -- Group/target aliases do not resolve directly via GetNamePlateForUnit in
    -- Forever (UnitTokenNamePlate only), and native plates omit namePlateUnitToken.
    local cachedTokens
    local plate=findWorldPlate(hoverUnit,hoverGUID,function()
        if not cachedTokens then cachedTokens=collectNameplateTokens(false) end
        return cachedTokens
    end,false)
    if not plate or not livePlate(plate) or publicGUID(hoverUnit)~=hoverGUID then
        NS.HoverLastReason=plate and "plate_not_live" or "no_plate"
        indicator:Hide();return
    end
    -- No world-position guessing and no modification of native nameplates/CVars.
    -- The indicator is unprotected and click-through; only a genuine plate anchors it.
    local ok=pcall(function()
        indicator:ClearAllPoints()
        indicator:SetPoint("BOTTOM",plate,"TOP",0,8)
        indicator:Show()
    end)
    if not ok then NS.HoverLastReason="anchor_error";indicator:Hide() else NS.HoverLastReason="shown" end
end

function NS.HideHover() NS.SetHoverUnit(nil) end

-- Read-only report for "/mytargets arrowcheck": why the hovered tile's
-- chevron is or is not shown. Only public values are reported.
local function show(value)
    if not NS.Public(value) then return "[secret]" end
    if value==nil then return "nil" end
    return tostring(value)
end

function NS.HoverCheck()
    local lines={}
    local function add(text) lines[#lines+1]=text end
    local tile=NS.HoveredTile
    local unit=hoverUnit or (tile and tile.unit)
    add("悬停格："..(tile and (show(tile.side).." "..show(tile.unit)) or "无")
        .."；箭头单位："..show(hoverUnit).."；箭头显示："..show(indicator and NS.Read(indicator.IsShown,indicator))
        .."；上次结果："..show(NS.HoverLastReason))
    local foci=NS.Read(GetMouseFoci)
    if NS.Public(foci) and type(foci)=="table" then
        local names={}
        for i,frame in ipairs(foci) do
            if i>3 then break end
            local name=NS.Public(frame) and NS.Read(member(frame,"GetName"),frame) or nil
            names[#names+1]=NS.Public(name) and name or "[匿名]"
        end
        add("鼠标下框体："..(#names>0 and table.concat(names,",") or "无"))
    end
    if not unit then return lines end
    local guid=publicGUID(unit)
    add("单位 "..unit.."：存在="..show(NS.Read(UnitExists,unit)).."，GUID可读="..show(guid~=nil)
        .."，友方玩家姓名板="..show(NS.Read(C_CVar and C_CVar.GetCVar or GetCVar,"nameplateShowFriendlyPlayers"))
        .."/"..show(NS.Read(C_CVar and C_CVar.GetCVar or GetCVar,"nameplateShowFriends")))
    local direct=NS.Read(C_NamePlate and C_NamePlate.GetNamePlateForUnit,unit)
    add("直接查姓名板："..(direct and "有" or "无"))
    local tokens=collectNameplateTokens(false)
    local matched={}
    for _,token in ipairs(tokens) do
        if guid and publicGUID(token)==guid then matched[#matched+1]=token end
    end
    add("姓名板令牌 "..#tokens.." 个；GUID相同："..(#matched>0 and table.concat(matched,",") or "无"))
    for _,token in ipairs(matched) do
        local plate=NS.Read(C_NamePlate and C_NamePlate.GetNamePlateForUnit,token)
        local declared,source=plate and anyDeclaredUnit(plate)
        add("  "..token.."：框体="..(plate and "有" or "无")
            ..(plate and ("，禁用="..show(NS.Read(member(plate,"IsForbidden"),plate))
                .."，可见="..show(NS.Read(member(plate,"IsVisible"),plate))
                .."，声明单位="..show(declared).."("..show(source)..")") or ""))
    end
    local plates=NS.Read(C_NamePlate and C_NamePlate.GetNamePlates)
    if NS.Public(plates) and type(plates)=="table" then
        local same=0
        for _,plate in ipairs(plates) do
            local declared=anyDeclaredUnit(plate)
            if guid and declared and publicGUID(declared)==guid then same=same+1 end
        end
        add("屏幕姓名板 "..#plates.." 个；其中声明单位就是此人："..same)
    end
    local plate,via=findWorldPlate(unit,guid,function() return tokens end,false)
    add("查找结果："..(plate and ("找到，经 "..show(via)) or "未找到"))
    return lines
end

-- The focus indicator is independent of the hover chevrons. Current targets
-- have no world marker. Native nameplates remain read-only anchor sources.
local worldIndicators={}
NS.WorldIndicators=worldIndicators
local WHITE="Interface\\Buttons\\WHITE8X8"

local function coloredStrip(parent,x,y,width,height,rotation,color)
    local shadow=parent:CreateTexture(nil,"ARTWORK")
    shadow:SetTexture(WHITE);shadow:SetSize(width+2,height+2)
    shadow:SetPoint("CENTER",x,y);shadow:SetRotation(rotation or 0)
    shadow:SetVertexColor(.015,.01,.01,.95)
    local strip=parent:CreateTexture(nil,"OVERLAY")
    strip:SetTexture(WHITE);strip:SetSize(width,height)
    strip:SetPoint("CENTER",x,y);strip:SetRotation(rotation or 0)
    strip:SetVertexColor(color[1],color[2],color[3],1)
    return strip
end

local function makeFocusIndicator()
    if worldIndicators.focus then return worldIndicators.focus end
    local frame=CreateFrame("Frame","MyForeverTargetsFocusIndicator",UIParent)
    frame:SetSize(56,56);frame:SetScale(.75);applyLayer(frame,{level=60});frame:EnableMouse(false)
    frame.kind="focus"
    frame.body=CreateFrame("Frame",nil,frame)
    frame.body:SetSize(44,44);frame.body:SetPoint("CENTER",0,5);frame.body:EnableMouse(false)
    local color={1,.75,.12}
    for _,point in ipairs({{-6,6,math.pi/4},{6,6,-math.pi/4},
        {-6,-6,-math.pi/4},{6,-6,math.pi/4}}) do
        coloredStrip(frame.body,point[1],point[2],17,3,point[3],color)
    end
    for _,sign in ipairs({-1,1}) do
        coloredStrip(frame.body,sign*20,0,3,24,0,color)
        coloredStrip(frame.body,sign*17.5,11,7,3,0,color)
        coloredStrip(frame.body,sign*17.5,-11,7,3,0,color)
    end
    frame.label=frame:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    local font=frame.label:GetFont()
    if font then frame.label:SetFont(font,10,"OUTLINE") end
    frame.label:SetPoint("BOTTOM",0,-1);frame.label:SetSize(42,10)
    frame.label:SetTextColor(color[1],color[2],color[3],1)
    frame.label:SetText("焦点")
    frame:Hide();worldIndicators.focus=frame
    return frame
end

local function hideWorldIndicator(frame)
    if not frame then return end
    frame:Hide()
    frame.guid,frame.plate,frame.plateUnit=nil,nil,nil
end

function NS.HideWorldIndicators()
    for _,frame in pairs(worldIndicators) do hideWorldIndicator(frame) end
end

function NS.UpdateWorldIndicators()
    if not NS.DB or NS.DB.shown~=true then NS.HideWorldIndicators();return end
    local now=NS.Read(GetTime)
    if not NS.Number(now) then now=0 end
    local cachedTokens
    local function tokens()
        if not cachedTokens then cachedTokens=collectNameplateTokens(true) end
        return cachedTokens
    end
    local expected=NS.Read(UnitExists,"focus")==true and publicGUID("focus") or nil
    if not expected then hideWorldIndicator(worldIndicators.focus);return end
    local plate,token=findWorldPlate("focus",expected,tokens,true)
    if not plate or publicGUID("focus")~=expected then hideWorldIndicator(worldIndicators.focus);return end
    local hovered=indicator and NS.Read(indicator.IsShown,indicator)==true and hoverGUID or nil
    local frame=makeFocusIndicator()
    local x=hovered==expected and 52 or 0
    local ok=pcall(function()
        if NS.Read(UnitExists,"focus")~=true or publicGUID("focus")~=expected
            or not plateMatches(plate,token,expected,true) then
            hideWorldIndicator(frame);return
        end
        frame:ClearAllPoints();frame:SetPoint("BOTTOM",plate,"TOP",x,10)
        local breath=(1+math.sin(now*2.2))*.5
        frame.body:SetAlpha(.72+.28*breath);frame.body:SetScale(.98+.04*breath)
        frame.guid,frame.plate,frame.plateUnit=expected,plate,token
        frame:Show()
    end)
    if not ok then hideWorldIndicator(frame) end
end
