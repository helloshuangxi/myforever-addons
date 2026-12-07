local _, NS = ...
-- 界面层级：跟随「我的无限」的层级设置（默认低，不挡背包和系统菜单）。
local function applyLayer(frame, opts)
    local Style = rawget(_G, "MyForeverStyle")
    if type(Style) == "table" and Style.ApplyLayer then return Style.ApplyLayer(frame, "navigator", opts) end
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

-- 半透明区域大地图小窗（ZoneMap）：
-- 1. 尺寸默认参考系统小地图，支持右下角拖拽自由缩放窗口大小（保持大地图 3:2 比例），
--    也支持鼠标滚轮与顶栏 -/+ 按钮缩放地图视野（1.0x 全图 ～ 4.0x 局部跟随）；
-- 2. 地图图层具可调透明度且鼠标左右键穿透不挡转视角；
-- 3. 绘制精巧的角色实时朝向箭头（16×16）；
-- 4. 标出当前区域内的进行中任务目标与可交付任务（悬停看详情，左键点击直接导航）；
-- 5. 激活导航时绘制单点或多段导航路线与终点标记。

local call, number = NS.Call, NS.Number
local HEADER_HEIGHT, PAD = 18, 2
local DEFAULT_SIDE = 180
local MIN_VIEW_W, MAX_VIEW_W = 140, 560
local MIN_ZOOM, MAX_ZOOM, ZOOM_STEP = 1.0, 4.0, 0.25
local ALPHA_STEPS = {0.68, 0.48, 0.85, 0.36}
local CIRCLE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local ARROW_FALLBACK = "Interface\\Minimap\\MinimapArrow"
local QUEST_TURNIN_ICON = "Interface\\GossipFrame\\ActiveQuestIcon"
local RESIZE_UP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up"
local RESIZE_HI = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight"

local root, header, viewport, artHolder, overlayHolder, emptyLabel, resizeGrip
local playerHalo, playerArrow
local baseTiles, overlayTiles = {}, {}
local lineOutlines, lineCores, breadcrumbs, pinFrames, fallbackLines = {}, {}, {}, {}, {}
local questPins = {}
local resizing = nil
local state = {
    mapID = nil, viewW = 0, viewH = 0, canvasW = 0, canvasH = 0, aspect = 1.5,
    zoom = 1.0, alpha = 0.68, explorationDirty = true, questsDirty = true,
    questMapID = nil, questList = {}, lastQuestScanAt = -100,
    lastPX = nil, lastPY = nil, lastFacing = nil, lastValidFacing = 0, lastRouteKey = nil,
    visibleQuestPins = 0,
}

local function mfLayout(name, ...)
    local S = rawget(_G, "MyForeverStyle")
    local fn = type(S) == "table" and rawget(S, name)
    if type(fn) == "function" then
        local ok, result = pcall(fn, ...)
        return ok and result or nil
    end
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function coord(x, y)
    return number(x) and number(y) and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

local function xy(value)
    if (issecretvalue and issecretvalue(value)) or (type(value) ~= "table" and type(value) ~= "userdata") then return end
    local x, y = call(value.GetXY, value)
    if not number(x) or not number(y) then
        if type(value) == "table" then x, y = value.x, value.y end
    end
    if number(x) and number(y) then return x, y end
end

local function pow2(n)
    local p = 16
    while p < n do p = p * 2 end
    return p
end

local function dbConfig()
    if not NS.DB then return nil end
    if type(NS.DB.zoneMap) ~= "table" then
        NS.DB.zoneMap = {
            shown = true, alpha = 0.68, zoom = 1.0, scale = 1.0,
            position = {point = "TOPRIGHT", relativePoint = "TOPRIGHT", x = -238, y = -66},
        }
    end
    return NS.DB.zoneMap
end

local function targetBaseSide()
    local mm = rawget(_G, "Minimap")
    if mm and (type(mm) == "table" or type(mm) == "userdata") then
        local w, h = call(mm.GetWidth, mm), call(mm.GetHeight, mm)
        local ms = call(mm.GetEffectiveScale, mm)
        local us = UIParent and call(UIParent.GetEffectiveScale, UIParent)
        local ratio = (number(ms) and number(us) and ms > 0 and us > 0) and (ms / us) or 1
        if number(w) and number(h) and w >= 80 and h >= 80 then
            return clamp(math.max(w, h) * ratio, 172, 220)
        end
    end
    return DEFAULT_SIDE
end

local function computeViewSize(aspect, cfg)
    aspect = clamp(number(aspect) and aspect or 1.5, 1.0, 2.0)
    if cfg and number(cfg.width) then
        local w = clamp(math.floor(cfg.width + 0.5), MIN_VIEW_W, MAX_VIEW_W)
        local h = math.max(90, math.floor(w / aspect + 0.5))
        return w, h
    end
    local side = targetBaseSide()
    local h = math.floor(side / math.sqrt(aspect) + 0.5)
    local w = math.floor(h * aspect + 0.5)
    return w, h
end

local function mapArt(mapID)
    if not number(mapID) or mapID <= 0 or not C_Map then return nil end
    local layers = call(C_Map.GetMapArtLayers, mapID)
    local layer = type(layers) == "table" and layers[1]
    if type(layer) ~= "table" then return nil end
    local lw, lh = layer.layerWidth, layer.layerHeight
    local tw, th = layer.tileWidth, layer.tileHeight
    if not number(lw) or not number(lh) or not number(tw) or not number(th)
        or lw <= 0 or lh <= 0 or tw <= 0 or th <= 0 then
        return nil
    end
    local files = call(C_Map.GetMapArtLayerTextures, mapID, 1)
    if type(files) ~= "table" or #files == 0 then return nil end
    return {layerWidth = lw, layerHeight = lh, tileWidth = tw, tileHeight = th, files = files}
end

local function playerOnMap(mapID)
    if not number(mapID) or mapID <= 0 or not C_Map then return nil end
    local x, y = xy(call(C_Map.GetPlayerMapPosition, mapID, "player"))
    if coord(x, y) then return x, y end
end

function NS.ResolveZoneMapDisplay()
    if not C_Map then return nil end
    local startID = call(C_Map.GetBestMapForUnit, "player")
    if not number(startID) or startID <= 0 then return nil end
    local fallbackID, fallbackArt
    local cursor, seen = startID, {}
    for _ = 1, 8 do
        if not number(cursor) or cursor <= 0 or seen[cursor] then break end
        seen[cursor] = true
        local art = mapArt(cursor)
        if art then
            if not fallbackID then fallbackID, fallbackArt = cursor, art end
            local px, py = playerOnMap(cursor)
            if px and py then
                local info = call(C_Map.GetMapInfo, cursor)
                return cursor, art, px, py, type(info) == "table" and NS.CleanText(info.name, 60) or ""
            end
        end
        local info = call(C_Map.GetMapInfo, cursor)
        cursor = type(info) == "table" and info.parentMapID or nil
    end
    if fallbackID then
        local info = call(C_Map.GetMapInfo, fallbackID)
        return fallbackID, fallbackArt, nil, nil, type(info) == "table" and NS.CleanText(info.name, 60) or ""
    end
end

local function clipSegment(x0, y0, x1, y1, xmin, xmax, ymin, ymax)
    local dx, dy = x1 - x0, y1 - y0
    local t0, t1 = 0, 1
    local p = {-dx, dx, -dy, dy}
    local q = {x0 - xmin, xmax - x0, y0 - ymin, ymax - y0}
    for i = 1, 4 do
        if p[i] == 0 then
            if q[i] < 0 then return nil end
        else
            local r = q[i] / p[i]
            if p[i] < 0 then
                if r > t1 then return nil end
                if r > t0 then t0 = r end
            else
                if r < t0 then return nil end
                if r < t1 then t1 = r end
            end
        end
    end
    return x0 + t0 * dx, y0 + t0 * dy, x0 + t1 * dx, y0 + t1 * dy, t0 > 0.00001, t1 < 0.99999
end

function NS.BuildZoneMapRoute(displayMapID, px, py)
    local result = {segments = {}, pins = {}}
    if not NS.DB or not NS.DB.activeID or not number(displayMapID) or not coord(px, py) then return result end
    if call(IsInInstance) == true then return result end
    local stops = {}
    local route = NS.GetActiveRoute and NS.GetActiveRoute()
    if route then
        if route.complete then return result end
        for i = route.index, #route.steps do
            local step = route.steps[i]
            local pt = step and NS.GetPoint(step.id)
            if pt and NS.ValidPoint(pt) then
                stops[#stops + 1] = {point = pt, mode = step.mode}
            end
        end
    else
        local pt = NS.GetPoint(NS.DB.activeID)
        if pt and NS.ValidPoint(pt) then
            stops[1] = {point = pt, mode = "walk"}
        end
    end
    if #stops == 0 then return result end

    local prevU, prevV, prevInside, prevConnect = px, py, true, true
    for k, stop in ipairs(stops) do
        if k > 1 and (stop.mode == "ship" or stop.mode == "zeppelin" or stop.mode == "tram") then
            prevConnect = false
        end
        local u, v
        if NS.ProjectPointToMap then
            u, v = NS.ProjectPointToMap(stop.point, displayMapID)
        elseif stop.point.mapID == displayMapID then
            u, v = stop.point.x, stop.point.y
        end
        if number(u) and number(v) then
            local inside = u >= 0 and u <= 1 and v >= 0 and v <= 1
            if prevConnect and prevU and prevV and (prevInside or inside) then
                local cu1, cv1, cu2, cv2, _, clippedEnd = clipSegment(prevU, prevV, u, v, 0, 1, 0, 1)
                if cu1 then
                    result.segments[#result.segments + 1] = {
                        u1 = cu1, v1 = cv1, u2 = cu2, v2 = cv2,
                        active = (k == 1), clippedEnd = clippedEnd, mode = stop.mode,
                    }
                    if not inside and clippedEnd then
                        result.pins[#result.pins + 1] = {
                            u = cu2, v = cv2,
                            kind = "edge",
                            active = (k == 1),
                            name = stop.point.name,
                        }
                    end
                end
            end
            if inside then
                result.pins[#result.pins + 1] = {
                    u = u, v = v,
                    kind = (k == #stops and "destination" or "waypoint"),
                    active = (k == 1),
                    name = stop.point.name,
                }
            end
            prevU, prevV, prevInside, prevConnect = u, v, inside, true
        else
            prevU, prevV, prevInside, prevConnect = nil, nil, false, false
        end
    end
    return result
end

-- Quest markers on displayMapID: reads active QuestLog entries, resolves targets
-- via NS.BuildQuestNavigation (plus optional QuestieDB spawns for Forever quests),
-- projects child-city quests onto parent zones, and clusters nearby pins cleanly.
local function questieEntityPointOnMap(db, zones, entityKind, entityID, displayMapID)
    local src = entityKind == "object" and db.Object or db.Npc
    if type(src) ~= "table" or type(src.Get) ~= "function" then return nil end
    local spawns = call(src.Get, entityID, "spawns")
    if type(spawns) ~= "table" then return nil end
    local ename = NS.CleanText(call(src.Get, entityID, "name"), 90)
    for areaID, locs in pairs(spawns) do
        local mid = call(zones.GetUiMapIdByAreaId, zones, areaID)
        if number(mid) and mid > 0 and type(locs) == "table" and #locs > 0 then
            local sx, sy, n = 0, 0, 0
            for _, loc in ipairs(locs) do
                if type(loc) == "table" and number(loc[1]) and number(loc[2]) then
                    sx, sy, n = sx + loc[1] / 100, sy + loc[2] / 100, n + 1
                end
            end
            if n > 0 then
                local candidate = {mapID = mid, x = sx / n, y = sy / n}
                if NS.ValidPoint(candidate) then
                    if mid == displayMapID then return candidate.x, candidate.y, ename end
                    if NS.ProjectPointToMap then
                        local u, v, scope = NS.ProjectPointToMap(candidate, displayMapID)
                        if scope == "child-map" and coord(u, v) then return u, v, ename end
                    end
                end
            end
        end
    end
end

local function questieFallbackTargets(questID, title, ready, displayMapID, out)
    local db = rawget(_G, "LibQuestieDB")
    local loader = rawget(_G, "QuestieLoader")
    if type(db) ~= "table" or type(db.Quest) ~= "table" or type(db.Quest.Get) ~= "function"
        or type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then
        return
    end
    local zones = call(loader.ImportModule, loader, "ZoneDB")
    if not zones or type(zones.GetUiMapIdByAreaId) ~= "function" then return end
    if ready then
        local fin = call(db.Quest.Get, questID, "finishedBy")
        if type(fin) == "table" then
            for idx, kind in ipairs({"npc", "object"}) do
                for _, eid in ipairs(type(fin[idx]) == "table" and fin[idx] or {}) do
                    local u, v, ename = questieEntityPointOnMap(db, zones, kind, eid, displayMapID)
                    if u and v then
                        out[#out + 1] = {
                            questID = questID, title = title, u = u, v = v, kind = "turnin",
                            detail = ename ~= "" and ("向 " .. ename .. " 交付") or "任务可交付",
                            target = {
                                id = string.format("quest:%d:qturnin:%s:%d", questID, kind, eid),
                                questID = questID, questPhase = "turnin", zoneMapPin = true,
                                name = ename ~= "" and (title .. " · " .. ename) or title,
                                mapID = displayMapID, x = u, y = v,
                            },
                        }
                    end
                end
            end
        end
    else
        local objs = call(db.Quest.Get, questID, "objectives")
        if type(objs) == "table" then
            for idx, kind in ipairs({"npc", "object"}) do
                for _, entry in ipairs(type(objs[idx]) == "table" and objs[idx] or {}) do
                    local eid = type(entry) == "table" and entry[1] or entry
                    if number(eid) then
                        local u, v, ename = questieEntityPointOnMap(db, zones, kind, eid, displayMapID)
                        if u and v then
                            out[#out + 1] = {
                                questID = questID, title = title, u = u, v = v, kind = "objective",
                                detail = ename ~= "" and ename or "任务目标",
                                target = {
                                    id = string.format("quest:%d:qobj:%s:%d", questID, kind, eid),
                                    questID = questID, questPhase = "objective", zoneMapPin = true,
                                    name = ename ~= "" and (title .. " · " .. ename) or title,
                                    mapID = displayMapID, x = u, y = v,
                                },
                            }
                        end
                    end
                end
            end
        end
    end
end

local function activeQuestEntries()
    local list, seen = {}, {}
    local api = C_QuestLog
    local count = (api and call(api.GetNumQuestLogEntries)) or call(GetNumQuestLogEntries) or 0
    if not number(count) or count <= 0 then return list end
    for i = 1, math.min(count, 200) do
        local qid, title, isHeader
        if api and type(api.GetInfo) == "function" then
            local info = call(api.GetInfo, i)
            if type(info) == "table" then
                qid, title, isHeader = info.questID, info.title, info.isHeader
            end
        elseif type(GetQuestLogTitle) == "function" then
            local t, _, _, header, _, _, _, id = call(GetQuestLogTitle, i)
            qid, title, isHeader = id, t, header
        end
        if not isHeader and number(qid) and qid > 0 and qid % 1 == 0 and not seen[qid] then
            seen[qid] = true
            list[#list + 1] = {questID = qid, title = NS.CleanText(title, 120)}
        end
    end
    return list
end

function NS.BuildZoneMapQuests(displayMapID)
    if not number(displayMapID) or displayMapID <= 0 then return {} end
    local raw = {}
    local entries = activeQuestEntries()
    local mapPOIs = {}
    if C_QuestLog and type(C_QuestLog.GetQuestsOnMap) == "function" then
        local pois = call(C_QuestLog.GetQuestsOnMap, displayMapID)
        if type(pois) == "table" then
            for _, poi in ipairs(pois) do
                if type(poi) == "table" and number(poi.questID) and coord(poi.x, poi.y) then
                    mapPOIs[poi.questID] = mapPOIs[poi.questID] or {}
                    table.insert(mapPOIs[poi.questID], poi)
                end
            end
        end
    end

    for _, entry in ipairs(entries) do
        local qid = entry.questID
        local title = entry.title ~= "" and entry.title or ("任务 " .. qid)
        local ready = (C_QuestLog and call(C_QuestLog.ReadyForTurnIn, qid) == true)
            or (C_QuestLog and call(C_QuestLog.IsComplete, qid) == true)
        local beforeCount = #raw

        if NS.BuildQuestNavigation then
            local qstate = call(NS.BuildQuestNavigation, qid)
            if type(qstate) == "table" and type(qstate.targets) == "table" then
                if qstate.title and qstate.title ~= "" then title = qstate.title end
                for _, t in ipairs(qstate.targets) do
                    if type(t) == "table" and NS.ValidPoint(t) then
                        local u, v
                        if t.mapID == displayMapID then
                            u, v = t.x, t.y
                        elseif NS.ProjectPointToMap then
                            local pu, pv, scope = NS.ProjectPointToMap(t, displayMapID)
                            if scope == "child-map" and coord(pu, pv) then u, v = pu, pv end
                        end
                        if coord(u, v) then
                            raw[#raw + 1] = {
                                questID = qid, title = title, u = u, v = v,
                                kind = (t.questPhase == "turnin" or ready) and "turnin" or "objective",
                                detail = NS.CleanText(t.objectiveText or t.name or "", 120),
                                target = t,
                            }
                        end
                    end
                end
            end
        end

        if #raw == beforeCount and mapPOIs[qid] then
            for idx, poi in ipairs(mapPOIs[qid]) do
                raw[#raw + 1] = {
                    questID = qid, title = title, u = poi.x, v = poi.y,
                    kind = ready and "turnin" or "objective",
                    detail = ready and "任务可交付" or "任务目标地点",
                    target = {
                        id = string.format("quest:%d:map:%d", qid, idx),
                        questID = qid, questPhase = ready and "turnin" or "objective", zoneMapPin = true,
                        name = title, mapID = displayMapID, x = poi.x, y = poi.y,
                        nativeQuestTracking = true,
                    },
                }
            end
        end

        if #raw == beforeCount then
            questieFallbackTargets(qid, title, ready, displayMapID, raw)
        end
    end

    -- Cluster markers within 1.4% map distance so multiple quests at one NPC/camp
    -- form a single crisp pin with a combined tooltip.
    local clusters = {}
    for _, item in ipairs(raw) do
        local merged = false
        for _, c in ipairs(clusters) do
            local du, dv = item.u - c.u, item.v - c.v
            if du * du + dv * dv <= 0.0002 then
                merged = true
                if item.kind == "turnin" and c.kind ~= "turnin" then
                    c.kind = "turnin"
                    c.primaryTarget = item.target
                end
                local dupQuest = false
                for _, q in ipairs(c.items) do
                    if q.questID == item.questID and q.detail == item.detail then dupQuest = true; break end
                end
                if not dupQuest and #c.items < 8 then c.items[#c.items + 1] = item end
                break
            end
        end
        if not merged then
            clusters[#clusters + 1] = {
                u = item.u, v = item.v, kind = item.kind,
                primaryTarget = item.target, items = {item},
            }
            if #clusters >= 40 then break end
        end
    end
    return clusters
end

local function configureTileSampling(tex)
    if tex.SetSnapToPixelGrid then pcall(tex.SetSnapToPixelGrid, tex, false) end
    if tex.SetTexelSnappingBias then pcall(tex.SetTexelSnappingBias, tex, 0) end
end

local function acquireTexture(pool, index, parent, layer, subLevel)
    local tex = pool[index]
    if not tex then
        tex = parent:CreateTexture(nil, layer, nil, subLevel)
        configureTileSampling(tex)
        pool[index] = tex
    elseif tex.SetDrawLayer then
        tex:SetDrawLayer(layer, subLevel)
    end
    return tex
end

local function hideFrom(pool, startIndex)
    for i = startIndex, #pool do
        if pool[i] then pool[i]:Hide() end
    end
end

local function renderMapArt(mapID, art, canvasW, canvasH)
    local lw, lh, tw, th = art.layerWidth, art.layerHeight, art.tileWidth, art.tileHeight
    local sx, sy = canvasW / lw, canvasH / lh
    local cols, rows = math.ceil(lw / tw), math.ceil(lh / th)
    local baseCount = 0
    for r = 1, rows do
        local ph = (r < rows) and th or (lh - (rows - 1) * th)
        for c = 1, cols do
            local pw = (c < cols) and tw or (lw - (cols - 1) * tw)
            local file = art.files[(r - 1) * cols + c]
            if file and pw > 0 and ph > 0 then
                baseCount = baseCount + 1
                local tex = acquireTexture(baseTiles, baseCount, artHolder, "ARTWORK", 0)
                tex:SetTexture(file, nil, nil, "TRILINEAR")
                tex:SetTexCoord(0, pw / tw, 0, ph / th)
                tex:SetVertexColor(1, 1, 1, 1)
                tex:ClearAllPoints()
                tex:SetPoint("TOPLEFT", artHolder, "TOPLEFT", (c - 1) * tw * sx, -(r - 1) * th * sy)
                tex:SetSize(pw * sx, ph * sy)
                tex:Show()
            end
        end
    end
    hideFrom(baseTiles, baseCount + 1)

    local overlayCount = 0
    local explored = C_MapExplorationInfo and call(C_MapExplorationInfo.GetExploredMapTextures, mapID)
    if type(explored) == "table" then
        for _, info in ipairs(explored) do
            if type(info) == "table" and not info.isShownByMouseOver and type(info.fileDataIDs) == "table" then
                local ew, eh = info.textureWidth, info.textureHeight
                local ox, oy = info.offsetX or 0, info.offsetY or 0
                if number(ew) and number(eh) and ew > 0 and eh > 0 and number(ox) and number(oy) then
                    local ecols, erows = math.ceil(ew / tw), math.ceil(eh / th)
                    for r = 1, erows do
                        local ph = (r < erows) and th or (eh - (erows - 1) * th)
                        local fh = (r < erows) and th or pow2(ph)
                        for c = 1, ecols do
                            local pw = (c < ecols) and tw or (ew - (ecols - 1) * tw)
                            local fw = (c < ecols) and tw or pow2(pw)
                            local file = info.fileDataIDs[(r - 1) * ecols + c]
                            if file and pw > 0 and ph > 0 then
                                overlayCount = overlayCount + 1
                                local tex = acquireTexture(overlayTiles, overlayCount, artHolder, "ARTWORK", 1)
                                tex:SetTexture(file, nil, nil, "TRILINEAR")
                                tex:SetTexCoord(0, pw / fw, 0, ph / fh)
                                tex:SetVertexColor(1, 1, 1, 1)
                                tex:ClearAllPoints()
                                tex:SetPoint("TOPLEFT", artHolder, "TOPLEFT", (ox + (c - 1) * tw) * sx, -(oy + (r - 1) * th) * sy)
                                tex:SetSize(pw * sx, ph * sy)
                                tex:Show()
                            end
                        end
                    end
                end
            end
        end
    end
    hideFrom(overlayTiles, overlayCount + 1)
    state.visibleBaseTiles = baseCount
    state.visibleOverlayTiles = overlayCount
end

local function makeQuestPin(index)
    local btn = CreateFrame("Button", nil, overlayHolder)
    btn:SetSize(12, 12)
    btn:SetFrameLevel((call(overlayHolder.GetFrameLevel, overlayHolder) or 3) + 1)
    if btn.RegisterForClicks then btn:RegisterForClicks("LeftButtonUp") end
    if btn.SetPassThroughButtons then pcall(btn.SetPassThroughButtons, btn, "RightButton") end
    btn.bg = btn:CreateTexture(nil, "OVERLAY", nil, 1)
    btn.bg:SetPoint("CENTER")
    btn.bg:SetTexture(CIRCLE)
    btn.icon = btn:CreateTexture(nil, "OVERLAY", nil, 2)
    btn.icon:SetPoint("CENTER")
    btn:SetScript("OnEnter", function(self)
        if not GameTooltip or not self.cluster then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local first = self.cluster.items[1]
        GameTooltip:SetText(first and first.title or "任务")
        for _, q in ipairs(self.cluster.items) do
            local tag = q.kind == "turnin" and "[可交付] " or ""
            local line = (q ~= first and (q.title .. " · ") or "") .. tag .. (q.detail ~= "" and q.detail or "任务目标")
            if q.kind == "turnin" then
                GameTooltip:AddLine(line, 1.0, 0.86, 0.32, true)
            else
                GameTooltip:AddLine(line, 0.90, 0.93, 1.00, true)
            end
        end
        GameTooltip:AddLine("左键点击：导航到此任务点", 0.45, 0.88, 0.68)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function(self)
        if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(self)) then GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", function(self)
        local t = self.cluster and self.cluster.primaryTarget
        if t and NS.StartTransient then
            NS.StartTransient(t)
        end
    end)
    questPins[index] = btn
    return btn
end

local function renderQuests(displayMapID, canvasW, canvasH, forceScan)
    local now = call(GetTime) or 0
    if forceScan or state.questsDirty or state.questMapID ~= displayMapID or (now > 0 and now - state.lastQuestScanAt >= 4) then
        state.questList = NS.BuildZoneMapQuests(displayMapID)
        state.questMapID = displayMapID
        state.questsDirty = false
        state.lastQuestScanAt = now
    end
    local count = 0
    for _, cluster in ipairs(state.questList) do
        count = count + 1
        local pin = questPins[count] or makeQuestPin(count)
        pin.cluster = cluster
        if cluster.kind == "turnin" then
            pin:SetSize(13, 13)
            pin.bg:SetSize(12, 12)
            pin.bg:SetVertexColor(0.03, 0.05, 0.12, 0.78)
            pin.icon:SetTexture(QUEST_TURNIN_ICON)
            pin.icon:SetSize(12, 12)
            pin.icon:SetVertexColor(1, 1, 1, 1)
        else
            pin:SetSize(10, 10)
            pin.bg:SetSize(10, 10)
            pin.bg:SetVertexColor(0.03, 0.05, 0.12, 0.88)
            pin.icon:SetTexture(CIRCLE)
            pin.icon:SetSize(6.5, 6.5)
            pin.icon:SetVertexColor(1.00, 0.76, 0.18, 0.96)
        end
        local qx = clamp(cluster.u * canvasW, 6, canvasW - 6)
        local qy = clamp(cluster.v * canvasH, 6, canvasH - 6)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", overlayHolder, "TOPLEFT", qx, -qy)
        pin:Show()
    end
    hideFrom(questPins, count + 1)
    state.visibleQuestPins = count
end

local function drawSegment(index, x1, y1, x2, y2, active)
    local hasNativeLine = type(overlayHolder.CreateLine) == "function"
    local r, g, b, a = 0.52, 0.65, 1.00, 0.90
    if active then r, g, b, a = 0.30, 0.94, 0.68, 0.98 end
    if hasNativeLine then
        local outline = lineOutlines[index]
        if not outline then
            outline = overlayHolder:CreateLine(nil, "OVERLAY", nil, 3)
            lineOutlines[index] = outline
        end
        outline:SetColorTexture(0.03, 0.05, 0.12, 0.85)
        outline:SetThickness(active and 4.2 or 3.2)
        outline:SetStartPoint("TOPLEFT", overlayHolder, x1, -y1)
        outline:SetEndPoint("TOPLEFT", overlayHolder, x2, -y2)
        outline:Show()

        local core = lineCores[index]
        if not core then
            core = overlayHolder:CreateLine(nil, "OVERLAY", nil, 4)
            lineCores[index] = core
        end
        core:SetColorTexture(r, g, b, a)
        core:SetThickness(active and 2.3 or 1.8)
        core:SetStartPoint("TOPLEFT", overlayHolder, x1, -y1)
        core:SetEndPoint("TOPLEFT", overlayHolder, x2, -y2)
        core:Show()
    else
        local seg = fallbackLines[index]
        if not seg then
            seg = overlayHolder:CreateTexture(nil, "OVERLAY", nil, 4)
            fallbackLines[index] = seg
        end
        local dx, dy = x2 - x1, y2 - y1
        local len = math.sqrt(dx * dx + dy * dy)
        seg:SetColorTexture(r, g, b, a)
        seg:SetSize(math.max(1, len), active and 2.4 or 1.8)
        seg:ClearAllPoints()
        seg:SetPoint("CENTER", overlayHolder, "TOPLEFT", (x1 + x2) * 0.5, -(y1 + y2) * 0.5)
        if seg.SetRotation then seg:SetRotation(math.atan2(-dy, dx)) end
        seg:Show()
    end
end

local function clearRouteVisuals()
    hideFrom(lineOutlines, 1)
    hideFrom(lineCores, 1)
    hideFrom(fallbackLines, 1)
    hideFrom(breadcrumbs, 1)
    hideFrom(pinFrames, 1)
    state.visibleSegments = 0
    state.visiblePins = 0
end

local function renderRoute(displayMapID, px, py, canvasW, canvasH)
    if not NS.DB or not NS.DB.activeID or not coord(px, py) then
        clearRouteVisuals()
        return
    end
    local routeData = NS.BuildZoneMapRoute(displayMapID, px, py)
    local segCount, crumbCount, pinCount = 0, 0, 0
    for _, seg in ipairs(routeData.segments) do
        local x1, y1 = seg.u1 * canvasW, seg.v1 * canvasH
        local x2, y2 = seg.u2 * canvasW, seg.v2 * canvasH
        local dx, dy = x2 - x1, y2 - y1
        local len = math.sqrt(dx * dx + dy * dy)
        if len >= 2 then
            segCount = segCount + 1
            drawSegment(segCount, x1, y1, x2, y2, seg.active)
            if seg.active and len >= 34 then
                local steps = math.min(10, math.floor(len / 28))
                for s = 1, steps do
                    local t = s / (steps + 1)
                    crumbCount = crumbCount + 1
                    local dot = acquireTexture(breadcrumbs, crumbCount, overlayHolder, "OVERLAY", 5)
                    dot:SetTexture(CIRCLE)
                    dot:SetVertexColor(0.84, 1.00, 0.94, 0.92)
                    dot:SetSize(3.5, 3.5)
                    dot:ClearAllPoints()
                    dot:SetPoint("CENTER", overlayHolder, "TOPLEFT", x1 + dx * t, -(y1 + dy * t))
                    dot:Show()
                end
            end
        end
    end
    hideFrom(lineOutlines, segCount + 1)
    hideFrom(lineCores, segCount + 1)
    hideFrom(fallbackLines, segCount + 1)
    hideFrom(breadcrumbs, crumbCount + 1)

    for _, p in ipairs(routeData.pins) do
        pinCount = pinCount + 1
        local marker = pinFrames[pinCount]
        if not marker then
            marker = CreateFrame("Frame", nil, overlayHolder)
            marker:SetFrameLevel((call(overlayHolder.GetFrameLevel, overlayHolder) or 3) + 2)
            marker.outer = marker:CreateTexture(nil, "OVERLAY", nil, 5)
            marker.outer:SetAllPoints()
            marker.outer:SetTexture(CIRCLE)
            marker.inner = marker:CreateTexture(nil, "OVERLAY", nil, 6)
            marker.inner:SetPoint("CENTER")
            marker.inner:SetTexture(CIRCLE)
            pinFrames[pinCount] = marker
        end
        local size, innerSize = 9, 5.5
        local ir, ig, ib = 0.52, 0.68, 1.00
        if p.kind == "destination" then
            size, innerSize = 12, 8
            ir, ig, ib = 0.30, 0.96, 0.70
        elseif p.kind == "edge" then
            size, innerSize = 11, 6.5
            ir, ig, ib = 1.00, 0.66, 0.28
        elseif p.active then
            ir, ig, ib = 0.30, 0.94, 0.68
        end
        marker:SetSize(size, size)
        marker.inner:SetSize(innerSize, innerSize)
        marker.outer:SetVertexColor(0.03, 0.05, 0.12, 0.92)
        marker.inner:SetVertexColor(ir, ig, ib, 1)
        local mx = clamp(p.u * canvasW, size * 0.5, canvasW - size * 0.5)
        local my = clamp(p.v * canvasH, size * 0.5, canvasH - size * 0.5)
        marker:ClearAllPoints()
        marker:SetPoint("CENTER", overlayHolder, "TOPLEFT", mx, -my)
        marker:Show()
    end
    hideFrom(pinFrames, pinCount + 1)
    state.visibleSegments = segCount
    state.visiblePins = pinCount
end

local function applyArrowTexture(arrow)
    local usedAtlas = false
    if type(arrow.SetAtlas) == "function" and C_Texture and type(C_Texture.GetAtlasInfo) == "function" then
        local info = call(C_Texture.GetAtlasInfo, "MinimapArrow")
        if type(info) == "table" then
            local ok = pcall(arrow.SetAtlas, arrow, "MinimapArrow", false)
            usedAtlas = ok
        end
    end
    if not usedAtlas then
        arrow:SetTexture(ARROW_FALLBACK)
    end
end

local function savePosition()
    if not root then return end
    local cfg = dbConfig()
    if not cfg then return end
    local point, _, relativePoint, x, y = root:GetPoint()
    if point then
        cfg.position = {point = point, relativePoint = relativePoint or point, x = x or 0, y = y or 0}
    end
end

local function applyPlacement()
    if not root then return end
    local cfg = dbConfig()
    local pos = cfg and cfg.position or {point = "TOPRIGHT", relativePoint = "TOPRIGHT", x = -238, y = -66}
    root:SetScale(cfg and number(cfg.scale) and cfg.scale or 1.0)
    root:ClearAllPoints()
    root:SetPoint(pos.point or "TOPRIGHT", UIParent, pos.relativePoint or "TOPRIGHT", pos.x or -238, pos.y or -66)
end

-- Resize window width while keeping the top-left corner stationary on screen.
function NS.SetZoneMapWidth(newWidth)
    local cfg = dbConfig()
    if not cfg then return false end
    local oldLeft = root and call(root.GetLeft, root)
    local oldTop = root and call(root.GetTop, root)
    if newWidth == nil then
        cfg.width = nil
    elseif number(newWidth) then
        cfg.width = clamp(math.floor(newWidth + 0.5), MIN_VIEW_W, MAX_VIEW_W)
    else
        return false
    end
    NS.RefreshZoneMap(true)
    if root and number(oldLeft) and number(oldTop) then
        local newLeft = call(root.GetLeft, root)
        local newTop = call(root.GetTop, root)
        local point, _, relativePoint, x, y = root:GetPoint()
        if point and number(newLeft) and number(newTop) then
            root:ClearAllPoints()
            root:SetPoint(point, UIParent, relativePoint or point, (x or 0) + (oldLeft - newLeft), (y or 0) + (oldTop - newTop))
            savePosition()
        end
    end
    return true
end

function NS.StepZoneMapZoom(delta)
    local cfg = dbConfig()
    if not cfg or not number(delta) then return end
    local nextZoom = clamp(math.floor(((cfg.zoom or 1.0) + delta * ZOOM_STEP) * 100 + 0.5) / 100, MIN_ZOOM, MAX_ZOOM)
    if math.abs(nextZoom - (cfg.zoom or 1.0)) < 0.001 then return end
    cfg.zoom = nextZoom
    NS.RefreshZoneMap(true)
end

local function zoomLabel(z)
    if math.abs(z - 1.0) < 0.05 then return "全图" end
    return string.format("%.2gx", z)
end

-- 小地图内嵌快捷搜索（NPC / 物品 / 地名 / 副本 / 任务 / 坐标）：
-- 独立 do...end 词法作用域，避免占用外层函数的 Lua 5.1 60-upvalue 配额，且支持热 /reload 即刻生效。
do
    local SEARCH_HEIGHT, SEARCH_GAP = 20, 1
    local MAX_VISIBLE, MAX_RESULTS, ROW_HEIGHT = 6, 24, 28
    local ui = {
        bar = nil, box = nil, hint = nil, clearBtn = nil, popup = nil,
        rows = {}, footer = nil, empty = nil, results = {}, offset = 0,
        drillQuery = nil, drillTitle = nil,
    }
    local tagColors = {
        ["地名"] = {0.42, 0.86, 0.96},
        ["副本"] = {0.82, 0.64, 1.00},
        ["地点"] = {0.98, 0.82, 0.38},
        ["收藏"] = {1.00, 0.84, 0.32},
        ["NPC"]  = {0.52, 0.92, 0.68},
        ["物品"] = {1.00, 0.72, 0.36},
        ["来源"] = {0.96, 0.78, 0.44},
        ["任务"] = {1.00, 0.88, 0.34},
        ["坐标"] = {0.46, 0.94, 0.78},
        ["路线"] = {0.58, 0.76, 1.00},
        ["返回"] = {0.76, 0.82, 0.94},
    }

    function NS.ZoneMapSearchHeight()
        return SEARCH_HEIGHT + SEARCH_GAP
    end

    local function lower(s)
        return type(s) == "string" and s:gsub("[A-Z]", string.lower) or ""
    end

    local function trim(s)
        if type(s) ~= "string" or (issecretvalue and issecretvalue(s)) then return "" end
        return (s:gsub("^%s+", ""):gsub("%s+$", ""))
    end

    local function formatDistance(d, scope)
        if number(d) and d >= 0 and d < math.huge then
            if d >= 1000 then return string.format("%.1f公里", d / 1000) end
            return string.format("%d米", math.floor(d + 0.5))
        end
        if scope == "other-continent" then return "跨大陆" end
        return ""
    end

    local function navigateToPoint(point)
        if not point or not NS.ValidPoint(point) then return false end
        if point.transient or tostring(point.id or ""):match("^quest:") then
            if NS.StartTransient then return NS.StartTransient(point) end
        end
        if point.id and NS.BuildRoute and NS.StartRoute and not tostring(point.id):match("^quest:") then
            local plan = NS.BuildRoute({point.id})
            if plan and NS.StartRoute(plan) then
                call(NS.RefreshHUD)
                call(NS.RefreshZoneMap, true)
                call(NS.RefreshUI)
                return true
            end
        end
        if NS.Start then
            local ok = NS.Start(point)
            if ok then
                call(NS.RefreshHUD)
                call(NS.RefreshZoneMap, true)
                call(NS.RefreshUI)
                return true
            end
        end
        return false
    end

    local function sortedItemSources(list, context)
        context = context or call(NS.GetLocationContext)
        local out = {}
        for i, src in ipairs(type(list) == "table" and list or {}) do
            local copy = {}
            for k, v in pairs(src) do copy[k] = v end
            local dist, scope = call(NS.MeasurePoint, copy, context)
            copy.distance = number(dist) and dist >= 0 and dist or nil
            copy.scope = scope
            copy.order = i
            out[#out + 1] = copy
        end
        table.sort(out, function(a, b)
            if (a.distance ~= nil) ~= (b.distance ~= nil) then return a.distance ~= nil end
            if a.distance and a.distance ~= b.distance then return a.distance < b.distance end
            if a.zone ~= b.zone then return (a.zone or "") < (b.zone or "") end
            return a.order < b.order
        end)
        return out
    end

    local function collectPlaceLandmarks(key, context, seenPoints, entries)
        local faction = call(UnitFactionGroup, "player")
        local function factionOK(p)
            return not faction or p.faction == "Neutral" or p.faction == "Hostile" or p.faction == faction
        end
        local zoneHubs = {}
        local function considerLandmark(p, isHubService)
            if not NS.ValidPoint(p) or not p.id or seenPoints[p.id] or not factionOK(p) then return end
            local zLower = lower(p.zone or "")
            local nLower = lower(p.name or "")
            local eLower = lower(p.english or "")
            local tLower = lower(p.tags or "")
            local isDungeon = p.category == "dungeons"
            local isCustom = p.category == "custom"
            local isFav = NS.DB and NS.DB.favorites and NS.DB.favorites[p.id] == true
            local isTransit = p.service == "交通站点"

            local score, tag
            if isDungeon and (nLower:find(key, 1, true) or eLower:find(key, 1, true) or tLower:find(key, 1, true) or zLower == key) then
                score = (nLower == key or eLower == key) and 112 or 98
                tag = "副本"
            elseif isCustom and (nLower:find(key, 1, true) or zLower:find(key, 1, true)) then
                score = nLower == key and 114 or 100
                tag = "地点"
            elseif isTransit and (nLower:find(key, 1, true) or zLower == key) then
                local count = zoneHubs[zLower] or 0
                if zLower == key and not nLower:find(key, 1, true) and count >= 2 then return end
                zoneHubs[zLower] = count + 1
                score = nLower:find(key, 1, true) and 104 or 99
                tag = "地名"
            elseif zLower ~= "" and (zLower == key or (#key >= 6 and zLower:find(key, 1, true))) and isHubService then
                local count = zoneHubs[zLower] or 0
                if count >= 3 then return end
                zoneHubs[zLower] = count + 1
                score = zLower == key and 106 or 95
                tag = "地名"
            elseif isFav and nLower:find(key, 1, true) then
                score = 103
                tag = "收藏"
            end
            if not score then return end
            seenPoints[p.id] = true
            local dist, scope = call(NS.MeasurePoint, p, context)
            entries[#entries + 1] = {
                kind = "point",
                tag = tag,
                score = score + (context and p.mapID == context.mapID and 4 or 0),
                point = p,
                title = (zLower == key and tag == "地名" and p.zone and not nLower:find(zLower, 1, true))
                    and (p.zone .. " · " .. (p.name or "")) or (p.name or p.id),
                subtitle = (p.service or "地点") .. (p.zone and p.zone ~= "" and (" · " .. p.zone) or ""),
                right = formatDistance(dist, scope),
                distance = number(dist) and dist >= 0 and dist or nil,
            }
        end

        for _, p in ipairs(NS.DB and NS.DB.custom or {}) do
            considerLandmark(p, true)
        end
        for _, p in ipairs(NS.GetTransitStops and NS.GetTransitStops() or {}) do
            considerLandmark(p, true)
        end
        for _, p in ipairs(NS.Points or {}) do
            local isHub = p.service == "飞行管理员" or p.service == "旅店老板" or p.service == "银行职员" or p.category == "dungeons"
            if isHub or (NS.DB and NS.DB.favorites and NS.DB.favorites[p.id]) then
                local resolved = NS.ResolvePoint and NS.ResolvePoint(p, context) or p
                considerLandmark(resolved, isHub)
            end
        end
    end

    local function collectActiveQuests(key, entries)
        local api = C_QuestLog
        local count = (api and call(api.GetNumQuestLogEntries)) or call(GetNumQuestLogEntries) or 0
        if not number(count) or count <= 0 then return end
        local seen = {}
        for i = 1, math.min(count, 200) do
            local qid, title, isHeader
            if api and type(api.GetInfo) == "function" then
                local info = call(api.GetInfo, i)
                if type(info) == "table" then qid, title, isHeader = info.questID, info.title, info.isHeader end
            elseif type(GetQuestLogTitle) == "function" then
                local t, _, _, h, _, _, _, id = call(GetQuestLogTitle, i)
                qid, title, isHeader = id, t, h
            end
            if not isHeader and number(qid) and qid > 0 and not seen[qid] then
                seen[qid] = true
                local cleanTitle = NS.CleanText(title, 120)
                local tLower = lower(cleanTitle)
                if cleanTitle ~= "" and (tLower:find(key, 1, true) or tostring(qid) == key) then
                    local ready = (api and call(api.ReadyForTurnIn, qid) == true) or (api and call(api.IsComplete, qid) == true)
                    entries[#entries + 1] = {
                        kind = "quest",
                        tag = "任务",
                        score = (tLower == key and 110 or 93),
                        questID = qid,
                        title = cleanTitle,
                        subtitle = ready and "已完成 · 点击导航交付位置" or "进行中任务 · 点击定位目标",
                        right = ready and "可交付" or "任务",
                    }
                end
            end
        end
    end

    function NS.QuickSearchZoneMap(rawQuery)
        local raw = trim(rawQuery)
        if raw == "" then return {} end
        local itemLinkID = raw:match("|Hitem:(%d+)")
        local clean = itemLinkID or NS.CleanText(raw:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), 120)
        clean = trim(clean)
        if clean == "" then return {} end

        local key = lower(clean)
        local context = call(NS.GetLocationContext)
        local entries = {}
        local seenPoints = {}

        if not itemLinkID and NS.ParseCoordinateInput and clean:match("%d") then
            local parsed = NS.ParseCoordinateInput(clean, context and context.mapID or nil)
            if parsed and NS.ValidPoint(parsed) then
                local mapInfo = C_Map and call(C_Map.GetMapInfo, parsed.mapID)
                local zoneName = type(mapInfo) == "table" and NS.CleanText(mapInfo.name, 60) or ("地图 " .. parsed.mapID)
                entries[#entries + 1] = {
                    kind = "coord",
                    tag = "坐标",
                    score = 130,
                    coordInput = parsed,
                    title = string.format("%s (%.1f, %.1f)", parsed.name or "坐标目标", parsed.x * 100, parsed.y * 100),
                    subtitle = "直接前往坐标 · " .. zoneName,
                    right = "导航",
                }
            end
        end

        if not itemLinkID and (clean:find(";", 1, true) or clean:find("；", 1, true) or clean:find("->", 1, true) or clean:find("→", 1, true)) then
            entries[#entries + 1] = {
                kind = "route",
                tag = "路线",
                score = 125,
                query = clean,
                title = clean,
                subtitle = "打开多站路线规划并逐步选点",
                right = "规划",
            }
        end

        if not itemLinkID then
            collectPlaceLandmarks(key, context, seenPoints, entries)
            collectActiveQuests(key, entries)
        end

        if NS.SearchItems then
            local items = NS.SearchItems(itemLinkID or clean, 8) or {}
            for idx, item in ipairs(items) do
                local iLower = lower(item.name or "")
                local iScore = 82 - math.min(idx, 6)
                if itemLinkID or tostring(item.id) == key or iLower == key then
                    iScore = 111
                elseif iLower:sub(1, #key) == key then
                    iScore = 96
                end
                local sub = "普通物品 · 点击查看掉落/商人并导航"
                if item.isQuest and type(item.quests) == "table" and item.quests[1] then
                    sub = "任务物品 · " .. (item.quests[1].name or "关联任务")
                end
                entries[#entries + 1] = {
                    kind = "item",
                    tag = "物品",
                    score = iScore,
                    itemID = item.id,
                    title = item.name or ("物品 " .. tostring(item.id)),
                    subtitle = sub,
                    right = item.sourceCount and (item.sourceCount .. "处") or "查来源",
                }
            end
        end

        if not itemLinkID then
            local searchFn = NS.FuzzySearch or NS.Search
            if searchFn then
                local points = searchFn(clean, {
                    sort = "distance", faction = "own",
                    includeTransit = true, includeCustom = true, limit = 18,
                }) or {}
                for idx, p in ipairs(points) do
                    if p.id and not seenPoints[p.id] then
                        seenPoints[p.id] = true
                        local tag = p.category == "dungeons" and "副本"
                            or p.category == "custom" and "地点"
                            or p.service == "交通站点" and "地名"
                            or (NS.DB and NS.DB.favorites and NS.DB.favorites[p.id] and "收藏")
                            or "NPC"
                        local base = p.matchScore or 78
                        if context and p.mapID == context.mapID then base = base + 5 end
                        if p.faction == "Hostile" and base < 95 then base = base - 4 end
                        entries[#entries + 1] = {
                            kind = "point",
                            tag = tag,
                            score = base - idx * 0.15,
                            point = p,
                            title = p.name or p.id,
                            subtitle = (p.service or "NPC") .. (p.zone and p.zone ~= "" and (" · " .. p.zone) or ""),
                            right = formatDistance(p.distance, p.scope),
                            distance = p.distance,
                        }
                    end
                end
            end
        end

        table.sort(entries, function(a, b)
            if math.abs((a.score or 0) - (b.score or 0)) > 0.5 then
                return (a.score or 0) > (b.score or 0)
            end
            if (a.distance ~= nil) ~= (b.distance ~= nil) then return a.distance ~= nil end
            if a.distance and b.distance and a.distance ~= b.distance then return a.distance < b.distance end
            return (a.title or "") < (b.title or "")
        end)

        while #entries > MAX_RESULTS do entries[#entries] = nil end
        return entries
    end

    function NS.HideZoneMapSearchPopup()
        if ui.popup then ui.popup:Hide() end
        if ui.box and ui.box.ClearFocus then ui.box:ClearFocus() end
    end

    local function refreshPopupRows()
        local popup = ui.popup
        if not popup then return end
        local list = ui.results or {}
        if #list == 0 then
            for i = 1, MAX_VISIBLE do ui.rows[i]:Hide() end
            ui.empty:Show()
            local itemStatus = NS.ItemIndexStatus and NS.ItemIndexStatus()
            ui.empty:SetText(itemStatus == "building"
                and "未找到匹配项（普通物品索引建立中…）"
                or "没有找到匹配的 NPC、物品或地名")
            ui.footer:Hide()
            popup:SetHeight(38)
            popup:Show()
            return
        end
        ui.empty:Hide()
        local maxOffset = math.max(0, #list - MAX_VISIBLE)
        if ui.offset < 0 then ui.offset = 0 end
        if ui.offset > maxOffset then ui.offset = maxOffset end
        local shownCount = math.min(MAX_VISIBLE, #list)
        local popW = popup:GetWidth() or 248
        for i = 1, MAX_VISIBLE do
            local row = ui.rows[i]
            local entry = list[ui.offset + i]
            if entry then
                row.entry = entry
                row:SetWidth(popW - 6)
                local tc = tagColors[entry.tag] or tagColors["NPC"]
                row.tag:SetText("[" .. (entry.tag or "目标") .. "]")
                row.tag:SetTextColor(tc[1], tc[2], tc[3], 1)
                row.title:SetText(entry.title or "")
                row.title:SetWidth(math.max(80, popW - 102))
                row.sub:SetText(entry.subtitle or "")
                row.sub:SetWidth(math.max(90, popW - 72))
                row.right:SetText(entry.right or "")
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", popup, "TOPLEFT", 3, -(3 + (i - 1) * ROW_HEIGHT))
                row:Show()
            else
                row.entry = nil
                row:Hide()
            end
        end
        local totalH = 6 + shownCount * ROW_HEIGHT
        if #list > MAX_VISIBLE then
            ui.footer:SetText(string.format("滚轮翻页 %d-%d / %d · 左键导航 · 右键看大地图",
                ui.offset + 1, ui.offset + shownCount, #list))
            ui.footer:Show()
            totalH = totalH + 16
        else
            ui.footer:Hide()
        end
        popup:SetHeight(totalH)
        popup:Show()
    end

    local function showItemDrilldown(itemID, queryText)
        local record = NS.GetItemInfo and NS.GetItemInfo(itemID)
        if not record then return false end
        local sources = sortedItemSources(record.sources)
        if #sources == 1 then
            navigateToPoint(sources[1])
            NS.HideZoneMapSearchPopup()
            return true
        end
        ui.drillQuery = queryText
        ui.drillTitle = record.name
        local list = {
            {
                kind = "back",
                tag = "返回",
                title = "‹ 返回「" .. (queryText or record.name) .. "」搜索结果",
                subtitle = #sources > 0
                    and (record.name .. " · 共 " .. #sources .. " 处参考来源（选一处直接导航）")
                    or (record.name .. " · 暂无已收录来源（普通物品需 Questie 就绪）"),
                right = "",
            },
        }
        for _, src in ipairs(sources) do
            list[#list + 1] = {
                kind = "point",
                tag = "来源",
                point = src,
                title = (src.sourceLabel or "来源") .. " · " .. (src.name or record.name),
                subtitle = (src.zone or ("地图 " .. tostring(src.mapID)))
                    .. (src.spawnCount and src.spawnCount > 1 and ("（" .. src.spawnCount .. "处刷新）") or ""),
                right = formatDistance(src.distance, src.scope),
            }
        end
        ui.results = list
        ui.offset = 0
        refreshPopupRows()
        return true
    end

    local function executeEntry(entry, mouseButton)
        if not entry then return false end
        if entry.kind == "back" then
            local q = ui.drillQuery or (ui.box and ui.box:GetText()) or ""
            ui.drillQuery, ui.drillTitle = nil, nil
            ui.results = NS.QuickSearchZoneMap(q)
            ui.offset = 0
            refreshPopupRows()
            return true
        end
        if mouseButton == "RightButton" then
            if entry.point and NS.ShowOnMap then
                NS.ShowOnMap(entry.point)
                NS.HideZoneMapSearchPopup()
                return true
            end
            return false
        end
        if entry.kind == "point" and entry.point then
            navigateToPoint(entry.point)
            NS.HideZoneMapSearchPopup()
            return true
        elseif entry.kind == "item" and entry.itemID then
            local q = ui.box and ui.box:GetText() or entry.title
            return showItemDrilldown(entry.itemID, q)
        elseif entry.kind == "quest" and entry.questID then
            NS.HideZoneMapSearchPopup()
            if NS.OpenQuestNavigation then NS.OpenQuestNavigation(entry.questID) end
            return true
        elseif entry.kind == "coord" and entry.coordInput then
            local c = entry.coordInput
            local p = NS.AddCustom and NS.AddCustom(c.name, c.mapID, c.x, c.y)
            if p then navigateToPoint(p) end
            NS.HideZoneMapSearchPopup()
            return true
        elseif entry.kind == "route" and entry.query then
            NS.HideZoneMapSearchPopup()
            if NS.OpenRoutePlanner then NS.OpenRoutePlanner(entry.query) end
            return true
        end
        return false
    end

    local function runSearchNow(queryText)
        local q = trim(queryText)
        if ui.clearBtn then ui.clearBtn:SetShown(q ~= "") end
        if ui.hint then ui.hint:SetShown(q == "") end
        ui.drillQuery, ui.drillTitle = nil, nil
        if q == "" then
            ui.results = {}
            if ui.popup then ui.popup:Hide() end
            return
        end
        ui.results = NS.QuickSearchZoneMap(q)
        ui.offset = 0
        if ui.popup then
            local barW = ui.bar and call(ui.bar.GetWidth, ui.bar) or 221
            ui.popup:SetWidth(math.max(248, barW))
        end
        refreshPopupRows()
    end

    function NS.SelectZoneMapSearchResult(index, mouseButton)
        local entry = ui.results and ui.results[index]
        return executeEntry(entry, mouseButton or "LeftButton")
    end

    function NS.SyncZoneMapSearch(viewW, collapsed, alpha)
        if not ui.bar then return end
        if collapsed then
            ui.bar:Hide()
            NS.HideZoneMapSearchPopup()
            return
        end
        ui.bar:Show()
        local a = number(alpha) and alpha or 0.68
        ui.bar:SetBackdropColor(0.04, 0.06, 0.11, math.max(0.36, math.min(0.82, a * 0.68)))
        ui.bar:SetBackdropBorderColor(0.22, 0.28, 0.44, math.max(0.22, math.min(0.55, a * 0.50)))
        if ui.popup and number(viewW) and viewW > 0 then
            ui.popup:SetWidth(math.max(248, viewW))
            if ui.popup:IsShown() then refreshPopupRows() end
        end
    end

    function NS.AttachZoneMapSearch(rootFrame, _, pad)
        if ui.bar then return ui.bar end
        pad = pad or 2
        local bar = CreateFrame("Frame", nil, rootFrame, "BackdropTemplate")
        bar:SetPoint("TOPLEFT", rootFrame, "TOPLEFT", pad, -(pad + HEADER_HEIGHT + SEARCH_GAP))
        bar:SetPoint("TOPRIGHT", rootFrame, "TOPRIGHT", -pad, -(pad + HEADER_HEIGHT + SEARCH_GAP))
        bar:SetHeight(SEARCH_HEIGHT)
        bar:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
        bar:SetBackdropColor(0.04, 0.06, 0.11, 0.46)
        bar:SetBackdropBorderColor(0.22, 0.28, 0.44, 0.34)
        bar:EnableMouse(true)

        local box = CreateFrame("EditBox", nil, bar)
        box:SetPoint("TOPLEFT", bar, "TOPLEFT", 6, -1)
        box:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -18, 1)
        if box.SetFontObject then pcall(box.SetFontObject, box, "GameFontHighlightSmall") end
        local okFace, face = false, nil
        if box.GetFont then okFace, face = pcall(box.GetFont, box) end
        if not okFace or type(face) ~= "string" then face = nil end
        if face and face ~= "" and box.SetFont then pcall(box.SetFont, box, face, 11, "") end
        if box.SetTextColor then pcall(box.SetTextColor, box, 0.94, 0.96, 1.00) end
        if box.SetAutoFocus then pcall(box.SetAutoFocus, box, false) end
        if box.SetMaxLetters then pcall(box.SetMaxLetters, box, 160) end

        local function applyFont(fs, sz)
            if fs and face and face ~= "" and fs.SetFont then
                pcall(fs.SetFont, fs, face, sz, "")
            end
        end

        local hint = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        applyFont(hint, 10)
        hint:SetPoint("LEFT", bar, "LEFT", 6, 0)
        hint:SetPoint("RIGHT", bar, "RIGHT", -18, 0)
        hint:SetJustifyH("LEFT")
        hint:SetWordWrap(false)
        hint:SetTextColor(0.56, 0.62, 0.78, 0.90)
        hint:SetText("搜 NPC / 物品 / 地名…")

        local clearBtn = CreateFrame("Button", nil, bar)
        clearBtn:SetSize(16, SEARCH_HEIGHT - 2)
        clearBtn:SetPoint("RIGHT", bar, "RIGHT", -1, 0)
        clearBtn.label = clearBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        applyFont(clearBtn.label, 10)
        clearBtn.label:SetPoint("CENTER")
        clearBtn.label:SetTextColor(0.72, 0.78, 0.92, 1)
        clearBtn.label:SetText("×")
        clearBtn:Hide()
        clearBtn:SetScript("OnClick", function()
            box:SetText("")
            runSearchNow("")
            if box.ClearFocus then box:ClearFocus() end
        end)

        local popup = CreateFrame("Frame", "MyForeverNavigatorZoneMapSearchPopup", UIParent, "BackdropTemplate")
        popup:SetSize(248, 40)
        popup:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -2)
        applyLayer(popup, { above = bar, raise = 20 })
        popup:SetClampedToScreen(true)
        popup:EnableMouse(true)
        popup:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
        popup:SetBackdropColor(0.05, 0.07, 0.13, 0.95)
        popup:SetBackdropBorderColor(0.28, 0.36, 0.56, 0.85)
        if popup.EnableMouseWheel then
            popup:EnableMouseWheel(true)
            popup:SetScript("OnMouseWheel", function(_, delta)
                ui.offset = ui.offset - (delta > 0 and 2 or -2)
                refreshPopupRows()
            end)
        end
        popup:Hide()

        for i = 1, MAX_VISIBLE do
            local row = CreateFrame("Button", nil, popup, "BackdropTemplate")
            row:SetSize(242, ROW_HEIGHT - 1)
            if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
            row:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
            row:SetBackdropColor(0.10, 0.14, 0.24, 0)

            row.tag = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if type(face) == "string" and face ~= "" and row.tag.SetFont then row.tag:SetFont(face, 10, "") end
            row.tag:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -2)
            row.tag:SetJustifyH("LEFT")

            row.title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if type(face) == "string" and face ~= "" and row.title.SetFont then row.title:SetFont(face, 11, "") end
            row.title:SetPoint("TOPLEFT", row.tag, "TOPRIGHT", 3, 0)
            row.title:SetJustifyH("LEFT")
            row.title:SetWordWrap(false)
            row.title:SetTextColor(0.94, 0.96, 1.00, 1)

            row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if type(face) == "string" and face ~= "" and row.right.SetFont then row.right:SetFont(face, 10, "") end
            row.right:SetPoint("TOPRIGHT", row, "TOPRIGHT", -5, -2)
            row.right:SetJustifyH("RIGHT")
            row.right:SetTextColor(0.46, 0.88, 0.72, 1)

            row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if type(face) == "string" and face ~= "" and row.sub.SetFont then row.sub:SetFont(face, 9, "") end
            row.sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 5, 2)
            row.sub:SetJustifyH("LEFT")
            row.sub:SetWordWrap(false)
            row.sub:SetTextColor(0.64, 0.70, 0.84, 1)

            row:SetScript("OnEnter", function(self)
                self:SetBackdropColor(0.16, 0.22, 0.36, 0.75)
            end)
            row:SetScript("OnLeave", function(self)
                self:SetBackdropColor(0.10, 0.14, 0.24, 0)
            end)
            row:SetScript("OnClick", function(self, btn)
                executeEntry(self.entry, btn)
            end)
            ui.rows[i] = row
        end

        local empty = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        if type(face) == "string" and face ~= "" and empty.SetFont then empty:SetFont(face, 10, "") end
        empty:SetPoint("CENTER", popup, "CENTER", 0, 0)
        empty:SetTextColor(0.64, 0.70, 0.84, 1)
        empty:Hide()

        local footer = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        if type(face) == "string" and face ~= "" and footer.SetFont then footer:SetFont(face, 9, "") end
        footer:SetPoint("BOTTOMLEFT", popup, "BOTTOMLEFT", 6, 3)
        footer:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -6, 3)
        footer:SetJustifyH("CENTER")
        footer:SetTextColor(0.54, 0.62, 0.78, 0.92)
        footer:Hide()

        box:SetScript("OnEscapePressed", function(self)
            if self.ClearFocus then self:ClearFocus() end
            popup:Hide()
        end)
        box:SetScript("OnEnterPressed", function(self)
            local text = self:GetText() or ""
            runSearchNow(text)
            if ui.results and ui.results[1] then
                executeEntry(ui.results[1], "LeftButton")
            end
            if self.ClearFocus then self:ClearFocus() end
        end)
        box:SetScript("OnEditFocusGained", function(self)
            bar:SetBackdropBorderColor(0.42, 0.76, 0.96, 0.78)
            local text = trim(self:GetText() or "")
            if text ~= "" then runSearchNow(text) end
        end)
        box:SetScript("OnEditFocusLost", function()
            bar:SetBackdropBorderColor(0.22, 0.28, 0.44, 0.34)
        end)
        box:SetScript("OnTextChanged", function(self, userInput)
            local value = self:GetText() or ""
            local cleanVal = trim(value)
            hint:SetShown(cleanVal == "")
            clearBtn:SetShown(cleanVal ~= "")
            if cleanVal == "" then
                ui.results = {}
                popup:Hide()
                return
            end
            if userInput and C_Timer and type(C_Timer.After) == "function" then
                local snapshot = value
                C_Timer.After(0.15, function()
                    if (box:GetText() or "") == snapshot then
                        runSearchNow(snapshot)
                    end
                end)
            else
                runSearchNow(value)
            end
        end)

        ui.bar, ui.box, ui.hint, ui.clearBtn, ui.popup, ui.empty, ui.footer =
            bar, box, hint, clearBtn, popup, empty, footer
        bar.controls = ui
        return bar
    end
end

function NS.RefreshZoneMap(force)
    if not root or not viewport then return false end
    local cfg = dbConfig()
    if not cfg or cfg.shown == false then
        if NS.HideZoneMapSearchPopup then NS.HideZoneMapSearchPopup() end
        root:Hide()
        return false
    end
    root:Show()
    local searchH = NS.ZoneMapSearchHeight and NS.ZoneMapSearchHeight() or 0

    local mapID, art, px, py, zoneName = NS.ResolveZoneMapDisplay()
    local zoom = clamp(number(cfg.zoom) and cfg.zoom or 1.0, MIN_ZOOM, MAX_ZOOM)
    local alpha = clamp(number(cfg.alpha) and cfg.alpha or 0.68, 0.25, 0.95)
    local collapsed = cfg.collapsed == true
    header.zoomBtn.label:SetText(zoomLabel(zoom))
    if header.collapseBtn then
        header.collapseBtn.label:SetText(collapsed and "展" or "收")
    end
    header.alphaBtn:SetShown(not collapsed)
    header.zoomInBtn:SetShown(not collapsed)
    header.zoomBtn:SetShown(not collapsed)
    header.zoomOutBtn:SetShown(not collapsed)

    if collapsed then
        local aspect = art and clamp(art.layerWidth / art.layerHeight, 1.0, 2.0) or 1.5
        local viewW, _ = computeViewSize(aspect, cfg)
        local collapsedH = HEADER_HEIGHT + PAD * 2
        if state.viewW ~= viewW or state.collapsed ~= true then
            local oldTop = call(root.GetTop, root)
            local oldLeft = call(root.GetLeft, root)
            root:SetSize(viewW + PAD * 2, collapsedH)
            header.title:SetWidth(math.max(60, viewW - 44))
            state.viewW, state.viewH, state.collapsed = viewW, 0, true
            if number(oldTop) and number(oldLeft) then
                local newTop = call(root.GetTop, root)
                local newLeft = call(root.GetLeft, root)
                local point, _, relativePoint, x, y = root:GetPoint()
                if point and number(newTop) and number(newLeft) then
                    root:ClearAllPoints()
                    root:SetPoint(point, UIParent, relativePoint or point, (x or 0) + (oldLeft - newLeft), (y or 0) + (oldTop - newTop))
                end
            end
        end
        if NS.SyncZoneMapSearch then NS.SyncZoneMapSearch(viewW, true, alpha) end
        viewport:Hide()
        resizeGrip:Hide()
        header:SetBackdropColor(0.05, 0.07, 0.12, clamp(alpha * 0.80, 0.40, 0.86))
        root:SetBackdropColor(0.05, 0.07, 0.12, clamp(alpha * 0.45, 0.20, 0.55))
        if coord(px, py) then
            header.title:SetText(string.format("%s %.1f,%.1f", zoneName ~= "" and zoneName or "小地图", px * 100, py * 100))
        else
            header.title:SetText(zoneName and zoneName ~= "" and zoneName or "小地图")
        end
        return true
    end

    viewport:Show()
    resizeGrip:Show()

    if not mapID or not art then
        local defaultW, defaultH = computeViewSize(1.5, cfg)
        if state.viewW ~= defaultW or state.viewH ~= defaultH or state.collapsed then
            state.viewW, state.viewH, state.mapID, state.collapsed = defaultW, defaultH, nil, false
            root:SetSize(defaultW + PAD * 2, defaultH + HEADER_HEIGHT + searchH + PAD * 2)
            viewport:SetSize(defaultW, defaultH)
        end
        if NS.SyncZoneMapSearch then NS.SyncZoneMapSearch(defaultW, false, alpha) end
        hideFrom(baseTiles, 1)
        hideFrom(overlayTiles, 1)
        hideFrom(questPins, 1)
        state.visibleQuestPins = 0
        clearRouteVisuals()
        playerArrow:Hide()
        playerHalo:Hide()
        emptyLabel:SetText(call(IsInInstance) == true and "副本内暂无区域大地图" or "当前区域暂无大地图")
        emptyLabel:Show()
        header.title:SetText("小地图")
        return false
    end

    emptyLabel:Hide()
    local aspect = clamp(art.layerWidth / art.layerHeight, 1.0, 2.0)
    state.aspect = aspect
    local viewW, viewH = computeViewSize(aspect, cfg)
    local canvasW, canvasH = viewW * zoom, viewH * zoom

    local rebuildArt = force or state.mapID ~= mapID or state.viewW ~= viewW or state.viewH ~= viewH
        or state.collapsed == true or math.abs(state.zoom - zoom) > 0.001 or state.explorationDirty
    if state.viewW ~= viewW or state.viewH ~= viewH or state.collapsed == true then
        local oldTop = state.collapsed == true and call(root.GetTop, root) or nil
        local oldLeft = state.collapsed == true and call(root.GetLeft, root) or nil
        root:SetSize(viewW + PAD * 2, viewH + HEADER_HEIGHT + searchH + PAD * 2)
        viewport:SetSize(viewW, viewH)
        header.title:SetWidth(math.max(48, viewW - 116))
        state.collapsed = false
        if number(oldTop) and number(oldLeft) then
            local newTop = call(root.GetTop, root)
            local newLeft = call(root.GetLeft, root)
            local point, _, relativePoint, x, y = root:GetPoint()
            if point and number(newTop) and number(newLeft) then
                root:ClearAllPoints()
                root:SetPoint(point, UIParent, relativePoint or point, (x or 0) + (oldLeft - newLeft), (y or 0) + (oldTop - newTop))
            end
        end
    end
    if NS.SyncZoneMapSearch then NS.SyncZoneMapSearch(viewW, false, alpha) end
    if rebuildArt then
        artHolder:SetSize(canvasW, canvasH)
        overlayHolder:SetSize(canvasW, canvasH)
        renderMapArt(mapID, art, canvasW, canvasH)
        state.mapID, state.viewW, state.viewH = mapID, viewW, viewH
        state.canvasW, state.canvasH, state.zoom = canvasW, canvasH, zoom
        state.explorationDirty = false
    end

    if math.abs(state.alpha - alpha) > 0.001 or rebuildArt then
        state.alpha = alpha
        artHolder:SetAlpha(alpha)
        root:SetBackdropColor(0.05, 0.07, 0.12, clamp(alpha * 0.35, 0.14, 0.45))
        root:SetBackdropBorderColor(0.22, 0.27, 0.42, clamp(alpha * 0.45, 0.18, 0.50))
        header:SetBackdropColor(0.05, 0.07, 0.12, clamp(alpha * 0.72, 0.32, 0.78))
    end

    local panX, panY = 0, 0
    if zoom > 1.001 and coord(px, py) then
        panX = clamp(viewW * 0.5 - px * canvasW, viewW - canvasW, 0)
        panY = clamp(viewH * 0.5 - py * canvasH, viewH - canvasH, 0)
    end
    artHolder:ClearAllPoints()
    artHolder:SetPoint("TOPLEFT", viewport, "TOPLEFT", panX, -panY)
    overlayHolder:ClearAllPoints()
    overlayHolder:SetPoint("TOPLEFT", viewport, "TOPLEFT", panX, -panY)

    renderQuests(mapID, canvasW, canvasH, rebuildArt)

    local facing = call(GetPlayerFacing)
    if number(facing) then state.lastValidFacing = facing end
    if coord(px, py) then
        local ax, ay = px * canvasW, -py * canvasH
        playerHalo:ClearAllPoints()
        playerHalo:SetPoint("CENTER", overlayHolder, "TOPLEFT", ax, ay)
        playerHalo:Show()
        playerArrow:ClearAllPoints()
        playerArrow:SetPoint("CENTER", overlayHolder, "TOPLEFT", ax, ay)
        if playerArrow.SetRotation then
            playerArrow:SetRotation(number(facing) and facing or state.lastValidFacing or 0)
        end
        playerArrow:Show()
        header.title:SetText(string.format("%s %.1f,%.1f", zoneName ~= "" and zoneName or "小地图", px * 100, py * 100))
    else
        playerArrow:Hide()
        playerHalo:Hide()
        header.title:SetText(zoneName ~= "" and zoneName or "小地图")
    end

    local route = NS.GetActiveRoute and NS.GetActiveRoute()
    local routeKey = tostring(NS.DB and NS.DB.activeID or "") .. ":" .. tostring(route and route.index or 0)
        .. ":" .. tostring(route and route.complete or false)
    local moved = not state.lastPX or not px or math.abs(px - state.lastPX) > 0.0002 or math.abs(py - state.lastPY) > 0.0002
    if rebuildArt or moved or routeKey ~= state.lastRouteKey then
        renderRoute(mapID, px, py, canvasW, canvasH)
        state.lastRouteKey = routeKey
    end
    state.lastPX, state.lastPY, state.lastFacing = px, py, facing
    return true
end

function NS.UpdateZoneMap()
    if not root or not root:IsShown() then return end
    if resizing then
        local cx, _ = call(GetCursorPosition)
        if number(cx) and resizing.effScale > 0 then
            local nextW = resizing.startW + (cx - resizing.startX) / resizing.effScale
            NS.SetZoneMapWidth(nextW)
        end
        return
    end
    NS.RefreshZoneMap(false)
end

function NS.OnZoneMapExplorationUpdated()
    state.explorationDirty = true
    if root and root:IsShown() then NS.RefreshZoneMap(true) end
end

function NS.OnZoneMapQuestsUpdated()
    state.questsDirty = true
    if root and root:IsShown() then NS.RefreshZoneMap(false) end
end

function NS.ToggleZoneMap(forceShown)
    local cfg = dbConfig()
    if not cfg then return false end
    if type(forceShown) == "boolean" then cfg.shown = forceShown
    else cfg.shown = not cfg.shown end
    if not root and NS.CreateZoneMap then NS.CreateZoneMap() end
    NS.RefreshZoneMap(true)
    call(NS.RefreshUI)
    return cfg.shown
end

function NS.ToggleZoneMapCollapse(forceCollapsed)
    local cfg = dbConfig()
    if not cfg then return false end
    if type(forceCollapsed) == "boolean" then cfg.collapsed = forceCollapsed
    else cfg.collapsed = not cfg.collapsed end
    cfg.shown = true
    if not root and NS.CreateZoneMap then NS.CreateZoneMap() end
    NS.RefreshZoneMap(true)
    savePosition()
    return cfg.collapsed
end

function NS.ResetZoneMap()
    local cfg = dbConfig()
    if not cfg then return end
    cfg.shown = true
    cfg.collapsed = false
    cfg.alpha = 0.68
    cfg.zoom = 1.0
    cfg.scale = 1.0
    cfg.width = nil
    cfg.position = {point = "TOPRIGHT", relativePoint = "TOPRIGHT", x = -238, y = -66}
    applyPlacement()
    NS.RefreshZoneMap(true)
    call(NS.RefreshUI)
end

local function makeHeaderButton(parent, caption, width, xOffset, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, HEADER_HEIGHT - 2)
    b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", xOffset, -1)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local face = b.label.GetFont and b.label:GetFont()
    if type(face) == "string" and face ~= "" and b.label.SetFont then b.label:SetFont(face, 10, "") end
    b.label:SetPoint("CENTER")
    b.label:SetTextColor(0.76, 0.80, 0.92, 1)
    b.label:SetText(caption)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self) self.label:SetTextColor(1, 0.92, 0.68, 1) end)
    b:SetScript("OnLeave", function(self) self.label:SetTextColor(0.76, 0.80, 0.92, 1) end)
    return b
end

function NS.CreateZoneMap()
    if root then return root end
    local Style = MyForeverStyle
    root = CreateFrame("Frame", "MyForeverNavigatorZoneMap", UIParent, "BackdropTemplate")
    root:SetSize(225, 169)
    applyLayer(root)
    root:SetClampedToScreen(true)
    root:SetMovable(true)
    root:EnableMouse(false)
    root:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    root:SetBackdropColor(0.05, 0.07, 0.12, 0.24)
    root:SetBackdropBorderColor(0.22, 0.27, 0.42, 0.30)

    header = CreateFrame("Frame", nil, root, "BackdropTemplate")
    header:SetPoint("TOPLEFT", PAD, -PAD)
    header:SetPoint("TOPRIGHT", -PAD, -PAD)
    header:SetHeight(HEADER_HEIGHT)
    header:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8"})
    header:SetBackdropColor(0.05, 0.07, 0.12, 0.48)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    local lastHeaderClick = 0
    local headerDragged = false
    header:SetScript("OnDragStart", function()
        headerDragged = true
        root:StartMoving()
        mfLayout("BeginDrag", root)
    end)
    header:SetScript("OnDragStop", function()
        root:StopMovingOrSizing()
        mfLayout("SnapToGrid", root)
        savePosition()
    end)
    header:SetScript("OnMouseUp", function(_, btn)
        if headerDragged then
            headerDragged = false
            return
        end
        if btn == "LeftButton" then
            local now = call(GetTime) or 0
            if now > 0 and now - lastHeaderClick <= 0.35 then
                lastHeaderClick = 0
                NS.ToggleZoneMapCollapse()
            else
                lastHeaderClick = now
            end
        end
    end)

    header.title = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local face = header.title.GetFont and header.title:GetFont()
    if type(face) == "string" and face ~= "" and header.title.SetFont then header.title:SetFont(face, 11, "") end
    header.title:SetPoint("LEFT", header, "LEFT", 6, 0)
    header.title:SetWidth(105)
    header.title:SetJustifyH("LEFT")
    header.title:SetWordWrap(false)
    header.title:SetTextColor(0.90, 0.93, 1.00, 0.95)
    header.title:SetText("小地图")

    header.closeBtn = makeHeaderButton(header, "×", 16, -2, function()
        NS.ToggleZoneMap(false)
        if Style and Style.Toast and NS.Launcher then
            Style.Toast(NS.Launcher, "已隐藏导航小地图（/mynav map 可重开）", "info")
        end
    end)
    header.collapseBtn = makeHeaderButton(header, "收", 18, -18, function()
        NS.ToggleZoneMapCollapse()
    end)
    header.alphaBtn = makeHeaderButton(header, "透", 18, -36, function()
        local cfg = dbConfig()
        if not cfg then return end
        local idx = 1
        for i, v in ipairs(ALPHA_STEPS) do
            if math.abs((cfg.alpha or 0.68) - v) < 0.05 then idx = i; break end
        end
        cfg.alpha = ALPHA_STEPS[idx % #ALPHA_STEPS + 1]
        NS.RefreshZoneMap(true)
    end)
    header.zoomInBtn = makeHeaderButton(header, "+", 15, -54, function()
        NS.StepZoneMapZoom(1)
    end)
    header.zoomBtn = makeHeaderButton(header, "全图", 28, -69, function(_, btn)
        local cfg = dbConfig()
        if not cfg then return end
        if btn == "RightButton" or (cfg.zoom or 1.0) >= 2.4 then
            cfg.zoom = 1.0
        elseif (cfg.zoom or 1.0) < 1.5 then
            cfg.zoom = 1.75
        else
            cfg.zoom = 2.5
        end
        NS.RefreshZoneMap(true)
    end)
    header.zoomOutBtn = makeHeaderButton(header, "-", 15, -97, function()
        NS.StepZoneMapZoom(-1)
    end)

    root:SetScript("OnHide", function()
        if NS.HideZoneMapSearchPopup then NS.HideZoneMapSearchPopup() end
    end)

    viewport = CreateFrame("Frame", nil, root)
    viewport:SetPoint("TOPLEFT", PAD, -(PAD + HEADER_HEIGHT))
    viewport:SetSize(221, 147)
    -- Left/right clicks pass straight through to the 3D world; mouse wheel zooms!
    viewport:EnableMouse(false)
    if viewport.SetMouseClickEnabled then pcall(viewport.SetMouseClickEnabled, viewport, false) end
    if viewport.EnableMouseWheel then
        viewport:EnableMouseWheel(true)
        viewport:SetScript("OnMouseWheel", function(_, delta)
            if IsControlKeyDown and IsControlKeyDown() then
                NS.SetZoneMapWidth((state.viewW > 0 and state.viewW or 221) + (delta > 0 and 24 or -24))
            else
                NS.StepZoneMapZoom(delta > 0 and 1 or -1)
            end
        end)
    end
    if viewport.SetClipsChildren then viewport:SetClipsChildren(true) end

    artHolder = CreateFrame("Frame", nil, viewport)
    artHolder:SetPoint("TOPLEFT", viewport, "TOPLEFT", 0, 0)
    artHolder:SetSize(221, 147)
    artHolder:EnableMouse(false)

    overlayHolder = CreateFrame("Frame", nil, viewport)
    overlayHolder:SetPoint("TOPLEFT", viewport, "TOPLEFT", 0, 0)
    overlayHolder:SetSize(221, 147)
    overlayHolder:SetFrameLevel((call(artHolder.GetFrameLevel, artHolder) or 1) + 2)
    overlayHolder:SetAlpha(0.96)
    overlayHolder:EnableMouse(false)

    emptyLabel = viewport:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    emptyLabel:SetPoint("CENTER")
    emptyLabel:SetTextColor(0.62, 0.66, 0.80, 0.9)
    emptyLabel:Hide()

    -- Compact player arrow (16x16, halo 10x10) on its own high-level child frame so it always sits above quest pins.
    local arrowFrame = CreateFrame("Frame", nil, overlayHolder)
    arrowFrame:SetAllPoints(overlayHolder)
    arrowFrame:SetFrameLevel((call(overlayHolder.GetFrameLevel, overlayHolder) or 3) + 5)
    arrowFrame:EnableMouse(false)

    playerHalo = arrowFrame:CreateTexture(nil, "OVERLAY", nil, 5)
    playerHalo:SetSize(10, 10)
    playerHalo:SetTexture(CIRCLE)
    playerHalo:SetVertexColor(0.03, 0.05, 0.12, 0.62)
    playerHalo:Hide()

    playerArrow = arrowFrame:CreateTexture(nil, "OVERLAY", nil, 6)
    applyArrowTexture(playerArrow)
    playerArrow:SetSize(16, 16)
    playerArrow:Hide()

    -- Bottom-right drag grip for smooth aspect-locked window resizing.
    resizeGrip = CreateFrame("Button", nil, root)
    resizeGrip:SetSize(14, 14)
    resizeGrip:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -1, 1)
    resizeGrip:SetFrameLevel((call(overlayHolder.GetFrameLevel, overlayHolder) or 3) + 8)
    if resizeGrip.SetNormalTexture then resizeGrip:SetNormalTexture(RESIZE_UP) end
    if resizeGrip.SetHighlightTexture then resizeGrip:SetHighlightTexture(RESIZE_HI) end
    resizeGrip:SetAlpha(0.55)
    if resizeGrip.RegisterForClicks then resizeGrip:RegisterForClicks("RightButtonUp") end
    resizeGrip:RegisterForDrag("LeftButton")
    resizeGrip:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("缩放小地图窗口")
            GameTooltip:AddLine("左键按住拖动：放大或缩小窗口", 0.9, 0.93, 1)
            GameTooltip:AddLine("滚轮：缩放地图视野（1x～4x）", 0.8, 0.86, 0.96)
            GameTooltip:AddLine("右键点击：恢复默认大小", 0.45, 0.88, 0.68)
            GameTooltip:Show()
        end
    end)
    resizeGrip:SetScript("OnLeave", function(self)
        self:SetAlpha(0.55)
        if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(self)) then GameTooltip:Hide() end
    end)
    resizeGrip:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then NS.SetZoneMapWidth(nil) end
    end)
    resizeGrip:SetScript("OnDragStart", function()
        local cx, _ = call(GetCursorPosition)
        local eff = call(root.GetEffectiveScale, root) or 1
        if number(cx) and eff > 0 then
            resizing = {startX = cx, startW = state.viewW > 0 and state.viewW or 221, effScale = eff}
        end
    end)
    local function stopResize()
        if resizing then
            resizing = nil
            savePosition()
        end
    end
    resizeGrip:SetScript("OnDragStop", stopResize)
    resizeGrip:SetScript("OnMouseUp", function(_, btn)
        if btn == "LeftButton" then stopResize() end
    end)

    local searchBar = nil
    if NS.AttachZoneMapSearch then
        local okSearch, builtBar = pcall(NS.AttachZoneMapSearch, root, header, PAD)
        if okSearch and builtBar then
            searchBar = builtBar
            local searchH = NS.ZoneMapSearchHeight and NS.ZoneMapSearchHeight() or 0
            viewport:ClearAllPoints()
            viewport:SetPoint("TOPLEFT", PAD, -(PAD + HEADER_HEIGHT + searchH))
        end
    end

    applyPlacement()
    mfLayout("RegisterLayout", root, "世界向导 · 小地图", {
        save = function() savePosition() end,
        reset = function() NS.ResetZoneMap() end,
        scale = {
            get = function() local c = dbConfig(); return c and c.scale or 1.0 end,
            set = function(s)
                local c = dbConfig()
                if not c or not number(s) then return end
                c.scale = clamp(s, 0.65, 1.60)
                root:SetScale(c.scale)
            end,
            min = 0.70, max = 1.50, step = 0.05,
        },
    })

    root.controls = {
        header = header, searchBar = searchBar, viewport = viewport, artHolder = artHolder, overlayHolder = overlayHolder,
        playerArrow = playerArrow, playerHalo = playerHalo, emptyLabel = emptyLabel, resizeGrip = resizeGrip,
        zoomBtn = header.zoomBtn, zoomInBtn = header.zoomInBtn, zoomOutBtn = header.zoomOutBtn,
        alphaBtn = header.alphaBtn, collapseBtn = header.collapseBtn, closeBtn = header.closeBtn,
        state = state, baseTiles = baseTiles, overlayTiles = overlayTiles, questPins = questPins,
        lineOutlines = lineOutlines, lineCores = lineCores, fallbackLines = fallbackLines,
        breadcrumbs = breadcrumbs, pins = pinFrames,
    }
    NS.ZoneMap = root
    NS.RefreshZoneMap(true)
    return root
end
