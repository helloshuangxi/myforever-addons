local addonName, NS = ...
local initialized, ready, dirty=false,false,true
local visualTick, rosterTick, probeTick=0,0,0
local worldActive=true
NS.Bindings={}
NS.Totals={friendly=0,enemy=0}
local settingValues={friendlyTab={raid=true,party=true,nearby=true},
    nearbyLimit={[5]=true,[10]=true,[20]=true},enemyLimit={[5]=true,[10]=true,[20]=true},
    raidLimit={[20]=true,[40]=true},raidSort={group=true,role=true,roster=true},
    lowHealthThreshold={[0.25]=true,[0.35]=true,[0.50]=true}}

local function releaseNativeHit()
    local scaleProbe=NS.NativeScaleProbe
    if scaleProbe and type(scaleProbe.Stop)=="function" and scaleProbe.Stop("layout_or_binding_change")~=true then return false end
    local module=NS.EnemyNativeHover
    return not module or type(module.Disable)~="function" or module.Disable()
end

local function sameBinding(previous,tokens,side,limit,mode)
    if not previous or previous.limit~=limit or previous.mode~=mode or #previous.tokens~=#tokens then return false end
    for i,unit in ipairs(tokens) do
        local data=NS.ReadUnit(unit,side)
        if previous.tokens[i]~=unit or not data or previous.guids[i]~=data.guid
            or (previous.targetNames or {})[i]~=data.targetName then return false end
    end
    return true
end

local function holdHoveredSide(previous,side,limit,mode)
    local actions=NS.InstanceActions
    if side=="enemy" and previous and previous.limit==limit and previous.mode==mode
        and actions and type(actions.Enabled)=="function" and NS.Read(actions.Enabled)==true then
        -- The opt-in layer owns fixed native addresses. Do not prepare an
        -- unrelated production action beneath it while the roster changes.
        return true
    end
    local scaleProbe=NS.NativeScaleProbe
    local scaleStatus=scaleProbe and type(scaleProbe.Status)=="function" and NS.Read(scaleProbe.Status)
    if side=="enemy" and previous and previous.limit==limit and previous.mode==mode
        and type(scaleStatus)=="table" and scaleStatus.active==true then return true end
    local cycle=NS.FocusCycle
    if cycle and type(cycle.HoldRoster)=="function" and cycle.HoldRoster(side,limit)==true then return true end
    local row=NS.HoveredEnemyTarget and NS.HoveredEnemyTarget.owner or NS.HoveredTile
    if not previous or previous.limit~=limit or previous.mode~=mode or not row or row.side~=side then return false end
    local current=NS.ReadUnit(row.unit,side)
    return current~=nil and current.guid==row.expectedGUID
end

local function enemyDiagnosticsEnabled()
    local d=NS.Diagnostics
    return d and type(d.Enabled)=="function" and NS.Read(d.Enabled)==true
        and type(d.EnemyRosterSnapshot)=="function"
end

local function restrictedEnemyTokens()
    if not worldActive or type(NS.RestrictedEnemyTokens)~="function" then return {} end
    local tokens=NS.Read(NS.RestrictedEnemyTokens)
    return NS.Public(tokens) and type(tokens)=="table" and tokens or {}
end

local function recordEnemyRoster(summary,combat,restrictedTokens)
    if not summary or not enemyDiagnosticsEnabled() then return end
    -- Observation errors must not affect the display or any prepared action.
    pcall(function()
        local section=NS.UI and NS.UI.enemy
        local limit=section and section.limit or NS.DB.enemyLimit
        summary.limit=limit
        summary.rosterMode=combat and "combat_display" or "bound"
        summary.displayed,summary.actionable=0,0
        for i,row in ipairs(section and section.tiles or {}) do
            if i>limit or i>20 then break end
            local data=row.data
            if NS.Public(data) and type(data)=="table" and NS.Public(data.guid)
                and type(data.guid)=="string" and data.guid~="" then
                summary.displayed=summary.displayed+1
                local identityReady=data.guid==row.expectedGUID
                    and NS.Read(UnitGUID,row.unit)==row.expectedGUID
                    and (not combat or row.displayActionReady==true)
                local shield=row.shield
                if identityReady and shield and NS.Read(shield.IsShown,shield)==false then
                    summary.actionable=summary.actionable+1
                end
            end
        end
        -- RefreshTiles owns the actual rendered/shielded counts. Do not turn
        -- discovered tokens into a claim that a visible cell was produced.
        local displayed=section and section.validCount
        local actionable=section and section.actionableCount
        if NS.Number(displayed) and displayed>=0 and displayed<=limit and displayed%1==0 then
            summary.displayed=displayed
        end
        if NS.Number(actionable) and actionable>=0 and actionable<=summary.displayed and actionable%1==0 then
            summary.actionable=actionable
        end
        summary.restrictedTokens=type(restrictedTokens)=="table" and #restrictedTokens or 0
        local restricted=section and section.restrictedCount
        local nameErrors=section and section.nameRenderErrors
        summary.restrictedDisplayed=NS.Number(restricted) and restricted>=0 and restricted<=summary.displayed
            and restricted%1==0 and restricted or 0
        summary.nameRenderErrors=NS.Number(nameErrors) and nameErrors>=0 and nameErrors<=limit
            and nameErrors%1==0 and nameErrors or 0
        NS.Diagnostics.EnemyRosterSnapshot(summary)
    end)
end

function NS.RequestRefresh()
    dirty=true
    if not ready then return end
    local combat=NS.InCombat()
    local diagnostics=enemyDiagnosticsEnabled()
    if combat then
        -- Discover fresh enemies during a pull without rewriting any secure
        -- unit, GUID, action or layout. New identities are display-only until
        -- the existing out-of-combat binding pass can prepare their actions.
        local tokens,total,summary=NS.Collect("enemy","enemy",20,diagnostics)
        NS.Totals.enemy=total
        local restricted=restrictedEnemyTokens()
        NS.Totals.enemyRestricted=#restricted
        local section=NS.UI and NS.UI.enemy
        if section and NS.EnemyDisplay then
            NS.EnemyDisplay.Update(tokens,section.limit,section.tiles,restricted)
        end
        if NS.RefreshTiles then NS.RefreshTiles() end
        recordEnemyRoster(summary,true,restricted)
        return
    end
    if NS.EnemyDisplay then NS.EnemyDisplay.Reset() end
    local friendlyLimit=NS.DB.friendlyTab=="raid" and (NS.DB.raidLimit==40 and 40 or 20)
        or NS.DB.friendlyTab=="party" and 5 or NS.DB.nearbyLimit
    local enemySummary,enemyTokens
    for _,side in ipairs({"friendly","enemy"}) do
        local limit=side=="friendly" and friendlyLimit or NS.DB.enemyLimit
        local mode=side=="friendly" and NS.DB.friendlyTab or "enemy"
        local tokens,total,summary=NS.Collect(side,mode,limit,side=="enemy" and diagnostics)
        if side=="enemy" then enemySummary,enemyTokens=summary,tokens end
        NS.Totals[side]=total
        if not sameBinding(NS.Bindings[side],tokens,side,limit,mode) and not holdHoveredSide(NS.Bindings[side],side,limit,mode) then
            -- A live native hit area must be released before reusing its cell.
            if side=="enemy" and not releaseNativeHit() then return end
            local guids,targetNames={},{}
            for i,unit in ipairs(tokens) do
                local data=NS.ReadUnit(unit,side);guids[i]=data and data.guid;targetNames[i]=data and data.targetName
            end
            NS.Bindings[side]={tokens=tokens,guids=guids,targetNames=targetNames,limit=limit,mode=mode}
            NS.BindTiles(side,tokens,limit)
        end
    end
    if NS.RefreshControls then NS.RefreshControls() end
    -- Anonymous native display addresses never enter BindTiles or the prepared
    -- action roster. Outside combat they only fill remaining visual cells.
    local restricted=restrictedEnemyTokens()
    NS.Totals.enemyRestricted=#restricted
    local enemySection=NS.UI and NS.UI.enemy
    if #restricted>0 and enemySection and NS.EnemyDisplay then
        NS.EnemyDisplay.Update(enemyTokens or {},enemySection.limit,enemySection.tiles,restricted)
    end
    if NS.RefreshTiles then NS.RefreshTiles() end
    recordEnemyRoster(enemySummary,false,restricted)
    dirty=false
end

local function applyVisualSettings()
    if not NS.UI then return end
    local becameShown=false
    for _,side in ipairs({"friendly","enemy"}) do
        local frame=NS.UI[side] and NS.UI[side].frame
        if frame then
            frame:SetScale(NS.DB.scale)
            if NS.IsPanelShown(side) then
                becameShown=not frame:IsShown() or becameShown
                frame:Show()
            else
                frame:Hide()
                if side=="friendly" and NS.RaidTools and type(NS.RaidTools.HideDrawer)=="function" then
                    NS.RaidTools.HideDrawer()
                end
                if side=="friendly" and NS.SocialMenu and type(NS.SocialMenu.Close)=="function" then
                    NS.SocialMenu.Close()
                end
                if NS.HoveredTile and NS.HoveredTile.side==side then
                    NS.HoveredTile=nil
                    if NS.HideHover then NS.HideHover() end
                end
                local hoveredTarget=NS.HoveredEnemyTarget
                if hoveredTarget and hoveredTarget.owner and hoveredTarget.owner.side==side
                    and NS.EnemyTargetHover then NS.EnemyTargetHover.Clear() end
            end
        end
    end
    if not NS.DB.shown then
        if NS.HideHover then NS.HideHover() end
        if NS.HideWorldIndicators then NS.HideWorldIndicators() end
        if NS.EnemyTargetHover then NS.EnemyTargetHover.Clear() end
    elseif worldActive and NS.UpdateWorldIndicators then
        NS.UpdateWorldIndicators()
    end
    if becameShown and not NS.InCombat() and NS.CombatCast
        and type(NS.CombatCast.RefreshAll)=="function" then NS.CombatCast.RefreshAll() end
    if NS.RefreshLauncher then NS.RefreshLauncher() end
end

local function saveSettings(values)
    for key,value in pairs(values) do NS.DB[key]=value end
    if values.shown~=nil then
        NS.DB.friendlyShown,NS.DB.enemyShown=values.shown,values.shown
    end
    NS.DB.shown=NS.DB.friendlyShown~=false or NS.DB.enemyShown~=false
end

local function requestedPanelShown(side)
    local pending=NS.PendingSettings
    if pending and pending[side.."Shown"]~=nil then return pending[side.."Shown"] end
    return NS.IsPanelShown(side)
end

local function leaveHiddenCast(values)
    local cast=NS.NearbyCast
    if not cast then return end
    if values.legacyNameBridgeEnabled~=nil or values.shown==false then cast.Leave();return end
    local row=cast.row
    local side=row and (row.owner and row.owner.side or row.side)
    if (side=="friendly" or side=="enemy") and values[side.."Shown"]==false then cast.Leave(row) end
end

local function clearSupersededSetting(key)
    local pending=NS.PendingSettings
    if not pending then return end
    if key=="shown" then pending.friendlyShown,pending.enemyShown=nil,nil
    else pending[key]=nil end
    if next(pending)==nil then NS.PendingSettings=nil end
end

function NS.ApplySetting(key,value)
    if settingValues[key] then
        if not settingValues[key][value] then return false end
    elseif key=="scale" then
        if not NS.Number(value) then return false end
        value=math.max(.7,math.min(1.4,value))
    elseif key=="shown" or key=="friendlyShown" or key=="enemyShown"
        or key=="locked" or key=="legacyNameBridgeEnabled"
        or key=="autoSwitchGroup" or key=="rangeFade"
        or key=="alertsEnabled" or key=="lowHealthAlert" or key=="otAlert"
        or key=="dispelAlert" or key=="buffFadeAlert" then value=value==true
    else return false end
    if not NS.InCombat() and NS.InstanceActions and NS.Read(NS.InstanceActions.Enabled)==true then
        NS.InstanceActions.Off()
    end
    if NS.InCombat() then
        NS.PendingSettings=NS.PendingSettings or {}
        if key=="shown" then
            NS.PendingSettings.friendlyShown,NS.PendingSettings.enemyShown=value,value
        else NS.PendingSettings[key]=value end
        if NS.RefreshLauncher then NS.RefreshLauncher() end
        NS.Notify("已记住设置，脱战后应用；战斗中名单与位置保持固定。","已记住，脱战后应用","pending")
        return false
    end
    if not releaseNativeHit() then
        NS.Print("原生命中区仍在恢复，暂缓改变面板；/mytargets native off 可重试。")
        return false
    end
    clearSupersededSetting(key)
    saveSettings({[key]=value})
    leaveHiddenCast({[key]=value})
    if NS.CloseMarkMenu then NS.CloseMarkMenu() end
    applyVisualSettings()
    NS.RequestRefresh()
    if NS.RaidTools and type(NS.RaidTools.RefreshDrawer)=="function" then NS.RaidTools.RefreshDrawer() end
    if key=="legacyNameBridgeEnabled" and NS.NearbyCast and NS.NearbyCast.Reconcile then
        NS.NearbyCast.Reconcile()
    end
    return true
end

function NS.SetShown(value)
    if value==nil then value=not (requestedPanelShown("friendly") or requestedPanelShown("enemy")) end
    return NS.ApplySetting("shown",value)
end
function NS.SetPanelShown(side,value)
    if side~="friendly" and side~="enemy" then return false end
    if value==nil then value=not requestedPanelShown(side) end
    return NS.ApplySetting(side.."Shown",value)
end
function NS.SetLocked(value) return NS.ApplySetting("locked",value) end
function NS.SetScale(value) return NS.ApplySetting("scale",value) end

local function resetPositions()
    local defaults=NS.NormalizeDB(nil)
    for _,side in ipairs({"friendly","enemy"}) do
        local key=side.."Position"
        NS.DB[key]=defaults[key]
        local frame=NS.UI and NS.UI[side] and NS.UI[side].frame
        if frame then
            local p=NS.DB[key]
            frame:ClearAllPoints();frame:SetPoint(p.point,UIParent,p.relativePoint,p.x,p.y)
        end
    end
    if NS.ResetLauncherPosition then NS.ResetLauncherPosition() end
end

local function macroHelp()
    NS.Print("使用你原来的鼠标指向宏及按键，例如：/cast [@mouseover,nodead,harm] 恐惧术; 恐惧术;")
    NS.Print("先匹配存活敌方鼠标单位，否则走原宏后续分支；已有宏保持原内容及原按键。")
    if NS.LegacyNameBridge==true then
        NS.Print("普通技能使用已授权的临时选目标兼容方式；已有宏不接入该方式。/mytargets legacycast on 或 off")
    end
    if type(NS.NativeMouseoverStatus)=="function" then
        local _,status=NS.NativeMouseoverStatus()
        NS.Print(status)
    end
end

local function nativeProbe(argument)
    local scaleProbe=NS.NativeScaleProbe
    local scaleStatus=scaleProbe and type(scaleProbe.Status)=="function" and NS.Read(scaleProbe.Status)
    if (argument=="on" or argument=="trial") and type(scaleStatus)=="table"
        and (scaleStatus.active or scaleStatus.restoring) then
        NS.Print("缩放探针尚未恢复，请先 /mytargets platescale stop。");return
    end
    local module=NS.EnemyNativeHover
    if not module then NS.Print("原生姓名板映射模块尚未加载，请 /reload。");return end
    local trial=NS.EnemyNativeTrial
    if argument=="trial" or argument=="trialstatus" then
        if not trial then NS.Print("顶部原生验证模块尚未加载，请 /reload。");return end
        if argument=="trial" and NS.NativeTrialUnavailable then
            NS.Print("此客户端的姓名板尺寸被限制为512×256，顶部映射试验已停用；尚未实现固定敌方格的原生mouseover。")
            return
        end
        if argument=="trial" and not module.Disable() then NS.Print("旧命中映射仍待恢复，暂不启动顶部验证。");return end
        module=trial
    end
    if argument=="on" and trial and not trial.Disable() then NS.Print("顶部验证仍待恢复，暂不启用另一映射。");return end
    if argument=="on" or argument=="trial" then
        local row=NS.HoveredTile
        if not row or row.side~="enemy" or not NS.ValidToken(row.unit) or not row.unit:match("^nameplate%d+$") then
            row=nil
            local tiles=NS.UI and NS.UI.enemy and NS.UI.enemy.tiles or {}
            for _,candidate in ipairs(tiles) do
                if candidate.expectedGUID and NS.ValidToken(candidate.unit) and candidate.unit:match("^nameplate%d+$") then row=candidate;break end
            end
        end
        local ok,reason=module.Enable(row)
        NS.Print(ok and (argument=="trial" and "顶部临时方块已准备。只需悬停，不用点击或施法；绿色表示真正鼠标GUID匹配。" or "已设置单格原生命中区候选。只需悬停此敌方格，不用施法；设置成功不等于鼠标身份已匹配。") or
            "原生命中区未启用："..NS.Text(reason))
    elseif argument=="off" then
        local trialRestored=not trial or trial.Disable()
        local restored=module.Disable() and trialRestored
        NS.Print(restored and "单格原生命中区已恢复。" or "原生命中区仍待恢复，脱战后重试。")
        if restored and (NS.PendingSettings or NS.PendingReset) and type(NS.HandleEvent)=="function" then
            NS.HandleEvent("PLAYER_REGEN_ENABLED")
        end
    end
    local status=module.Status()
    if type(status)=="table" then
        NS.Print("原生映射："..NS.Text(status.reason).."；单位="..NS.Text(status.unit)..
            "；真实鼠标身份="..(NS.Public(status.matches) and status.matches==true and "匹配" or "尚未匹配")..
            "。/mytargets native on / off / status")
    end
end

-- Explicit @mouseover macros do not need the global mouseover-cast option.
-- Undo only changes recorded as owned by older addon versions. The restoration
-- retains its backup when another binding profile or a failed save remains.
local function restoreLegacyMouseover()
    NS.PendingMouseover=nil
    NS.DB.mouseoverRequested=false
    if NS.DB.mouseoverBackup then NS.SetMouseoverEnabled(false,true) end
    NS.MouseoverApplied=true
end

function NS.HandleCommand(message)
    local command,argument=NS.Text(message):match("^%s*(%S*)%s*(.-)%s*$")
    command=command:lower()
    if command=="unitmatch" then
        if NS.UnitMatchProbe and type(NS.UnitMatchProbe.Command)=="function" then NS.UnitMatchProbe.Command(argument)
        else NS.Print("单位匹配测试未加载，请 /reload。");end
        return
    end
    if command=="instanceactions" then
        if NS.InstanceActions and type(NS.InstanceActions.Command)=="function" then NS.InstanceActions.Command(argument)
        else NS.Print("原生操作试验未加载，请 /reload。");end
        return
    end
    if command=="platescale" then
        if NS.NativeScaleProbe and type(NS.NativeScaleProbe.Command)=="function" then NS.NativeScaleProbe.Command(argument)
        else NS.Print("缩放诊断模块未加载，请 /reload 后重试。") end
        return
    end
    if command=="focuscycle" then
        if NS.FocusCycle and type(NS.FocusCycle.Command)=="function" then NS.FocusCycle.Command(argument)
        else NS.Print("焦点查找模块未加载，请 /reload 后重试。") end
        return
    end
    if command=="focusprobe" then
        local scaleProbe=NS.NativeScaleProbe
        local scaleStatus=scaleProbe and type(scaleProbe.Status)=="function" and NS.Read(scaleProbe.Status)
        if type(scaleStatus)=="table" and (scaleStatus.active or scaleStatus.restoring) then
            NS.Print("缩放探针尚未恢复，请先 /mytargets platescale stop。");return
        end
        if NS.FocusAPIProbe and type(NS.FocusAPIProbe.Command)=="function" then NS.FocusAPIProbe.Command(argument)
        else NS.Print("测试模块未加载，请 /reload；若仍提示此消息，请保留游戏错误供排查。") end
        return
    end
    if command=="legacycast" or command=="friendlycast" then
        if argument=="on" or argument=="off" then
            NS.ApplySetting("legacyNameBridgeEnabled",argument=="on")
        end
        NS.Print("普通技能悬停兼容："..(NS.DB.legacyNameBridgeEnabled and "开启" or "关闭")..
            "；脱战时临时选中悬停单位、施法并恢复原目标；战斗中固定单位格直接施法。/mytargets legacycast on 或 off；/mytargets combatcast 查看战斗准备。")
        return
    end
    if command=="combatcast" then
        local module=NS.CombatHover
        local status=module and NS.Read(module.Status)
        if type(status)~="table" then NS.Print("战斗悬停模块未加载，请 /reload。");return end
        NS.Print("战斗悬停施法："..(status.enabled and "开启" or "关闭")..
            "；友方 "..tostring(status.friendlySpells).." 个技能/"..tostring(status.friendlyKeys).." 个键，"..
            "敌方 "..tostring(status.enemySpells).." 个技能/"..tostring(status.enemyKeys).." 个键。"..
            "固定单位格（自己、小队、团队、宠物、目标、焦点、首领、竞技场）可在战斗中直接施法，待游戏验收；敌方战前唯一名称桥沿用，附近新出现或同名格不接管。技能或键位改动后脱战自动重读。")
        return
    end
    if command=="debug" then
        if NS.NativeMacroOnly then
            macroHelp()
            return
        end
        if argument=="enemyunit" and NS.NearbyCast then
            if NS.InCombat() then NS.Print("敌方单位诊断请在脱战后执行。");return end
            local row=NS.HoveredTile
            if not row or row.side~="enemy" then row=NS.UI and NS.UI.enemy and NS.UI.enemy.tiles[1] end
            local data=row and row.unit and NS.ReadUnit(row.unit,"enemy")
            if NS.PreserveCastTarget then
                local eligible=data and not data.player and NS.Public(data.guid) and type(data.guid)=="string"
                    and data.guid~="" and data.guid==row.expectedGUID
                NS.Print("敌方 GUID直施尝试="..(eligible and "身份已读，待验证" or "此单位未接入")..
                    "；Z绑定="..NS.Text(NS.Read(GetBindingAction,"Z",true))..
                    "；悬停接管键="..tostring(NS.NearbyCast.count or 0).."；当前目标保持。这不是施法成功记录。")
                return
            end
            local eligible=data and (data.player or NS.NearbyCast.KnownUniqueNPC(data))
            NS.Print("敌方单位兼容="..(eligible and "可用" or "未确认唯一")..
                "；Z绑定="..NS.Text(NS.Read(GetBindingAction,"Z",true))..
                "；悬停接管键="..tostring(NS.NearbyCast.count or 0).."。这不是施法成功记录。")
            return
        end
        if argument=="enemy" and NS.NearbyCast then
            if NS.InCombat() then NS.Print("敌方按键诊断请在脱战后执行。");return end
            local entries=NS.NearbyCast.DiscoverActions("enemy")
            local keyCount,wKind=0,"未接管"
            for _,entry in ipairs(entries) do
                for _,key in ipairs(entry.keys) do
                    if not NS.PreserveCastTarget or entry.actionKind=="spell" then keyCount=keyCount+1 end
                    if key=="W" then
                        wKind=entry.actionKind=="macro" and (NS.PreserveCastTarget and "原宏保持，未接入" or "保留原宏分支") or "普通技能"
                    end
                end
            end
            if NS.PreserveCastTarget then
                NS.Print("敌方 GUID直施尝试："..keyCount.."个普通技能键；W="..wKind..
                    "；不切换当前目标。准备状态不代表施法成功，仍待游戏验证。")
                return
            end
            NS.Print("敌方非战斗兼容："..keyCount.."个可用技能键；W="..wKind.."。尚不代表实际施法成功。")
            return
        end
        local row=NS.UI and NS.UI.friendly and NS.UI.friendly.tiles[1]
        if row then
            NS.Print("点击诊断 native="..tostring(row.nativeClick==SecureActionButton_OnClick).." inherited="..tostring(row.nativeHandlerWasPresent)..
                " unit="..tostring(row:GetAttribute("unit")).." type="..tostring(row:GetAttribute("*type1")))
        end
    elseif command=="help" then
        if NS.NativeMacroOnly then
            NS.Print("/mytargets 显隐；raid 团队；party 小队；nearby 5/10/20；enemy 5/10/20；legacycast on/off 普通技能兼容；combatcast 战斗悬停状态；macro 原生宏说明；plates on/off 附近识别与原设置恢复；scale 0.7–1.4；lock/unlock；reset；log start/stop/status/mark。")
            return
        end
        local guidHelp=NS.PreserveCastTarget and "guid 查看GUID直施尝试说明。悬停正常敌方方块后按普通技能键，当前目标保持。" or
            "guid 打开两只同名怪的 GUID 隔离测试。悬停后按原技能键，左键选中，右键设焦点，Ctrl+右键标记。"
        NS.Print("/mytargets 显隐；raid 团队；party 小队；nearby 附近；enemy 5/10/20；nearby 5/10/20；hover on/off 悬停施法；plates on/off 附近识别与原设置恢复；scale 0.7–1.4；lock/unlock；reset；log start/stop/status/mark；"..guidHelp)
    elseif command=="guid" then
        if NS.NativeMacroOnly then
            NS.Print("GUID施法与旧实验已停用。")
            macroHelp()
        elseif NS.PreserveCastTarget then
            if NS.GUIDProbe and type(NS.GUIDProbe.Stop)=="function" then pcall(NS.GUIDProbe.Stop) end
            NS.Print("已停用A/B切目标测试；直接悬停正常敌方方块按普通技能键。GUID施法待验证，当前目标保持。")
        elseif NS.GUIDProbe and type(NS.GUIDProbe.Command)=="function" then NS.GUIDProbe.Command(argument)
        else NS.Print("GUID 测试模块尚未加载，请完整重启游戏。") end
    elseif command=="log" then
        if NS.Diagnostics and type(NS.Diagnostics.Command)=="function" then NS.Diagnostics.Command(argument)
        else NS.Print("日志模块尚未就绪。") end
    elseif command=="raid" or command=="party" or command=="nearby" then
        if command=="nearby" and argument~="" then NS.ApplySetting("nearbyLimit",tonumber(argument)) end
        if command=="raid" and argument~="" then NS.ApplySetting("raidLimit",tonumber(argument)) end
        NS.ApplySetting("friendlyTab",command)
    elseif command=="sort" then
        if argument=="group" or argument=="role" or argument=="roster" then
            NS.ApplySetting("raidSort",argument)
        else
            NS.Print("当前团队排序："..tostring(NS.DB and NS.DB.raidSort or "group").."；/mytargets sort group（小队）| role（职责）| roster（原始）。")
        end
    elseif command=="autotab" then
        if argument=="on" or argument=="off" then
            NS.ApplySetting("autoSwitchGroup",argument=="on")
            NS.Print("进组/进团自动切页已"..(argument=="on" and "开启。" or "关闭。"))
        else
            NS.Print("进组自动切页："..(NS.DB and NS.DB.autoSwitchGroup~=false and "开启" or "关闭").."；/mytargets autotab on 或 off。")
        end
    elseif command=="rangefade" then
        if argument=="on" or argument=="off" then
            NS.ApplySetting("rangeFade",argument=="on")
            NS.Print("友方超距变暗已"..(argument=="on" and "开启。" or "关闭。"))
        else
            NS.Print("友方超距变暗："..(NS.DB and NS.DB.rangeFade~=false and "开启" or "关闭").."；/mytargets rangefade on 或 off。")
        end
    elseif command=="ready" then
        if NS.RaidTools and type(NS.RaidTools.StartReadyCheck)=="function" then NS.RaidTools.StartReadyCheck() end
    elseif command=="pull" then
        if NS.RaidTools and type(NS.RaidTools.StartCountdown)=="function" then
            NS.RaidTools.StartCountdown(tonumber(argument) or 5)
        end
    elseif command=="check" then
        if NS.RaidTools and type(NS.RaidTools.PrintAudit)=="function" then NS.RaidTools.PrintAudit() end
    elseif command=="raidtools" then
        if NS.RaidTools and type(NS.RaidTools.ToggleDrawer)=="function" then
            local anchor=NS.UI and NS.UI.friendly and NS.UI.friendly.raidTools
            NS.RaidTools.ToggleDrawer(anchor)
        end
    elseif command=="alerts" or command=="alert" then
        if NS.Alerts and type(NS.Alerts.Command)=="function" then NS.Alerts.Command(argument)
        else NS.Print("报警动画模块尚未加载，请 /reload。") end
    elseif command=="enemy" then NS.ApplySetting("enemyLimit",tonumber(argument))
    elseif command=="scale" then NS.SetScale(tonumber(argument))
    elseif command=="lock" or command=="unlock" then NS.SetLocked(command=="lock")
    elseif command=="show" then NS.SetShown(true)
    elseif command=="hide" then NS.SetShown(false)
    elseif command=="hover" then
        if NS.LegacyNameBridge==true and NS.NativeMacroOnly==true then
            NS.HandleCommand("legacycast "..argument)
        elseif NS.NativeMacroOnly then macroHelp()
        elseif argument=="on" or argument=="off" then NS.SetMouseoverEnabled(argument=="on")
        else local _,status=NS.MouseoverStatus();NS.Print(status.."；/mytargets hover on 或 off。") end
    elseif command=="macro" then macroHelp()
    elseif command=="native" then nativeProbe(argument)
    elseif command=="arrowcheck" then
        local lines=NS.HoverCheck and NS.HoverCheck() or {"箭头检查不可用，请 /reload。"}
        NS.DB.lastArrowCheck={time=NS.Read(date,"%Y-%m-%d %H:%M:%S"),lines=lines}
        NS.Print("头顶箭头检查（已存档，/reload 后可读取）：")
        for _,line in ipairs(lines) do NS.Print(line) end
    elseif command=="plates" then
        if argument=="on" or argument=="off" then NS.SetDetectionEnabled(argument=="on")
        else local _,status=NS.DetectionStatus();NS.Print(status.."；/mytargets plates on 或 off。") end
    elseif command=="reset" then
        if NS.InCombat() then NS.PendingReset=true;NS.Notify("脱战后重置位置。",nil,"pending")
        elseif not releaseNativeHit() then NS.PendingReset=true;NS.Print("原生命中区恢复后再重置位置。")
        else resetPositions();NS.SetShown(true) end
    elseif command=="" then NS.SetShown()
    else NS.Print("未知命令。输入 /mytargets help 查看用法。") end
end

-- An isolated probe must not accidentally pass through the normal name-based
-- targeting bridge. These changes happen only outside combat; secure combat
-- handlers also read their own protected suspension attribute on every entry.
function NS.SetGUIDProbeSuspended(value)
    if NS.NativeMacroOnly then return false end
    if NS.InCombat() then return false end
    NS.GUIDProbeSuspended=value==true
    if NS.NearbyCast then NS.NearbyCast.Leave() end
    local combatCast=NS.CombatCast
    if combatCast and combatCast.owner then
        combatCast.owner:SetAttribute("guid-probe-suspended",NS.GUIDProbeSuspended)
        ClearOverrideBindings(combatCast.owner)
    end
    if not NS.GUIDProbeSuspended then
        if combatCast and combatCast.RefreshAll then combatCast.RefreshAll()
        elseif NS.NearbyCast and NS.NearbyCast.Reconcile then NS.NearbyCast.Reconcile() end
    end
    return true
end

local function create()
    if ready or not initialized or NS.InCombat() then return end
    NS.CreateUI()
    if NS.CreateLauncher then NS.CreateLauncher() end
    ready=true
    applyVisualSettings()
    NS.RequestRefresh()
end

function NS.HandleEvent(event,unit,arg2,arg3,arg4)
    if event=="ADDON_LOADED" then
        if unit~=addonName or initialized then return end
        MyForeverTargetsDB=NS.Initialize(MyForeverTargetsDB)
        if NS.Diagnostics and type(NS.Diagnostics.Initialize)=="function" then NS.Diagnostics.Initialize() end
        initialized=true
        SLASH_MYFOREVERTARGETS1="/mytargets"
        SLASH_MYFOREVERTARGETS2="/mytarget"
        SlashCmdList.MYFOREVERTARGETS=NS.HandleCommand
        create()
        if NS.NativeMacroOnly then
            NS.DB.mouseoverRequested=false
            if NS.LegacyNameBridge==true then
                NS.Print("目标选择 "..NS.VERSION.." 已加载；全部目标普通技能兼容"..
                    (NS.DB.legacyNameBridgeEnabled and "已开启" or "已关闭").."；脱战临时选人施法，战斗中固定单位格直接施法。")
            else
                NS.Print("目标选择 "..NS.VERSION.." 本机试用版已加载；使用自己的 @mouseover 宏和原按键，/mytargets macro 查看识别状态。")
            end
        else
            NS.Print("目标选择 "..NS.VERSION.." 本机试用版已加载，/mytargets。悬停方块后按技能键；首次开启会保存原生悬停设置。")
        end
        return
    end
    if not initialized then return end
    -- Invalidate frozen probe addresses before the visual roster can advance
    -- their epochs or expose a reused token to any subsequent observer.
    if NS.UnitMatchProbe and type(NS.UnitMatchProbe.OnEvent)=="function" then NS.UnitMatchProbe.OnEvent(event,unit) end
    if NS.InstanceActions and type(NS.InstanceActions.OnEvent)=="function" then NS.InstanceActions.OnEvent(event,unit) end
    if NS.FocusCycle and type(NS.FocusCycle.OnEvent)=="function" then NS.FocusCycle.OnEvent(event,unit) end
    if NS.Auras and type(NS.Auras.OnEvent)=="function" then NS.Auras.OnEvent(event,unit) end
    if NS.RaidTools and type(NS.RaidTools.OnEvent)=="function"
        and (event=="READY_CHECK" or event=="READY_CHECK_CONFIRM" or event=="READY_CHECK_FINISHED"
            or event=="GROUP_ROSTER_UPDATE" or event=="PLAYER_ENTERING_WORLD") then
        NS.RaidTools.OnEvent(event,unit)
    end
    if event=="PLAYER_LEAVING_WORLD" or event=="PLAYER_LOGOUT" then
        worldActive=false
        if NS.HideWorldIndicators then NS.HideWorldIndicators() end
        if NS.Alerts and type(NS.Alerts.OnWorldTransition)=="function" then NS.Alerts.OnWorldTransition() end
    elseif event=="PLAYER_ENTERING_WORLD" then
        worldActive=true
        if NS.Alerts and type(NS.Alerts.OnWorldTransition)=="function" then NS.Alerts.OnWorldTransition() end
    end
    if NS.EnemyDisplay and type(NS.EnemyDisplay.OnEvent)=="function" then
        NS.EnemyDisplay.OnEvent(event,unit)
    end
    if NS.UnitMatchProbe and type(NS.UnitMatchProbe.OnAfterEvent)=="function" then NS.UnitMatchProbe.OnAfterEvent(event,unit) end
    if NS.EnemyNativeHover and type(NS.EnemyNativeHover.OnEvent)=="function" then
        NS.EnemyNativeHover.OnEvent(event,unit)
    end
    if NS.EnemyNativeTrial and type(NS.EnemyNativeTrial.OnEvent)=="function" then
        NS.EnemyNativeTrial.OnEvent(event,unit)
    end
    if (event=="UNIT_TARGET" or event=="NAME_PLATE_UNIT_REMOVED" or event=="PLAYER_TARGET_CHANGED"
        or event=="PLAYER_FOCUS_CHANGED" or event=="UNIT_NAME_UPDATE" or event=="UNIT_FACTION"
        or event=="GROUP_ROSTER_UPDATE") and type(NS.InvalidateMarkMenu)=="function" then
        -- Recheck only the unprotected input shield before the next visual tick.
        NS.InvalidateMarkMenu()
    end
    if event=="QUEST_LOG_UPDATE" or event=="UNIT_QUEST_LOG_CHANGED" or event=="QUEST_ACCEPTED"
        or event=="QUEST_REMOVED" or event=="QUEST_TURNED_IN" or event=="QUEST_WATCH_UPDATE" then
        if NS.InvalidateQuestCache then NS.InvalidateQuestCache() end
        visualTick=.1
        return
    end
    if event=="UNIT_SPELLCAST_SENT" or event=="UNIT_SPELLCAST_SUCCEEDED" then
        if unit=="player" and NS.Alerts and type(NS.Alerts.OnPlayerSpellcast)=="function" then
            if NS.Alerts.OnPlayerSpellcast(event,unit,arg2,arg3,arg4) then
                visualTick=.1
            end
        end
        return
    end
    if event=="UNIT_AURA" or event=="UNIT_HEALTH" or event=="UNIT_MAXHEALTH" or event=="UNIT_FLAGS" or event=="UNIT_CONNECTION" or event=="RAID_TARGET_UPDATE" or event=="UNIT_TARGET"
        or event=="UNIT_POWER_UPDATE" or event=="UNIT_POWER_FREQUENT" or event=="UNIT_MAXPOWER" or event=="UNIT_DISPLAYPOWER"
        or event=="INCOMING_RESURRECT_CHANGED" or event=="UNIT_IN_RANGE_UPDATE"
        or event=="UNIT_THREAT_SITUATION_UPDATE" or event=="UNIT_THREAT_LIST_UPDATE"
        or event=="READY_CHECK" or event=="READY_CHECK_CONFIRM" or event=="READY_CHECK_FINISHED" then
        -- Coalesce high-volume status events into the 10 Hz visual refresh.
        visualTick=.1
        return
    end
    if event=="UPDATE_BINDINGS" and not NS.ChangingMouseover
        and not (NS.NearbyCast and NS.NearbyCast.changing) and not NS.InCombat() then
        if NS.NativeMacroOnly then restoreLegacyMouseover()
        else NS.SetMouseoverEnabled(NS.DB.mouseoverRequested,true) end
    end
    if event=="NAME_PLATE_UNIT_ADDED" and NS.ValidToken(unit) then NS.Nameplates[unit]=true end
    if event=="NAME_PLATE_UNIT_REMOVED" and NS.ValidToken(unit) then NS.Nameplates[unit]=nil end
    if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_REGEN_ENABLED" then
        create()
        if not NS.InCombat() then
            if NS.PendingDetection~=nil then
                local enabled=NS.PendingDetection;NS.PendingDetection=nil;NS.SetDetectionEnabled(enabled,true)
                NS.DetectionApplied=true
            elseif not NS.DetectionApplied then
                NS.SetDetectionEnabled(NS.DB.detectionRequested,true)
                NS.DetectionApplied=true
            end
            local canApplyLayout=not (NS.PendingSettings or NS.PendingReset) or releaseNativeHit()
            if NS.PendingSettings and canApplyLayout then
                local settings=NS.PendingSettings
                saveSettings(NS.PendingSettings)
                NS.PendingSettings=nil
                if NS.CloseMarkMenu then NS.CloseMarkMenu() end
                leaveHiddenCast(settings)
                applyVisualSettings()
                if NS.Notify then NS.Notify("战斗中记住的设置已应用。","设置已应用","success") end
            end
            if NS.PendingReset and canApplyLayout then
                NS.PendingReset=nil;resetPositions();saveSettings({shown=true});applyVisualSettings()
            end
            if NS.NativeMacroOnly then
                restoreLegacyMouseover()
            elseif NS.PendingMouseover~=nil then
                local enabled=NS.PendingMouseover;NS.PendingMouseover=nil;NS.SetMouseoverEnabled(enabled,true)
            elseif not NS.MouseoverApplied then
                NS.SetMouseoverEnabled(NS.DB.mouseoverRequested,true)
                NS.MouseoverApplied=true
            end
        end
    end
    if event=="PLAYER_REGEN_DISABLED" then
        -- Cancel the unprotected drag preview; no protected panel move occurs here.
        if NS.StopDragging then NS.StopDragging() end
        if NS.SocialMenu and type(NS.SocialMenu.Close)=="function" then NS.SocialMenu.Close() end
        if NS.Alerts and type(NS.Alerts.OnCombatChange)=="function" then NS.Alerts.OnCombatChange(true) end
    end
    if event=="PLAYER_REGEN_ENABLED" and NS.Alerts and type(NS.Alerts.OnCombatChange)=="function" then
        NS.Alerts.OnCombatChange(false)
    end
    if ready then
        if NS.RefreshTiles then NS.RefreshTiles() end
        NS.RequestRefresh()
        if worldActive and (event=="PLAYER_TARGET_CHANGED" or event=="PLAYER_FOCUS_CHANGED"
            or event=="NAME_PLATE_UNIT_ADDED" or event=="NAME_PLATE_UNIT_REMOVED"
            or event=="PLAYER_ENTERING_WORLD") and NS.UpdateWorldIndicators then NS.UpdateWorldIndicators() end
        if event=="PLAYER_REGEN_ENABLED" and not NS.InCombat()
            and NS.CombatCast and type(NS.CombatCast.Reconcile)=="function" then NS.CombatCast.Reconcile() end
        if NS.RefreshLauncher and (event=="PLAYER_ENTERING_WORLD" or event=="DISPLAY_SIZE_CHANGED"
            or event=="UI_SCALE_CHANGED") then NS.RefreshLauncher() end
    else dirty=true end
end

local events=CreateFrame("Frame")
NS.EventFrame=events
for _,event in ipairs({"ADDON_LOADED","PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","PLAYER_TARGET_CHANGED",
    "PLAYER_FOCUS_CHANGED","NAME_PLATE_UNIT_ADDED","NAME_PLATE_UNIT_REMOVED","PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED","UNIT_HEALTH","UNIT_MAXHEALTH","UNIT_NAME_UPDATE","UNIT_FACTION",
    "UNIT_POWER_UPDATE","UNIT_POWER_FREQUENT","UNIT_MAXPOWER","UNIT_DISPLAYPOWER",
    "UNIT_CONNECTION","UNIT_FLAGS","UNIT_TARGET","UNIT_AURA","RAID_TARGET_UPDATE","UPDATE_BINDINGS","CVAR_UPDATE",
    "READY_CHECK","READY_CHECK_CONFIRM","READY_CHECK_FINISHED","INCOMING_RESURRECT_CHANGED","UNIT_IN_RANGE_UPDATE",
    "UNIT_THREAT_SITUATION_UPDATE","UNIT_THREAT_LIST_UPDATE",
    "UNIT_SPELLCAST_SENT","UNIT_SPELLCAST_SUCCEEDED",
    "SPELLS_CHANGED","PLAYER_TALENT_UPDATE","PLAYER_SPECIALIZATION_CHANGED","UNIT_PET",
    "QUEST_LOG_UPDATE","UNIT_QUEST_LOG_CHANGED","QUEST_ACCEPTED","QUEST_REMOVED","QUEST_TURNED_IN","QUEST_WATCH_UPDATE",
    "PLAYER_LOGOUT","PLAYER_LEAVING_WORLD","DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED",
    "ADDON_ACTION_BLOCKED","ADDON_ACTION_FORBIDDEN"}) do
    pcall(events.RegisterEvent,events,event)
end
events:SetScript("OnEvent",function(_,event,unit,arg2,arg3,arg4) NS.HandleEvent(event,unit,arg2,arg3,arg4) end)
events:SetScript("OnUpdate",function(_,elapsed)
    if not ready then return end
    if NS.DB.shown and NS.Alerts and type(NS.Alerts.Animate)=="function" then NS.Alerts.Animate(elapsed) end
    if NS.Alerts and type(NS.Alerts.TickLog)=="function" then NS.Alerts.TickLog(elapsed) end
    visualTick,rosterTick,probeTick=visualTick+elapsed,rosterTick+elapsed,probeTick+elapsed
    if visualTick>=.1 then
        local delta=visualTick
        visualTick=0
        if NS.UnitMatchProbe and type(NS.UnitMatchProbe.Tick)=="function" then NS.UnitMatchProbe.Tick(delta) end
        if NS.EnemyNativeHover and type(NS.EnemyNativeHover.Tick)=="function" then NS.EnemyNativeHover.Tick() end
        if NS.EnemyNativeTrial and type(NS.EnemyNativeTrial.Tick)=="function" then NS.EnemyNativeTrial.Tick(delta) end
        if NS.DB.shown and NS.RefreshTiles then NS.RefreshTiles() end
        if worldActive and NS.UpdateWorldIndicators then NS.UpdateWorldIndicators(delta) end
    end
    if rosterTick>=.5 then
        rosterTick=0
        if NS.DB.shown then NS.RequestRefresh() end
    end
    if probeTick>=1 then
        probeTick=0
        local module,d=NS.EnemyNativeHover,NS.Diagnostics
        if NS.DB.shown and module and type(module.ProbeReadback)=="function"
            and d and NS.Read(d.Enabled)==true and NS.Read(InCombatLockdown)==false then
            -- Run the passive observation in the addon's installed callback,
            -- independent from chat-created /run closures and the hit-test toggle.
            local tiles=NS.UI and NS.UI.enemy and NS.UI.enemy.tiles
            for i=1,math.min(20,tiles and #tiles or 0) do module.ProbeReadback(tiles[i]) end
        end
    end
end)
