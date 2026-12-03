local _, NS = ...
local groups={{"nameplateShowFriendlyPlayers","nameplateShowFriends"},{"nameplateShowEnemies"},{"nameplateShowAll"}}
local allowed={nameplateShowFriendlyPlayers=true,nameplateShowFriends=true,nameplateShowEnemies=true,nameplateShowAll=true}
local function getter() return C_CVar and C_CVar.GetCVar or GetCVar end
local function setter() return C_CVar and C_CVar.SetCVar or SetCVar end
local function settingNames()
    local names={}
    for _,group in ipairs(groups) do
        for _,name in ipairs(group) do
            local value=NS.Read(getter(),name)
            if value=="0" or value=="1" then names[#names+1]=name;break end
        end
    end
    return names
end

function NS.DetectionStatus()
    local names=settingNames()
    if #names<3 then return false,"客户端姓名板开关不可用",false end
    for _,name in ipairs(names) do
        if NS.Read(getter(),name)~="1" then return false,"附近识别需要开启友方玩家与敌方姓名板",true end
    end
    return true,"附近识别已开启",true
end

function NS.SetDetectionEnabled(enabled,quiet)
    enabled=enabled==true
    if NS.InCombat() then
        NS.PendingDetection=enabled
        if not quiet then (NS.Notify or NS.Print)("附近识别设置将在脱战后应用。","附近识别：脱战后应用","pending") end
        return false
    end
    NS.DB.detectionRequested=enabled
    NS.DB.nameplateBackup=NS.DB.nameplateBackup or {}
    local backup=NS.DB.nameplateBackup
    if enabled then
        local names=settingNames()
        if #names<3 or type(setter())~="function" then
            if not quiet then NS.Print("客户端姓名板开关不可用，附近列表仅能显示已提供的单位。") end
            return false
        end
        local changed={}
        for _,name in ipairs(names) do
            local previous=NS.Read(getter(),name)
            if previous~="1" then
                changed[name]=previous
                if backup[name]==nil then backup[name]=previous end
                NS.Read(setter(),name,"1")
                if NS.Read(getter(),name)~="1" then
                    local rolledBack=true
                    for key,value in pairs(changed) do
                        NS.Read(setter(),key,value)
                        if NS.Read(getter(),key)==value then
                            if backup[key]==value then backup[key]=nil end
                        else rolledBack=false end
                    end
                    if not quiet then NS.Print(rolledBack and "姓名板设置未生效，已恢复本次修改。" or "姓名板设置未生效，未恢复的原设置已保留备份，可关闭附近识别重试。") end
                    return false
                end
            end
        end
        for name,value in pairs(changed) do if backup[name]==nil then backup[name]=value end end
    else
        local failed=false
        for name,value in pairs(backup) do
            if allowed[name] then
                local current=NS.Read(getter(),name)
                if current=="1" then
                    NS.Read(setter(),name,value)
                    if NS.Read(getter(),name)~=value then failed=true else backup[name]=nil end
                elseif current=="0" then backup[name]=nil
                else failed=true end
            else backup[name]=nil end
        end
        if failed then
            if not quiet then NS.Print("姓名板原设置未完全恢复，已保留备份，可再次关闭附近识别重试。") end
            return false
        end
    end
    if not quiet then NS.Print(enabled and "已开启附近识别所需的玩家和敌方姓名板，原设置已保存。" or "已恢复原姓名板设置。") end
    if NS.RequestRefresh then NS.RequestRefresh() end
    return true
end

local function publicGUID(unit)
    local guid=NS.Read(UnitGUID,unit)
    return type(guid)=="string" and guid~="" and guid or nil
end

local function declaredPlateToken(plate)
    local ok,forbiddenFn=pcall(function() return plate.IsForbidden end)
    if not ok or not NS.Public(forbiddenFn) then return false,nil end
    if forbiddenFn~=nil then
        if type(forbiddenFn)~="function" then return false,nil end
        local fok,forbidden=pcall(forbiddenFn,plate)
        if not fok or not NS.Public(forbidden) or forbidden~=false then return false,nil end
    end
    local found
    for _,field in ipairs({"namePlateUnitToken","unitToken"}) do
        local tok,value=pcall(function() return plate[field] end)
        if not tok or not NS.Public(value) then return false,nil end
        if value~=nil then
            if not NS.ValidToken(value) then return false,nil end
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
            if not NS.ValidToken(value) then return false,nil end
            if found and found~=value then return false,nil end
            found=value
        end
    end
    return true,found
end

local function validPlate(plate,guid,verifiedToken)
    if not NS.Public(plate) or (type(plate)~="table" and type(plate)~="userdata") then return nil end
    local ok,declared=declaredPlateToken(plate)
    if not ok then return nil end
    if declared~=nil then
        return publicGUID(declared)==guid and plate or nil
    end
    if verifiedToken and NS.ValidToken(verifiedToken)
        and publicGUID(verifiedToken)==guid
        and NS.Read(C_NamePlate and C_NamePlate.GetNamePlateForUnit,verifiedToken)==plate then
        return plate
    end
end

local function candidatePlateTokens()
    local tokens,seen={},{}
    local function add(token)
        if NS.ValidToken(token) and token:match("^nameplate%d+$") and not seen[token] then
            seen[token]=true;tokens[#tokens+1]=token
        end
    end
    local exposed=NS.Read(NS.NameplateTokens)
    if type(exposed)=="table" then
        for _,token in ipairs(exposed) do add(token) end
    end
    if type(NS.Nameplates)=="table" then
        for token in pairs(NS.Nameplates) do add(token) end
    end
    for i=1,40 do
        local token="nameplate"..i
        if publicGUID(token)~=nil or NS.Read(UnitExists,token)==true then add(token) end
    end
    return tokens
end

function NS.FindUnitNameplate(unit)
    if not NS.ValidToken(unit) then return nil end
    local guid=publicGUID(unit)
    if not guid then return nil end
    local getForUnit=C_NamePlate and C_NamePlate.GetNamePlateForUnit
    local direct=NS.Read(getForUnit,unit)
    local plate=validPlate(direct,guid,unit)
    if plate and publicGUID(unit)==guid then return plate end
    if unit~="player" and publicGUID("player")==guid then
        plate=validPlate(NS.Read(getForUnit,"player"),guid,"player")
        if plate and publicGUID(unit)==guid then return plate end
    end
    for _,token in ipairs(candidatePlateTokens()) do
        if publicGUID(token)==guid then
            plate=validPlate(NS.Read(getForUnit,token),guid,token)
            if plate and publicGUID(unit)==guid then return plate end
        end
    end
    local plates=NS.Read(C_NamePlate and C_NamePlate.GetNamePlates)
    if type(plates)=="table" then
        for _,candidate in ipairs(plates) do
            plate=validPlate(candidate,guid)
            if plate and publicGUID(unit)==guid then return plate end
        end
    end
end
