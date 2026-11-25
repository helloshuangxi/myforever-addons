local _, NS = ...
-- 物品查询：任务物品（离线任务资料）与普通物品（Questie 就绪后）。按物品名、物品链接、
-- 任务名或物品 ID 查找，列出掉落/容器/商人来源并直接导航。
local PAGE_SIZE = 5
local ui, results, info, selectedID, page = nil, {}, nil, nil, 1
local submitted = ""

local function statusNote()
    local status = NS.ItemIndexStatus and NS.ItemIndexStatus() or "offline"
    if status == "building" then return "\n普通物品索引建立中，稍候会自动补全。" end
    if status == "offline" then return "\n未检测到就绪的 Questie；目前只能查任务物品。" end
    return ""
end

local function sortedSources(list)
    local context = NS.Call(NS.GetLocationContext)
    local copy = {}
    for i, source in ipairs(list) do
        local p = {}
        for k, v in pairs(source) do p[k] = v end
        local distance = context and NS.Call(NS.MeasurePoint, p, context)
        p.distance = NS.Number(distance) and distance >= 0 and distance or nil
        p.order = i
        copy[i] = p
    end
    table.sort(copy, function(a, b)
        if (a.distance ~= nil) ~= (b.distance ~= nil) then return a.distance ~= nil end
        if a.distance and a.distance ~= b.distance then return a.distance < b.distance end
        if a.zone ~= b.zone then return (a.zone or "") < (b.zone or "") end
        return a.order < b.order
    end)
    return copy
end

local function questSummary(record)
    if not record.quests or #record.quests == 0 then return "普通物品" end
    local names = {}
    for i = 1, math.min(2, #record.quests) do names[i] = record.quests[i].name end
    local text = table.concat(names, "、")
    if record.questCount > #names then text = text .. " 等 " .. record.questCount .. " 个任务" end
    return text
end

local function selectedPoint()
    if not info or not selectedID then return nil end
    for _, p in ipairs(info.sources) do if p.id == selectedID then return p end end
end

function NS.RefreshItems()
    if not ui then return end
    local list = info and info.sources or results
    local pages = math.max(1, math.ceil(#list / PAGE_SIZE))
    page = math.max(1, math.min(page, pages))
    if info then
        ui.title:SetText(info.name)
        local head = (#info.quests > 0 and ("任务：" .. questSummary(info)) or "普通物品")
        ui.detail:SetText(head .. "\n" .. (#info.sources > 0 and ("共 " .. #info.sources .. " 个来源地点；选一个再开始导航。")
            or "没有已收录的来源。普通物品需要 Questie 与 QuestieDB 就绪。"))
        if not selectedPoint() then selectedID = info.sources[1] and info.sources[1].id or nil end
    elseif submitted == "" then
        ui.title:SetText("物品查询")
        ui.detail:SetText("输入物品名、物品链接或物品 ID，也可输入任务名查任务物品。例如「硬狼肉」「林中的群狼」。" .. statusNote())
    elseif #results == 0 then
        ui.title:SetText("没有找到物品")
        ui.detail:SetText("「" .. submitted .. "」没有匹配的物品。可换个关键词，或输入物品 ID。" .. statusNote())
    else
        ui.title:SetText(#results .. " 个物品")
        ui.detail:SetText("选择物品，查看它的来源并导航。" .. statusNote())
    end
    for i, row in ipairs(ui.rows) do
        local entry = list[(page - 1) * PAGE_SIZE + i]
        row:SetShown(entry ~= nil)
        row.itemID, row.pointID = nil, nil
        if entry and info then
            row.pointID = entry.id
            local distance = entry.distance and string.format(" · 直线 %.0f 米", entry.distance) or ""
            row.label:SetText((entry.id == selectedID and "▶ " or "") .. entry.sourceLabel .. " · " .. entry.name
                .. " · " .. (entry.zone or tostring(entry.mapID)) .. distance)
        elseif entry then
            row.itemID = entry.id
            row.label:SetText(entry.name .. " · " .. (entry.isQuest and ("任务物品 · " .. questSummary(entry)) or "普通物品"))
        end
    end
    ui.prev:SetShown(pages > 1); ui.more:SetShown(pages > 1); ui.counter:SetShown(pages > 1)
    ui.prev:SetEnabled(page > 1); ui.more:SetEnabled(page < pages); ui.counter:SetText(page .. " / " .. pages)
    local point = selectedPoint()
    ui.start:SetShown(info ~= nil); ui.map:SetShown(info ~= nil); ui.back:SetShown(info ~= nil)
    ui.start:SetEnabled(point ~= nil); ui.map:SetEnabled(point ~= nil)
    ui.start.label:SetText(point and NS.DB and NS.DB.activeID == point.id and "继续导航" or "开始导航")
end

local function search(query)
    ui.query:ClearFocus()
    local link = (query or ""):match("|Hitem:(%d+)")
    submitted = link or NS.CleanText(query or "", 120)
    info, selectedID, page = nil, nil, 1
    results = NS.SearchItems and NS.SearchItems(submitted) or {}
    -- A single result is opened at once.
    if #results == 1 then
        local record = NS.GetItemInfo(results[1].id)
        if record then record.sources = sortedSources(record.sources); info = record end
    end
    NS.RefreshItems()
end

function NS.OnItemIndexReady()
    if not ui then return end
    if submitted ~= "" and not info then search(submitted) else NS.RefreshItems() end
end

function NS.OpenItems(query)
    NS.ToggleUI(true)
    if not ui then return end
    ui.open("items")
    if query and query ~= "" then ui.query:SetText(query); search(query) end
end

function NS.CreateItemSearch(parent, widgets)
    local width = parent:GetWidth()
    ui = {open = widgets.open, rows = {}, width = width}
    NS.ItemUI = ui
    local function caption(w, h, y, color, font)
        local f = widgets.label(parent, w, h, font or "GameFontHighlight", color)
        f:SetPoint("TOPLEFT", 0, -y)
        return f
    end
    local function action(text, w, x, y, fn, kind)
        local b = widgets.button(parent, text, w, 30, fn, kind)
        b:SetPoint("TOPLEFT", x, -y)
        return b
    end
    local function submit() search(ui.query:GetText() or "") end
    ui.query = widgets.input(parent, width - 120, "物品名、物品链接、任务名或 ID", 0, 0, true)
    ui.query:SetMaxLetters(240)
    ui.query:SetScript("OnTextChanged", function(self)
        if self.hint then self.hint:SetShown((self:GetText() or "") == "") end
    end)
    ui.query:SetScript("OnEnterPressed", submit)
    ui.search = action("查询", 110, width - 110, 0, submit, "primary")
    ui.title = caption(width, 28, 44, widgets.colors.title, "GameFontNormalLarge")
    ui.detail = caption(width, 64, 76, widgets.colors.muted)
    for i = 1, PAGE_SIZE do
        local row = action("", width, 0, 150 + (i - 1) * 34, function(self)
            if self.itemID then
                local record = NS.GetItemInfo(self.itemID)
                if not record then return end
                record.sources = sortedSources(record.sources)
                info, selectedID, page = record, record.sources[1] and record.sources[1].id or nil, 1
            elseif self.pointID then
                selectedID = self.pointID
            end
            NS.RefreshItems()
        end)
        row:SetHeight(32); row.label:SetHeight(30); row.label:SetWordWrap(true); row.label:SetJustifyH("LEFT")
        ui.rows[i] = row
    end
    ui.prev = action("上一页", 72, 0, 326, function() page = page - 1; NS.RefreshItems() end, "quiet")
    ui.more = action("下一页", 72, width - 72, 326, function() page = page + 1; NS.RefreshItems() end, "quiet")
    ui.counter = caption(width - 150, 20, 332, widgets.colors.muted)
    ui.counter:ClearAllPoints(); ui.counter:SetPoint("TOPLEFT", 75, -332); ui.counter:SetJustifyH("CENTER")
    ui.start = action("开始导航", 144, 0, 380, function()
        local point = selectedPoint()
        if not point then return end
        local ok, reason = NS.Start(point)
        if not ok then ui.detail:SetText(reason or "无法开始导航。"); return end
        NS.RefreshHUD(); ui.open("navigation")
    end, "primary")
    ui.map = action("地图", 100, 154, 380, function()
        local point = selectedPoint()
        if not point then return end
        local ok, reason = NS.ShowOnMap(point)
        if ok then NS.ToggleUI(false) else ui.detail:SetText(reason or "无法打开地图。") end
    end, "quiet")
    ui.back = action("返回结果", 100, width - 100, 380, function()
        info, selectedID, page = nil, nil, 1
        NS.RefreshItems()
    end, "quiet")
    NS.RefreshItems()
end
