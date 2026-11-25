local _, NS = ...

local function plain(value, limit)
    return type(value) == "string" and #value <= limit and value ~= "" and value == NS.CleanText(value, limit)
end
local function integer(id)
    return NS.Number(id) and id > 0 and id < 2147483647 and id % 1 == 0
end
local function locale()
    return NS.CleanText(NS.Call(GetLocale), 12):match("^[A-Za-z]+$") or "zhCN"
end
local function questionKey(s)
    return s:gsub("[A-Z]", string.lower):gsub(" +", " ")
end
local function relativeQuestion(question)
    local q=question:lower()
    for _,term in ipairs({"最近","附近","离我","离这","就近","身边","周边","从这","从我",
        "当前位置","这里","这儿","nearest","closest","near me","nearby","from here","my location"}) do
        if q:find(term,1,true) then return true end
    end
    return false
end
local function cleanQuestion(s)
    if type(s) ~= "string" then return end
    s = s:match("^ *(.-) *$")
    return plain(s, 180) and s or nil
end

local cachedFacts, logObserved = {},false
function NS.InvalidateClientQuestFacts(fromLog)
    cachedFacts = {}
    if fromLog then logObserved=true end
end
local function questFacts(id)
    if not integer(id) then return end
    local cached, now = cachedFacts[id], NS.Call(GetTime) or 0
    if not cached or now < cached.at or now - cached.at >= 15 then
        cached = {facts=NS.BuildClientQuestFacts(id),at=now}
        cachedFacts[id] = cached
    end
    return cached.facts
end

function NS.GetClientQuestPoint(id)
    local facts = questFacts(tonumber(id:match("^askq:(%d+):")))
    return facts and facts.byID[id]
end

local function phase(id)
    if type(id) ~= "string" then return end
    local q,kind,ref=id:match("^askq:(%d+):([a-z]+):([^:]+)")
    if not q then return end
    if kind=="turnin" or (kind=="native" and ref=="turnin") then return tonumber(q),"turnin" end
    return tonumber(q),kind=="native" and "native" or kind..":"..ref
end
function NS.ClientQuestHistory(id)
    local q=phase(id)
    local facts=q and questFacts(q)
    if facts then return facts.handedIn end
end
function NS.ClientQuestGate(id,step)
    local q,ref=phase(id)
    if not q then return end
    local facts=questFacts(q)
    if step and step.questTurnedIn then return true end
    if facts and facts.handedIn and not facts.onQuest and not (step and step.questPreviouslyDone) then return true end
    if not facts or not facts.onQuest then return false,"请先在任务日志中确认已接取该任务。" end
    if ref=="turnin" then return false,"请与任务 NPC 完成交付。" end
    if facts.ready or (facts.byRef[ref] and facts.byRef[ref].done) then return true end
    return false,"请继续当前任务目标，完成后会切换到下一步。"
end
function NS.ClientCanEnterStep(step)
    local q,ref=phase(step.questGoal or step.id)
    if not q then return true end
    local facts=questFacts(q)
    if facts and facts.handedIn and not facts.onQuest then return false,"该任务已交付，请重新查看路线。" end
    if not facts or not facts.onQuest then return false,"请先接取此任务再开始这一步。" end
    if ref=="turnin" and not facts.ready then return false,"任务日志仍有未完成目标，完成后才能前往交付。" end
    return true
end

-- An exact map name denotes arrival in that region, not an arbitrary NPC
-- whose search metadata happens to include its zone.
local function regionEntrances(term)
    local known,points=false,{}
    local faction=NS.Call(UnitFactionGroup,"player")
    local function usable(p) return p.faction=="Neutral" or p.faction==faction end
    for _,p in ipairs(NS.GetTransitStops and NS.GetTransitStops() or {}) do
        if p.zone==term then
            known=true
            if usable(p) then points[#points+1]=p end
        end
    end
    if #points>0 then return points end
    for _,p in ipairs(NS.Points or {}) do
        if p.zone==term then
            known=true
            if p.service=="飞行管理员" and usable(p) then points[#points+1]=p end
        end
    end
    if #points>0 then return points end
    if known then
        local landmarks=NS.FuzzySearch(term,{sort="distance",faction="own"})
        for _,p in ipairs(landmarks) do
            if p.zone==term then points[#points+1]=p end
        end
        return points,true
    end
end
local function nearbyPoints(input)
    local points={}
    local context=NS.Call(NS.GetLocationContext) or {}
    for _,target in ipairs(input) do
        local point={}
        for k,v in pairs(target) do point[k]=v end
        local d=NS.Call(NS.MeasurePoint,point,context)
        point.distance=NS.Number(d) and d>=0 and d or nil
        points[#points+1]=point
    end
    table.sort(points,function(a,b)
        if (a.mapID==context.mapID)~=(b.mapID==context.mapID) then return a.mapID==context.mapID end
        if (a.distance~=nil)~=(b.distance~=nil) then return a.distance~=nil end
        if a.distance~=b.distance then return a.distance<b.distance end
        return a.id<b.id
    end)
    return points
end

local capitals={Alliance={"暴风城","铁炉堡","达纳苏斯","埃索达"}, Horde={"奥格瑞玛","幽暗城","雷霆崖","银月城"}}
local function asksCapital(term,question)
    local compact=term:gsub(" ","")
    if compact=="主城" or compact=="最近的主城" or compact=="最近主城" or compact=="附近的主城" or compact=="附近主城"
        or compact=="本阵营主城" or compact=="本阵营的主城" or term:lower():find("capital city",1,true) then return true end
    if relativeQuestion(question) and question:find("主城",1,true) then
        for _,names in pairs(capitals) do
            for _,name in ipairs(names) do if term==name then return true end end
        end
    end
    return false
end
local function capitalStops()
    local points={}
    local faction=NS.Call(UnitFactionGroup,"player")
    for _,zone in ipairs(capitals[faction] or {}) do
        local entries,landmark=regionEntrances(zone)
        if entries then
            for i,p in ipairs(entries) do
                if not landmark or i==1 then points[#points+1]=p end
            end
        end
    end
    return nearbyPoints(points)
end
function NS.GetClientCandidates(state)
    state.candidateNotice=nil
    local step=state.clientSteps[state.index]
    if not step then return {},0 end
    local points={}
    if step.kind=="place" then
        local landmarks
        if asksCapital(step.term,state.question) then
            points=capitalStops()
            state.candidateNotice="当前主城优先。跨地图交通距离无法直接比较，请选择本阵营的城市和落点。"
        else points,landmarks=regionEntrances(step.term) end
        if not points then points=NS.FuzzySearch(step.term,{sort="distance",faction="own",includeTransit=true}) end
        if landmarks then state.candidateNotice="此区域没有已收录的入口，请选择一个已知地点作为落点。" end
    else
        local facts=questFacts(state.record.questID)
        local group=facts and facts.byRef[step.ref]
        if group and not group.done then
            points=nearbyPoints(group.points)
        end
    end
    local maps,n={},0
    for _,p in ipairs(points) do if not maps[p.mapID] then maps[p.mapID],n=true,n+1 end end
    return points,n
end
function NS.RebuildClientPlan(state,avoid)
    if #state.ids ~= #state.clientSteps or #state.ids == 0 then return nil,"请先选择每一步的地点。" end
    local plan,why=NS.BuildRoute(state.ids,nil,{noUnconfirmedFlights=avoid==true})
    if not plan then return nil,why end
    local index=1
    for _,leg in ipairs(plan.steps) do
        if leg.id==state.ids[index] then
            local instruction=state.clientSteps[index].text
            leg.label=NS.CleanText(instruction.." · "..leg.label,240)
            index=index+1
            -- Two actions can legitimately use one NPC. The route builder
            -- coalesces the point, so preserve the second instruction too.
            while state.ids[index] and state.ids[index]==leg.id do
                leg.label=NS.CleanText(leg.label.." · "..state.clientSteps[index].text,240)
                index=index+1
            end
        end
    end
    state.noUnconfirmedFlights,state.plan=avoid==true,plan
    return plan
end
local function fillSingleChoices(state)
    while state.index<=#state.clientSteps do
        local points=NS.GetClientCandidates(state)
        local first,second=points[1],points[2]
        if not first then break end
        local certain=state.clientSteps[state.index].kind=="quest" and not second
        if state.clientSteps[state.index].kind=="place" then
            certain=first.matchKind~="fuzzy" and not second
                or (first.matchScore or 0)>=100 and (not second or first.matchScore>(second.matchScore or 0))
        end
        if not certain or state.candidateNotice then break end
        state.ids[state.index],state.index=first.id,state.index+1
    end
    if state.index>#state.clientSteps then return NS.RebuildClientPlan(state,state.noUnconfirmedFlights) end
    return true
end
local function stateFor(record,source)
    local state={record=record, source=source, question=record.question, message=record.message, clientSteps={},terms={},ids={},index=1}
    local facts=questFacts(record.questID)
    for _,step in ipairs(record.steps) do
        local group=step.kind=="quest" and facts and facts.byRef[step.ref]
        local done=step.kind=="quest" and facts and (facts.handedIn and not facts.onQuest
            or (step.ref~="turnin" and facts.ready) or group and group.done)
        if not done then
            state.clientSteps[#state.clientSteps+1]=step
            state.terms[#state.terms+1]=step.term or (group and group.name) or step.text
        end
    end
    if #state.clientSteps==0 then return nil,"这些任务步骤已经完成。" end
    local ok,why=fillSingleChoices(state)
    if not ok then return nil,why end
    return state
end
-- Only exact map names and curated phrases can bypass a first desktop query.
function NS.KnownPlaceRoute(question)
    question=cleanQuestion(question)
    if not question or relativeQuestion(question) then return end
    local terms=NS.LookupRoutePhrase and NS.LookupRoutePhrase(question)
    if not terms then
        local destination=question:match("^我要去(.+)$") or question:match("^去(.+)$")
        if destination then
            local entrances=regionEntrances(destination)
            if entrances and #entrances>0 then terms={destination} end
        end
    end
    if not terms or #terms==0 then return end
    local record={question=question,locale=locale(),questID=0,signature="",steps={},message="已在本地地点库找到。"}
    for _,term in ipairs(terms) do
        record.steps[#record.steps+1]={kind="place",term=term,text="前往"..term}
    end
    local state=stateFor(record,"local")
    if state and (state.plan or #NS.GetClientCandidates(state)>0) then return state end
end

function NS.ResetClientRouteState(state)
    state.ids,state.index,state.plan={},1,nil
    return state
end
function NS.ChooseClientCandidate(state,id)
    if state.plan then return false,"请先重新选择地点。" end
    local points=NS.GetClientCandidates(state)
    local found=false
    for _,p in ipairs(points) do if p.id==id then found=true;break end end
    if not found then return false,"该地点不在这一步当前的候选中。" end
    state.ids[state.index],state.index=id,state.index+1
    local ok,why=fillSingleChoices(state)
    return not not ok,why
end
function NS.ConfirmClientRoute(state)
    if not state.plan then return false,"请先选择各站并查看路线。" end
    local plan,why=NS.RebuildClientPlan(state,state.noUnconfirmedFlights)
    if not plan then return false,why end
    return NS.StartRoute(plan)
end

-- Repeatable quests can return to exactly the same objectives after reacquisition.
-- Drop cached facts for that quest even if today's objective text is identical.
if type(CreateFrame)=="function" then
    local events=CreateFrame("Frame")
    if events.RegisterEvent and events.SetScript then
        events:RegisterEvent("QUEST_ACCEPTED")
        events:RegisterEvent("QUEST_TURNED_IN")
        events:SetScript("OnEvent",function(_,event,a,b)
            local q=event=="QUEST_ACCEPTED" and (b or a) or a
            if not integer(q) or not NS.DB then return end
            cachedFacts[q]=nil
            local route=NS.GetActiveRoute and NS.GetActiveRoute()
            if route and event=="QUEST_TURNED_IN" then
                -- Some repeatable quests never set a completion history flag.
                for _,step in ipairs(route.steps) do
                    if phase(step.questGoal or step.id)==q then step.questTurnedIn=true end
                end
                NS.Call(NS.UpdateRouteProgress)
            end
        end)
    end
end
