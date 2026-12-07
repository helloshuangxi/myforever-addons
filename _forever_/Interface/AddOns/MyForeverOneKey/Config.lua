local _, NS = ...
-- 界面层级：跟随「我的无限」的层级设置（默认低，不挡背包和系统菜单）。
local function applyLayer(frame, opts)
    local Style = rawget(_G, "MyForeverStyle")
    if type(Style) == "table" and Style.ApplyLayer then return Style.ApplyLayer(frame, "onekey", opts) end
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
local Profiles = NS.Profiles
local Core = NS.Core
local S = _G.MyForeverStyle

-- 设置窗口（0.3 界面）
--   标题栏
--   状态卡：按键键帽（点它改键）· 当前职业和状态 · 启用开关
--   三个页签：输出 / 提示条 / 高级
--   每一行设置：左边名字 + 一句说明，右边是开关或分段按钮
-- 只用游戏字体里一定有的字符；勾号用游戏自带的勾选贴图。

local Config = {}
NS.Config = Config

local PANEL_WIDTH = 468
local PAD = 16
local CONTENT_WIDTH = PANEL_WIDTH - PAD * 2
local ROW_H = 46
local CHECK_TEX = "Interface\\Buttons\\UI-CheckBox-Check"

local frame
local capturing = false
local captureFor = "main"     -- "main" 主键 / "switch" 两条链的切换键
local currentTab = "rotation"

local function notify(msg, kind)
    if S and S.Toast then
        S.Toast(frame, msg, kind or "info")
    else
        Core.Print(msg)
    end
end

local function applyChanges(toastMsg, toastKind)
    Core.CompileProfile()
    local ok, reason = false, nil
    if NS.Secure and NS.Secure.Sync then
        ok, reason = NS.Secure.Sync()
    end
    if NS.HUD and NS.HUD.Refresh then
        NS.HUD.Refresh()
    end
    Config.Refresh()
    if reason == "combat" then
        notify("战斗中：已保存，脱战后自动生效", "pending")
    elseif toastMsg then
        notify(toastMsg, toastKind or "success")
    end
    return ok, reason
end

local function stopCapture()
    capturing = false
    if frame and frame.captureOverlay then
        frame.captureOverlay:EnableKeyboard(false)
        frame.captureOverlay:Hide()
    end
    Config.Refresh()
end

local function startCapture(target)
    if not frame or not frame.captureOverlay then return end
    capturing = true
    captureFor = target or "main"
    if frame.capTitle then
        frame.capTitle:SetText(captureFor == "switch" and "按下切换链用的键" or "按下要用的按键")
        frame.capSub:SetText(captureFor == "switch"
            and "可以带 Shift / Ctrl / Alt，比如 Shift + R、G、侧键5\nEsc 或点鼠标左/右键取消"
            or "推荐单个字母、数字或鼠标侧键，如 R、F、Q、侧键4\nEsc 或点鼠标左/右键取消")
    end
    frame.captureOverlay:Show()
    frame.captureOverlay:EnableKeyboard(true)
    if frame.captureOverlay.SetPropagateKeyboardInput then
        frame.captureOverlay:SetPropagateKeyboardInput(false)
    end
    Config.Refresh()
end

local function commitSwitchKey(raw)
    local parsed = Core.ParseHotkey(raw)
    local db = Core.EnsureDB()
    local main = Core.ParseHotkey(db.hotkey)
    if not parsed then
        notify("这个键不能用，换一个试试", "danger")
        stopCapture()
        return false
    end
    if main and parsed.raw == main.raw then
        notify("切换键不能和主键一样", "danger")
        stopCapture()
        return false
    end
    db.switchKey = parsed.raw
    stopCapture()
    applyChanges("切换键已设为 " .. parsed.display, "success")
    return true
end

local function commitHotkey(raw)
    if captureFor == "switch" then return commitSwitchKey(raw) end
    local parsed = Core.ParseHotkey(raw)
    if not parsed then
        notify("请选择字母、数字、功能键或鼠标侧键（不支持单独的修饰键或滚轮）", "danger")
        stopCapture()
        return false
    end
    local db = Core.EnsureDB()
    db.hotkey = parsed.raw
    stopCapture()
    applyChanges("快捷键已设为 " .. parsed.display, "success")
    return true
end

local function clearHotkey()
    local db = Core.EnsureDB()
    db.hotkey = ""
    stopCapture()
    applyChanges("已清除快捷键", "info")
end

-- 优先级分支用 ">"（从左到右依次尝试），「一按一招」分支用 "→"（每按一次换下一招）
local function formatSpellList(entries, branch)
    if not entries or #entries == 0 then
        return "这个角色还没学会这些技能"
    end
    local names = {}
    for _, e in ipairs(entries) do
        names[#names + 1] = e.spell
    end
    local steps = Core.state.modes and Core.state.modes[branch] == "steps"
    return table.concat(names, steps and " → " or " > ")
end

local function addonVersion()
    local getter = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if type(getter) == "function" then
        local ok, v = pcall(getter, NS.addonName or "MyForeverOneKey", "Version")
        if ok and type(v) == "string" and v ~= "" then return v end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- 小部件
-- ---------------------------------------------------------------------------

-- 滑动开关：开 = 蓝色轨道、圆点在右；关 = 灰色轨道、圆点在左
local function makeSwitch(parent, onToggle)
    local sw = CreateFrame("Button", nil, parent)
    sw:SetSize(36, 20)
    local knob = CreateFrame("Frame", nil, sw)
    knob:SetSize(14, 14)
    sw.knob = knob
    function sw:SetOn(on)
        self.isOn = on == true
        S.Round(self, self.isOn and "accent" or "line", 1, 10)
        S.Round(self.knob, self.isOn and "onAccent" or "secondary", 1, 7)
        self.knob:ClearAllPoints()
        if self.isOn then
            self.knob:SetPoint("RIGHT", self, "RIGHT", -3, 0)
        else
            self.knob:SetPoint("LEFT", self, "LEFT", 3, 0)
        end
    end
    sw:SetScript("OnClick", function(self)
        if S.Sound then S.Sound("select") end
        onToggle(not self.isOn)
    end)
    sw:SetOn(false)
    return sw
end

-- 分段按钮：items = { { value = , label = , w = }, ... }
local function makeSegment(parent, items, onPick)
    local seg = CreateFrame("Frame", nil, parent)
    local total = 4
    for _, it in ipairs(items) do total = total + (it.w or 52) end
    seg:SetSize(total, 26)
    S.Round(seg, "side", 1, 9)
    seg.buttons = {}
    local x = 2
    for i, it in ipairs(items) do
        local b = S.Button(seg, it.label, it.w or 52, 22, function()
            onPick(it.value)
        end, "quiet")
        b.styleRadius = 11
        b.value = it.value
        b:SetPoint("LEFT", seg, "LEFT", x, 0)
        x = x + (it.w or 52)
        seg.buttons[i] = b
    end
    function seg:Set(value)
        for _, b in ipairs(self.buttons) do
            S.SetButtonKind(b, b.value == value and "selected" or "quiet")
        end
    end
    return seg
end

-- 一行设置：名字 + 一句说明（左），控件（右）
local function makeRow(parent, y, title, desc)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(CONTENT_WIDTH, ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
    row.title = S.Text(row, "body", CONTENT_WIDTH - 190, title)
    row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -7)
    if desc then
        row.desc = S.Text(row, "caption", CONTENT_WIDTH - 190, desc)
        row.desc:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -4)
        if row.desc.SetWordWrap then row.desc:SetWordWrap(false) end
    end
    local rule = S.Rule(row, "line", 0.35)
    if rule then
        rule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        rule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    end
    function row:Place(control)
        control:ClearAllPoints()
        control:SetPoint("RIGHT", self, "RIGHT", 0, 0)
        self.control = control
    end
    return row
end

local function sectionTitle(parent, y, text)
    local t = S.Text(parent, "caption", CONTENT_WIDTH, text)
    S.SetType(t, "caption", "accent")
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", 2, y)
    return t
end

-- 小步进器：[-] 数值 [+]
local function makeStepper(parent, onStep)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(132, 24)
    local minus = S.Button(box, "-", 24, 22, function() onStep(-1) end, "default")
    minus:SetPoint("LEFT", box, "LEFT", 0, 0)
    local plus = S.Button(box, "+", 24, 22, function() onStep(1) end, "default")
    plus:SetPoint("RIGHT", box, "RIGHT", 0, 0)
    local val = S.Text(box, "body", 80, "")
    val:SetPoint("CENTER", box, "CENTER", 0, 0)
    val:SetJustifyH("CENTER")
    box.valueText = val
    return box
end

-- 小图标（方案卡里的起手链）
local function makeChainIcon(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    local edge = f:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints(f)
    edge:SetColorTexture(S.Color("line", 1))
    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.icon = icon
    return f
end

local function spellIcon(name)
    local e = Core.state.knownSpells and Core.state.knownSpells[name]
    return e and e.icon or nil
end

local TWIST_ITEMS = { { value = "auto", label = "自动", w = 50 }, { value = "on", label = "开", w = 40 }, { value = "off", label = "关", w = 40 } }
local SEALPREF_ITEMS = { { value = "auto", label = "自动", w = 50 }, { value = "十字军圣印", label = "十字军", w = 58 }, { value = "智慧圣印", label = "智慧", w = 50 } }
local SCOPE_ITEMS = { { value = "all", label = "所有怪", w = 58 }, { value = "elite", label = "仅精英", w = 58 }, { value = "off", label = "关闭", w = 46 } }
local MAINSEAL_ITEMS = { { value = "auto", label = "自动", w = 50 }, { value = "命令圣印", label = "命令", w = 50 }, { value = "正义圣印", label = "正义", w = 50 } }
local HUDMODE_ITEMS = { { value = "always", label = "常驻", w = 50 }, { value = "combat", label = "战斗中", w = 58 }, { value = "off", label = "隐藏", w = 50 } }

-- ---------------------------------------------------------------------------
-- 设置项的写入
-- ---------------------------------------------------------------------------

local function setOption(key, value, toast)
    local db = Core.EnsureDB()
    db[key] = value
    if key == "quietErrors" and not value and NS.Secure and NS.Secure.QuietRestore then
        NS.Secure.QuietRestore()
    end
    applyChanges(toast, "info")
end

local function softRefresh()
    if NS.HUD and NS.HUD.Refresh then NS.HUD.Refresh() end
    Config.Refresh()
end

local function isPaladin() return Core.state.classFile == "PALADIN" end

-- 每个页签是一列「行」；Refresh 时按可见性从上往下重新排，隐藏的行不留空。
local function addRow(tab, row, height, visibleFn)
    tab.rows[#tab.rows + 1] = { frame = row, h = height or ROW_H, visible = visibleFn }
    return row
end

local function layoutTab(tab)
    local y = 0
    for _, r in ipairs(tab.rows) do
        if r.visible == nil or r.visible() then
            r.frame:ClearAllPoints()
            r.frame:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, y)
            r.frame:Show()
            y = y - r.h
        else
            r.frame:Hide()
        end
    end
    return -y
end

local function switchRow(tab, title, desc, key, onLabel, offLabel, visibleFn)
    local row = makeRow(tab, 0, title, desc)
    local sw = makeSwitch(row, function(on)
        setOption(key, on, title .. (on and ("：" .. (onLabel or "开")) or ("：" .. (offLabel or "关"))))
    end)
    row:Place(sw)
    row.switch = sw
    row.key = key
    addRow(tab, row, ROW_H, visibleFn)
    tab.switches[#tab.switches + 1] = row
    return row
end

local function segmentRow(tab, title, desc, items, key, onPick, visibleFn)
    local row = makeRow(tab, 0, title, desc)
    local seg = makeSegment(row, items, function(value)
        if onPick then
            onPick(value)
        else
            local label = value
            for _, it in ipairs(items) do if it.value == value then label = it.label end end
            setOption(key, value, title .. "：" .. label)
        end
    end)
    row:Place(seg)
    row.segment = seg
    row.key = key
    addRow(tab, row, ROW_H, visibleFn)
    tab.segments[#tab.segments + 1] = row
    return row
end

local function newTab(parent)
    local tab = CreateFrame("Frame", nil, parent)
    tab:SetSize(CONTENT_WIDTH, 10)
    tab.rows, tab.switches, tab.segments = {}, {}, {}
    return tab
end

-- ---------------------------------------------------------------------------
-- 窗口
-- ---------------------------------------------------------------------------

local TAB_SPECS = {
    { id = "rotation", label = "输出" },
    { id = "hud", label = "提示条" },
    { id = "advanced", label = "高级" },
    { id = "spells", label = "技能" },
}

local function buildStatusCard(parent, y)
    local card = CreateFrame("Frame", nil, parent)
    card:SetSize(CONTENT_WIDTH, 64)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y)
    S.Round(card, "surface", 0.9, 10)

    -- 键帽：点击改键，右键清除
    local key = CreateFrame("Button", nil, card)
    key:SetSize(56, 44)
    key:SetPoint("LEFT", card, "LEFT", 10, 0)
    S.Round(key, "side", 1, 8)
    local keyEdge = CreateFrame("Frame", nil, key)
    keyEdge:SetPoint("BOTTOMLEFT", key, "BOTTOMLEFT", 0, 0)
    keyEdge:SetPoint("BOTTOMRIGHT", key, "BOTTOMRIGHT", 0, 0)
    keyEdge:SetHeight(3)
    S.Round(keyEdge, "accent", 1, 2)
    key.edge = keyEdge
    key.text = S.Text(key, "value", nil, "")
    key.text:SetPoint("CENTER", key, "CENTER", 0, 1)
    key.text:SetJustifyH("CENTER")
    if key.RegisterForClicks then key:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    key:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then
            clearHotkey()
        elseif capturing then
            stopCapture()
        else
            startCapture("main")
        end
    end)
    key:SetScript("OnEnter", function(self) S.Round(self, "hover", 1) end)
    key:SetScript("OnLeave", function(self) S.Round(self, "side", 1) end)
    card.key = key

    local who = S.Text(card, "body", CONTENT_WIDTH - 170, "")
    who:SetPoint("TOPLEFT", key, "TOPRIGHT", 12, -4)
    card.who = who
    local status = S.Text(card, "secondary", CONTENT_WIDTH - 170, "")
    status:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -5)
    card.status = status
    local hint = S.Text(card, "caption", CONTENT_WIDTH - 170, "")
    hint:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -4)
    card.hint = hint

    local sw = makeSwitch(card, function(on)
        local db = Core.EnsureDB()
        db.enabled = on
        applyChanges(on and "已启用一键输出" or "已暂停一键输出", on and "success" or "info")
    end)
    sw:SetPoint("RIGHT", card, "RIGHT", -14, 6)
    card.enableSwitch = sw
    local swLabel = S.Text(card, "caption", 60, "")
    swLabel:SetPoint("TOP", sw, "BOTTOM", 0, -4)
    swLabel:SetJustifyH("CENTER")
    card.enableLabel = swLabel
    return card
end

local function buildTabs(parent, y)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetSize(CONTENT_WIDTH, 30)
    strip:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y)
    local base = S.Rule(strip, "line", 0.6)
    base:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 0, 0)
    base:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", 0, 0)
    strip.buttons = {}
    local w = math.floor(CONTENT_WIDTH / #TAB_SPECS)
    for i, spec in ipairs(TAB_SPECS) do
        local b = S.Button(strip, spec.label, w, 28, function()
            currentTab = spec.id
            Config.Refresh()
        end, "quiet")
        b:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", (i - 1) * w, 1)
        b.tabId = spec.id
        local bar = b:CreateTexture(nil, "OVERLAY")
        bar:SetColorTexture(S.Color("accent", 1))
        bar:SetHeight(2)
        bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 18, -1)
        bar:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -18, -1)
        b.bar = bar
        strip.buttons[i] = b
    end
    return strip
end

-- 方案卡：图标链 + 一句话
local function buildPlanCard(tab)
    local card = CreateFrame("Frame", nil, tab)
    card:SetSize(CONTENT_WIDTH, 76)
    S.Round(card, "side", 1, 10)
    local accentBar = card:CreateTexture(nil, "ARTWORK")
    accentBar:SetColorTexture(S.Color("accent", 1))
    accentBar:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -12)
    accentBar:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 0, 12)
    accentBar:SetWidth(2)
    card.icons, card.arrows = {}, {}
    for i = 1, 3 do
        local ic = makeChainIcon(card, 30)
        ic:SetPoint("LEFT", card, "LEFT", 14 + (i - 1) * 48, 0)
        card.icons[i] = ic
        if i < 3 then
            local a = S.Text(card, "secondary", 18, "→")
            a:SetJustifyH("CENTER")
            a:SetPoint("LEFT", ic, "RIGHT", 0, 0)
            card.arrows[i] = a
        end
    end
    local textLeft = 14 + 3 * 48 - 4
    local head = S.Text(card, "caption", CONTENT_WIDTH - textLeft - 12, "本场方案")
    S.SetType(head, "caption", "accent")
    head:SetPoint("TOPLEFT", card, "TOPLEFT", textLeft, -11)
    card.head = head
    local label = S.Text(card, "body", CONTENT_WIDTH - textLeft - 12, "")
    label:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -5)
    card.label = label
    local note = S.Text(card, "caption", CONTENT_WIDTH - textLeft - 12, "")
    note:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
    card.note = note
    card.textLeft = textLeft
    return card
end

local function buildRotationTab(parent)
    local tab = newTab(parent)
    tab.plan = buildPlanCard(tab)
    addRow(tab, tab.plan, 88)

    segmentRow(tab, "起手圣印", "开怪先挂哪个圣印再审判", SEALPREF_ITEMS, "openerSealPref", nil, isPaladin)
    segmentRow(tab, "起手对象", "哪些怪需要先挂审判", SCOPE_ITEMS, "openerScope", nil, isPaladin)
    segmentRow(tab, "主圣印", "挂完审判后一直用的圣印", MAINSEAL_ITEMS, "mainSeal", nil, isPaladin)
    segmentRow(tab, "圣印舞", "两种圣印交替审判（需要相应天赋）", TWIST_ITEMS, "sealTwist", nil, isPaladin)
    local function hasChains()
        local sp = Core.state.activeSpec
        return sp ~= nil and (sp.chains ~= nil or sp.id == "ret")
    end
    switchRow(tab, "多条输出链", "按职业天赋备好输出 / 回蓝等几条，点页签或切换键换", "dualChain", nil, nil, hasChains)

    local swRow = makeRow(tab, 0, "切换键", "战斗中也能按；切了就一直用，右键提示条页签交还自动")
    local swHolder = CreateFrame("Frame", nil, swRow)
    swHolder:SetSize(170, 26)
    local autoBtn = S.Button(swHolder, "自动", 50, 24, function()
        local db = Core.EnsureDB()
        db.switchKey = nil
        applyChanges("切换键：自动（Shift + 主键）", "info")
    end, "quiet")
    autoBtn:SetPoint("RIGHT", swHolder, "RIGHT", 0, 0)
    local swKey = S.Button(swHolder, "", 112, 24, nil, "default")
    swKey:SetPoint("RIGHT", autoBtn, "LEFT", -6, 0)
    if swKey.RegisterForClicks then swKey:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    swKey:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then
            local db = Core.EnsureDB()
            db.switchKey = ""
            applyChanges("不再绑定切换键", "info")
        elseif capturing then
            stopCapture()
        else
            startCapture("switch")
        end
    end)
    swRow:Place(swHolder)
    tab.switchKeyBtn, tab.switchAutoBtn = swKey, autoBtn
    addRow(tab, swRow, ROW_H, function() return hasChains() and Core.EnsureDB().dualChain ~= false end)

    switchRow(tab, "蓝不够时智慧起手", "法力偏低时起手改挂智慧圣印回蓝", "manaSeal", nil, nil, isPaladin)
    switchRow(tab, "血量低时光明起手", "血量偏低时起手改挂光明圣印回血", "lightSeal", nil, nil, isPaladin)
    switchRow(tab, "自动选敌", "没有目标时按键自动选最近的敌人", "autoTarget", nil, nil,
        function() return not isPaladin() end)
    return tab
end

local function buildHudTab(parent)
    local tab = newTab(parent)
    segmentRow(tab, "显示方式", "屏幕上的技能提示条", HUDMODE_ITEMS, "hudMode", function(value)
        local db = Core.EnsureDB()
        db.hudMode = value
        softRefresh()
    end)

    local posRow = makeRow(tab, 0, "位置", "拖动提示条到顺手的地方")
    local holder = CreateFrame("Frame", nil, posRow)
    holder:SetSize(146, 26)
    local resetBtn = S.Button(holder, "还原", 52, 24, function()
        if NS.HUD and NS.HUD.ResetPosition then
            NS.HUD.ResetPosition()
            notify("已还原提示条默认位置", "info")
        end
    end, "quiet")
    resetBtn:SetPoint("RIGHT", holder, "RIGHT", 0, 0)
    local moveBtn = S.Button(holder, "拖动位置", 88, 24, function()
        if NS.HUD and NS.HUD.SetPreview then
            NS.HUD.SetPreview(not NS.HUD.IsPreviewing())
            Config.Refresh()
        end
    end, "default")
    moveBtn:SetPoint("RIGHT", resetBtn, "LEFT", -6, 0)
    posRow:Place(holder)
    tab.moveBtn = moveBtn
    addRow(tab, posRow)

    switchRow(tab, "连按不报错", "狂按时不刷「技能还没准备好」的红字和音效", "quietErrors")
    switchRow(tab, "每场打完总结", "脱战后在聊天框打一行本场小结", "logAutoPrint")
    switchRow(tab, "记录战斗日志", "保存最近几场战斗，/ok log 查看", "logEnabled")
    return tab
end

local function buildAdvancedTab(parent)
    local tab = newTab(parent)

    local specRow = makeRow(tab, 0, "职业方案", "默认按天赋自动识别")
    tab.specRow = specRow
    addRow(tab, specRow)

    local branchRow = makeRow(tab, 0, "组合键分支", "开启后 Shift / Ctrl / Alt + 按键各有一套技能")
    local branchSw = makeSwitch(branchRow, function(on)
        setOption("singleChain", not on, on and "已启用组合键分支" or "只用一条输出链")
    end)
    branchRow:Place(branchSw)
    tab.branchSwitch = branchSw
    addRow(tab, branchRow)

    switchRow(tab, "自动选敌", "没有目标时按键自动选最近的敌人", "autoTarget", nil, nil, isPaladin)
    switchRow(tab, "脱战补祝福", "脱战时按键先补自己的祝福", "preBuff", nil, nil, isPaladin)

    local head = CreateFrame("Frame", nil, tab)
    head:SetSize(CONTENT_WIDTH, 30)
    local headText = S.Text(head, "caption", CONTENT_WIDTH, "判断用的血量线")
    S.SetType(headText, "caption", "accent")
    headText:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 2, 6)
    addRow(tab, head, 30)

    local grid = CreateFrame("Frame", nil, tab)
    grid:SetSize(CONTENT_WIDTH, 124)
    local cellW = math.floor((CONTENT_WIDTH - 10) / 2)
    local function cell(i, title, onStep)
        local c = CreateFrame("Frame", nil, grid)
        c:SetSize(cellW, 56)
        local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
        c:SetPoint("TOPLEFT", grid, "TOPLEFT", col * (cellW + 10), -line * 64)
        S.Round(c, "surface", 0.7, 8)
        local t = S.Text(c, "caption", cellW - 16, title)
        t:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -8)
        local st = makeStepper(c, onStep)
        st:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 8, 6)
        st:SetWidth(cellW - 16)
        return st
    end
    tab.stepTargetAbs = cell(1, "目标残血线（血量）", function(dir)
        local db = Core.EnsureDB()
        local cur = db.targetLowAbsHp or 0
        if cur == 0 then
            cur = dir > 0 and Core.GetEffectiveTargetAbsHp() or 0
        else
            cur = math.max(0, cur + dir * 250)
        end
        db.targetLowAbsHp = cur
        softRefresh()
    end)
    tab.stepTargetPct = cell(2, "目标残血线（百分比）", function(dir)
        local db = Core.EnsureDB()
        db.targetExecutePct = math.max(5, math.min(60, (db.targetExecutePct or 20) + dir * 5))
        softRefresh()
    end)
    tab.stepSelfHp = cell(3, "自己血量偏低", function(dir)
        local db = Core.EnsureDB()
        db.selfLowHpPct = math.max(10, math.min(80, (db.selfLowHpPct or 35) + dir * 5))
        softRefresh()
    end)
    tab.stepSelfMana = cell(4, "自己法力偏低", function(dir)
        local db = Core.EnsureDB()
        db.selfLowManaPct = math.max(5, math.min(70, (db.selfLowManaPct or 25) + dir * 5))
        softRefresh()
    end)
    addRow(tab, grid, 124)
    return tab
end

local BRANCH_NAMES = { normal = "单按", shift = "Shift", ctrl = "Ctrl", alt = "Alt" }

local function buildSpellsTab(parent)
    local tab = newTab(parent)
    tab.lines = {}
    for _, branch in ipairs(Core.BRANCH_ORDER) do
        local row = CreateFrame("Frame", nil, tab)
        row:SetSize(CONTENT_WIDTH, 54)
        S.Round(row, "surface", 0.7, 8)
        local chip = S.Text(row, "caption", 70, BRANCH_NAMES[branch] or branch)
        S.SetType(chip, "caption", "accent")
        chip:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -9)
        local sub = S.Text(row, "caption", 70, "")
        sub:SetPoint("TOPLEFT", chip, "BOTTOMLEFT", 0, -4)
        local text = S.Text(row, "secondary", CONTENT_WIDTH - 110, "")
        text:SetPoint("TOPLEFT", row, "TOPLEFT", 92, -9)
        if text.SetMaxLines then text:SetMaxLines(2) end
        row.chip, row.sub, row.text = chip, sub, text
        tab.lines[branch] = row
        addRow(tab, row, 62, function()
            return branch == "normal" or not Core.EnsureDB().singleChain
        end)
    end

    local foot = CreateFrame("Frame", nil, tab)
    foot:SetSize(CONTENT_WIDTH, 46)
    local note = S.Text(foot, "caption", CONTENT_WIDTH - 200, "")
    note:SetPoint("LEFT", foot, "LEFT", 2, 0)
    tab.footNote = note
    local resetBtn = S.Button(foot, "恢复默认", 78, 26, function()
        Core.ResetBranchSpells()
        applyChanges("已恢复默认技能", "info")
    end, "quiet")
    resetBtn:SetPoint("RIGHT", foot, "RIGHT", 0, 0)
    local editBtn = S.Button(foot, "增删技能", 88, 26, function()
        Config.ToggleSpellEditor()
    end, "default")
    editBtn:SetPoint("RIGHT", resetBtn, "LEFT", -6, 0)
    addRow(tab, foot, 46)
    return tab
end

local CONTENT_TOP = -36 - 8 - 64 - 12 - 30 - 14   -- 标题栏、状态卡、页签之后
local FOOT_H = 34

local function buildFrame()
    if frame then return frame end
    if type(CreateFrame) ~= "function" or not UIParent or not S then return nil end

    frame = CreateFrame("Frame", "MyForeverOneKeyConfigFrame", UIParent)
    frame:SetSize(PANEL_WIDTH, 560)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 10)
    applyLayer(frame, { toplevel = true })
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    S.Panel(frame, "window")

    local bar = S.TitleBar(frame, "一键输出", function()
        stopCapture()
        if NS.HUD and NS.HUD.IsPreviewing() then NS.HUD.SetPreview(false) end
        frame:Hide()
    end)
    bar.handle:EnableMouse(true)
    bar.handle:RegisterForDrag("LeftButton")
    bar.handle:SetScript("OnDragStart", function() frame:StartMoving() end)
    bar.handle:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
    local ver = addonVersion()
    if ver then
        local v = S.Text(bar, "caption", nil, "v" .. ver)
        v:SetPoint("RIGHT", bar.close, "LEFT", -8, 0)
        bar.versionLabel = v
    end
    local MFS = rawget(_G, "MyForeverStyle")
    if type(MFS) == "table" and MFS.AddLayerButton then frame.layerButton = MFS.AddLayerButton(bar, "onekey", bar.versionLabel or bar.close) end

    frame.card = buildStatusCard(frame, -44)
    frame.tabStrip = buildTabs(frame, -120)

    frame.tabs = {
        rotation = buildRotationTab(frame),
        hud = buildHudTab(frame),
        advanced = buildAdvancedTab(frame),
        spells = buildSpellsTab(frame),
    }
    for _, tab in pairs(frame.tabs) do
        tab:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, CONTENT_TOP)
    end

    local foot = S.Text(frame, "caption", CONTENT_WIDTH, "输入 /ok 打开这个窗口  ·  拖动标题栏移动  ·  Esc 关闭")
    foot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, 14)
    frame.footText = foot

    -- 改键遮罩
    local overlay = CreateFrame("Button", nil, frame)
    overlay:SetAllPoints(frame)
    overlay:SetFrameLevel(frame:GetFrameLevel() + 20)
    overlay:EnableMouse(true)
    overlay:EnableKeyboard(false)
    overlay:RegisterForClicks("AnyDown")
    S.Round(overlay, "outer", 0.94, 12)

    local capKey = CreateFrame("Frame", nil, overlay)
    capKey:SetSize(72, 56)
    capKey:SetPoint("CENTER", overlay, "CENTER", 0, 52)
    S.Round(capKey, "side", 1, 10)
    local capEdge = CreateFrame("Frame", nil, capKey)
    capEdge:SetPoint("BOTTOMLEFT", capKey, "BOTTOMLEFT", 0, 0)
    capEdge:SetPoint("BOTTOMRIGHT", capKey, "BOTTOMRIGHT", 0, 0)
    capEdge:SetHeight(3)
    S.Round(capEdge, "accent", 1, 2)
    local capQ = S.Text(capKey, "value", nil, "?")
    capQ:SetPoint("CENTER", capKey, "CENTER", 0, 1)
    S.SetType(capQ, "value", "accent")

    local capTitle = S.Text(overlay, "title", CONTENT_WIDTH - 24, "按下要用的按键")
    frame.capTitle = capTitle
    capTitle:SetPoint("TOP", capKey, "BOTTOM", 0, -18)
    capTitle:SetJustifyH("CENTER")
    local capSub = S.Text(overlay, "secondary", CONTENT_WIDTH - 36,
        "推荐单个字母、数字或鼠标侧键，如 R、F、Q、侧键4\nEsc 或点鼠标左/右键取消")
    capSub:SetPoint("TOP", capTitle, "BOTTOM", 0, -10)
    frame.capSub = capSub
    capSub:SetJustifyH("CENTER")

    overlay:SetScript("OnKeyDown", function(_, key)
        if not capturing then return end
        local upper = type(key) == "string" and key:upper() or ""
        if upper == "ESCAPE" then
            stopCapture()
            return
        end
        if upper == "LALT" or upper == "RALT" or upper == "LCTRL" or upper == "RCTRL"
            or upper == "LSHIFT" or upper == "RSHIFT" or upper == "LMETA" or upper == "RMETA" then
            return
        end
        if captureFor == "switch" then
            local mods = ""
            if type(IsAltKeyDown) == "function" and IsAltKeyDown() then mods = mods .. "ALT-" end
            if type(IsControlKeyDown) == "function" and IsControlKeyDown() then mods = mods .. "CTRL-" end
            if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then mods = mods .. "SHIFT-" end
            upper = mods .. upper
        end
        commitHotkey(upper)
    end)
    overlay:SetScript("OnMouseDown", function(_, mouseBtn)
        if not capturing then return end
        if mouseBtn == "LeftButton" or mouseBtn == "RightButton" then
            stopCapture()
            return
        end
        local upper = type(mouseBtn) == "string" and mouseBtn:upper() or ""
        if upper == "MIDDLEBUTTON" then upper = "BUTTON3" end
        commitHotkey(upper)
    end)
    overlay:Hide()
    frame.captureOverlay = overlay

    if type(UISpecialFrames) == "table" then
        local exists = false
        for _, name in ipairs(UISpecialFrames) do
            if name == "MyForeverOneKeyConfigFrame" then exists = true; break end
        end
        if not exists then
            table.insert(UISpecialFrames, "MyForeverOneKeyConfigFrame")
        end
    end

    frame:SetScript("OnHide", function()
        stopCapture()
        if frame.editorFrame then frame.editorFrame:Hide() end
        if NS.HUD and NS.HUD.IsPreviewing() then NS.HUD.SetPreview(false) end
    end)

    frame:Hide()
    return frame
end

-- ---------------------------------------------------------------------------
-- 刷新
-- ---------------------------------------------------------------------------

local function refreshStatusCard(db, parsed, cp, spec)
    local card = frame.card
    if capturing and captureFor == "main" then
        card.key.text:SetText("...")
    else
        card.key.text:SetText(parsed and parsed.display or "+")
    end
    S.SetType(card.key.text, "value", parsed and "text" or "muted")
    local tw = card.key.text.GetStringWidth and card.key.text:GetStringWidth()
    card.key:SetWidth(math.max(56, math.min(110, (type(tw) == "number" and tw or 0) + 26)))

    local who
    if cp and spec then
        who = (spec.name or "") .. (cp.label or "")
            .. (((db.specId or "auto") == "auto") and "  ·  按天赋自动识别" or "  ·  手动指定")
    elseif cp then
        who = cp.label or "等待读取天赋"
    else
        who = "等待读取角色职业"
    end
    card.who:SetText(who)

    local status, color
    if not db.enabled then
        status, color = "已暂停，不接管任何按键", "muted"
    elseif Core.state.pendingSync then
        status, color = "已记住，脱战后自动生效", "warning"
    elseif not parsed then
        status, color = "还没有设置按键", "warning"
    elseif cp and spec then
        status, color = "已就绪，一直按 " .. parsed.display .. " 即可", "success"
    else
        status, color = "等待读取角色职业", "muted"
    end
    card.status:SetText(status)
    S.SetType(card.status, "secondary", color)
    card.hint:SetText(parsed and "点键帽改键，右键清除" or "点左边的键帽设置按键")

    card.enableSwitch:SetOn(db.enabled ~= false)
    card.enableLabel:SetText(db.enabled ~= false and "启用" or "暂停")
end

local function refreshPlanCard(db, spec)
    local card = frame.tabs.rotation.plan
    local plan = Core.state.plan
    local names = {}
    local label, note
    if plan and plan.info then
        local info = plan.info
        if info.icons then
            for i = 1, math.min(3, #info.icons) do names[i] = info.icons[i] end
        elseif info.opener and info.openerSeal then
            names = { info.openerSeal, "审判", info.main }
        else
            names = { info.main }
        end
        label = (plan.alt and plan.name and info.variant ~= "generic") and (plan.name .. "链 · " .. tostring(plan.label)) or plan.label
        note = plan.notes and plan.notes[1]
        if Core.HasAltChain() then
            local sk = Core.GetSwitchKey()
            local names2 = {}
            for i = 2, Core.ChainCount() do names2[#names2 + 1] = Core.ChainName(i) or "?" end
            note = "还可切：" .. table.concat(names2, " / ") .. "（点提示条页签"
                .. (sk and ("或按 " .. sk.display) or "") .. "）"
        end
    else
        local compiled = Core.state.compiled and Core.state.compiled.normal or {}
        for i = 1, math.min(3, #compiled) do names[i] = compiled[i].spell end
        label = spec and ("主力：" .. formatSpellList(compiled, "normal")) or "等待读取角色职业"
        note = "每次按键从左到右尝试，放得出哪个就放哪个"
    end
    local shown = 0
    for i = 1, 3 do
        local ic = card.icons[i]
        local tex = names[i] and spellIcon(names[i])
        if names[i] then
            ic.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
            ic:Show()
            shown = i
        else
            ic:Hide()
        end
        if card.arrows[i] then
            if names[i + 1] then card.arrows[i]:Show() else card.arrows[i]:Hide() end
        end
    end
    -- 图标少时文字往左靠
    local left = 14 + math.max(1, shown) * 48 - 4
    card.head:ClearAllPoints()
    card.head:SetPoint("TOPLEFT", card, "TOPLEFT", left, -11)
    for _, fs in ipairs({ card.head, card.label, card.note }) do fs:SetWidth(CONTENT_WIDTH - left - 12) end

    local cut = Core.state.truncated and Core.state.truncated.normal
    if cut and #cut > 0 then
        note = "宏超长，已省略：" .. table.concat(cut, "、")
        S.SetType(card.note, "caption", "warning")
    else
        S.SetType(card.note, "caption", "muted")
    end
    card.label:SetText(label or "")
    card.note:SetText(note or "")
    if not db.enabled then card:SetAlpha(0.5) else card:SetAlpha(1) end
end

local function refreshSpecRow(db, cp)
    local tab = frame.tabs.advanced
    local specs = cp and cp.specs or {}
    local key = {}
    for _, s in ipairs(specs) do key[#key + 1] = tostring(s.id) end
    key = table.concat(key, ",")
    if tab.specKey ~= key then
        if tab.specSeg then tab.specSeg:Hide() end
        local items = { { value = "auto", label = "自动", w = 50 } }
        for _, s in ipairs(specs) do
            items[#items + 1] = { value = s.id, label = s.name, w = math.max(48, 14 * #(s.name or "") / 3 + 20) }
        end
        tab.specSeg = makeSegment(tab.specRow, items, function(value)
            local d = Core.EnsureDB()
            d.specId = value
            local name = "自动识别"
            for _, s in ipairs(specs) do if s.id == value then name = s.name end end
            applyChanges("职业方案：" .. name, "success")
        end)
        tab.specRow:Place(tab.specSeg)
        tab.specKey = key
    end
    tab.specSeg:Set(db.specId or "auto")
end

local function refreshSpells(db, spec, parsed)
    local tab = frame.tabs.spells
    local compiled = Core.state.compiled or {}
    local keyName = parsed and parsed.display or "按键"
    for _, branch in ipairs(Core.BRANCH_ORDER) do
        local row = tab.lines[branch]
        local steps = Core.state.modes and Core.state.modes[branch] == "steps"
        row.chip:SetText(branch == "normal" and keyName or (BRANCH_NAMES[branch] .. "+" .. keyName))
        local sub = ({
            normal = "主力",
            shift = spec and spec.shiftLabel or "爆发",
            ctrl = spec and spec.ctrlLabel or "保命",
            alt = spec and spec.altLabel or "控蓝",
        })[branch]
        row.sub:SetText(sub .. (steps and " · 一按一招" or ""))
        if spec and spec.branches and branch ~= "normal" and #(spec.branches[branch] or {}) == 0 then
            row.text:SetText("这个分支不放技能")
        else
            row.text:SetText(formatSpellList(compiled[branch], branch))
        end
    end
    tab.footNote:SetText(db.singleChain and "只用一条输出链，组合键不占用" or "按住组合键时用对应那行")
end

function Config.Refresh()
    if not frame then return end
    local db = Core.EnsureDB()
    local cp = Core.state.classProfile
    local spec = Core.state.activeSpec
    local parsed = Core.ParseHotkey(db.hotkey)

    refreshStatusCard(db, parsed, cp, spec)

    for _, b in ipairs(frame.tabStrip.buttons) do
        local on = b.tabId == currentTab
        S.SetButtonKind(b, "quiet")
        if b.label then S.SetType(b.label, "body", on and "text" or "muted") end
        if on then b.bar:Show() else b.bar:Hide() end
    end

    -- 各页签的开关和分段按钮
    for _, tab in pairs(frame.tabs) do
        for _, row in ipairs(tab.switches) do row.switch:SetOn(db[row.key] == true) end
        for _, row in ipairs(tab.segments) do
            local v = db[row.key]
            if v == nil then v = "auto" end
            row.segment:Set(v)
        end
    end

    refreshPlanCard(db, spec)
    refreshSpecRow(db, cp)
    refreshSpells(db, spec, parsed)

    local adv = frame.tabs.advanced
    adv.branchSwitch:SetOn(not db.singleChain)
    local absLabel = (db.targetLowAbsHp and db.targetLowAbsHp > 0)
        and tostring(db.targetLowAbsHp)
        or ("自动 " .. tostring(Core.GetEffectiveTargetAbsHp()))
    adv.stepTargetAbs.valueText:SetText(absLabel)
    adv.stepTargetPct.valueText:SetText(tostring(db.targetExecutePct or 20) .. "%")
    adv.stepSelfHp.valueText:SetText(tostring(db.selfLowHpPct or 35) .. "%")
    adv.stepSelfMana.valueText:SetText(tostring(db.selfLowManaPct or 25) .. "%")

    do
        local rot = frame.tabs.rotation
        local sk = Core.GetSwitchKey()
        if capturing and captureFor == "switch" then
            rot.switchKeyBtn:SetText("请按键...")
            S.SetButtonKind(rot.switchKeyBtn, "selected")
        else
            rot.switchKeyBtn:SetText(sk and sk.display or "不用")
            S.SetButtonKind(rot.switchKeyBtn, sk and "default" or "quiet")
        end
        S.SetButtonKind(rot.switchAutoBtn, db.switchKey == nil and "selected" or "quiet")
    end

    local previewing = NS.HUD and NS.HUD.IsPreviewing and NS.HUD.IsPreviewing()
    local hudTab = frame.tabs.hud
    hudTab.moveBtn:SetText(previewing and "完成" or "拖动位置")
    S.SetButtonKind(hudTab.moveBtn, previewing and "primary" or "default")

    -- 窗口高度取最高的页签，切页签时窗口不跳
    local maxH = 0
    for id, tab in pairs(frame.tabs) do
        local h = layoutTab(tab)
        tab:SetHeight(math.max(10, h))
        if h > maxH then maxH = h end
        if id == currentTab then tab:Show() else tab:Hide() end
    end
    frame:SetHeight(-CONTENT_TOP + maxH + 8 + FOOT_H)
end

local editorBranch = "normal"
local editorRows = {}
local EDITOR_PAGE_SIZE = 12
local editorOffset = 0

local function buildEditorFrame()
    if not frame then return nil end
    if frame.editorFrame then return frame.editorFrame end

    local ed = CreateFrame("Frame", "MyForeverOneKeySpellEditor", frame)
    ed:SetSize(270, 444)
    ed:SetPoint("TOPLEFT", frame, "TOPRIGHT", 8, 0)
    applyLayer(ed, { above = frame, raise = 2 })
    ed:EnableMouse(true)
    ed:EnableMouseWheel(true)
    S.Panel(ed, "popup")

    local bar = S.TitleBar(ed, "从法术本增删技能", function() ed:Hide() end)
    bar.handle:EnableMouse(false)

    -- Branch selector tabs
    local tabSpecs = {
        { id = "normal", label = "主力", w = 54 },
        { id = "shift",  label = "Shift", w = 56 },
        { id = "ctrl",   label = "Ctrl", w = 52 },
        { id = "alt",    label = "Alt", w = 50 },
    }
    ed.tabBtns = {}
    local tx = 14
    for i, t in ipairs(tabSpecs) do
        local b = S.Pill(ed, t.label, t.w, function()
            editorBranch = t.id
            editorOffset = 0
            Config.RefreshSpellEditor()
        end)
        b:SetPoint("TOPLEFT", ed, "TOPLEFT", tx, -42)
        b.branchId = t.id
        ed.tabBtns[i] = b
        tx = tx + t.w + 6
    end

    local hint = S.Text(ed, "caption", 242, "点技能加入或移出这一行，打勾的会放")
    hint:SetPoint("TOPLEFT", ed, "TOPLEFT", 14, -72)

    for i = 1, EDITOR_PAGE_SIZE do
        local row = S.Button(ed, "", 242, 26, function(self)
            if not self.spellName then return end
            if self.isActive then
                Core.RemoveBranchSpell(editorBranch, self.spellName)
            else
                Core.AddBranchSpell(editorBranch, self.spellName)
            end
            applyChanges(nil)
            Config.RefreshSpellEditor()
        end, "quiet")
        row:SetPoint("TOPLEFT", ed, "TOPLEFT", 14, -92 - (i - 1) * 28)
        if row.label then
            row.label:ClearAllPoints()
            row.label:SetPoint("LEFT", row, "LEFT", 30, 0)
            row.label:SetJustifyH("LEFT")
        end
        local ic = row:CreateTexture(nil, "ARTWORK")
        ic:SetSize(18, 18)
        ic:SetPoint("LEFT", row, "LEFT", 6, 0)
        ic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.icon = ic
        local check = row:CreateTexture(nil, "OVERLAY")
        check:SetSize(18, 18)
        check:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        check:SetTexture(CHECK_TEX)
        row.check = check
        editorRows[i] = row
    end

    local pageText = S.Text(ed, "caption", 242, "")
    pageText:SetPoint("BOTTOMLEFT", ed, "BOTTOMLEFT", 14, 10)
    pageText:SetJustifyH("CENTER")
    ed.pageText = pageText

    ed:SetScript("OnMouseWheel", function(_, delta)
        local list = Core.GetKnownSpellList()
        local maxOff = math.max(0, #list - EDITOR_PAGE_SIZE)
        if delta > 0 then
            editorOffset = math.max(0, editorOffset - 3)
        else
            editorOffset = math.min(maxOff, editorOffset + 3)
        end
        Config.RefreshSpellEditor()
    end)

    ed:Hide()
    frame.editorFrame = ed
    return ed
end

function Config.RefreshSpellEditor()
    if not frame or not frame.editorFrame or not frame.editorFrame:IsShown() then return end
    local ed = frame.editorFrame
    for _, b in ipairs(ed.tabBtns) do
        S.SetButtonKind(b, b.branchId == editorBranch and "selected" or "quiet")
    end

    local inBranch = {}
    for _, entry in ipairs(Core.state.compiled[editorBranch] or {}) do
        inBranch[entry.spell] = true
    end

    local list = Core.GetKnownSpellList()
    local maxOff = math.max(0, #list - EDITOR_PAGE_SIZE)
    if editorOffset > maxOff then editorOffset = maxOff end

    for i = 1, EDITOR_PAGE_SIZE do
        local row = editorRows[i]
        local spell = list[editorOffset + i]
        if spell then
            local active = inBranch[spell.name] == true
            row.spellName = spell.name
            row.isActive = active
            row.icon:SetTexture(spell.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            row:SetText(spell.name)
            if active then row.check:Show() else row.check:Hide() end
            S.SetButtonKind(row, active and "selected" or "quiet")
            row:Show()
        else
            row.spellName = nil
            row:Hide()
        end
    end

    ed.pageText:SetText(string.format("共 %d 个技能，显示 %d - %d（滚轮翻页）",
        #list, math.min(#list, editorOffset + 1), math.min(#list, editorOffset + EDITOR_PAGE_SIZE)))
end

function Config.ToggleSpellEditor()
    local ed = buildEditorFrame()
    if not ed then return end
    if ed:IsShown() then
        ed:Hide()
    else
        Core.ScanSpellBook()
        editorOffset = 0
        ed:Show()
        Config.RefreshSpellEditor()
    end
end

function Config.Toggle()
    local f = buildFrame()
    if not f then return end
    if f:IsShown() then
        f:Hide()
    else
        Core.CompileProfile()
        Config.Refresh()
        f:Show()
    end
end

function Config.Open()
    local f = buildFrame()
    if not f then return end
    Core.CompileProfile()
    Config.Refresh()
    f:Show()
end
