local addon, ns = ...
local S = MyForeverStyle
local liveKey, lastMessage, session
local function say(text)
    DEFAULT_CHAT_FRAME:AddMessage(S.Paint("accent", "战场防御者") .. "  " .. text)
end
ns.Say = say

local function bounded(value, low, high, default)
    if type(value) ~= "number" or value ~= value or value < low or value > high then return default end
    return value
end

function ns.Scale(value)
    ns.db.scale = bounded(value, 0.7, 2, 1)
    ns.Place()
end

function ns.Reset()
    ns.db.x, ns.db.y, ns.db.scale = 0, 176, 1
    ns.Place()
end

local function clearSelection()
    ns.CloseCopy()
    ns.ClearWatch()
    ns.picked = nil
    ns.ShowPicker(false)
end

local function resetSession()
    clearSelection()
    if ns.MacroLocked() then ns.macroExpired = true end
    liveKey, ns.preview, ns.key, ns.point, ns.hidden = nil, nil, nil, nil, false
    lastMessage, ns.lastTime, ns.directBlocked, session = nil, nil, nil, {}
end

local function refresh()
    if not ns.inWorld then return end
    local key, point = ns.Observe()
    if key ~= liveKey then
        resetSession()
        liveKey = key
    end
    ns.key = ns.preview or liveKey
    ns.point = ns.picked or (ns.preview and ns.maps[ns.preview].demo) or point
    if ns.watch and ns.watch.point ~= ns.point then ns.StopWatch("已离开原防守点。") end
    if ns.copy and ns.copy.point ~= ns.point then ns.CloseCopy() end
    ns.Render()
    ns.SyncMacros()
end
ns.Refresh = refresh

local function preview(key)
    clearSelection()
    ns.hidden, ns.preview = false, key
    refresh()
    if key then say("本地预览，点击只在自己屏幕显示。输入 /mfbg preview off 退出。") end
end

function ns.Close()
    clearSelection()
    ns.preview, ns.hidden = nil, true
    refresh()
end

function ns.Choose(i)
    local key, demo = ns.key, ns.preview
    refresh()
    if not key or key ~= ns.key or demo ~= ns.preview or ns.hidden then return end
    local point = ns.maps[key].choices[i]
    if not point then return end
    clearSelection()
    if i ~= 1 then ns.picked = point end
    refresh()
end

function ns.IsDuplicate(message)
    return message == lastMessage and GetTime() - ns.lastTime < 2
end

-- Record attempts for throttling. Neither chat path acknowledges delivery.
function ns.RecordReport(message, automatic)
    lastMessage, ns.lastTime = message, GetTime()
    if ns.watch and not automatic then
        ns.watch.peak = math.max(ns.watch.peak, ns.nearby or 0)
        ns.watch.pending = nil
        ns.RenderNearby()
    end
end

function ns.SendReport(message, nearby, automatic)
    if ns.IsDuplicate(message) then return false end
    local ok, reason, mode = ns.Submit(message, nearby)
    if not ok then
        if not automatic then
            if mode == "confirm" then
                if ns.watch then ns.ConfirmWatch(ns.watch, reason) end
                say(reason .. "。未重试，右键点报数按钮可复制副本报文。")
            else
                say(reason)
            end
        end
        return false, reason, mode
    end
    ns.RecordReport(message, automatic)
    return true
end

function ns.ManualReport(message, nearby, copyOnly)
    local limit = ns.ChatLimit()
    if not copyOnly and not limit and not (ns.watch and ns.watch.confirm) then
        ns.SendReport(message, nearby, false)
        return
    end
    local prepared, feedback = ns.ShowCopy(message, nearby)
    if ns.watch and (prepared or limit) then
        ns.ConfirmWatch(ns.watch, limit or "已选择复制报文")
    end
    if feedback then say(feedback) end
end

function ns.Report(index, copyOnly)
    if not ns.inWorld or not ns.key or ns.hidden or not ns.actions[index] then return end
    local key, demo = ns.key, ns.preview
    -- Don't let an old preview button or a click during a map change turn
    -- into a live call. Re-read the subzone even if its event hasn't fired.
    refresh()
    if key ~= ns.key or demo ~= ns.preview then return end
    local message = ns.Message(ns.point, index)
    if not message then
        ns.ShowPicker(true)
        say("未识别防守点。请先选点，再点人数、求援或安全。")
        return
    end
    ns.ShowPicker(false)
    if demo then say("预览  " .. message); return end
    ns.ManualReport(message, false, copyOnly)
end

local function status()
    local key, _, sub, mini = ns.Observe()
    local target = ns.point or "未选点"
    local mode = ns.preview and "本地预览" or (ns.hidden and "面板已关闭"
        or (key and ns.Route(false, false) and "本方副本频道 INSTANCE_CHAT" or "不可发送"))
    say(mode .. "  " .. (ns.key and ns.maps[ns.key].name or "不在支持的战场")
        .. "  " .. (ns.picked and "手选" or "自动") .. " · " .. target)
    if key then
        local function text(value)
            return value and value ~= "" and value:gsub("|", "||") or "无"
        end
        say("子区域 " .. text(sub) .. "  小地图 " .. text(mini))
        if not ns.preview then
            say((ns.scanIssue or ("可见敌方玩家 " .. tostring(ns.nearby or "待识别")))
                .. "  守点 " .. (not ns.watch and "关" or ns.watch.confirm and "本地提醒" or "自动报点"))
            say("0.2.4  " .. (ns.ChatLimit() or "未检测到聊天锁定") .. "。" .. ns.MacroStatus() .. "。")
        end
    end
end

local function command(msg)
    if not ns.inWorld then return end
    refresh()
    local cmd, arg = msg:lower():match("^%s*(%S*)%s*(.-)%s*$")
    if cmd == "hide" or (cmd == "" and ns.frame:IsShown()) then
        ns.Close()
    elseif cmd == "" or cmd == "show" then
        if ns.key then ns.hidden = false; refresh() else preview("ab") end
    elseif cmd == "preview" or cmd == "test" then
        if arg == "off" then
            if ns.preview then preview(nil) end
        elseif ns.maps[arg] or arg == "" then
            preview(arg == "" and "ab" or arg)
        else
            say("用法 /mfbg preview ab、/mfbg preview wsg 或 /mfbg preview off")
        end
    elseif cmd == "auto" then
        ns.Choose(1)
    elseif cmd == "announce" and arg == "on" then
        if not ns.watch then ns.ToggleWatch() end
    elseif cmd == "announce" and arg == "off" then
        ns.StopWatch("本场仍可手动报点。")
    elseif cmd == "i" and arg == "" then
        -- Wait for the slash box to release focus. This path never sends.
        if not ns.key or ns.hidden then say("请在阿拉希或战歌打开面板。"); return end
        local current, key, point, demo = session, ns.key, ns.point, ns.preview
        C_Timer.After(0, function()
            if current == session and key == ns.key and point == ns.point and demo == ns.preview then
                ns.ReportNearby(nil, "RightButton")
            end
        end)
    elseif cmd == "status" then
        status()
    elseif cmd == "lock" or cmd == "unlock" then
        ns.db.locked = cmd == "lock"
        say(ns.db.locked and "已锁定位置。" or "已解锁，拖动标题栏可移动。")
    elseif cmd == "reset" then
        ns.Reset()
        say("已还原面板位置和大小。")
    elseif cmd == "scale" then
        local value = tonumber(arg)
        if bounded(value, 0.7, 2) then ns.Scale(value) else say("缩放范围 0.7 到 2，例如 /mfbg scale 1.2") end
    else
        say("/mfbg 开关面板，场外仅预览。点换点手选位置，选自动恢复跟随。5+ 代表超过5人。")
        say("/mfbg announce on 或 off 开关守点。左键点击报点按钮使用副本宏，战斗中点上排数字。右键或 /mfbg i 可复制。")
        say("/mfbg preview ab 或 wsg 预览，preview off 退出。status 查看识别结果，auto 恢复自动。")
        say("/mfbg lock 锁定，unlock 解锁，scale 1.2 缩放，reset 还原。可在按键设置中自行绑定报点。")
    end
end

BINDING_HEADER_MYFOREVERBGD = "我的无限 · 战场防御者"
for i, action in ipairs(ns.actions) do
    _G["BINDING_NAME_MYFOREVERBGD_" .. i] = i <= 6 and action[2] or action[1]
end
BINDING_NAME_MYFOREVERBGD_NEARBY = "报当前可见敌方人数"
MyForeverBGD_Nearby = ns.ReportNearby
MyForeverBGD_Report = ns.Report
SLASH_MYFOREVERBGD1 = "/mfbg"
if not SLASH_BGDEFENDER1 and not SLASH_BGD1 then SLASH_MYFOREVERBGD2 = "/bgd" end
SlashCmdList.MYFOREVERBGD = command

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_LEAVING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("ZONE_CHANGED_INDOORS")
events:RegisterEvent("ZONE_CHANGED")
events:RegisterEvent("UPDATE_BATTLEFIELD_STATUS")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        ns.ChatBlocked(name)
        ns.MacroBlocked(name)
        return
    end
    if event == "ADDON_LOADED" then
        if name ~= addon then return end
        self:UnregisterEvent("ADDON_LOADED")
        local db = type(MyForeverBGDefenderDB) == "table" and MyForeverBGDefenderDB or {}
        ns.db = {
            x = bounded(db.x, -10000, 10000, 0), y = bounded(db.y, -10000, 10000, 176),
            scale = bounded(db.scale, 0.7, 2, 1), locked = db.locked == true,
        }
        MyForeverBGDefenderDB = ns.db
        ns.CreateUI()
        ns.InstallMacros()
        return
    elseif not ns.frame then
        return
    elseif event == "PLAYER_REGEN_DISABLED" then
        ns.StopDrag()
    elseif event == "PLAYER_REGEN_ENABLED" then
        ns.InstallMacros()
        if ns.placePending then ns.Place() end
        if not ns.inWorld then ns.Render(); ns.SyncMacros(); return end
    elseif event == "PLAYER_LEAVING_WORLD" then
        ns.inWorld = false
        resetSession()
        ns.Render()
        ns.SyncMacros()
        return
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.inWorld = true
        resetSession()
        -- Map metadata can arrive shortly after the loading screen.
        C_Timer.After(1, refresh)
    end
    refresh()
end)
