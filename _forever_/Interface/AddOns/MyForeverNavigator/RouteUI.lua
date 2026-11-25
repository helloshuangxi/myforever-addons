local _, NS = ...
local ui, state, candidates, mapCount, page, catalogue
local zones, byMap, selectedMap, choosingMap
local pageSize = 5
local notice, submittedQuestion
local function useState(nextState)
    state, candidates, page = nextState, {}, 1
end
local function stepLine(step, index)
    return string.format("%d. %s", index, step.label or step.id)
end

function NS.RouteStepSummary(plan, start, count)
    local lines = {}
    for i = start, math.min(start + count - 1, #plan.steps) do
        lines[#lines+1] = stepLine(plan.steps[i], i)
    end
    return table.concat(lines, "\n\n")
end

local function refreshCandidates()
    candidates, mapCount = NS.GetRouteCandidates(state)
    zones, byMap, selectedMap, choosingMap = {}, {}, nil, false
    for _, point in ipairs(candidates) do
        local group = byMap[point.mapID]
        if not group then
            group = {mapID=point.mapID, name=point.zone or tostring(point.mapID), points={}}
            byMap[point.mapID] = group
            zones[#zones+1] = group
        end
        group.points[#group.points+1] = point
    end
    catalogue = NS.GetCatalogPoints and NS.GetCatalogPoints()
    page = 1
end

function NS.RefreshRoutePlanner()
    if not ui or not ui.ground then return end
    if not state then selectedMap,choosingMap=nil,false end
    if state and not state.plan and NS.GetCatalogPoints and NS.GetCatalogPoints() ~= catalogue then refreshCandidates() end
    local plan = state and state.plan
    local group = selectedMap and byMap and byMap[selectedMap]
    local list = state and (choosingMap and zones or (group and group.points) or candidates) or {}
    local count = plan and #plan.steps or #list
    local canGroup = state and not plan and (mapCount or 0)>1
    ui.zones:SetShown(canGroup and true or false)
    ui.zones.label:SetText((choosingMap or group) and "全部地点" or "按地图选")
    ui.title:SetWidth(ui.width - (canGroup and 90 or 0))
    ui.question:SetText(submittedQuestion and ("我的问题 · "..submittedQuestion) or "")
    local pages = math.max(1, math.ceil(count / pageSize))
    page = math.max(1, math.min(page or 1, pages))
    if state then
        if plan then
            ui.title:SetText(((state.source=="cache" or state.source=="client-cache") and "已记住的路线" or "路线预览") .. " · " .. #plan.steps .. " 步")
            local detail=state.message or ""
            if plan.note and plan.note ~= "" then detail=detail ~= "" and detail.."\n"..plan.note or plan.note end
            ui.detail:SetText(detail)
        else
            ui.title:SetText(string.format("选择第 %d / %d 站 · %s", state.index, #state.terms, state.terms[state.index]))
            local instruction=state.clientSteps and state.clientSteps[state.index] and state.clientSteps[state.index].text
            local detail
            if choosingMap then detail="选择地图查看该区域的地点。"
            elseif group then detail=string.format("%s · %d 个候选地点",group.name,#group.points)
            elseif count==0 then detail="本地暂时找不到这一站。请检查任务进度、Questie 是否就绪，或换一个更具体的问法。"
            else detail=string.format("找到 %d 个地点，分布在 %d 张地图。",count,mapCount) end
            if state.candidateNotice and not choosingMap and not group then detail=state.candidateNotice end
            ui.detail:SetText(instruction and instruction ~= "" and instruction.."\n"..detail or detail)
        end
    else
        ui.title:SetText("查找路线")
        ui.detail:SetText(notice or "输入地点或「我要去铁炉堡」，选择各站后生成路线。任务目标请用任务日志中的「导航」。")
    end
    for i,row in ipairs(ui.rows) do
        local k = (page-1)*pageSize+i
        local entry = plan and plan.steps[k] or (not plan and list[k])
        row:SetShown(entry~=nil)
        row.pointID, row.mapKey = nil,nil
        if entry and plan then
            row.label:SetText(stepLine(entry,k));row:SetEnabled(false);row:SetAlpha(1)
        elseif entry and choosingMap then
            row.mapKey=entry.mapID;row:SetEnabled(true)
            row.label:SetText(entry.name .. "   ·   " .. #entry.points .. " 个地点")
        elseif entry then
            row.pointID=entry.id;row:SetEnabled(true)
            local where=entry.zone or tostring(entry.mapID)
            local info=entry.distance and string.format(" · 直线 %.0f 米",entry.distance) or ""
            row.label:SetText((entry.name or entry.id).."   ·   "..where..info)
        end
    end
    ui.prev:SetShown(pages>1);ui.more:SetShown(pages>1);ui.counter:SetShown(pages>1)
    ui.prev:SetEnabled(page>1);ui.more:SetEnabled(page<pages);ui.counter:SetText(page.." / "..pages)
    ui.start:SetShown(plan~=nil)
    ui.ground:SetShown(plan and (plan.hasUnconfirmedFlights or state.noUnconfirmedFlights) or false)
    ui.ground.label:SetText(state and state.noUnconfirmedFlights and "允许待开航点" or "避开待开航点")
    ui.repick:SetShown(state~=nil and ((state.index or 1)>1 or plan~=nil))
    ui.search.label:SetText("查找路线")
end

local function begin(input, preferredID)
    submittedQuestion=NS.CleanText(input,180)
    local nextState, reason
    if preferredID then
        local plan
        plan,reason=NS.BuildRoute({preferredID})
        if plan then nextState={terms={input},ids={preferredID},index=2,source="selected",plan=plan} end
    else
        nextState,reason=NS.NewRouteQuery(input)
    end
    state,candidates,page=nextState,{},1
    notice = nil
    if state and not state.plan then refreshCandidates() end
    NS.RefreshRoutePlanner()
    if reason then ui.detail:SetText(reason) end
end

local function ask(input)
    ui.query:ClearFocus()
    local known = NS.KnownPlaceRoute(input)
    if known then
        submittedQuestion, notice = known.question or input, nil
        useState(known)
        if not state.plan then refreshCandidates() end
        NS.RefreshRoutePlanner()
        return
    end
    begin(input)
end

function NS.OpenRoutePlanner(input, preferredID)
    NS.ToggleUI(true)
    if not ui then return end
    ui.open("route")
    if input and input~="" then
        ui.query:SetText(input)
        if preferredID or input:match("^MFN%d") or input:match("^/mynav +route +MFN%d") then
            begin(input,preferredID)
        else
            ask(input)
        end
    elseif preferredID then
        local point=NS.GetPoint(preferredID)
        if point then ui.query:SetText(point.name);begin(point.name,preferredID) end
    end
end

function NS.CreateRoutePlanner(parent, widgets)
    local width=parent:GetWidth()
    ui={open=widgets.open, rows={},width=width}
    NS.RoutePlannerUI=ui
    local function caption(w,h,y,color,font)
        local f=widgets.label(parent,w,h,font or "GameFontHighlight",color)
        f:SetPoint("TOPLEFT",0,-y)
        return f
    end
    local function action(text,w,x,y,fn,kind)
        local b=widgets.button(parent,text,w,30,fn,kind)
        b:SetPoint("TOPLEFT",x,-y)
        return b
    end
    local function submit()
        ui.query:ClearFocus()
        ask(ui.query:GetText() or "")
    end
    ui.query=widgets.input(parent,width-120,"想去哪里？",0,0,true)
    ui.query:SetMaxLetters(254)
    ui.query:SetScript("OnTextChanged",function(self)
        local value=self:GetText() or ""
        if self.hint then self.hint:SetShown(value=="") end

    end)
    ui.query:SetScript("OnEnterPressed",submit)
    ui.search=action("查找路线",110,width-110,0,submit,"primary")
    ui.zones=action("按地图选",82,width-82,83,function()
        if selectedMap or choosingMap then selectedMap,choosingMap=nil,false else choosingMap=true end
        page=1;NS.RefreshRoutePlanner()
    end,"quiet")
    ui.question=caption(width,48,34,widgets.colors.title)
    ui.question:SetWordWrap(true)
    ui.title=caption(width,28,84,widgets.colors.title,"GameFontNormalLarge")
    ui.detail=caption(width,64,113,widgets.colors.muted)
    for i=1,pageSize do
        local row=action("",width,0,179+(i-1)*34,function(self)
            if self.mapKey then
                selectedMap,choosingMap,page=self.mapKey,false,1
                NS.RefreshRoutePlanner();return
            end
            if not self.pointID then return end
            local ok,err=NS.ChooseRouteCandidate(state,self.pointID)
            if not ok then ui.detail:SetText(err);return end
            if not state.plan then refreshCandidates() else page=1 end
            NS.RefreshRoutePlanner()
        end)
        row:SetHeight(32);row.label:SetHeight(30);row.label:SetWordWrap(true);row.label:SetJustifyH("LEFT")
        ui.rows[i]=row
    end
    ui.prev=action("上一页",72,0,355,function()page=page-1;NS.RefreshRoutePlanner()end,"quiet")
    ui.more=action("下一页",72,width-72,355,function()page=page+1;NS.RefreshRoutePlanner()end,"quiet")
    ui.counter=caption(width-150,20,361,widgets.colors.muted)
    ui.counter:ClearAllPoints();ui.counter:SetPoint("TOPLEFT",75,-361);ui.counter:SetJustifyH("CENTER")
    ui.start=action("按此路线导航",144,0,412,function()
        local ok,err=NS.ConfirmRouteQuery(state)
        if not ok then ui.detail:SetText(err);return end
        if state.clientSteps then
            useState(nil)
            notice=nil
        end
        NS.RefreshHUD();ui.open("navigation")
    end,"primary")
    ui.repick=action("重选地点",100,width-100,412,function()
        if not state then return end
        if state.clientSteps then NS.ResetClientRouteState(state)
        else state.index,state.plan,state.ids,state.source=1,nil,{},state.source=="cache" and "local" or state.source end
        state.noUnconfirmedFlights=nil
        refreshCandidates();NS.RefreshRoutePlanner()
    end,"quiet")
    ui.ground=action("避开待开航点",132,154,412,function()
        if not state or not state.plan then return end
        local avoid=not state.noUnconfirmedFlights
        local plan,err
        if state.clientSteps then plan,err=NS.RebuildClientPlan(state,avoid)
        else plan,err=NS.BuildRoute(state.ids,nil,{noUnconfirmedFlights=avoid}) end
        if not plan then ui.detail:SetText(err);return end
        state.plan,state.noUnconfirmedFlights,page=plan,avoid,1
        NS.RefreshRoutePlanner()
    end,"quiet")
    NS.RefreshRoutePlanner()
end
