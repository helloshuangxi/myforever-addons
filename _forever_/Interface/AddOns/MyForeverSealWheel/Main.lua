local addonName, NS = ...
local Core = NS.Core
local Secure = NS.Secure
local HUD = NS.HUD
local Config = NS.Config

local Main = {}
NS.Main = Main

local function fullRefresh()
    Core.ScanKnownSeals()
    Core.RefreshActiveBuff()
    if Secure and Secure.Sync then
        Secure.Sync()
    end
    if HUD and HUD.Refresh then
        HUD.Refresh()
    end
    if Config and Config.Refresh then
        Config.Refresh()
    end
end
Main.FullRefresh = fullRefresh

local function syncSelectionToActiveBuff()
    local buff = Core.state.activeBuffName
    if not buff then return end
    for i, seal in ipairs(Core.state.activeSeals) do
        if seal.name == buff then
            if Core.state.selectedIndex ~= i then
                Core.SetSelectedIndex(i)
                if Secure and Secure.SyncSelectedIndex then
                    Secure.SyncSelectedIndex(i)
                end
            end
            break
        end
    end
end

local function handleSlash(msg)
    local raw = tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = raw:match("^(%S+)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if not Core.IsPaladin() then
        Core.Print("滚轮圣印仅对圣骑士角色生效。")
        return
    end

    local db = Core.EnsureDB()

    if cmd == "" or cmd == "config" or cmd == "ui" then
        Config.Toggle()
    elseif cmd == "on" then
        db.enabled = true
        fullRefresh()
        Core.Print("已启用。当前快捷键：" .. Core.FormatHotkey(db.hotkey) .. " + 鼠标滚轮。")
    elseif cmd == "off" then
        db.enabled = false
        fullRefresh()
        Core.Print("已暂停。输入 /sw on 可重新启用。")
    elseif cmd == "key" then
        if rest == "" then
            Core.Print("当前快捷键：" .. Core.FormatHotkey(db.hotkey) .. "。示例：/sw key alt、/sw key f、/sw key button4、/sw key clear")
            return
        end
        if rest:lower() == "clear" or rest:lower() == "none" then
            db.hotkey = ""
            fullRefresh()
            Core.Print("已清除快捷键。")
            return
        end
        local parsed = Core.ParseHotkey(rest)
        if not parsed then
            Core.Print("无法识别或不支持该快捷键：" .. rest)
            return
        end
        db.hotkey = parsed.raw
        fullRefresh()
        Core.Print("快捷键已设为：" .. parsed.display .. (Core.state.pendingSync and "（脱战后自动生效）" or "。"))
    elseif cmd == "test" or cmd == "preview" then
        HUD.SetPreview(not HUD.IsPreviewing())
        Core.Print(HUD.IsPreviewing() and "已显示提示条预览（可直接拖动位置），再次输入 /sw test 关闭。" or "已关闭预览。")
    elseif cmd == "reset" then
        HUD.ResetPosition()
        Core.Print("已还原提示条默认位置。")
    elseif cmd == "status" then
        local names = {}
        for _, s in ipairs(Core.state.activeSeals) do names[#names + 1] = s.name end
        Core.Print(string.format("状态=%s | 快捷键=%s | 绑定模式=%s | 圣印=%s",
            db.enabled and "启用" or "暂停",
            Core.FormatHotkey(db.hotkey),
            tostring(Secure.boundMode or "未绑定"),
            #names > 0 and table.concat(names, "、") or "无"))
    else
        Core.Print("/sw 打开设置面板；/sw key <键名> 设快捷键（如 alt / f / button4）；/sw on|off 开关；/sw test 拖动预览；/sw reset 还原位置。")
    end
end
Main.HandleSlash = handleSlash

SLASH_MYFOREVERSEALWHEEL1 = "/sw"
SLASH_MYFOREVERSEALWHEEL2 = "/sealwheel"
SLASH_MYFOREVERSEALWHEEL3 = "/mysealwheel"
SlashCmdList.MYFOREVERSEALWHEEL = handleSlash

if type(CreateFrame) == "function" then
    local events = CreateFrame("Frame")
    local function safeRegister(ev, unit)
        if unit and events.RegisterUnitEvent then
            pcall(events.RegisterUnitEvent, events, ev, unit)
        else
            pcall(events.RegisterEvent, events, ev)
        end
    end

    safeRegister("ADDON_LOADED")
    safeRegister("PLAYER_ENTERING_WORLD")
    safeRegister("PLAYER_LEAVING_WORLD")
    safeRegister("SPELLS_CHANGED")
    safeRegister("PLAYER_REGEN_ENABLED")
    safeRegister("PLAYER_DEAD")
    safeRegister("SPELL_UPDATE_COOLDOWN")
    safeRegister("UNIT_AURA", "player")
    safeRegister("UNIT_SPELLCAST_SENT")
    safeRegister("UNIT_SPELLCAST_SUCCEEDED", "player")

    events:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4)
        if event == "ADDON_LOADED" then
            if arg1 == addonName then
                Core.EnsureDB()
            end
            return
        end

        if not Core.IsPaladin() then return end

        if event == "PLAYER_ENTERING_WORLD" then
            Core.state.inWorld = true
            fullRefresh()
            syncSelectionToActiveBuff()
            if HUD and HUD.Refresh then HUD.Refresh() end

            local db = Core.EnsureDB()
            if not db.announced then
                db.announced = true
                Core.Print("已加载。当前快捷键 " .. Core.FormatHotkey(db.hotkey) .. " + 滚轮切换并施放圣印；输入 /sw 修改快捷键或顺序。")
            end
            -- Spellbook data can settle one frame after login on some builds.
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.5, function()
                    if Core.state.inWorld and #Core.state.knownSeals == 0 then
                        fullRefresh()
                    end
                end)
            end
        elseif event == "PLAYER_LEAVING_WORLD" then
            Core.state.inWorld = false
            Secure.ReleaseHold()
        elseif event == "SPELLS_CHANGED" then
            fullRefresh()
        elseif event == "PLAYER_REGEN_ENABLED" then
            if Core.state.pendingSync then
                Secure.Sync()
            end
            Core.RefreshActiveBuff()
            if HUD and HUD.Refresh then HUD.Refresh() end
            if Config and Config.Refresh then Config.Refresh() end
        elseif event == "PLAYER_DEAD" then
            Secure.ReleaseHold()
        elseif event == "UNIT_AURA" then
            if arg1 ~= "player" then return end
            local before = Core.state.activeBuffName
            Core.RefreshActiveBuff()
            if before ~= Core.state.activeBuffName then
                syncSelectionToActiveBuff()
                if HUD and HUD.Refresh then HUD.Refresh() end
                if Config and Config.Refresh then Config.Refresh() end
            end
        elseif event == "UNIT_SPELLCAST_SENT" then
            -- UNIT_SPELLCAST_SENT: unit, target, castGUID, spellID
            if arg1 == "player" then
                Core.OnSpellcastSent(arg3, arg4)
            end
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            -- UNIT_SPELLCAST_SUCCEEDED: unit, castGUID, spellID
            if arg1 == "player" then
                local castName = Core.OnSpellcastSucceeded(arg2, arg3)
                if castName then
                    if not Core.InCombat() then
                        syncSelectionToActiveBuff()
                    end
                    if HUD and HUD.Refresh then HUD.Refresh() end
                    if Config and Config.Refresh then Config.Refresh() end
                end
            end
        elseif event == "SPELL_UPDATE_COOLDOWN" then
            if HUD and HUD.UpdateCooldowns then HUD.UpdateCooldowns() end
        end
    end)
end
