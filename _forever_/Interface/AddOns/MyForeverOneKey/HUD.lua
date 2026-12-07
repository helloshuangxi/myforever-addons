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
local Advisor = NS.Advisor
local S = _G.MyForeverStyle

-- 提示条（0.3 界面）：
--   [ 大图标（右上角是按键）]  技能名
--                              下两招的小图标
--   ─ 一行说明：这一场怎么打 / 该换哪个分支 / 圣印断了 ─
-- 只用游戏字体里一定有的字符（不用 › ✓ ⇄ 之类，客户端字体会显示成方框）。

local HUD = {}
NS.HUD = HUD

local PAD = 8
local ICON = 46
local QUEUE = 20
local WIDTH = 232
local BODY_H = ICON + PAD * 2          -- 62
local NOTE_H = 18

local TONE = {
    accent  = { 0.486, 0.576, 1.000 },
    warning = { 0.949, 0.702, 0.361 },
    danger  = { 1.000, 0.392, 0.392 },
    info    = { 0.486, 0.576, 1.000 },
    success = { 0.310, 0.827, 0.604 },
    muted   = { 0.451, 0.486, 0.620 },
}
local BRANCH_TONE = { normal = "accent", shift = "warning", ctrl = "danger", alt = "info" }
local BRANCH_NAME = { shift = "Shift", ctrl = "Ctrl", alt = "Alt" }
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local frame
local previewing = false

-- 提示条改成左上角定位：说明行出现时往下长，上方的链页签不用跟着动
local function anchorTopLeft(f)
    if not (f.GetLeft and f.GetTop) then return end
    local l, t = f:GetLeft(), f:GetTop()
    if type(l) == "number" and type(t) == "number" then
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", math.floor(l + 0.5), math.floor(t + 0.5))
    end
end

local function applyPosition(f)
    local db = Core.EnsureDB()
    local p = db.hudPoint or Core.DEFAULTS.hudPoint
    f:ClearAllPoints()
    f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    anchorTopLeft(f)
end

local function savePosition(f)
    local point, _, relPoint, x, y = f:GetPoint(1)
    if type(point) == "string" and type(x) == "number" and type(y) == "number" then
        local db = Core.EnsureDB()
        db.hudPoint = { point, relPoint or point, math.floor(x + 0.5), math.floor(y + 0.5) }
    end
end

local function resetPosition()
    local db = Core.EnsureDB()
    db.hudPoint = { "CENTER", "CENTER", 0, -115 }
    if frame then applyPosition(frame); savePosition(frame) end
    HUD.Refresh()
end
HUD.ResetPosition = resetPosition

-- 脱战且没锁定时可以直接拖；战斗中永远点穿
local function shouldAllowMouse()
    if Core.InCombat() then return false end
    local db = Core.EnsureDB()
    if previewing then return true end
    if S and S.layout and S.layout.active then return true end
    if db.hudMode == "always" and not db.hudLocked then return true end
    return false
end

local function updateMouseInteractive()
    if not frame then return end
    local allow = shouldAllowMouse()
    frame:EnableMouse(allow)
    frame:SetMovable(true)
    if allow then frame:RegisterForDrag("LeftButton") else frame:RegisterForDrag() end
end

local function outlineFont(fs, size)
    if not fs then return end
    local face = fs.GetFont and fs:GetFont()
    if type(face) == "string" and face ~= "" and fs.SetFont then
        fs:SetFont(face, size, "OUTLINE")
    end
end

-- 图标外面一圈细边，颜色表示状态
local function makeIconSlot(parent, size, withKey)
    local slot = CreateFrame("Frame", nil, parent)
    slot:SetSize(size, size)

    local edge = slot:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints(slot)
    edge:SetColorTexture(0.200, 0.239, 0.380, 1)
    slot.edge = edge

    local icon = slot:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1.5, -1.5)
    icon:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    slot.icon = icon

    if withKey then
        local okCd, cd = pcall(CreateFrame, "Cooldown", nil, slot, "CooldownFrameTemplate")
        if okCd and cd then
            cd:SetPoint("TOPLEFT", 1.5, -1.5)
            cd:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
            if cd.SetDrawEdge then cd:SetDrawEdge(false) end
            if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
            slot.cooldown = cd
        end
        -- 按键写在图标右上角，和动作条一样
        local holder = CreateFrame("Frame", nil, slot)
        holder:SetAllPoints(slot)
        if holder.SetFrameLevel and slot.GetFrameLevel then holder:SetFrameLevel(slot:GetFrameLevel() + 3) end
        local key = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        outlineFont(key, 12)
        key:SetPoint("TOPRIGHT", slot, "TOPRIGHT", -3, -3)
        key:SetJustifyH("RIGHT")
        if key.SetTextColor then key:SetTextColor(0.957, 0.918, 0.816) end
        slot.keyText = key
    end
    return slot
end

local function setEdge(slot, tone, alpha)
    local c = TONE[tone] or TONE.accent
    slot.edge:SetColorTexture(c[1], c[2], c[3], alpha or 1)
end

local function setCooldown(cd, spellID)
    if not cd then return end
    local st, dur, en = Core.GetSpellCooldown(spellID)
    if en and st > 0 and dur > 0 then
        if type(CooldownFrame_Set) == "function" then
            CooldownFrame_Set(cd, st, dur, true)
        elseif cd.SetCooldown then
            cd:SetCooldown(st, dur)
        end
    elseif cd.Clear then
        cd:Clear()
    end
end

local function ensureFrame()
    if frame then return frame end
    if type(CreateFrame) ~= "function" or not UIParent then return nil end

    frame = CreateFrame("Frame", "MyForeverOneKeyHUD", UIParent)
    applyLayer(frame)
    frame:SetClampedToScreen(true)
    frame:SetSize(WIDTH, BODY_H)
    applyPosition(frame)
    if S and S.Panel then S.Panel(frame, "hud") end

    -- 左侧一条细色带：当前分支 / 提示的颜色
    local stripe = frame:CreateTexture(nil, "ARTWORK")
    stripe:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -10)
    stripe:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 10)
    stripe:SetWidth(2)
    stripe:SetColorTexture(TONE.accent[1], TONE.accent[2], TONE.accent[3], 0.9)
    frame.stripe = stripe

    local main = makeIconSlot(frame, ICON, true)
    main:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 2, -PAD)
    frame.mainSlot = main

    local name = (S and S.Text and S.Text(frame, "title", WIDTH - ICON - PAD * 3 - 6, ""))
        or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    name:SetPoint("TOPLEFT", main, "TOPRIGHT", 10, -2)
    if name.SetWordWrap then name:SetWordWrap(false) end
    frame.spellText = name

    -- 状态小字：跟在技能名下面（例如「按住 Shift」「冷却中」）
    local state = (S and S.Text and S.Text(frame, "caption", 80, ""))
        or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    state:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -PAD - 2, -(PAD + ICON) - 1)
    state:SetJustifyH("RIGHT")
    frame.stateText = state

    -- 右上角：当前是哪条链（只有两条链时显示）
    local tag = CreateFrame("Frame", nil, frame)
    tag:SetSize(36, 16)
    tag:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD - 2, -PAD + 1)
    if S and S.Round then S.Round(tag, "accentSoft", 1, 8) end
    local tagText = (S and S.Text and S.Text(tag, "caption", nil, ""))
        or tag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tagText:SetPoint("CENTER", tag, "CENTER", 0, 0)
    tagText:SetJustifyH("CENTER")
    tag.text = tagText
    tag:Hide()
    frame.chainTag = tag

    frame.queue = {}
    for i = 1, 2 do
        local q = makeIconSlot(frame, QUEUE, false)
        if i == 1 then
            q:SetPoint("BOTTOMLEFT", main, "BOTTOMRIGHT", 10, 1)
        else
            q:SetPoint("LEFT", frame.queue[i - 1], "RIGHT", 4, 0)
        end
        frame.queue[i] = q
    end
    local queueLabel = (S and S.Text and S.Text(frame, "caption", 110, ""))
        or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    queueLabel:SetPoint("LEFT", frame.queue[2], "RIGHT", 6, 0)
    if queueLabel.SetWordWrap then queueLabel:SetWordWrap(false) end
    frame.queueLabel = queueLabel

    -- 底部一行说明（有内容时才把面板拉高）
    local rule = frame:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 2, -BODY_H + 2)
    rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -BODY_H + 2)
    rule:SetHeight(1)
    rule:SetColorTexture(0.200, 0.239, 0.380, 0.6)
    frame.noteRule = rule

    local dot = frame:CreateTexture(nil, "ARTWORK")
    dot:SetSize(5, 5)
    dot:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + 3, -BODY_H - 6)
    dot:SetColorTexture(TONE.accent[1], TONE.accent[2], TONE.accent[3], 1)
    frame.noteDot = dot

    local note = (S and S.Text and S.Text(frame, "caption", WIDTH - PAD * 2 - 12, ""))
        or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("LEFT", dot, "RIGHT", 6, 0)
    if note.SetWordWrap then note:SetWordWrap(false) end
    frame.noteText = note

    frame:SetScript("OnDragStart", function(self)
        if not shouldAllowMouse() then return end
        if S and S.BeginDrag then S.BeginDrag(self) end
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if S and S.SnapToGrid then S.SnapToGrid(self) end
        anchorTopLeft(self)
        savePosition(self)
        HUD.Refresh()
    end)

    if S and S.RegisterLayout then
        S.RegisterLayout(frame, "一键输出图标", { save = savePosition, reset = resetPosition })
    end

    frame:Hide()
    return frame
end

-- 底部一行说明：优先级 预览提示 > 换分支建议 > 方案说明
local function pickNote(advice, activeBranch)
    if previewing then
        return "拖动调整位置，再次输入 /ok test 结束", "accent"
    end
    if advice.branch ~= "normal" and advice.spell then
        local key = advice.keyLabel or ""
        if activeBranch == advice.branch then
            return "已按住 " .. (BRANCH_NAME[advice.branch] or "") .. "：" .. (advice.reason or ""), "success"
        end
        return "建议 " .. key .. "：" .. (advice.reason or ""), advice.tone or "warning"
    end
    if advice.notice and advice.notice.text then
        return advice.notice.text, advice.notice.tone or "info"
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- 链页签（提示条上方的「输出 | 回蓝」）：按钮本身是安全按钮（Secure.lua 建的），
-- 这里只负责外观；位置和显示规则只在脱战时改。
-- ---------------------------------------------------------------------------
local function styleTabs()
    local tabs = NS.Secure and NS.Secure.chainTabs
    if not tabs or tabs.styled then return tabs end
    for i, tab in ipairs(tabs) do
        if S and S.Round then S.Round(tab, "surface", 0.92, 6) end
        local text = (S and S.Text and S.Text(tab, "caption", nil, ""))
            or tab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("CENTER", tab, "CENTER", 0, 0)
        text:SetJustifyH("CENTER")
        tab.mfText = text
        tab:HookScript("OnEnter", function(self)
            self.mfHover = true
            HUD.StyleTabs()
            if GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                local info = Core.ChainInfo(i)
                local which = info and info.plan
                GameTooltip:SetText((Core.ChainName(i) or "") .. "链", 1, 1, 1)
                if which and which.label then GameTooltip:AddLine(which.label, 0.8, 0.8, 0.8, true) end
                local sk = Core.GetSwitchKey()
                GameTooltip:AddLine("点这里切换" .. (sk and ("，或按 " .. sk.display) or "") .. "；切了就一直用这条", 0.5, 0.7, 1, true)
                GameTooltip:AddLine("右键：交还插件按情况自动选", 0.5, 0.7, 1, true)
                GameTooltip:Show()
            end
        end)
        tab:HookScript("OnLeave", function(self)
            self.mfHover = false
            HUD.StyleTabs()
            if GameTooltip then GameTooltip:Hide() end
        end)
    end
    tabs.styled = true
    return tabs
end

-- 外观（战斗中也能改）：选中的那条填满主色，另一条是暗底
function HUD.StyleTabs()
    local tabs = styleTabs()
    if not tabs then return nil end
    local widths = {}
    local n = Core.ChainCount()
    for i, tab in ipairs(tabs) do
        if i > n then break end
        local name = Core.ChainName(i) or ""
        tab.mfText:SetText(name)
        local on = (Core.state.chain or 1) == i
        local fill = on and (i == 1 and "accent" or "warning") or (tab.mfHover and "hover" or "surface")
        if S and S.Round then S.Round(tab, fill, on and 1 or 0.92) end
        if S and S.SetType then S.SetType(tab.mfText, "caption", on and "onAccent" or "muted") end
        local w = tab.mfText.GetStringWidth and tab.mfText:GetStringWidth()
        widths[i] = math.max(n > 3 and 40 or 44, math.floor((type(w) == "number" and w or 24) + (n > 3 and 16 or 22)))
    end
    return widths
end

-- 位置和显示规则（脱战时）。mode："show" / "combat" / "hide"
local function placeTabs(mode)
    local Secure = NS.Secure
    if not (Secure and Secure.PlaceChainBar) then return end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
    local hasTabs = Core.HasAltChain() and Core.EnsureDB().dualChain ~= false
    if not hasTabs then mode = "hide" end
    local widths = (mode ~= "hide") and HUD.StyleTabs() or nil
    local l, t
    if frame and frame.GetLeft then l, t = frame:GetLeft(), frame:GetTop() end
    if type(l) ~= "number" then
        local p = Core.EnsureDB().hudPoint
        if p and p[1] == "TOPLEFT" and p[2] == "BOTTOMLEFT" then l, t = p[3], p[4] end
    end
    Secure.PlaceChainBar(l, t, mode, widths)
end

function HUD.Refresh(metricsOverride, heldBranchOverride)
    local db = Core.EnsureDB()
    if not db.enabled and not previewing then
        if frame then frame:Hide() end
        placeTabs("hide")
        return
    end

    local advice = Advisor.Evaluate(metricsOverride, heldBranchOverride)
    local m = advice.metrics
    local nc = advice.nextCast

    local layoutActive = S and S.layout and S.layout.active
    local shouldShow = previewing or layoutActive or db.hudMode == "always"
        or (db.hudMode == "combat" and (Core.InCombat() or m.hasHostileTarget or advice.branch ~= "normal"))
    if db.hudMode == "off" and not previewing and not layoutActive then shouldShow = false end
    if not shouldShow then
        if frame then frame:Hide() end
        -- 「战斗中显示」：页签交给状态驱动，进战斗或选中敌人时自己出来
        placeTabs((db.hudMode == "combat") and "combat" or "hide")
        return
    end

    local f = ensureFrame()
    if not f then return end

    local activeBranch = nc and nc.branch or "normal"
    local tone = BRANCH_TONE[activeBranch] or "accent"

    -- 主图标
    local spell = nc and nc.spell
    local keyText = (nc and nc.keyLabel) or Core.FormatBranchKey(db.hotkey, activeBranch)
    f.mainSlot.keyText:SetText(keyText ~= "未设快捷键" and keyText or "")
    if spell then
        f.mainSlot.icon:SetTexture(spell.icon or QUESTION)
        f.spellText:SetText(spell.spell)
        setCooldown(f.mainSlot.cooldown, spell.spellID)
        if f.mainSlot.icon.SetDesaturated then
            f.mainSlot.icon:SetDesaturated(nc.mode == "priority" and nc.ready == false)
        end
    else
        f.mainSlot.icon:SetTexture(QUESTION)
        f.spellText:SetText(db.hotkey == "" and "还没设快捷键" or "暂无可用技能")
        if f.mainSlot.cooldown and f.mainSlot.cooldown.Clear then f.mainSlot.cooldown:Clear() end
        if f.mainSlot.icon.SetDesaturated then f.mainSlot.icon:SetDesaturated(true) end
    end
    setEdge(f.mainSlot, tone, 1)
    local c = TONE[tone] or TONE.accent
    f.stripe:SetColorTexture(c[1], c[2], c[3], 0.9)

    -- 右上角状态小字
    if activeBranch ~= "normal" then
        f.stateText:SetText("按住 " .. (BRANCH_NAME[activeBranch] or ""))
        if S and S.SetType then S.SetType(f.stateText, "caption", tone) end
    elseif nc and nc.mode == "steps" and nc.total and nc.total > 1 then
        f.stateText:SetText(string.format("%d / %d", nc.stepIndex or 1, nc.total))
        if S and S.SetType then S.SetType(f.stateText, "caption", "muted") end
    else
        f.stateText:SetText("")
    end

    -- 当前链：上方页签负责显示；第二条时边框变黄
    if Core.HasAltChain() and activeBranch == "normal" and (Core.state.chain or 1) ~= 1 then
        setEdge(f.mainSlot, "warning", 1)
        f.stripe:SetColorTexture(TONE.warning[1], TONE.warning[2], TONE.warning[3], 0.9)
    end
    f.chainTag:Hide()

    -- 后两招
    local q = (nc and nc.queue) or {}
    local shown = 0
    for i = 1, 2 do
        local entry = q[i + 1]
        local slot = f.queue[i]
        if entry then
            slot.icon:SetTexture(entry.icon or QUESTION)
            setEdge(slot, "muted", 0.7)
            slot:Show()
            shown = shown + 1
        else
            slot:Hide()
        end
    end
    if shown > 0 and (f.stateText:GetText() or "") == "" then
        f.queueLabel:SetText(q[2] and q[2].spell or "")
        f.queueLabel:ClearAllPoints()
        f.queueLabel:SetPoint("LEFT", f.queue[shown], "RIGHT", 6, 0)
        f.queueLabel:Show()
    else
        f.queueLabel:SetText("")
        f.queueLabel:Hide()
    end

    -- 底部说明
    local text, noteTone = pickNote(advice, activeBranch)
    if text then
        f.noteText:SetText(text)
        if S and S.SetType then S.SetType(f.noteText, "caption", noteTone == "info" and "secondary" or noteTone) end
        local nc2 = TONE[noteTone] or TONE.accent
        f.noteDot:SetColorTexture(nc2[1], nc2[2], nc2[3], 1)
        f.noteText:Show(); f.noteDot:Show(); f.noteRule:Show()
        f:SetHeight(BODY_H + NOTE_H)
        if noteTone == "danger" or noteTone == "warning" then
            setEdge(f.mainSlot, noteTone, 1)
            f.stripe:SetColorTexture(nc2[1], nc2[2], nc2[3], 0.9)
        end
    else
        f.noteText:SetText("")
        f.noteText:Hide(); f.noteDot:Hide(); f.noteRule:Hide()
        f:SetHeight(BODY_H)
    end

    updateMouseInteractive()
    f:Show()
    placeTabs((previewing or layoutActive or db.hudMode == "always") and "show" or "combat")
    HUD.StyleTabs()
end

function HUD.SetPreview(active)
    previewing = active == true
    HUD.Refresh()
end

function HUD.IsPreviewing()
    return previewing
end
