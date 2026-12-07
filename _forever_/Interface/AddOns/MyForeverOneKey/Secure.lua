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
local Core = NS.Core

local Secure = {}
NS.Secure = Secure

-- Restricted PreClick snippet for each of the 4 branch buttons (normal / shift / ctrl / alt).
-- Advances the branch's step index on every press inside Blizzard's restricted environment
-- so cooldowns never jam the rotation, and works 100% in combat.
local STEP_PRECLICK = [[
    local branch = self:GetAttribute("branch")
    -- 第二条链：主力键在切换后执行 normal2 那一套
    local chain = control:GetAttribute("chain") or 1
    if branch == "normal" and chain > 1
        and (control:GetAttribute("normal" .. chain .. "Count") or 0) > 0 then
        branch = "normal" .. chain
    end
    local count = control:GetAttribute(branch .. "Count") or 0
    if count <= 0 then
        self:SetAttribute("type", nil)
        self:SetAttribute("macrotext", nil)
        return
    end
    local step = control:GetAttribute(branch .. "Step") or 1
    if step < 1 or step > count then step = 1 end

    local macro = control:GetAttribute(branch .. "Macro" .. step)
    local nextStep = step + 1
    if nextStep > count then nextStep = 1 end
    control:SetAttribute(branch .. "Step", nextStep)

    if macro and macro ~= "" then
        self:SetAttribute("type", "macro")
        self:SetAttribute("macrotext", macro)
    else
        self:SetAttribute("type", nil)
        self:SetAttribute("macrotext", nil)
    end
    control:CallMethod("OnBranchStep", self:GetAttribute("branch"), step, nextStep)
]]

-- 切换键：在两条链之间来回切（战斗中也能用）。只有一条链时什么都不做。
local SWITCH_PRECLICK = [[
    local chain = control:GetAttribute("chain") or 1
    local n = control:GetAttribute("chainCount") or 1
    if n > 1 then
        chain = (chain % n) + 1
    else
        chain = 1
    end
    control:SetAttribute("chain", chain)
    -- 玩家自己切的：记住，之后不再自动切回默认那条
    control:SetAttribute("chainManual", 1)
    control:CallMethod("OnChainSwitch", chain, 1)
]]

-- Reset all 4 branch step counters to step 1 automatically when leaving combat.
local COMBAT_STATE = [[
    if newstate == "idle" then
        self:SetAttribute("normalStep", 1)
        self:SetAttribute("shiftStep", 1)
        self:SetAttribute("ctrlStep", 1)
        self:SetAttribute("altStep", 1)
        -- 每场打完回到默认那条链；玩家自己切过的保持不动
        if not self:GetAttribute("chainManual") then
            self:SetAttribute("chain", self:GetAttribute("homeChain") or 1)
        end
        self:CallMethod("OnStepsReset")
    end
]]

Secure.SNIPPET_STEP_PRECLICK = STEP_PRECLICK
Secure.SNIPPET_COMBAT_STATE = COMBAT_STATE
Secure.SNIPPET_SWITCH_PRECLICK = SWITCH_PRECLICK

-- 提示条上方的链页签：点哪个就用哪条（战斗中也能点）
local PICK_PRECLICK = [[
    local want = self:GetAttribute("chainIndex") or 1
    if button == "RightButton" then
        -- 右键：不再固定，交还给插件按情况选（回到默认那条）
        control:SetAttribute("chainManual", nil)
        want = control:GetAttribute("homeChain") or 1
        control:SetAttribute("chain", want)
        control:CallMethod("OnChainSwitch", want, 0)
        return
    end
    if want > (control:GetAttribute("chainCount") or 1) then want = 1 end
    control:SetAttribute("chain", want)
    control:SetAttribute("chainManual", 1)
    control:CallMethod("OnChainSwitch", want, 1)
]]
Secure.SNIPPET_PICK_PRECLICK = PICK_PRECLICK

-- 连按静音：优先级宏每次按键都会让放不出的技能报一次「还没准备好」。
-- 按键后的一小段时间内暂停错误红字和错误语音，停手后自动恢复。不影响施法本身。
local QUIET_WINDOW = 0.35
local quiet = { active = false, generation = 0 }
Secure.quiet = quiet

local function quietRestore()
    if not quiet.active then return end
    quiet.active = false
    if UIErrorsFrame and UIErrorsFrame.RegisterEvent then
        pcall(UIErrorsFrame.RegisterEvent, UIErrorsFrame, "UI_ERROR_MESSAGE")
    end
    local db = Core.EnsureDB()
    if db.savedErrorSpeech ~= nil and type(SetCVar) == "function" then
        pcall(SetCVar, "Sound_EnableErrorSpeech", db.savedErrorSpeech)
    end
    db.savedErrorSpeech = nil
end
Secure.QuietRestore = quietRestore

function Secure.QuietBegin()
    local db = Core.EnsureDB()
    if not db.quietErrors then return end
    if not (C_Timer and type(C_Timer.After) == "function") then return end
    if not quiet.active then
        quiet.active = true
        if UIErrorsFrame and UIErrorsFrame.UnregisterEvent then
            pcall(UIErrorsFrame.UnregisterEvent, UIErrorsFrame, "UI_ERROR_MESSAGE")
        end
        if type(GetCVar) == "function" and type(SetCVar) == "function" then
            local ok, cur = pcall(GetCVar, "Sound_EnableErrorSpeech")
            if ok and cur ~= nil and tostring(cur) ~= "0" then
                db.savedErrorSpeech = tostring(cur)
                pcall(SetCVar, "Sound_EnableErrorSpeech", "0")
            end
        end
    end
    quiet.generation = quiet.generation + 1
    local mine = quiet.generation
    C_Timer.After(QUIET_WINDOW, function()
        if quiet.generation == mine then quietRestore() end
    end)
end

-- 上次静音窗口没来得及恢复（例如中途掉线）：登录时把错误语音设置还原
function Secure.QuietRecover()
    local db = Core.EnsureDB()
    if db.savedErrorSpeech ~= nil and not quiet.active then
        if type(SetCVar) == "function" then
            pcall(SetCVar, "Sound_EnableErrorSpeech", db.savedErrorSpeech)
        end
        db.savedErrorSpeech = nil
    end
end

local BUTTON_NAMES = {
    normal = "MyForeverOneKeyNormalBtn",
    shift  = "MyForeverOneKeyShiftBtn",
    ctrl   = "MyForeverOneKeyCtrlBtn",
    alt    = "MyForeverOneKeyAltBtn",
}

local function canBuildSecure()
    return type(CreateFrame) == "function"
        and type(SecureHandlerWrapScript) == "function"
        and type(SetOverrideBindingClick) == "function"
        and type(ClearOverrideBindings) == "function"
end

function Secure.Init()
    if Secure.initialized then return true end
    if not canBuildSecure() then return false end

    local keyOwner = CreateFrame("Frame", "MyForeverOneKeyOwner", UIParent)
    local handler = CreateFrame("Frame", "MyForeverOneKeyHandler", UIParent, "SecureHandlerStateTemplate")

    handler.OnBranchStep = function(_, branch, firedStep, nextStep)
        if branch and nextStep then
            Core.state.steps[branch] = nextStep
            -- 只有「一按一招」分支能确定这次按键放的是哪一招；
            -- 优先级分支由游戏决定，成功施放后由 UNIT_SPELLCAST_SUCCEEDED 记录。
            if Core.state.modes and Core.state.modes[branch] == "steps" then
                local list = Core.state.compiled[branch]
                local entry = list and list[firedStep]
                if entry then
                    Core.state.lastCastSpell = entry.spell
                    Core.state.lastCastTime = type(GetTime) == "function" and GetTime() or 0
                end
            end
        end
        Core.state.lastPressTime = type(GetTime) == "function" and GetTime() or 0
        if NS.Log and NS.Log.OnPress then pcall(NS.Log.OnPress, branch) end
        Secure.QuietBegin()
        if NS.HUD and NS.HUD.Refresh then
            NS.HUD.Refresh()
        end
    end

    handler.OnChainSwitch = function(_, chain, manual)
        local n = Core.ChainCount()
        chain = tonumber(chain) or 1
        Core.state.chain = (chain >= 1 and chain <= n) and chain or 1
        -- 记住玩家选的链（按名字，重新规划、/reload 后照样用这条）；右键交还时清掉
        local db = Core.EnsureDB()
        if manual == 1 then
            db.pickedChain = Core.ChainName(Core.state.chain)
        elseif manual == 0 then
            db.pickedChain = nil
        end
        Core.state.chainManual = db.pickedChain ~= nil
        if NS.Log and NS.Log.OnChainSwitch then pcall(NS.Log.OnChainSwitch, Core.state.chain) end
        if NS.HUD and NS.HUD.Refresh then NS.HUD.Refresh() end
        if NS.Config and NS.Config.Refresh then pcall(NS.Config.Refresh) end
    end

    handler.OnStepsReset = function()
        for _, b in ipairs(Core.BRANCH_ORDER) do
            Core.state.steps[b] = 1
        end
        if not Core.state.chainManual then Core.state.chain = Core.state.homeChain or 1 end
        if NS.HUD and NS.HUD.Refresh then
            NS.HUD.Refresh()
        end
    end

    local buttons = {}
    for _, branch in ipairs(Core.BRANCH_ORDER) do
        local btn = CreateFrame("Button", BUTTON_NAMES[branch], handler, "SecureActionButtonTemplate")
        btn:RegisterForClicks("AnyDown")
        btn:SetAttribute("useOnKeyDown", true)
        btn:SetAttribute("branch", branch)
        handler:SetAttribute(branch .. "Count", 0)
        handler:SetAttribute(branch .. "Step", 1)
        SecureHandlerWrapScript(btn, "PreClick", handler, STEP_PRECLICK)
        buttons[branch] = btn
    end

    local switchBtn = CreateFrame("Button", "MyForeverOneKeySwitchBtn", handler, "SecureActionButtonTemplate")
    switchBtn:RegisterForClicks("AnyDown")
    switchBtn:SetAttribute("useOnKeyDown", true)
    SecureHandlerWrapScript(switchBtn, "PreClick", handler, SWITCH_PRECLICK)
    Secure.switchButton = switchBtn
    -- 链页签条：自己挂在 UIParent 上（不锚到提示条，提示条在战斗中照样能显示隐藏、改高度），
    -- 位置和显示规则只在脱战时由提示条更新。
    local bar = CreateFrame("Frame", "MyForeverOneKeyChainBar", UIParent, "SecureHandlerStateTemplate")
    bar:SetSize(120, 22)
    applyLayer(bar)
    bar:Hide()
    Secure.chainBar = bar
    Secure.chainTabs = {}
    for i = 1, Core.MAX_CHAINS do
        local tab = CreateFrame("Button", "MyForeverOneKeyChainTab" .. i, bar, "SecureActionButtonTemplate")
        tab:SetSize(56, 20)
        tab:RegisterForClicks("AnyDown")
        tab:SetAttribute("chainIndex", i)
        SecureHandlerWrapScript(tab, "PreClick", handler, PICK_PRECLICK)
        if i == 1 then
            tab:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
        else
            tab:SetPoint("LEFT", Secure.chainTabs[i - 1], "RIGHT", 3, 0)
        end
        Secure.chainTabs[i] = tab
    end

    handler:SetAttribute("chain", 1)
    handler:SetAttribute("chainCount", 1)
    handler:SetAttribute("homeChain", 1)
    for i = 2, Core.MAX_CHAINS do
        handler:SetAttribute("normal" .. i .. "Count", 0)
        handler:SetAttribute("normal" .. i .. "Step", 1)
    end

    handler:SetAttribute("_onstate-combat", COMBAT_STATE)
    if type(RegisterStateDriver) == "function" then
        pcall(RegisterStateDriver, handler, "combat", "[combat] combat; idle")
    end

    Secure.keyOwner = keyOwner
    Secure.handler = handler
    Secure.buttons = buttons
    Secure.boundKey = nil
    Secure.boundModBranches = false
    Secure.initialized = true
    return true
end

function Secure.ResetSteps()
    if Core.InCombat() or not Secure.handler then return false end
    for _, branch in ipairs(Core.BRANCH_ORDER) do
        Secure.handler:SetAttribute(branch .. "Step", 1)
        Core.state.steps[branch] = 1
    end
    return true
end

function Secure.ClearBindings()
    if Core.InCombat() then
        Core.state.pendingSync = true
        return false
    end
    if Secure.keyOwner and type(ClearOverrideBindings) == "function" then
        ClearOverrideBindings(Secure.keyOwner)
    end
    Secure.boundKey = nil
    Secure.boundModBranches = false
    return true
end

-- Sync all compiled branch macros onto the secure handler and bind the single user hotkey
-- (plus Shift/Ctrl/Alt modifier branches automatically when the hotkey is a bare key).
function Secure.Sync()
    if Core.InCombat() then
        Core.state.pendingSync = true
        return false, "combat"
    end
    if not Secure.Init() then
        return false, "unavailable"
    end

    Core.state.pendingSync = false
    local db = Core.EnsureDB()
    local handler = Secure.handler
    local keyOwner = Secure.keyOwner

    ClearOverrideBindings(keyOwner)
    Secure.boundKey = nil
    Secure.boundModBranches = false

    -- 其它链（回蓝 / 只回蓝 / 回血 / 群怪…）
    do
        local chains = Core.state.chains or { { key = "normal" } }
        local n = #chains
        for i = 2, Core.MAX_CHAINS do
            local key = "normal" .. i
            local list = (i <= n and Core.state.macros and Core.state.macros[key]) or {}
            local prevCount = handler:GetAttribute(key .. "Count") or 0
            handler:SetAttribute(key .. "Count", #list)
            for j = 1, #list do handler:SetAttribute(key .. "Macro" .. j, list[j]) end
            for j = #list + 1, prevCount do handler:SetAttribute(key .. "Macro" .. j, nil) end
            handler:SetAttribute(key .. "Step", 1)
        end
        local home = Core.state.homeChain or 1
        handler:SetAttribute("chainCount", n)
        handler:SetAttribute("homeChain", home)
        local cur = home
        -- 玩家自己选过的链（按名字找）：一直用它，不自动切回；这条链没了才回到默认
        local picked = Core.EnsureDB().pickedChain
        local pickedIndex
        if picked then
            for i, c in ipairs(chains) do
                if c.name == picked then pickedIndex = i; break end
            end
        end
        if pickedIndex then
            cur = pickedIndex
            handler:SetAttribute("chainManual", 1)
        else
            handler:SetAttribute("chainManual", nil)
        end
        Core.state.chainManual = pickedIndex ~= nil
        handler:SetAttribute("chain", cur)
        Core.state.chain = cur
    end

    -- Write compiled macros for all 4 branches into secure attributes.
    -- 优先级分支只有 1 条宏（每次按键都执行同一段优先级）；「一按一招」分支有多条，逐个轮换。
    for _, branch in ipairs(Core.BRANCH_ORDER) do
        local list = (Core.state.macros and Core.state.macros[branch]) or {}
        local prevCount = handler:GetAttribute(branch .. "Count") or 0
        local count = #list
        handler:SetAttribute(branch .. "Count", count)
        for i = 1, count do
            handler:SetAttribute(branch .. "Macro" .. i, list[i])
        end
        for i = count + 1, prevCount do
            handler:SetAttribute(branch .. "Macro" .. i, nil)
        end
        local step = Core.state.steps[branch] or 1
        if count == 0 or step < 1 or step > count then step = 1 end
        handler:SetAttribute(branch .. "Step", step)
        Core.state.steps[branch] = step
    end

    if not db.enabled or not Core.state.activeSpec then
        return true, "idle"
    end

    local parsed = Core.ParseHotkey(db.hotkey)
    if not parsed then
        return true, "unbound"
    end

    -- Bind the single base hotkey to Normal branch.
    local normalList = (Core.state.macros and Core.state.macros.normal) or {}
    if #normalList > 0 then
        SetOverrideBindingClick(keyOwner, false, parsed.raw, Secure.buttons.normal:GetName(), "LeftButton")
    end

    -- If the hotkey is a bare key (e.g. R, F, Q, BUTTON4), automatically bind its 3 situational
    -- modifier branches (Shift / Ctrl / Alt) whenever those branches have learned spells.
    if Core.ModBranchesEnabled(parsed) then
        local modMap = {
            shift = "SHIFT-" .. parsed.baseKey,
            ctrl  = "CTRL-" .. parsed.baseKey,
            alt   = "ALT-" .. parsed.baseKey,
        }
        for branch, bindKey in pairs(modMap) do
            local list = (Core.state.macros and Core.state.macros[branch]) or {}
            if #list > 0 then
                SetOverrideBindingClick(keyOwner, false, bindKey, Secure.buttons[branch]:GetName(), "LeftButton")
            end
        end
        Secure.boundModBranches = true
    end

    -- 两条链的切换键
    Secure.boundSwitchKey = nil
    if Core.HasAltChain() and Secure.switchButton then
        local sk = Core.GetSwitchKey()
        if sk and sk.raw ~= parsed.raw then
            SetOverrideBindingClick(keyOwner, false, sk.raw, Secure.switchButton:GetName(), "LeftButton")
            Secure.boundSwitchKey = sk.raw
        end
    end

    Secure.boundKey = parsed.raw
    return true, "bound"
end

-- 链页签条的位置和显示规则（只能脱战时改）
--   left, top : 提示条左上角的屏幕坐标；mode : "show" / "combat" / "hide"
function Secure.PlaceChainBar(left, top, mode, widths)
    local bar = Secure.chainBar
    if not bar or InCombatLockdown() then return false end
    if type(left) == "number" and type(top) == "number" then
        bar:ClearAllPoints()
        bar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, top + 3)
    end
    local n = Core.ChainCount()
    local total = 0
    for i, tab in ipairs(Secure.chainTabs) do
        if i <= n then
            local w = (type(widths) == "table" and widths[i]) or 48
            tab:SetWidth(w)
            tab:Show()
            total = total + w + (i > 1 and 3 or 0)
        else
            tab:Hide()
        end
    end
    bar:SetWidth(math.max(10, total))
    if mode == bar.mfMode then return true end
    bar.mfMode = mode
    if type(UnregisterStateDriver) == "function" then UnregisterStateDriver(bar, "visibility") end
    if mode == "show" then
        bar:Show()
    elseif mode == "combat" and type(RegisterStateDriver) == "function" then
        RegisterStateDriver(bar, "visibility", "[combat][harm,nodead] show; hide")
    else
        bar:Hide()
    end
    return true
end
