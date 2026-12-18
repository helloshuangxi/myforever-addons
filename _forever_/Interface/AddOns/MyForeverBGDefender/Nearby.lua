local _, ns = ...
local read, public = ns.Read, ns.Public
local INTERVAL, STABLE, CLEAR, COOLDOWN = 0.5, 1.5, 6, 12
local elapsed = 0

-- Only live nameplate tokens. Never include target/focus, the scoreboard,
-- roster targets or cached units. A hidden GUID is not needed to count a
-- single plate. Public GUIDs additionally coalesce duplicate aliases.
local function plateUnit(plate)
    if not public(plate) then return nil end
    if plate.IsForbidden and read(plate.IsForbidden, plate) ~= false then return nil end
    if type(plate.GetUnit) == "function" then return read(plate.GetUnit, plate) end
    return public(plate.namePlateUnitToken) or public(plate.unitToken)
end

local function enemy(unit)
    local exists = read(UnitExists, unit)
    if exists ~= true then return exists end
    local player = read(UnitIsPlayer, unit)
    if player ~= true then return player end
    local hostile = read(UnitIsEnemy, "player", unit)
    if hostile ~= true then return hostile end
    local dead = read(UnitIsDeadOrGhost, unit)
    if dead == false then return true end
    if dead == true then return false end
end

local function countPlates()
    local enabled = read(C_CVar and C_CVar.GetCVar or GetCVar, "nameplateShowEnemies")
    if enabled == "0" then return nil, "敌方姓名板已关" end
    local plates = read(C_NamePlate and C_NamePlate.GetNamePlates)
    if type(plates) ~= "table" then return nil, "姓名板不可读" end
    local seen, count, partial = {}, 0, false
    for _, plate in pairs(plates) do
        local ok, unit = pcall(plateUnit, plate)
        if not ok or type(unit) ~= "string" or not unit:match("^nameplate[1-9]%d*$") then
            if not ok or unit ~= "player" then partial = true end
        elseif not seen[unit] then
            seen[unit] = true
            local hostile = enemy(unit)
            if hostile == true then
                local guid = read(UnitGUID, unit)
                if type(guid) ~= "string" or guid == "" then guid = unit end
                if guid == unit or not seen[guid] then
                    seen[guid] = true
                    count = count + 1
                end
            elseif hostile ~= false then
                partial = true
            end
        end
    end
    return count, partial and "部分数据受限" or nil
end

local function sample()
    local ok, count, issue = pcall(countPlates)
    if not ok then count, issue = nil, "姓名板不可读" end
    if ns.watch and (issue or count ~= ns.watch.pending) then ns.watch.pending = nil end
    ns.nearby, ns.scanIssue = count, issue
    ns.RenderNearby()
    return count, issue
end

function ns.ClearWatch()
    ns.watch, ns.nearby, ns.scanIssue = nil, nil, nil
    elapsed = 0
end

function ns.StopWatch(reason)
    if not ns.watch then return end
    ns.watch = nil
    ns.RenderNearby()
    if reason then ns.Say("守点已关。" .. reason) end
end

local function livePoint()
    if not ns.point then return false, "无法确认当前防守点。" end
    if ns.picked then
        local key, actual = ns.Observe()
        if key ~= ns.key or actual ~= ns.point then return false, "手选点与当前位置不符，请切回自动定位。" end
    end
    if read(UnitIsDeadOrGhost, "player") ~= false then return false, "角色存活状态未确认。" end
    return true
end

-- Once a watch has required confirmation it stays local until the player
-- explicitly starts a new one. There is no queue to flush after lockdown.
function ns.ConfirmWatch(watch, reason)
    if watch.confirm then return end
    watch.confirm = true
    ns.Say(reason .. (ns.macroButtons and "。守点继续，左键点数字触发副本宏。" or "。守点继续，点人数可复制 /i 报文。"))
    ns.RenderNearby()
end

function ns.ToggleWatch()
    if ns.watch then ns.StopWatch("本场仍可手动报点。"); return end
    local key, demo, point = ns.key, ns.preview, ns.point
    ns.Refresh()
    if demo then
        ns.Say("演示模式不会开启自动报点。进入战场后，在要守的位置点「守点」。")
        return
    end
    if key ~= ns.key or point ~= ns.point then return end
    local ok, reason = livePoint()
    if ok then ok, reason = ns.Route(true, false) end
    if not ok then ns.Say(reason); return end
    local _, issue = sample()
    if issue then ns.Say(issue .. "，未开启守点。"); return end
    ns.watch = { key = key, point = point, peak = 0 }
    local limit = ns.ChatLimit()
    if limit then ns.ConfirmWatch(ns.watch, limit); return end
    ns.RenderNearby()
    ns.Say("正在守" .. point .. "，仅向本方副本频道报可见敌人数。离开该点自动关闭。")
end

local function message(point, count)
    return ("%s附近发现%d名敌方玩家！"):format(point, count)
end

-- Button and optional key binding share the same fresh sample.
function ns.ReportNearby(_, button)
    if not ns.inWorld or ns.hidden or not ns.key then return end
    local key, demo, point = ns.key, ns.preview, ns.point
    ns.Refresh()
    if key ~= ns.key or demo ~= ns.preview or point ~= ns.point or ns.hidden then return end
    if demo then ns.Say("预览  " .. message(point, 3)); return end
    local text = ns.NearbyMessage()
    if text then ns.ManualReport(text, true, button == "RightButton") end
end

function ns.NearbyMessage()
    local ok, reason = livePoint()
    if not ok then ns.Say(reason); return end
    local expected = ns.watch and ns.watch.pending
    local count, issue = sample()
    if issue or count == 0 then ns.Say((issue or "未看到敌方玩家") .. "，未发送。"); return end
    if expected and expected ~= count then
        ns.Say("附近人数已变为" .. count .. "，请重新确认。")
        return
    end
    return message(ns.point, count)
end

local function tick()
    local count, issue = sample()
    ns.CheckCopy(count, issue)
    if ns.macroButtons then ns.SyncMacros() end
    local watch = ns.watch
    if not watch then return end
    local key, point = ns.Observe()
    if key ~= watch.key or point ~= watch.point then
        ns.StopWatch("已离开原防守点或无法确认位置。")
        ns.Refresh()
        return
    end
    local ready, reason = livePoint()
    if ready then ready, reason = ns.Route(true, false) end
    if not ready then ns.StopWatch(reason); return end
    local limit = ns.ChatLimit()
    if limit then ns.ConfirmWatch(watch, limit) end
    local now = GetTime()
    if issue or not count or (watch.last and now - watch.last > 1.5) then
        watch.since, watch.previous = nil, nil
    end
    watch.last = now
    if issue or not count then return end
    if count ~= watch.previous then
        watch.previous, watch.since = count, now
        return
    end
    local duration = now - watch.since
    if count == 0 then
        if duration >= CLEAR then watch.peak, watch.notifiedPeak = 0, nil end
        return
    end
    if duration < STABLE or count <= watch.peak or (ns.lastTime and now - ns.lastTime < COOLDOWN) then return end
    if not watch.confirm then
        local ok, why, mode = ns.SendReport(message(point, count), true, true)
        if ok then watch.peak = count; return end
        if mode ~= "confirm" then ns.StopWatch(why or "报点未提交。"); return end
        ns.ConfirmWatch(watch, why)
    end
    -- A prompt is a local display only. The user's click scans again.
    watch.pending = count
    ns.RenderNearby()
    if count > (watch.notifiedPeak or 0) and (not watch.reminded or now - watch.reminded >= COOLDOWN) then
        watch.reminded, watch.notifiedPeak = now, count
        local hint = ns.MacroLocked() and "点上排数字报副本。" or (ns.macroButtons and "点左下角报副本。" or "点左下角复制副本报文。")
        ns.Say(message(point, count) .. "  " .. hint)
    end
end

-- OnUpdate belongs to the HUD. A hidden panel has no background scanner.
function ns.UpdateNearby(_, dt)
    if not ns.inWorld or not ns.key or ns.hidden or ns.preview then return end
    elapsed = elapsed + dt
    if elapsed < INTERVAL then return end
    elapsed = 0
    tick()
end
