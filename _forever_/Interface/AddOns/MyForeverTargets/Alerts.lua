local _, NS = ...
-- Friendly tile combat & status alert animations:
-- 1. Low-health pulse (interior crimson double-beat heartbeat wash + bottom urgency bar; NO outline box)
-- 2. Targeted / OT alarm (crisp flashing scarlet border + 4 corner lock-on brackets; NO "OT" text badge, NO interior fill)
-- 3. Dispellable debuff cue (dispel-type-colored breathing glow + "魔/咒/病/毒/驱" badge)
-- 4. Helpful buff pre-expiry cue (flashes + clean borderless big icon gliding smoothly over final 3s;
--    works out-of-combat via public timers and in-combat via carried-over cache + player cast tracking
--    (requiring UNIT_SPELLCAST_SENT so passive procs never reset timers) + native AuraContainer fallback;
--    cancels immediately if re-applied)
--
-- All overlays live on unprotected, click-through (EnableMouse(false)) child
-- frames under row.labels so they animate smoothly in combat without tainting
-- secure unit buttons or blocking clicks/hover casting.
-- Secret values (Forever 1.60.1 / Interface 16001) fail closed with zero errors.
local Alerts = {
    rows = {},
    phase = 0,
    animAccum = 0,
    activeCount = 0,
    previewUntil = 0,
    previewStartedAt = 0,
    logEnabled = false,
    logAccum = 0,
    diag = {},
    activeBuffCache = {},
    pendingCasts = {},
    learnedByName = {},
}
NS.Alerts = Alerts

local WHITE = "Interface\\Buttons\\WHITE8X8"
local BACKDROP = {
    bgFile = WHITE,
    edgeFile = WHITE,
    edgeSize = 1,
    insets = { left = 0, right = 0, top = 0, bottom = 0 },
}

local BUFF_WARN_WINDOW = 3.0
local PREVIEW_DURATION = 12.0
local MAX_SECRET_BUFF_SLOTS = 6
local MAX_ANIM_DELTA = 0.1 -- clamp huge frame stalls; animate every frame when active, zero work when idle

-- Exclude passive hunter/gatherer tracking spells (aligned with Auras.lua).
local TRACKING_SPELL_IDS = {
    [2580] = true,
    [2383] = true,
    [43308] = true,
}

-- Starter durations for common Classic/Forever finite player buffs (rank-independent by name).
-- Any exact duration observed out of combat via C_UnitAuras automatically overrides these
-- and is persisted in NS.DB.learnedBuffs so talents/Forever modifications stay accurate.
local PALADIN_SEAL_NAMES = {
    ["命令圣印"] = true, ["正义圣印"] = true, ["光明圣印"] = true, ["智慧圣印"] = true,
    ["公正圣印"] = true, ["十字军圣印"] = true, ["殉难圣印"] = true, ["鲜血圣印"] = true,
    ["复仇圣印"] = true,
    ["Seal of Command"] = true, ["Seal of Righteousness"] = true, ["Seal of Light"] = true,
    ["Seal of Wisdom"] = true, ["Seal of Justice"] = true, ["Seal of the Crusader"] = true,
}
local SEED_BUFF_BY_NAME = {
    -- Paladin
    ["命令圣印"] = { dur = 30, selfOnly = true, seal = true },
    ["正义圣印"] = { dur = 30, selfOnly = true, seal = true },
    ["光明圣印"] = { dur = 30, selfOnly = true, seal = true },
    ["智慧圣印"] = { dur = 30, selfOnly = true, seal = true },
    ["公正圣印"] = { dur = 30, selfOnly = true, seal = true },
    ["十字军圣印"] = { dur = 30, selfOnly = true, seal = true },
    ["殉难圣印"] = { dur = 30, selfOnly = true, seal = true },
    ["鲜血圣印"] = { dur = 30, selfOnly = true, seal = true },
    ["复仇圣印"] = { dur = 30, selfOnly = true, seal = true },
    ["神圣之盾"] = { dur = 10, selfOnly = true },
    ["圣盾术"] = { dur = 12, selfOnly = true },
    ["圣佑术"] = { dur = 8, selfOnly = true },
    ["复仇之怒"] = { dur = 20, selfOnly = true },
    ["保护祝福"] = { dur = 10 },
    ["自由祝福"] = { dur = 10 },
    ["牺牲祝福"] = { dur = 30 },
    ["圣光道标"] = { dur = 60 },
    -- Priest
    ["恢复"] = { dur = 15 },
    ["真言术：盾"] = { dur = 30 },
    ["渐隐术"] = { dur = 10, selfOnly = true },
    ["能量灌注"] = { dur = 15 },
    ["愈合祷言"] = { dur = 30 },
    -- Druid
    ["回春术"] = { dur = 12 },
    ["愈合"] = { dur = 21 },
    ["生命绽放"] = { dur = 7 },
    ["树皮术"] = { dur = 12, selfOnly = true },
    ["激活"] = { dur = 20 },
    ["猛虎之怒"] = { dur = 6, selfOnly = true },
    -- Shaman
    ["闪电之盾"] = { dur = 600, selfOnly = true },
    ["水之护盾"] = { dur = 600, selfOnly = true },
    ["大地之盾"] = { dur = 600 },
    ["激流"] = { dur = 15 },
    -- Mage
    ["寒冰护体"] = { dur = 60, selfOnly = true },
    ["法力护盾"] = { dur = 60, selfOnly = true },
    ["寒冰屏障"] = { dur = 10, selfOnly = true },
    ["奥术强化"] = { dur = 15, selfOnly = true },
    ["冰冷血脉"] = { dur = 20, selfOnly = true },
    -- Warrior
    ["战斗怒吼"] = { dur = 120, selfOnly = true },
    ["命令怒吼"] = { dur = 120, selfOnly = true },
    ["盾牌格挡"] = { dur = 5, selfOnly = true },
    ["盾墙"] = { dur = 10, selfOnly = true },
    ["破釜沉舟"] = { dur = 20, selfOnly = true },
    ["狂暴之怒"] = { dur = 10, selfOnly = true },
    ["反击风暴"] = { dur = 15, selfOnly = true },
    ["鲁莽"] = { dur = 15, selfOnly = true },
    -- Rogue
    ["切割"] = { dur = 15, selfOnly = true },
    ["闪避"] = { dur = 15, selfOnly = true },
    ["疾跑"] = { dur = 15, selfOnly = true },
    ["剑刃乱舞"] = { dur = 15, selfOnly = true },
    ["冲动"] = { dur = 15, selfOnly = true },
    -- Hunter / Warlock
    ["急速射击"] = { dur = 15, selfOnly = true },
    ["威慑"] = { dur = 10, selfOnly = true },
    ["狂野怒火"] = { dur = 18, selfOnly = true },
    ["暗影防护结界"] = { dur = 30, selfOnly = true },
    -- English fallbacks
    ["Seal of Command"] = { dur = 30, selfOnly = true, seal = true },
    ["Seal of Righteousness"] = { dur = 30, selfOnly = true, seal = true },
    ["Renew"] = { dur = 15 },
    ["Power Word: Shield"] = { dur = 30 },
    ["Rejuvenation"] = { dur = 12 },
    ["Regrowth"] = { dur = 21 },
}

local DISPEL_STYLES = {
    Magic   = { label = "魔", name = "魔法", color = { 0.28, 0.74, 1.00 }, bg = { 0.06, 0.18, 0.34, 0.94 } },
    Curse   = { label = "咒", name = "诅咒", color = { 0.74, 0.38, 1.00 }, bg = { 0.20, 0.08, 0.32, 0.94 } },
    Disease = { label = "病", name = "疾病", color = { 0.88, 0.62, 0.24 }, bg = { 0.26, 0.16, 0.05, 0.94 } },
    Poison  = { label = "毒", name = "中毒", color = { 0.26, 0.92, 0.44 }, bg = { 0.06, 0.24, 0.11, 0.94 } },
    Unknown = { label = "驱", name = "可驱散", color = { 1.00, 0.84, 0.22 }, bg = { 0.26, 0.20, 0.04, 0.94 } },
}

local COLOR_LOW_HP_CRIT = { 0.96, 0.10, 0.16 }
local COLOR_LOW_HP_WARN = { 0.92, 0.22, 0.20 }
local COLOR_OT          = { 1.00, 0.14, 0.10 }
local COLOR_OT_CORNER   = { 1.00, 0.42, 0.24 }
local COLOR_OT_WARN     = { 1.00, 0.58, 0.12 }
local COLOR_BUFF_FADE   = { 0.36, 0.92, 0.96 }
local DEFAULT_BUFF_ICON = "Interface\\Icons\\Spell_Holy_WordFortitude"

-- Double-beat heartbeat wave in [0, 1]: lub-dub ... pause (distinct from strobe).
local function heartbeatWave(t)
    local c = t % 1
    if c < 0.16 then
        return math.sin((c / 0.16) * math.pi)
    elseif c >= 0.22 and c < 0.38 then
        return 0.72 * math.sin(((c - 0.22) / 0.16) * math.pi)
    end
    return 0
end

-- Continuous C-infinity cosine ease-out curve over the final 3 seconds:
-- holds bright & prominent at the start of the 3s window and glides smoothly
-- to 0 right as the buff expires with zero piecewise corners.
local function buffSmoothFade(remaining, dur)
    if remaining <= 0 or dur <= 0 then return 0 end
    local progress = math.max(0, math.min(1, 1 - remaining / dur))
    return math.cos(progress * math.pi * 0.5)
end

-- Native C++ Linear curve matching buffVisibilityFactor for secret combat durations.
local buffWarnCurve, buffWarnCurveTried
local function getBuffWarnCurve()
    if buffWarnCurveTried then return buffWarnCurve end
    buffWarnCurveTried = true
    local factory = C_CurveUtil and C_CurveUtil.CreateCurve
    if type(factory) ~= "function" then return nil end
    local ok, curve = pcall(function()
        local c = factory()
        if Enum and Enum.LuaCurveType and Enum.LuaCurveType.Linear and type(c.SetType) == "function" then
            c:SetType(Enum.LuaCurveType.Linear)
        end
        c:AddPoint(0.00, 0.00)
        c:AddPoint(0.15, 0.28)
        c:AddPoint(0.90, 0.85)
        c:AddPoint(BUFF_WARN_WINDOW - 0.04, 1.00)
        c:AddPoint(BUFF_WARN_WINDOW + 0.02, 0.00)
        c:AddPoint(99999, 0.00)
        return c
    end)
    if ok and curve then buffWarnCurve = curve end
    return buffWarnCurve
end

local function createSecretBuffSlot(layer)
    local slot = CreateFrame("Frame", nil, layer)
    slot:SetAllPoints(layer)
    slot:EnableMouse(false)

    local pulse = CreateFrame("Frame", nil, slot)
    pulse:SetAllPoints(slot)
    pulse:EnableMouse(false)

    local wash = pulse:CreateTexture(nil, "BACKGROUND")
    wash:SetTexture(WHITE)
    wash:SetPoint("TOPLEFT", 3, -3)
    wash:SetPoint("BOTTOMRIGHT", -3, 3)
    if wash.SetBlendMode then wash:SetBlendMode("ADD") end
    wash:SetVertexColor(COLOR_BUFF_FADE[1], COLOR_BUFF_FADE[2], COLOR_BUFF_FADE[3], 0.16)

    local edges = {}
    for _, side in ipairs({ "top", "bottom", "left", "right" }) do
        local tex = pulse:CreateTexture(nil, "ARTWORK")
        tex:SetTexture(WHITE)
        tex:SetVertexColor(COLOR_BUFF_FADE[1], COLOR_BUFF_FADE[2], COLOR_BUFF_FADE[3], 0.92)
        edges[side] = tex
    end
    edges.top:SetPoint("TOPLEFT", 2, -2); edges.top:SetPoint("TOPRIGHT", -2, -2); edges.top:SetHeight(2)
    edges.bottom:SetPoint("BOTTOMLEFT", 2, 2); edges.bottom:SetPoint("BOTTOMRIGHT", -2, 2); edges.bottom:SetHeight(2)
    edges.left:SetPoint("TOPLEFT", 2, -4); edges.left:SetPoint("BOTTOMLEFT", 2, 4); edges.left:SetWidth(2)
    edges.right:SetPoint("TOPRIGHT", -2, -4); edges.right:SetPoint("BOTTOMRIGHT", -2, 4); edges.right:SetWidth(2)

    local iconWrap = CreateFrame("Frame", nil, pulse)
    iconWrap:SetSize(68, 68)
    iconWrap:SetPoint("CENTER", 0, 0)
    iconWrap:SetFrameLevel(layer:GetFrameLevel() + 20)
    iconWrap:EnableMouse(false)

    local icon = iconWrap:CreateTexture(nil, "OVERLAY")
    icon:SetAllPoints(iconWrap)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    slot.pulse = pulse
    slot.iconWrap = iconWrap
    slot.icon = icon
    slot:SetAlpha(0)
    slot:Hide()
    return slot
end

local function ensureSecretBuffSlots(layer)
    if layer.secretBuffSlots then return layer.secretBuffSlots end
    local slots = {}
    for i = 1, MAX_SECRET_BUFF_SLOTS do
        slots[i] = createSecretBuffSlot(layer)
    end
    layer.secretBuffSlots = slots
    return slots
end

local function hideSecretBuffSlots(layer)
    local slots = layer and layer.secretBuffSlots
    if not slots then return end
    for i = 1, #slots do
        slots[i].durationObj = nil
        slots[i]:SetAlpha(0)
        slots[i]:Hide()
    end
end

-- Native Forever 1.60.1 CustomAuraContainer combat overlays:
-- When C_Secrets.ShouldAurasBeSecret() is active (combat/instances), Blizzard denies
-- RequiresUnitAuraAccess to addon Lua C_UnitAuras.* calls. Only AuraContainer
-- (CustomAuraContainerTemplate) retains native UnitAuraAccess in combat.
local nativeBuffFormatter, nativeBuffColorCurve, nativeFormattersTried
local function getNativeBuffTimerOptions()
    if nativeFormattersTried then return nativeBuffFormatter, nativeBuffColorCurve end
    nativeFormattersTried = true
    local makeFmt = C_StringUtil and C_StringUtil.CreateNumericRuleFormatter
    local makeCurve = C_CurveUtil and C_CurveUtil.CreateColorCurve
    if type(makeFmt) == "function" then
        local ok, fmt = pcall(function()
            local f = makeFmt()
            local roundDown = Enum and Enum.NumericRuleFormatRounding and Enum.NumericRuleFormatRounding.Down or 0
            f:SetBreakpoints({
                { threshold = BUFF_WARN_WINDOW + 0.01, format = "" },
                { threshold = 0, step = 0.1, rounding = roundDown, format = "%.1f" },
            })
            return f
        end)
        if ok and fmt then nativeBuffFormatter = fmt end
    end
    if type(makeCurve) == "function" and type(CreateColor) == "function" then
        local ok, curve = pcall(function()
            local c = makeCurve()
            if Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step and type(c.SetType) == "function" then
                c:SetType(Enum.LuaCurveType.Step)
            end
            c:AddPoint(0, CreateColor(1, 1, 1, 0))
            c:AddPoint(0.05, CreateColor(1, 0.90, 0.30, 1))
            c:AddPoint(BUFF_WARN_WINDOW + 0.01, CreateColor(1, 1, 1, 0))
            return c
        end)
        if ok and curve then nativeBuffColorCurve = curve end
    end
    return nativeBuffFormatter, nativeBuffColorCurve
end

local function passthroughRegion(frame)
    if not frame then return end
    if type(frame.EnableMouse) == "function" then frame:EnableMouse(false) end
    if type(frame.SetMouseClickEnabled) == "function" then frame:SetMouseClickEnabled(false) end
    if type(frame.SetMouseMotionEnabled) == "function" then frame:SetMouseMotionEnabled(false) end
end

local function addBounceAlphaAnim(animGroup, target, fromAlpha, toAlpha, duration)
    if not animGroup or not target or type(animGroup.CreateAnimation) ~= "function" then return end
    local anim = animGroup:CreateAnimation("Alpha")
    anim:SetTarget(target)
    anim:SetFromAlpha(fromAlpha)
    anim:SetToAlpha(toAlpha)
    anim:SetDuration(duration)
end

local function createNativeCombatContainers(layer)
    if NS.InCombat() then return end
    if type(AuraContainerSortMethod) ~= "table" or type(AuraContainerSortDirection) ~= "table" then return end

    -- Container 1: Native combat expiring player buff (HELPFUL|PLAYER, soonest first, finite only)
    local okBuff, buffContainer = pcall(function()
        local c = CreateFrame("AuraContainer", nil, layer, "CustomAuraContainerTemplate")
        if not c or type(c.AddAuraSlot) ~= "function" then return nil end
        if type(c.SetEnabled) == "function" then c:SetEnabled(false) end
        c:SetAllPoints(layer)
        passthroughRegion(c)
        c:SetAlpha(0)
        c:Hide()
        c:AddAuraSlot("expiringBuff", "HELPFUL|PLAYER", {
            sortMethod = AuraContainerSortMethod.ExpirationOnly,
            sortDirection = AuraContainerSortDirection.Normal,
            candidateFilters = {
                excludeSpellIDs = TRACKING_SPELL_IDS,
                maxDuration = math.huge,
            },
            initializeFrame = function(button)
                button:SetAllPoints(c)
                passthroughRegion(button)

                local wash = button:CreateTexture(nil, "BACKGROUND")
                wash:SetTexture(WHITE)
                wash:SetPoint("TOPLEFT", 3, -3)
                wash:SetPoint("BOTTOMRIGHT", -3, 3)
                if wash.SetBlendMode then wash:SetBlendMode("ADD") end
                wash:SetVertexColor(COLOR_BUFF_FADE[1], COLOR_BUFF_FADE[2], COLOR_BUFF_FADE[3], 0.18)
                wash:Hide()

                local edges = {}
                for _, side in ipairs({ "top", "bottom", "left", "right" }) do
                    local tex = button:CreateTexture(nil, "ARTWORK")
                    tex:SetTexture(WHITE)
                    tex:SetVertexColor(COLOR_BUFF_FADE[1], COLOR_BUFF_FADE[2], COLOR_BUFF_FADE[3], 0.95)
                    tex:Hide()
                    edges[side] = tex
                end
                edges.top:SetPoint("TOPLEFT", 2, -2); edges.top:SetPoint("TOPRIGHT", -2, -2); edges.top:SetHeight(2)
                edges.bottom:SetPoint("BOTTOMLEFT", 2, 2); edges.bottom:SetPoint("BOTTOMRIGHT", -2, 2); edges.bottom:SetHeight(2)
                edges.left:SetPoint("TOPLEFT", 2, -4); edges.left:SetPoint("BOTTOMLEFT", 2, 4); edges.left:SetWidth(2)
                edges.right:SetPoint("TOPRIGHT", -2, -4); edges.right:SetPoint("BOTTOMRIGHT", -2, 4); edges.right:SetWidth(2)

                local icon = button:CreateTexture(nil, "OVERLAY")
                icon:SetSize(68, 68)
                icon:SetPoint("CENTER", 0, 0)
                icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                icon:Hide()

                if type(button.SetIcon) == "function" then
                    local okI, errI = pcall(button.SetIcon, button, icon)
                    Alerts.diag.setIcon = okI and "ok" or NS.Text(tostring(errI))
                else
                    Alerts.diag.setIcon = "missing"
                end

                -- Pandemic / refresh window: Blizzard automatically shows the clean borderless icon +
                -- cyan flashing border in combat, and hides immediately when refreshed or gone.
                if type(button.AddPandemicRegion) == "function" then
                    local okP, errP = pcall(function()
                        button:AddPandemicRegion(wash)
                        button:AddPandemicRegion(icon)
                        for _, edge in pairs(edges) do button:AddPandemicRegion(edge) end
                    end)
                    Alerts.diag.addPandemicRegion = okP and "ok" or NS.Text(tostring(errP))
                else
                    Alerts.diag.addPandemicRegion = "missing"
                end

                if type(button.AddPandemicActiveAnimation) == "function" and type(button.CreateAnimationGroup) == "function" then
                    local okA, errA = pcall(function()
                        local flashGroup = button:CreateAnimationGroup()
                        flashGroup:SetLooping("BOUNCE")
                        addBounceAlphaAnim(flashGroup, icon, 1.0, 0.55, 0.32)
                        addBounceAlphaAnim(flashGroup, wash, 0.22, 0.05, 0.32)
                        for _, edge in pairs(edges) do
                            addBounceAlphaAnim(flashGroup, edge, 0.95, 0.30, 0.32)
                        end
                        button:AddPandemicActiveAnimation(flashGroup)
                    end)
                    Alerts.diag.addPandemicAnim = okA and "ok" or NS.Text(tostring(errA))
                else
                    Alerts.diag.addPandemicAnim = "missing"
                end

                -- Final 3-second countdown fallback for ALL finite combat buffs (including
                -- non-pandemic shields/blessings): invisible above 3.01s, bright gold-cyan <= 3.0s.
                local timerText
                if type(button.SetDurationText) == "function" then
                    local fmt, curve = getNativeBuffTimerOptions()
                    if fmt and curve then
                        timerText = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                        local font = timerText:GetFont()
                        if font then timerText:SetFont(font, 15, "OUTLINE") end
                        timerText:SetPoint("CENTER", 0, -1)
                        local prop = Enum and Enum.DurationTextBindingProperty and Enum.DurationTextBindingProperty.RemainingDuration
                        local opts = { textFormatter = fmt }
                        if prop then
                            opts.textColor = { curve = curve, property = prop }
                        end
                        local okT, errT = pcall(button.SetDurationText, button, timerText, opts)
                        Alerts.diag.setDurationText = okT and "ok" or NS.Text(tostring(errT))
                    else
                        Alerts.diag.setDurationText = "no_fmt_or_curve:" .. tostring(fmt ~= nil) .. "/" .. tostring(curve ~= nil)
                    end
                else
                    Alerts.diag.setDurationText = "missing"
                end
                layer.nativeBuffButton = button
                layer.nativeBuffIcon = icon
                layer.nativeBuffTimer = timerText
            end,
        })
        return c
    end)
    if okBuff and buffContainer then
        layer.nativeBuffContainer = buffContainer
    elseif not okBuff then
        Alerts.lastNativeBuffError = NS.Text(tostring(buffContainer))
    end

    -- Container 2: Native combat dispellable debuff glow + badge (HARMFUL|RAID)
    local okDispel, dispelContainer = pcall(function()
        local c = CreateFrame("AuraContainer", nil, layer, "CustomAuraContainerTemplate")
        if not c or type(c.AddAuraSlot) ~= "function" then return nil end
        if type(c.SetEnabled) == "function" then c:SetEnabled(false) end
        c:SetAllPoints(layer)
        passthroughRegion(c)
        c:SetAlpha(0)
        c:Hide()
        c:AddAuraSlot("dispelAlert", "HARMFUL|RAID", {
            sortMethod = AuraContainerSortMethod.UnitFrameDebuff or AuraContainerSortMethod.Default,
            sortDirection = AuraContainerSortDirection.Normal,
            initializeFrame = function(button)
                button:SetAllPoints(c)
                passthroughRegion(button)

                local preserveStyle = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
                    and Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset
                local texOpts = {
                    style = preserveStyle,
                    showWhenHarmful = true,
                    showWhenHelpful = false,
                }

                local wash = button:CreateTexture(nil, "BACKGROUND")
                wash:SetTexture(WHITE)
                wash:SetPoint("TOPLEFT", 3, -3)
                wash:SetPoint("BOTTOMRIGHT", -3, 3)
                if wash.SetBlendMode then wash:SetBlendMode("ADD") end
                wash:SetAlpha(0.16)

                local edges = {}
                for _, side in ipairs({ "top", "bottom", "left", "right" }) do
                    local tex = button:CreateTexture(nil, "OVERLAY")
                    tex:SetTexture(WHITE)
                    edges[side] = tex
                end
                edges.top:SetPoint("TOPLEFT", 2, -2); edges.top:SetPoint("TOPRIGHT", -2, -2); edges.top:SetHeight(2)
                edges.bottom:SetPoint("BOTTOMLEFT", 2, 2); edges.bottom:SetPoint("BOTTOMRIGHT", -2, 2); edges.bottom:SetHeight(2)
                edges.left:SetPoint("TOPLEFT", 2, -4); edges.left:SetPoint("BOTTOMLEFT", 2, 4); edges.left:SetWidth(2)
                edges.right:SetPoint("TOPRIGHT", -2, -4); edges.right:SetPoint("BOTTOMRIGHT", -2, 4); edges.right:SetWidth(2)

                local pillBg = button:CreateTexture(nil, "ARTWORK")
                pillBg:SetTexture(WHITE)
                pillBg:SetSize(16, 11)
                pillBg:SetPoint("BOTTOMRIGHT", -3, 8)
                pillBg:SetVertexColor(0.06, 0.14, 0.24, 0.94)

                local pillText = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                local font = pillText:GetFont()
                if font then pillText:SetFont(font, 8, "OUTLINE") end
                pillText:SetPoint("CENTER", pillBg, "CENTER", 0, 0)
                pillText:SetTextColor(0.96, 0.98, 1.0, 1)

                if type(button.AddDispelTypeTexture) == "function" then
                    pcall(button.AddDispelTypeTexture, button, wash, texOpts)
                    for _, edge in pairs(edges) do
                        pcall(button.AddDispelTypeTexture, button, edge, texOpts)
                    end
                    pcall(button.AddDispelTypeTexture, button, pillBg, texOpts)
                end
                if type(button.SetDispelTypeText) == "function" then
                    pcall(button.SetDispelTypeText, button, pillText, {
                        showWhenHarmful = true,
                        showWhenHelpful = false,
                        customDispelTextMap = {
                            Magic = "魔",
                            Curse = "咒",
                            Disease = "病",
                            Poison = "毒",
                            None = "驱",
                        },
                    })
                end
                if type(button.AddAuraShownAnimation) == "function" and type(button.CreateAnimationGroup) == "function" then
                    local okDA, errDA = pcall(function()
                        local breath = button:CreateAnimationGroup()
                        breath:SetLooping("BOUNCE")
                        addBounceAlphaAnim(breath, wash, 0.22, 0.06, 0.55)
                        for _, edge in pairs(edges) do
                            addBounceAlphaAnim(breath, edge, 0.96, 0.36, 0.55)
                        end
                        button:AddAuraShownAnimation(breath)
                    end)
                    Alerts.diag.dispelAnim = okDA and "ok" or NS.Text(tostring(errDA))
                end
                layer.nativeDispelButton = button
            end,
        })
        return c
    end)
    if okDispel and dispelContainer then
        layer.nativeDispelContainer = dispelContainer
    elseif not okDispel then
        Alerts.lastNativeDispelError = NS.Text(tostring(dispelContainer))
    end
end

local function isAuraDataRestricted()
    if NS.InCombat() then return true end
    local fn = C_Secrets and C_Secrets.ShouldAurasBeSecret
    return type(fn) == "function" and NS.Read(fn) == true
end

-- Out-of-combat binding of native AuraContainers to a friendly tile's unit token.
-- Never calls SetUnit/SetEnabled during combat lockdown.
function Alerts.Bind(row, unit)
    if not row or row.side ~= "friendly" or not row.alertLayer then return end
    if NS.InCombat() then return end
    local layer = row.alertLayer
    local validUnit = NS.ValidToken(unit) and unit or nil
    if layer.nativeBoundUnit == validUnit then return end
    layer.nativeBoundUnit = validUnit
    for _, container in ipairs({ layer.nativeBuffContainer, layer.nativeDispelContainer }) do
        if container then
            if validUnit then
                local ok, err = pcall(function()
                    container:SetUnit(validUnit)
                    container:SetEnabled(true)
                    container:Show()
                end)
                if not ok then
                    Alerts.diag.lastBindError = NS.Text(tostring(err))
                    pcall(container.SetEnabled, container, false)
                    pcall(container.Hide, container)
                end
            else
                pcall(container.SetEnabled, container, false)
                pcall(container.Hide, container)
            end
        end
    end
end

local function syncNativeContainersVisibility(row, showBuff, showDispel)
    local layer = row and row.alertLayer
    if not layer then return end
    if layer.nativeBuffContainer then
        pcall(layer.nativeBuffContainer.SetAlpha, layer.nativeBuffContainer, showBuff and 1 or 0)
    end
    if layer.nativeDispelContainer then
        pcall(layer.nativeDispelContainer.SetAlpha, layer.nativeDispelContainer, showDispel and 1 or 0)
    end
end

local function nowTime()
    local t = NS.Read(GetTime)
    return NS.Number(t) and t or 0
end

local function isEnabled(key)
    if not NS.DB then return true end
    if NS.DB.alertsEnabled == false then return false end
    if key and NS.DB[key] == false then return false end
    return true
end

local function lowHealthThreshold()
    local value = NS.DB and NS.DB.lowHealthThreshold
    if value == 0.25 or value == 0.35 or value == 0.50 then return value end
    return 0.35
end

local function resolveSpellIcon(spellId)
    if not NS.Number(spellId) or spellId <= 0 then return nil end
    local tex = NS.Read(C_Spell and C_Spell.GetSpellTexture, spellId)
        or NS.Read(GetSpellTexture, spellId)
    if NS.Number(tex) or (type(tex) == "string" and tex ~= "") then return tex end
    return nil
end

local function makeLabel(parent, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local font = fs:GetFont()
    if font then fs:SetFont(font, size or 8, "OUTLINE") end
    fs:SetTextColor(r or 1, g or 1, b or 1, 1)
    return fs
end

local function makeBadge(parent, width, height, bgColor, borderColor, textColor, defaultText)
    local badge = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    badge:SetSize(width, height)
    badge:EnableMouse(false)
    badge:SetBackdrop(BACKDROP)
    badge:SetBackdropColor(unpack(bgColor))
    badge:SetBackdropBorderColor(unpack(borderColor))
    badge.label = makeLabel(badge, 8, unpack(textColor))
    badge.label:SetPoint("CENTER", 0, 0)
    badge.label:SetText(defaultText or "")
    badge:Hide()
    return badge
end

local function showEdges(edges, visible)
    for _, edge in pairs(edges) do
        if visible then edge:Show() else edge:Hide() end
    end
end

local function colorEdges(edges, r, g, b, a)
    for _, edge in pairs(edges) do
        edge:SetVertexColor(r, g, b, a)
    end
end

-- Attach unprotected animated alert visuals to a friendly tile.
function Alerts.Attach(row)
    if not row or row.side ~= "friendly" or row.alertLayer or not row.labels then return nil end

    local layer = CreateFrame("Frame", nil, row.labels)
    layer:SetAllPoints(row)
    layer:SetFrameLevel(row.labels:GetFrameLevel() + 2)
    layer:EnableMouse(false)

    -- 1. Translucent full-tile animated wash (additive pulse)
    local wash = layer:CreateTexture(nil, "BACKGROUND")
    wash:SetTexture(WHITE)
    wash:SetPoint("TOPLEFT", 3, -3)
    wash:SetPoint("BOTTOMRIGHT", -3, 3)
    if wash.SetBlendMode then wash:SetBlendMode("ADD") end
    wash:SetVertexColor(1, 0.2, 0.2, 0)
    wash:Hide()

    -- 2. Animated inner glow frame (inset 2px inside outer target/focus edges)
    local edges = {}
    for _, side in ipairs({ "top", "bottom", "left", "right" }) do
        local tex = layer:CreateTexture(nil, "OVERLAY")
        tex:SetTexture(WHITE)
        tex:Hide()
        edges[side] = tex
    end
    edges.top:SetPoint("TOPLEFT", 2, -2)
    edges.top:SetPoint("TOPRIGHT", -2, -2)
    edges.top:SetHeight(2)
    edges.bottom:SetPoint("BOTTOMLEFT", 2, 2)
    edges.bottom:SetPoint("BOTTOMRIGHT", -2, 2)
    edges.bottom:SetHeight(2)
    edges.left:SetPoint("TOPLEFT", 2, -4)
    edges.left:SetPoint("BOTTOMLEFT", 2, 4)
    edges.left:SetWidth(2)
    edges.right:SetPoint("TOPRIGHT", -2, -4)
    edges.right:SetPoint("BOTTOMRIGHT", -2, 4)
    edges.right:SetWidth(2)

    -- 3. Dedicated low-health urgency bar just above the power bar
    local hpStrip = layer:CreateTexture(nil, "OVERLAY")
    hpStrip:SetTexture(WHITE)
    hpStrip:SetPoint("BOTTOMLEFT", 3, 7)
    hpStrip:SetPoint("BOTTOMRIGHT", -3, 7)
    hpStrip:SetHeight(3)
    hpStrip:SetVertexColor(1, 0.16, 0.18, 0.9)
    hpStrip:Hide()

    -- 4. Targeted / OT tactical corner brackets (flashing red frame accents, NO text box)
    local threatCorners = {}
    local function addCornerSegment(point, x, y, w, h)
        local tex = layer:CreateTexture(nil, "OVERLAY")
        tex:SetTexture(WHITE)
        tex:SetPoint(point, x, y)
        tex:SetSize(w, h)
        tex:Hide()
        threatCorners[#threatCorners + 1] = tex
    end
    addCornerSegment("TOPLEFT", 2, -2, 10, 2)
    addCornerSegment("TOPLEFT", 2, -2, 2, 10)
    addCornerSegment("TOPRIGHT", -2, -2, 10, 2)
    addCornerSegment("TOPRIGHT", -2, -2, 2, 10)
    addCornerSegment("BOTTOMLEFT", 2, 2, 10, 2)
    addCornerSegment("BOTTOMLEFT", 2, 2, 2, 10)
    addCornerSegment("BOTTOMRIGHT", -2, 2, 10, 2)
    addCornerSegment("BOTTOMRIGHT", -2, 2, 2, 10)

    -- 5. Dispellable debuff pulsing pill (bottom-right above power bar)
    local dispelBadge = makeBadge(
        layer, 16, 11,
        { 0.06, 0.18, 0.34, 0.95 },
        { 0.28, 0.74, 1.00, 1.00 },
        { 0.94, 0.98, 1.00, 1.00 },
        "驱"
    )
    dispelBadge:SetPoint("BOTTOMRIGHT", -3, 8)

    -- 6. Helpful buff expiry oversized big icon (clean & borderless, no text, no yellow box;
    --    slightly overflows the 76x58 tile height, raised frame level so edges draw cleanly
    --    above neighboring tiles, anchored dead-center so per-frame SetScale has zero jitter)
    local buffBadge = CreateFrame("Frame", nil, layer)
    buffBadge:SetSize(68, 68)
    buffBadge:SetPoint("CENTER", 0, 0)
    buffBadge:SetFrameLevel(layer:GetFrameLevel() + 20)
    buffBadge:EnableMouse(false)
    buffBadge.icon = buffBadge:CreateTexture(nil, "OVERLAY")
    buffBadge.icon:SetAllPoints(buffBadge)
    buffBadge.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    buffBadge:Hide()

    layer.wash = wash
    layer.edges = edges
    layer.hpStrip = hpStrip
    layer.threatCorners = threatCorners
    layer.dispelBadge = dispelBadge
    layer.buffBadge = buffBadge

    createNativeCombatContainers(layer)

    row.alertLayer = layer
    row.alertState = nil
    Alerts.rows[row] = true
    return layer
end

-- Signal 1: Low-health alert (secret-safe)
function Alerts.ReadLowHealth(unit, data)
    if not isEnabled("lowHealthAlert") or not data or data.dead or data.offline then return nil end
    local ratio = NS.Number(data.health) and data.health or nil
    if ratio == nil and NS.ValidToken(unit) and type(UnitHealthPercent) == "function" then
        local pct = NS.Read(UnitHealthPercent, unit)
        if NS.Number(pct) then
            ratio = pct > 1 and (pct / 100) or pct
            if ratio < 0 or ratio > 1 then ratio = nil end
        end
    end
    if ratio == nil then return nil end
    local threshold = lowHealthThreshold()
    if ratio > threshold then return nil end
    local critical = math.min(0.25, threshold * 0.72)
    return {
        level = ratio <= critical and "critical" or "low",
        ratio = ratio,
        pct = math.floor(ratio * 100 + 0.5),
    }
end

-- Signal 2: OT / high-threat alert (secret-safe, role-aware)
function Alerts.ReadThreat(unit, data)
    if not isEnabled("otAlert") or not data or data.dead or data.offline then return nil end
    if not NS.ValidToken(unit) or type(UnitThreatSituation) ~= "function" then return nil end
    local status = NS.Read(UnitThreatSituation, unit)
    if not NS.Number(status) or status % 1 ~= 0 or status < 2 or status > 3 then return nil end
    if data.role == "TANK" then
        -- Active tank securely holding aggro (3) is normal; only alert when losing aggro (2).
        if status == 2 then
            return { level = "losing", status = status, text = "坦克仇恨不稳" }
        end
        return nil
    end
    if status == 3 then
        return { level = "ot", status = status, text = "被敌人盯上（OT）" }
    end
    return { level = "ot_high", status = status, text = "高仇恨即将被盯上" }
end

-- Signal 3: Dispellable debuff alert (HARMFUL|RAID, secret-safe)
function Alerts.ReadDispellable(unit, data)
    if not isEnabled("dispelAlert") or not data or data.dead or data.offline then return nil end
    if not NS.ValidToken(unit) then return nil end
    local getter = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if type(getter) ~= "function" then return nil end

    local count = 0
    local chosenType, firstName
    for index = 1, 16 do
        local ok, aura = pcall(getter, unit, index, "HARMFUL|RAID")
        if not ok then break end
        if not NS.Public(aura) then return nil end
        if aura == nil then break end
        if type(aura) == "table" then
            count = count + 1
            if not chosenType then
                local dnOK, dn = pcall(function() return aura.dispelName end)
                if dnOK and NS.Public(dn) and type(dn) == "string" and DISPEL_STYLES[dn] then
                    chosenType = dn
                end
            end
            if not firstName then
                local nOK, n = pcall(function() return aura.name end)
                if nOK and NS.Public(n) and type(n) == "string" and n ~= "" then
                    firstName = n
                end
            end
        end
    end
    if count == 0 then return nil end
    local style = DISPEL_STYLES[chosenType] or DISPEL_STYLES.Unknown
    return {
        dispelType = chosenType or "Unknown",
        label = style.label,
        typeName = style.name,
        color = style.color,
        bg = style.bg,
        count = count,
        name = firstName,
    }
end

-- Signal 4: Helpful player-cast buff final-3-second pre-expiry warning (HELPFUL|PLAYER, secret-safe)
-- * Out of combat (C_UnitAuras public): exact live timers + updates activeBuffCache & learnedBuffs.
-- * In combat (Forever 1.60.1 seals C_UnitAuras for addons): seamlessly carries over known OOC
--   buff expiration times AND updates on UNIT_SPELLCAST_SENT/SUCCEEDED for player casts in combat,
--   so the exact same prominent 38x38 glowing icon + 3-second countdown flashes in combat and
--   cancels immediately when re-applied!
local function resolveSpellNameAndIcon(spellId)
    if not NS.Number(spellId) or spellId <= 0 then return nil, nil end
    local name, icon
    if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellId)
        if ok and NS.Public(info) and type(info) == "table" then
            if NS.Public(info.name) and type(info.name) == "string" and info.name ~= "" then name = info.name end
            if NS.Public(info.iconID) and NS.Number(info.iconID) then icon = info.iconID end
        end
    end
    if not name and C_Spell and type(C_Spell.GetSpellName) == "function" then
        local n = NS.Read(C_Spell.GetSpellName, spellId)
        if type(n) == "string" and n ~= "" then name = n end
    end
    if not name and type(GetSpellInfo) == "function" then
        local n, _, ic = NS.Read(GetSpellInfo, spellId)
        if type(n) == "string" and n ~= "" then name = n end
        if not icon and (NS.Number(ic) or (type(ic) == "string" and ic ~= "")) then icon = ic end
    end
    if not icon then icon = resolveSpellIcon(spellId) end
    return name, icon
end

local function learnBuffSpell(spellId, name, icon, duration)
    if not NS.Number(duration) or duration < 2 or duration > 7200 then return end
    local cleanName = type(name) == "string" and name ~= "" and name or nil
    if cleanName then
        Alerts.learnedByName[cleanName] = { dur = duration, icon = icon, name = cleanName }
    end
    if NS.Number(spellId) and spellId > 0 and spellId % 1 == 0 and NS.DB then
        NS.DB.learnedBuffs = type(NS.DB.learnedBuffs) == "table" and NS.DB.learnedBuffs or {}
        local existing = NS.DB.learnedBuffs[spellId]
        if existing then
            existing.dur = duration
            if cleanName then existing.name = cleanName end
            if icon then existing.icon = icon end
        else
            local count = 0
            for _ in pairs(NS.DB.learnedBuffs) do count = count + 1 end
            if count < 120 then
                NS.DB.learnedBuffs[spellId] = { dur = duration, name = cleanName, icon = icon }
            end
        end
    end
end

local function lookupTrackedBuff(spellId, spellName)
    local learned = NS.DB and type(NS.DB.learnedBuffs) == "table" and NS.DB.learnedBuffs[spellId] or nil
    if type(learned) == "table" and NS.Number(learned.dur) and learned.dur >= 2 then
        local name = learned.name or spellName
        local seed = name and SEED_BUFF_BY_NAME[name] or nil
        return {
            dur = learned.dur,
            name = name or "增益",
            icon = learned.icon,
            selfOnly = seed and seed.selfOnly or false,
            seal = seed and seed.seal or (name and PALADIN_SEAL_NAMES[name] == true) or false,
        }
    end
    if spellName and Alerts.learnedByName[spellName] then
        local l = Alerts.learnedByName[spellName]
        local seed = SEED_BUFF_BY_NAME[spellName]
        return {
            dur = l.dur,
            name = spellName,
            icon = l.icon,
            selfOnly = seed and seed.selfOnly or false,
            seal = seed and seed.seal or PALADIN_SEAL_NAMES[spellName] == true,
        }
    end
    if spellName and SEED_BUFF_BY_NAME[spellName] then
        local seed = SEED_BUFF_BY_NAME[spellName]
        return {
            dur = seed.dur,
            name = spellName,
            icon = nil,
            selfOnly = seed.selfOnly == true,
            seal = seed.seal == true,
        }
    end
    return nil
end

local function stripRealm(name)
    if type(name) ~= "string" then return "" end
    return (name:gsub("%-.*$", ""))
end

local function resolveCastTargetGUID(targetName, selfOnly)
    local playerGUID = NS.Read(UnitGUID, "player")
    if selfOnly or not targetName or targetName == "" then
        return type(playerGUID) == "string" and playerGUID ~= "" and playerGUID or nil
    end
    local cleanTarget = NS.Text(targetName)
    local shortTarget = stripRealm(cleanTarget)
    local playerName = NS.Text(NS.Read(UnitName, "player"))
    if cleanTarget == playerName or shortTarget == playerName then
        return type(playerGUID) == "string" and playerGUID ~= "" and playerGUID or nil
    end
    local section = NS.UI and NS.UI.friendly
    if section and section.tiles then
        for i = 1, math.min(section.limit or 40, #section.tiles) do
            local row = section.tiles[i]
            local d = row and row.data
            if d and type(d.guid) == "string" and d.guid ~= "" then
                if d.targetName == cleanTarget or d.name == cleanTarget or d.name == shortTarget
                    or stripRealm(d.targetName) == shortTarget then
                    return d.guid
                end
            end
        end
    end
    if NS.Read(UnitCanAssist, "player", "target") == true then
        local tGUID = NS.Read(UnitGUID, "target")
        if type(tGUID) == "string" and tGUID ~= "" then return tGUID end
    end
    return type(playerGUID) == "string" and playerGUID ~= "" and playerGUID or nil
end

local function clearPaladinSealsFromCache(guid)
    local bucket = guid and Alerts.activeBuffCache[guid]
    if not bucket then return false end
    local removed = false
    for key, entry in pairs(bucket) do
        if entry.seal or (entry.name and PALADIN_SEAL_NAMES[entry.name]) then
            bucket[key] = nil
            removed = true
        end
    end
    return removed
end

-- Track player's own casts in combat so freshly cast or refreshed buffs count down
-- cleanly even while Forever 1.60.1 denies C_UnitAuras.* access.
function Alerts.OnPlayerSpellcast(event, unit, arg2, arg3, arg4)
    if unit ~= "player" then return false end
    local now = nowTime()
    if event == "UNIT_SPELLCAST_SENT" then
        -- Payload: unit, targetName, castGUID, spellID
        local targetName = NS.Public(arg2) and type(arg2) == "string" and NS.Text(arg2) or ""
        local castGUID = NS.Public(arg3) and type(arg3) == "string" and arg3 or nil
        local spellID = NS.Number(arg4) and arg4 or nil
        if castGUID then
            Alerts.pendingCasts[castGUID] = { targetName = targetName, spellID = spellID, at = now }
        end
        for k, v in pairs(Alerts.pendingCasts) do
            if now - (v.at or 0) > 15 then Alerts.pendingCasts[k] = nil end
        end
        return false
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Payload: unit, castGUID, spellID
        local castGUID = NS.Public(arg2) and type(arg2) == "string" and arg2 or nil
        local spellID = NS.Number(arg3) and arg3 or nil
        local pending = castGUID and Alerts.pendingCasts[castGUID] or nil
        if castGUID then Alerts.pendingCasts[castGUID] = nil end
        -- Require a matching UNIT_SPELLCAST_SENT so server-triggered passive procs
        -- (e.g. Paladin Seal of Command melee procs, which share the spell name
        -- "命令圣印" and fire UNIT_SPELLCAST_SUCCEEDED without UNIT_SPELLCAST_SENT)
        -- NEVER reset an active buff's expiration timer.
        if not pending then return false end
        if not spellID then spellID = pending.spellID or nil end
        if not spellID or TRACKING_SPELL_IDS[spellID] then return false end

        local spellName, spellIcon = resolveSpellNameAndIcon(spellID)
        -- Forever 1.60.1 Judgement does NOT consume Paladin seals (verified from live combat log),
        -- so never clear active seals on Judgement. Only casting another seal replaces the old one.
        local info = lookupTrackedBuff(spellID, spellName)
        if not info then return false end
        local targetGUID = resolveCastTargetGUID(pending and pending.targetName or nil, info.selfOnly)
        if not targetGUID then return false end

        if info.seal then clearPaladinSealsFromCache(targetGUID) end
        local bucket = Alerts.activeBuffCache[targetGUID]
        if not bucket then
            bucket = {}
            Alerts.activeBuffCache[targetGUID] = bucket
        end
        local key = "name:" .. (info.name or tostring(spellID))
        bucket[key] = {
            key = key,
            spellId = spellID,
            name = info.name or spellName or "增益",
            icon = info.icon or spellIcon or DEFAULT_BUFF_ICON,
            duration = info.dur,
            expirationTime = now + info.dur,
            seal = info.seal,
        }
        if Alerts.logEnabled then Alerts.LogSnapshot("cast:" .. (info.name or tostring(spellID)), false) end
        return true
    end
    return false
end

local function readCachedExpiringBuff(guid, now)
    local bucket = guid and Alerts.activeBuffCache[guid]
    if not bucket then return nil end
    local soonest
    for key, entry in pairs(bucket) do
        local remaining = (entry.expirationTime or 0) - now
        if remaining <= 0 then
            bucket[key] = nil
        elseif remaining <= BUFF_WARN_WINDOW then
            if not soonest or remaining < soonest.remaining then
                local window = math.min(BUFF_WARN_WINDOW, entry.duration or BUFF_WARN_WINDOW)
                soonest = {
                    key = key,
                    name = entry.name or "增益",
                    icon = entry.icon or DEFAULT_BUFF_ICON,
                    startedAt = entry.expirationTime - window,
                    expiresAt = entry.expirationTime,
                    remaining = remaining,
                    fromCache = true,
                }
            end
        end
    end
    return soonest
end

local function collectPlayerHelpfulAuras(unit)
    local getList = C_UnitAuras and C_UnitAuras.GetUnitAuras
    if type(getList) == "function" then
        local sortRule = Enum and Enum.UnitAuraSortRule and Enum.UnitAuraSortRule.ExpirationOnly or 4
        local sortDir = Enum and Enum.UnitAuraSortDirection and Enum.UnitAuraSortDirection.Normal or 0
        local ok, list = pcall(getList, unit, "HELPFUL|PLAYER", 40, sortRule, sortDir)
        if ok and NS.Public(list) and type(list) == "table" then
            return list, true
        end
    end
    local getter = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if type(getter) ~= "function" then return nil, false end
    local list = {}
    local anyReadOK = false
    for index = 1, 40 do
        local ok, aura = pcall(getter, unit, index, "HELPFUL|PLAYER")
        if not ok then
            return nil, false
        end
        anyReadOK = true
        if not NS.Public(aura) then return nil, false end
        if aura == nil then break end
        list[#list + 1] = aura
    end
    return list, anyReadOK
end

function Alerts.UpdateBuffFade(unit, data, now)
    local guid = data and NS.Public(data.guid) and type(data.guid) == "string" and data.guid ~= "" and data.guid or nil
    if not isEnabled("buffFadeAlert") or not data or data.dead or data.offline then
        if guid then Alerts.activeBuffCache[guid] = nil end
        return nil, nil
    end
    if not NS.ValidToken(unit) then return nil, nil end
    now = now or nowTime()
    local auras, readable = collectPlayerHelpfulAuras(unit)
    if not readable or not auras then
        -- Forever 1.60.1 combat/instances: C_UnitAuras.* is denied to addons.
        -- Seamlessly continue counting down carried-over OOC buffs & combat player casts!
        return readCachedExpiringBuff(guid, now), nil
    end

    local soonest
    local secretCandidates
    local freshBucket = guid and {} or nil
    local hasSecretTimer = false
    local getDuration = C_UnitAuras and C_UnitAuras.GetAuraDuration
    local hasExpFn = C_UnitAuras and C_UnitAuras.DoesAuraHaveExpirationTime
    local curve = type(getDuration) == "function" and getBuffWarnCurve() or nil

    for i = 1, #auras do
        local aura = auras[i]
        if NS.Public(aura) and type(aura) == "table" then
            local idOK, spellId = pcall(function() return aura.spellId end)
            local validID = idOK and NS.Number(spellId) and spellId > 0 and spellId % 1 == 0
            if not (validID and TRACKING_SPELL_IDS[spellId]) then
                local durOK, duration = pcall(function() return aura.duration end)
                local expOK, expirationTime = pcall(function() return aura.expirationTime end)
                local durPublic = durOK and NS.Public(duration)
                local expPublic = expOK and NS.Public(expirationTime)
                if durPublic and expPublic then
                    if NS.Number(duration) and duration > 0 and NS.Number(expirationTime) and expirationTime > now then
                        local nameOK, name = pcall(function() return aura.name end)
                        local iconOK, icon = pcall(function() return aura.icon end)
                        local cleanName = nameOK and NS.Public(name) and type(name) == "string" and name ~= "" and name or "增益"
                        local validIcon = iconOK and NS.Public(icon)
                            and (NS.Number(icon) or (type(icon) == "string" and icon ~= "")) and icon or nil
                        if not validIcon and validID then validIcon = resolveSpellIcon(spellId) end
                        learnBuffSpell(validID and spellId or nil, cleanName, validIcon, duration)
                        local key = cleanName ~= "增益" and ("name:" .. cleanName) or (validID and ("id:" .. spellId) or ("idx:" .. i))
                        if freshBucket then
                            freshBucket[key] = {
                                key = key,
                                spellId = validID and spellId or nil,
                                name = cleanName,
                                icon = validIcon or DEFAULT_BUFF_ICON,
                                duration = duration,
                                expirationTime = expirationTime,
                                seal = PALADIN_SEAL_NAMES[cleanName] == true,
                            }
                        end
                        local remaining = expirationTime - now
                        if remaining > 0 and remaining <= BUFF_WARN_WINDOW then
                            if not soonest or remaining < soonest.remaining then
                                local window = math.min(BUFF_WARN_WINDOW, duration)
                                soonest = {
                                    key = key,
                                    name = cleanName,
                                    icon = validIcon or DEFAULT_BUFF_ICON,
                                    startedAt = expirationTime - window,
                                    expiresAt = expirationTime,
                                    remaining = remaining,
                                }
                            end
                        end
                    end
                elseif curve and (not secretCandidates or #secretCandidates < MAX_SECRET_BUFF_SLOTS) then
                    hasSecretTimer = true
                    -- Secret duration/expiration fallback: delegate threshold + fade to C++ DurationObject + Curve.
                    local instOK, instID = pcall(function() return aura.auraInstanceID end)
                    if instOK and NS.Number(instID) and instID >= 0 then
                        local skipPermanent = false
                        if type(hasExpFn) == "function" then
                            local hOK, hasExp = pcall(hasExpFn, unit, instID)
                            if hOK and NS.Public(hasExp) and hasExp == false then
                                skipPermanent = true
                            end
                        end
                        if not skipPermanent then
                            local dObjOK, durationObj = pcall(getDuration, unit, instID)
                            if dObjOK and durationObj and type(durationObj.EvaluateRemainingDuration) == "function" then
                                local iconOK, rawIcon = pcall(function() return aura.icon end)
                                secretCandidates = secretCandidates or {}
                                secretCandidates[#secretCandidates + 1] = {
                                    instanceID = instID,
                                    durationObj = durationObj,
                                    rawIcon = iconOK and rawIcon or nil,
                                }
                            end
                        end
                    end
                end
            end
        end
    end
    if guid and freshBucket and not hasSecretTimer then
        Alerts.activeBuffCache[guid] = freshBucket
    end
    if not soonest and hasSecretTimer then
        local cached = readCachedExpiringBuff(guid, now)
        if cached then return cached, nil end
    end
    return soonest, secretCandidates
end

-- Live preview helper so users can inspect all 4 animations immediately via
-- /mytargets alerts test or the Raid Tools drawer button.
function Alerts.IsPreviewActive(now)
    now = now or nowTime()
    return Alerts.previewUntil > now
end

function Alerts.TogglePreview()
    local now = nowTime()
    if Alerts.previewUntil > now then
        Alerts.previewUntil = 0
        Alerts.previewStartedAt = 0
        if NS.RefreshTiles then NS.RefreshTiles() end
        if NS.RaidTools and type(NS.RaidTools.RefreshDrawer) == "function" then NS.RaidTools.RefreshDrawer() end
        if NS.Notify then NS.Notify("已停止报警动画预览。", "已停止预览", "success") end
        return false
    end
    Alerts.previewStartedAt = now
    Alerts.previewUntil = now + PREVIEW_DURATION
    if NS.RefreshTiles then NS.RefreshTiles() end
    if NS.RaidTools and type(NS.RaidTools.RefreshDrawer) == "function" then NS.RaidTools.RefreshDrawer() end
    if NS.Notify then
        NS.Notify("开始 12 秒报警动画预览（低血量／被成为目标／可驱散／增益3秒倒计时）；再次点击或输入 /mytargets alerts test 可提前结束。", "报警动画预览中", "success")
    end
    return true
end

local function previewStateForRow(row, now)
    if Alerts.previewUntil <= now then return nil end
    local section = NS.UI and NS.UI.friendly
    if not section or not section.tiles then return nil end
    -- Count how many friendly tiles currently hold live units so solo players
    -- see all 4 animations cycled sequentially on tile 1, while groups see them
    -- simultaneously across tiles 1..4.
    local liveSlot = 0
    local totalLive = 0
    for i, tile in ipairs(section.tiles) do
        if i <= (section.limit or 20) and tile.data then
            totalLive = totalLive + 1
            if tile == row then liveSlot = totalLive end
        end
    end
    if liveSlot == 0 then return nil end
    local elapsed = math.max(0, now - Alerts.previewStartedAt)
    local mode
    if totalLive >= 4 then
        if liveSlot > 4 then return nil end
        mode = liveSlot
    else
        if liveSlot ~= 1 then return nil end
        mode = (math.floor(elapsed / BUFF_WARN_WINDOW) % 4) + 1
    end
    if mode == 1 then
        return { lowHealth = { level = "critical", ratio = 0.22, pct = 22 }, preview = true }
    elseif mode == 2 then
        return { threat = { level = "ot", status = 3, text = "被敌人盯上（OT）" }, preview = true }
    elseif mode == 3 then
        local style = DISPEL_STYLES.Magic
        return {
            dispel = {
                dispelType = "Magic",
                label = style.label,
                typeName = style.name,
                color = style.color,
                bg = style.bg,
                count = 1,
                name = "示例魔法减益",
            },
            preview = true,
        }
    else
        local stageStart = Alerts.previewStartedAt + math.floor(elapsed / BUFF_WARN_WINDOW) * BUFF_WARN_WINDOW
        return {
            buffFade = {
                key = "preview:fortitude",
                name = "真言术：韧",
                icon = resolveSpellIcon(1243) or DEFAULT_BUFF_ICON,
                startedAt = stageStart,
                expiresAt = stageStart + BUFF_WARN_WINDOW,
            },
            preview = true,
        }
    end
end

local function applyVisualFrame(row, state, phase, now)
    local layer = row.alertLayer
    if not layer then return end
    if not state or not (state.lowHealth or state.threat or state.dispel or state.buffFade or state.secretBuffs) then
        layer.wash:Hide()
        showEdges(layer.edges, false)
        showEdges(layer.threatCorners, false)
        layer.hpStrip:Hide()
        layer.dispelBadge:Hide()
        layer.buffBadge:SetScale(1)
        layer.buffBadge:Hide()
        hideSecretBuffSlots(layer)
        return
    end

    local low = state.lowHealth
    local threat = state.threat
    local dispel = state.dispel
    local buff = state.buffFade
    local secretBuffs = state.secretBuffs

    -- Distinct motion signatures so each alert reads instantly at a glance:
    -- * Targeted / OT: crisp high-frequency red frame strobe + 4 corner lock-on brackets (NO interior red wash, NO text box)
    -- * Low Health: interior double-beat crimson heartbeat wash + pulsing bottom urgency bar (NO outer red frame)
    -- * Dispel: smooth slow breathing dispel-colored glow + bottom-right dispel badge
    -- * Buff expiring (final 3s): silky per-frame cyan shimmer + clean borderless big icon gliding smoothly out
    local buffBreath = 0.5 + 0.5 * math.sin(phase * 6.5)
    local medPulse   = 0.5 + 0.5 * math.sin(phase * 5.2)
    local slowPulse  = 0.5 + 0.5 * math.sin(phase * 3.8)
    local threatStrobe = (0.5 + 0.5 * math.sin(phase * 11.5)) ^ 2
    local hbCrit = heartbeatWave(phase * 1.15)
    local hbWarn = heartbeatWave(phase * 0.80)

    local buffDur, buffRemaining, buffProgress, buffFadeVal
    if buff then
        buffDur = math.max(0.1, (buff.expiresAt or now) - (buff.startedAt or now))
        buffRemaining = math.max(0, (buff.expiresAt or now) - now)
        buffProgress = math.max(0, math.min(1, 1 - buffRemaining / buffDur))
        buffFadeVal = buffSmoothFade(buffRemaining, buffDur)
    end

    -- 1. Inner border (owned by Targeted/OT -> Dispel -> Buff; NEVER used by Low Health)
    local borderColor, borderAlpha
    if threat and threat.level == "ot" then
        borderColor = COLOR_OT
        borderAlpha = 0.18 + 0.82 * threatStrobe
    elseif dispel then
        borderColor = dispel.color
        borderAlpha = 0.40 + 0.58 * slowPulse
    elseif threat then
        borderColor = COLOR_OT_WARN
        borderAlpha = 0.22 + 0.72 * medPulse
    elseif buff then
        borderColor = COLOR_BUFF_FADE
        borderAlpha = (0.32 + 0.58 * buffBreath) * buffFadeVal
    end

    if borderColor then
        colorEdges(layer.edges, borderColor[1], borderColor[2], borderColor[3], borderAlpha)
        showEdges(layer.edges, true)
    else
        showEdges(layer.edges, false)
    end

    -- 2. Targeted / OT flashing tactical corner brackets (no OT text badge)
    if threat then
        local c = threat.level == "ot" and COLOR_OT_CORNER or COLOR_OT_WARN
        local a = threat.level == "ot" and (0.28 + 0.72 * threatStrobe) or (0.30 + 0.62 * medPulse)
        colorEdges(layer.threatCorners, c[1], c[2], c[3], a)
        showEdges(layer.threatCorners, true)
    else
        showEdges(layer.threatCorners, false)
    end

    -- 3. Interior tile wash (owned by Low Health heartbeat -> Dispel -> Buff; NOT used by Targeted/OT)
    local washColor, washAlpha
    if low and low.level == "critical" then
        washColor = COLOR_LOW_HP_CRIT
        washAlpha = 0.10 + 0.36 * hbCrit
    elseif low then
        washColor = COLOR_LOW_HP_WARN
        washAlpha = 0.06 + 0.24 * hbWarn
    elseif dispel then
        washColor = dispel.color
        washAlpha = 0.06 + 0.16 * slowPulse
    elseif buff then
        washColor = COLOR_BUFF_FADE
        washAlpha = (0.04 + 0.14 * buffBreath) * buffFadeVal
    end

    if washColor then
        layer.wash:SetVertexColor(washColor[1], washColor[2], washColor[3], washAlpha)
        layer.wash:Show()
    else
        layer.wash:Hide()
    end

    -- 4. Low-health bottom urgency bar (pulses with the heartbeat wave)
    if low then
        local c = low.level == "critical" and COLOR_LOW_HP_CRIT or COLOR_LOW_HP_WARN
        local wave = low.level == "critical" and hbCrit or hbWarn
        layer.hpStrip:SetVertexColor(c[1], c[2], c[3], 0.35 + 0.65 * wave)
        layer.hpStrip:Show()
    else
        layer.hpStrip:Hide()
    end

    -- 5. Dispellable debuff badge
    if dispel then
        layer.dispelBadge:SetBackdropColor(unpack(dispel.bg))
        layer.dispelBadge:SetBackdropBorderColor(dispel.color[1], dispel.color[2], dispel.color[3], 1)
        layer.dispelBadge.label:SetText(dispel.label or "驱")
        layer.dispelBadge:SetAlpha(0.60 + 0.40 * slowPulse)
        layer.dispelBadge:Show()
    else
        layer.dispelBadge:Hide()
    end

    -- 6. Helpful buff final-3s oversized clean borderless icon (slightly overflows tile height;
    --    continuous per-frame SetScale + cosine ease-out)
    if buff then
        local compact = row.compactRaid == true
        local baseSize = compact and 46 or 68
        local tex = buff.icon or DEFAULT_BUFF_ICON
        if layer.buffBadge.currentIcon ~= tex then
            layer.buffBadge.currentIcon = tex
            layer.buffBadge.icon:SetTexture(tex)
        end
        if layer.buffBadge.baseSize ~= baseSize then
            layer.buffBadge.baseSize = baseSize
            layer.buffBadge:SetSize(baseSize, baseSize)
        end
        local scale = (1.0 - 0.24 * (buffProgress ^ 1.35)) * (0.98 + 0.06 * buffBreath)
        layer.buffBadge:SetScale(scale)
        layer.buffBadge:SetAlpha(math.max(0, math.min(1, buffFadeVal * (0.65 + 0.35 * buffBreath))))
        layer.buffBadge:Show()
    else
        layer.buffBadge:SetScale(1)
        layer.buffBadge:Hide()
    end

    -- 7. Combat secret-duration buff slots (Path 2: native DurationObject + Curve -> SetAlpha sink)
    local curve = secretBuffs and getBuffWarnCurve() or nil
    if secretBuffs and #secretBuffs > 0 and curve then
        local slots = ensureSecretBuffSlots(layer)
        local compact = row.compactRaid == true
        local iconSize = compact and 46 or 68
        local pulseAlpha = 0.68 + 0.32 * buffBreath
        for i = 1, #slots do
            local slot = slots[i]
            local cand = secretBuffs[i]
            if cand and cand.durationObj then
                if slot.iconSize ~= iconSize then
                    slot.iconSize = iconSize
                    slot.iconWrap:SetSize(iconSize, iconSize)
                end
                if cand.rawIcon ~= nil then
                    pcall(slot.icon.SetTexture, slot.icon, cand.rawIcon)
                else
                    slot.icon:SetTexture(DEFAULT_BUFF_ICON)
                end
                slot.durationObj = cand.durationObj
                slot.pulse:SetAlpha(pulseAlpha)
                local ok = pcall(function()
                    slot:SetAlpha(cand.durationObj:EvaluateRemainingDuration(curve))
                end)
                if ok then
                    slot:Show()
                else
                    slot:SetAlpha(0)
                    slot:Hide()
                end
            else
                slot.durationObj = nil
                slot:SetAlpha(0)
                slot:Hide()
            end
        end
    else
        hideSecretBuffSlots(layer)
    end
end

-- Called from UI.lua RefreshTiles for every friendly tile.
function Alerts.Refresh(row, unit, data)
    if not row or row.side ~= "friendly" then return nil end
    if not row.alertLayer then Alerts.Attach(row) end
    if not row.alertLayer then return nil end

    if not NS.InCombat() then
        Alerts.Bind(row, data and unit or nil)
    end

    local wasActive = row.alertState ~= nil
    if not data or (NS.DB and NS.DB.alertsEnabled == false and not Alerts.IsPreviewActive()) then
        row.alertState = nil
        if wasActive then Alerts.activeCount = math.max(0, Alerts.activeCount - 1) end
        syncNativeContainersVisibility(row, false, false)
        applyVisualFrame(row, nil, Alerts.phase, nowTime())
        return nil
    end

    local now = nowTime()
    local state
    local showNativeBuff, showNativeDispel = false, false
    if Alerts.previewUntil > now then
        state = previewStateForRow(row, now)
    else
        local low = Alerts.ReadLowHealth(unit, data)
        local threat = Alerts.ReadThreat(unit, data)
        local dispel = Alerts.ReadDispellable(unit, data)
        local buff, secretBuffs = Alerts.UpdateBuffFade(unit, data, now)
        local restricted = isAuraDataRestricted()
        local aliveConnected = not data.dead and not data.offline
        -- In Forever 1.60.1 combat/instances, C_UnitAuras.* requires UnitAuraAccess and
        -- returns empty/restricted; hand off to the native CustomAuraContainer slots!
        if restricted and aliveConnected then
            if isEnabled("buffFadeAlert") and not buff and not secretBuffs then
                showNativeBuff = true
            end
            if isEnabled("dispelAlert") and not dispel then
                showNativeDispel = true
            end
        end
        if low or threat or dispel or buff or secretBuffs then
            state = {
                lowHealth = low,
                threat = threat,
                dispel = dispel,
                buffFade = buff,
                secretBuffs = secretBuffs,
            }
        end
    end

    syncNativeContainersVisibility(row, showNativeBuff, showNativeDispel)

    row.alertState = state
    local isActive = state ~= nil
    if isActive and not wasActive then
        Alerts.activeCount = Alerts.activeCount + 1
    elseif not isActive and wasActive then
        Alerts.activeCount = math.max(0, Alerts.activeCount - 1)
    end

    applyVisualFrame(row, state, Alerts.phase, now)
    return state
end

-- Lightweight shared animator driven every frame by Main.lua OnUpdate (60-144 FPS when active, zero work when idle).
function Alerts.Animate(elapsed)
    local now = nowTime()
    local previewRunning = Alerts.previewUntil > 0
    if previewRunning and now >= Alerts.previewUntil then
        Alerts.previewUntil = 0
        Alerts.previewStartedAt = 0
        if NS.RefreshTiles then NS.RefreshTiles() end
        if NS.RaidTools and type(NS.RaidTools.RefreshDrawer) == "function" then NS.RaidTools.RefreshDrawer() end
        return
    end
    if Alerts.activeCount <= 0 and not previewRunning then return end
    if not NS.Number(elapsed) or elapsed <= 0 then
        elapsed = 1 / 60
    elseif elapsed > MAX_ANIM_DELTA then
        elapsed = MAX_ANIM_DELTA
    end
    Alerts.phase = (Alerts.phase + elapsed) % (math.pi * 200)

    local refreshedPreview = false
    if previewRunning then
        -- Re-evaluate preview stage transitions (3s per stage when solo).
        local section = NS.UI and NS.UI.friendly
        if section and section.tiles then
            for _, row in ipairs(section.tiles) do
                if row.alertLayer then
                    Alerts.Refresh(row, row.unit, row.data)
                    refreshedPreview = true
                end
            end
        end
    end
    if refreshedPreview then return end

    local active = 0
    for row in pairs(Alerts.rows) do
        local state = row.alertState
        if state then
            if state.buffFade and now >= state.buffFade.expiresAt then
                state.buffFade = nil
                if not (state.lowHealth or state.threat or state.dispel or state.secretBuffs) then
                    row.alertState = nil
                    state = nil
                end
            end
            applyVisualFrame(row, state, Alerts.phase, now)
            if state then active = active + 1 end
        end
    end
    Alerts.activeCount = active
end

-- Return human-readable tooltip lines for active alerts on a tile.
function Alerts.TooltipLines(row)
    local state = row and row.alertState
    if not state then return nil end
    local lines = {}
    if state.lowHealth then
        lines[#lines + 1] = (state.lowHealth.level == "critical" and "报警：血量危急（" or "报警：低血量（")
            .. tostring(state.lowHealth.pct) .. "%）"
    end
    if state.threat then
        lines[#lines + 1] = "报警：" .. (state.threat.text or "OT 高仇恨")
    end
    if state.dispel then
        local detail = state.dispel.name and ("（" .. state.dispel.name .. "）") or ""
        lines[#lines + 1] = "报警：可驱散 " .. (state.dispel.typeName or "减益") .. detail
    end
    if state.buffFade then
        local rem = math.max(0, (state.buffFade.expiresAt or 0) - nowTime())
        lines[#lines + 1] = string.format("提示：本人增益即将消失（%s，剩余 %.1f 秒）", state.buffFade.name or "增益", rem)
    end
    return #lines > 0 and lines or nil
end

function Alerts.OnWorldTransition()
    Alerts.previewUntil = 0
    Alerts.previewStartedAt = 0
    Alerts.activeBuffCache = {}
    Alerts.pendingCasts = {}
    for row in pairs(Alerts.rows) do
        row.alertState = nil
        syncNativeContainersVisibility(row, false, false)
        if row.alertLayer then applyVisualFrame(row, nil, 0, 0) end
    end
    Alerts.activeCount = 0
end

function Alerts.Reset()
    Alerts.OnWorldTransition()
    Alerts.phase = 0
    Alerts.animAccum = 0
end

-- Secret-safe diagnostic logger for live Forever 1.60.1 combat verification.
-- Saves sanitized records into MyForeverTargetsLogDB.alertLog (flushed on /reload).
local function diagSafe(v)
    if not NS.Public(v) then return "[secret]" end
    local t = type(v)
    if t == "boolean" or t == "number" then return v end
    if t == "string" then return NS.Text(v):sub(1, 180) end
    if v == nil then return "nil" end
    return "[" .. t .. "]"
end

local function diagReadField(tbl, key)
    local ok, val = pcall(function() return tbl[key] end)
    if not ok then return "[err:" .. NS.Text(tostring(val)):sub(1, 60) .. "]" end
    return diagSafe(val)
end

local function probeUnitAuras(unit, now)
    local out = {}
    -- 1. Probe C_UnitAuras.GetUnitAuras
    local getList = C_UnitAuras and C_UnitAuras.GetUnitAuras
    if type(getList) == "function" then
        local sortRule = Enum and Enum.UnitAuraSortRule and Enum.UnitAuraSortRule.ExpirationOnly or 4
        local sortDir = Enum and Enum.UnitAuraSortDirection and Enum.UnitAuraSortDirection.Normal or 0
        local ok, list = pcall(getList, unit, "HELPFUL|PLAYER", 10, sortRule, sortDir)
        if not ok then
            out.getUnitAuras = { ok = false, err = NS.Text(tostring(list)):sub(1, 120) }
        elseif not NS.Public(list) then
            out.getUnitAuras = { ok = true, secret = true }
        elseif type(list) == "table" then
            local sample = {}
            for i = 1, math.min(3, #list) do
                local a = list[i]
                if not NS.Public(a) then
                    sample[i] = "[secret-aura]"
                elseif type(a) == "table" then
                    local inst = diagReadField(a, "auraInstanceID")
                    local dur = diagReadField(a, "duration")
                    local exp = diagReadField(a, "expirationTime")
                    local rem = (type(exp) == "number" and exp > 0) and (math.floor((exp - now) * 10 + 0.5) / 10) or nil
                    local carry
                    if type(inst) == "number" and C_UnitAuras and type(C_UnitAuras.GetRefreshCarryOverDuration) == "function" then
                        local cOK, cVal = pcall(C_UnitAuras.GetRefreshCarryOverDuration, unit, inst)
                        carry = cOK and diagSafe(cVal) or ("err:" .. NS.Text(tostring(cVal)):sub(1, 60))
                    end
                    local durObjInfo
                    if type(inst) == "number" and C_UnitAuras and type(C_UnitAuras.GetAuraDuration) == "function" then
                        local dOK, dObj = pcall(C_UnitAuras.GetAuraDuration, unit, inst)
                        if not dOK then
                            durObjInfo = "err:" .. NS.Text(tostring(dObj)):sub(1, 60)
                        elseif not dObj then
                            durObjInfo = "nil"
                        else
                            local hsOK, hs = pcall(function() return dObj.HasSecretValues and dObj:HasSecretValues() end)
                            local curve = getBuffWarnCurve()
                            local evOK, ev = pcall(function()
                                return curve and dObj.EvaluateRemainingDuration and dObj:EvaluateRemainingDuration(curve)
                            end)
                            durObjInfo = "ok(sec=" .. tostring(hsOK and diagSafe(hs) or "err")
                                .. ",eval=" .. tostring(evOK and diagSafe(ev) or ("err:" .. NS.Text(tostring(ev)):sub(1, 40))) .. ")"
                        end
                    end
                    sample[i] = {
                        id = diagReadField(a, "spellId"),
                        name = diagReadField(a, "name"),
                        inst = inst,
                        dur = dur,
                        exp = exp,
                        rem = rem,
                        icon = diagReadField(a, "icon"),
                        carry = carry,
                        durObj = durObjInfo,
                    }
                else
                    sample[i] = diagSafe(a)
                end
            end
            out.getUnitAuras = { ok = true, count = #list, sample = sample }
        else
            out.getUnitAuras = { ok = true, val = diagSafe(list) }
        end
    else
        out.getUnitAuras = "missing"
    end

    -- 2. Probe C_UnitAuras.GetAuraDataByIndex
    local getter = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if type(getter) == "function" then
        local ok, first = pcall(getter, unit, 1, "HELPFUL|PLAYER")
        if not ok then
            out.byIndex1 = { ok = false, err = NS.Text(tostring(first)):sub(1, 120) }
        elseif first == nil then
            out.byIndex1 = { ok = true, empty = true }
        elseif not NS.Public(first) then
            out.byIndex1 = { ok = true, secret = true }
        elseif type(first) == "table" then
            out.byIndex1 = {
                ok = true,
                id = diagReadField(first, "spellId"),
                inst = diagReadField(first, "auraInstanceID"),
                dur = diagReadField(first, "duration"),
                exp = diagReadField(first, "expirationTime"),
            }
        else
            out.byIndex1 = { ok = true, val = diagSafe(first) }
        end
    else
        out.byIndex1 = "missing"
    end

    -- 3. Probe HARMFUL|RAID index 1
    if type(getter) == "function" then
        local ok, d1 = pcall(getter, unit, 1, "HARMFUL|RAID")
        out.dispelByIndex1 = not ok and ("err:" .. NS.Text(tostring(d1)):sub(1, 80))
            or d1 == nil and "nil" or diagSafe(d1)
    end
    return out
end

local function probeEnvironment()
    return {
        GetUnitAuras = type(C_UnitAuras and C_UnitAuras.GetUnitAuras),
        GetAuraDataByIndex = type(C_UnitAuras and C_UnitAuras.GetAuraDataByIndex),
        GetAuraDuration = type(C_UnitAuras and C_UnitAuras.GetAuraDuration),
        GetRefreshCarryOverDuration = type(C_UnitAuras and C_UnitAuras.GetRefreshCarryOverDuration),
        DoesAuraHaveExpirationTime = type(C_UnitAuras and C_UnitAuras.DoesAuraHaveExpirationTime),
        ShouldAurasBeSecret = type(C_Secrets and C_Secrets.ShouldAurasBeSecret),
        CreateCurve = type(C_CurveUtil and C_CurveUtil.CreateCurve),
        CreateColorCurve = type(C_CurveUtil and C_CurveUtil.CreateColorCurve),
        CreateNumericRuleFormatter = type(C_StringUtil and C_StringUtil.CreateNumericRuleFormatter),
        AuraContainerSortMethod = type(AuraContainerSortMethod),
        lastNativeBuffError = Alerts.lastNativeBuffError or "ok",
        lastNativeDispelError = Alerts.lastNativeDispelError or "ok",
        diag = Alerts.diag,
    }
end

local function ensureAlertLogDB()
    if type(MyForeverTargetsLogDB) ~= "table" then MyForeverTargetsLogDB = {} end
    if type(MyForeverTargetsLogDB.alertLog) ~= "table" then MyForeverTargetsLogDB.alertLog = {} end
    return MyForeverTargetsLogDB.alertLog
end

function Alerts.LogSnapshot(reason, printSummary)
    local now = nowTime()
    local secFn = C_Secrets and C_Secrets.ShouldAurasBeSecret
    local shouldSecret = type(secFn) == "function" and diagSafe(select(2, pcall(secFn))) or "missing"
    local entry = {
        reason = tostring(reason or "tick"),
        t = math.floor(now * 100 + 0.5) / 100,
        combat = NS.InCombat(),
        shouldSecret = shouldSecret,
        tab = NS.DB and NS.DB.friendlyTab or "?",
        alertsOn = NS.DB and NS.DB.alertsEnabled ~= false or false,
        buffOn = NS.DB and NS.DB.buffFadeAlert ~= false or false,
        tiles = {},
    }
    if reason == "start" or reason == "debug" then
        entry.env = probeEnvironment()
    end

    local section = NS.UI and NS.UI.friendly
    local tiles = section and section.tiles or {}
    local limit = math.min(4, section and section.limit or 4)
    for i = 1, limit do
        local row = tiles[i]
        if row and row.unit and row.data then
            local layer = row.alertLayer
            local nb = layer and layer.nativeBuffContainer
            local nd = layer and layer.nativeDispelContainer
            local nbBtn = layer and layer.nativeBuffButton
            local nbIcon = layer and layer.nativeBuffIcon
            local nbTimer = layer and layer.nativeBuffTimer
            local st = row.alertState
            local cachedCount, cachedSoonest = 0, nil
            local bucket = row.data and row.data.guid and Alerts.activeBuffCache[row.data.guid]
            if bucket then
                for _, cEntry in pairs(bucket) do
                    cachedCount = cachedCount + 1
                    local rem = math.floor(((cEntry.expirationTime or 0) - now) * 10 + 0.5) / 10
                    if not cachedSoonest or rem < cachedSoonest.rem then
                        cachedSoonest = { name = cEntry.name, rem = rem }
                    end
                end
            end
            entry.tiles[#entry.tiles + 1] = {
                slot = i,
                unit = row.unit,
                rowShown = row.IsShown and diagSafe(select(2, pcall(row.IsShown, row))) or "?",
                layerAlpha = layer and diagSafe(select(2, pcall(layer.GetAlpha, layer))) or "nil",
                auras = probeUnitAuras(row.unit, now),
                cache = { count = cachedCount, soonest = cachedSoonest },
                nativeBuff = nb and {
                    boundUnit = layer.nativeBoundUnit or "nil",
                    shown = diagSafe(select(2, pcall(nb.IsShown, nb))),
                    visible = diagSafe(select(2, pcall(nb.IsVisible, nb))),
                    alpha = diagSafe(select(2, pcall(nb.GetAlpha, nb))),
                } or "nil",
                nativeDispel = nd and {
                    shown = diagSafe(select(2, pcall(nd.IsShown, nd))),
                    alpha = diagSafe(select(2, pcall(nd.GetAlpha, nd))),
                } or "nil",
                state = st and {
                    low = st.lowHealth and st.lowHealth.pct or false,
                    threat = st.threat and st.threat.level or false,
                    dispel = st.dispel and st.dispel.dispelType or false,
                    buff = st.buffFade and st.buffFade.name or false,
                    secretBuffs = st.secretBuffs and #st.secretBuffs or 0,
                } or "none",
                buffBadgeShown = layer and layer.buffBadge and diagSafe(select(2, pcall(layer.buffBadge.IsShown, layer.buffBadge))) or "nil",
            }
        end
    end

    local log = ensureAlertLogDB()
    log[#log + 1] = entry
    while #log > 120 do table.remove(log, 1) end

    if printSummary then
        local t1 = entry.tiles[1]
        local gua = t1 and t1.auras and t1.auras.getUnitAuras
        local guaDesc = type(gua) == "table" and (gua.ok and ("ok:" .. tostring(gua.count or gua.secret)) or ("err:" .. tostring(gua.err))) or tostring(gua)
        local nb = t1 and t1.nativeBuff
        local nbDesc = type(nb) == "table"
            and string.format("u=%s sh=%s a=%s btn=%s ico=%s tm=%s(%s)",
                tostring(nb.boundUnit), tostring(nb.shown), tostring(nb.alpha),
                tostring(nb.btnShown), tostring(nb.iconShown), tostring(nb.timerShown), tostring(nb.timerText))
            or "nil"
        NS.Print(string.format(
            "报警日志[%s] combat=%s sec=%s unit=%s GUA=%s NB=[%s] init=(ico=%s pan=%s anim=%s txt=%s err=%s) 总计%d条",
            entry.reason, tostring(entry.combat), tostring(entry.shouldSecret),
            tostring(t1 and t1.unit or "none"), guaDesc, nbDesc,
            tostring(Alerts.diag.setIcon), tostring(Alerts.diag.addPandemicRegion),
            tostring(Alerts.diag.addPandemicAnim), tostring(Alerts.diag.setDurationText),
            tostring(Alerts.lastNativeBuffError or "ok"), #log
        ))
    end
    return entry
end

function Alerts.OnCombatChange(entering)
    if not Alerts.logEnabled then return end
    Alerts.LogSnapshot(entering and "combat_enter" or "combat_leave", true)
end

function Alerts.TickLog(elapsed)
    if not Alerts.logEnabled then return end
    if not NS.Number(elapsed) or elapsed < 0 then return end
    Alerts.logAccum = Alerts.logAccum + elapsed
    if Alerts.logAccum < 1.0 then return end
    Alerts.logAccum = 0
    Alerts.LogSnapshot(NS.InCombat() and "combat_tick" or "ooc_tick", false)
end

-- Slash command handler: /mytargets alerts [on|off|hp|ot|dispel|buff|test|debug|log]
function Alerts.Command(argument)
    local sub, rest = (argument or ""):match("^(%S*)%s*(.-)$")
    sub = (sub or ""):lower()
    rest = (rest or ""):lower()
    if sub == "on" or sub == "off" then
        NS.ApplySetting("alertsEnabled", sub == "on")
        NS.Print("友方报警动画已" .. (sub == "on" and "开启。" or "关闭。"))
    elseif sub == "test" or sub == "preview" then
        Alerts.TogglePreview()
    elseif sub == "debug" then
        Alerts.LogSnapshot("debug", true)
    elseif sub == "log" then
        if rest == "on" or rest == "start" then
            if type(MyForeverTargetsLogDB) ~= "table" then MyForeverTargetsLogDB = {} end
            MyForeverTargetsLogDB.alertLog = {}
            Alerts.logEnabled = true
            Alerts.logAccum = 0
            NS.Print("报警诊断日志已开启（每秒采样并记录进出战斗；测完输入 /reload 即可保存到本地）。")
            Alerts.LogSnapshot("start", true)
        elseif rest == "off" or rest == "stop" then
            Alerts.logEnabled = false
            local count = MyForeverTargetsLogDB and MyForeverTargetsLogDB.alertLog and #MyForeverTargetsLogDB.alertLog or 0
            NS.Print("报警诊断日志已停止（共 " .. count .. " 条，/reload 保存至本地 MyForeverTargetsLogDB）。")
        elseif rest == "clear" then
            if type(MyForeverTargetsLogDB) == "table" then MyForeverTargetsLogDB.alertLog = {} end
            NS.Print("已清空报警诊断日志。")
        else
            local count = MyForeverTargetsLogDB and MyForeverTargetsLogDB.alertLog and #MyForeverTargetsLogDB.alertLog or 0
            NS.Print("报警诊断日志：" .. (Alerts.logEnabled and "记录中" or "已关闭") .. "（已存 " .. count .. " 条）；/mytargets alerts log on|off|clear，或 /mytargets alerts debug 立即采样。")
        end
    elseif sub == "hp" then
        if rest == "on" or rest == "off" then
            NS.ApplySetting("lowHealthAlert", rest == "on")
            NS.Print("低血量报警动画已" .. (rest == "on" and "开启。" or "关闭。"))
        else
            local pct = tonumber(rest)
            local ratio = pct == 25 and 0.25 or pct == 35 and 0.35 or pct == 50 and 0.50 or nil
            if ratio then
                NS.ApplySetting("lowHealthThreshold", ratio)
                NS.ApplySetting("lowHealthAlert", true)
                NS.Print("低血量报警阈值已设为 " .. pct .. "%。")
            else
                NS.Print("低血量报警：" .. (NS.DB.lowHealthAlert ~= false and "开" or "关")
                    .. "（阈值 " .. math.floor(lowHealthThreshold() * 100 + 0.5) .. "%）；/mytargets alerts hp 25|35|50|on|off。")
            end
        end
    elseif sub == "ot" then
        if rest == "on" or rest == "off" then
            NS.ApplySetting("otAlert", rest == "on")
            NS.Print("OT 仇恨报警动画已" .. (rest == "on" and "开启。" or "关闭。"))
        else
            NS.Print("OT 报警：" .. (NS.DB.otAlert ~= false and "开" or "关") .. "；/mytargets alerts ot on 或 off。")
        end
    elseif sub == "dispel" then
        if rest == "on" or rest == "off" then
            NS.ApplySetting("dispelAlert", rest == "on")
            NS.Print("可驱散 Debuff 提示动画已" .. (rest == "on" and "开启。" or "关闭。"))
        else
            NS.Print("可驱散提示：" .. (NS.DB.dispelAlert ~= false and "开" or "关") .. "；/mytargets alerts dispel on 或 off。")
        end
    elseif sub == "buff" then
        if rest == "on" or rest == "off" then
            NS.ApplySetting("buffFadeAlert", rest == "on")
            NS.Print("增益 Buff 消失提示动画已" .. (rest == "on" and "开启。" or "关闭。"))
        else
            NS.Print("增益消失提示：" .. (NS.DB.buffFadeAlert ~= false and "开" or "关") .. "；/mytargets alerts buff on 或 off。")
        end
    else
        NS.Print("友方报警动画：" .. (NS.DB.alertsEnabled ~= false and "开" or "关")
            .. "｜低血量(" .. (NS.DB.lowHealthAlert ~= false and (math.floor(lowHealthThreshold() * 100 + 0.5) .. "%") or "关")
            .. ")｜OT(" .. (NS.DB.otAlert ~= false and "开" or "关")
            .. ")｜可驱散(" .. (NS.DB.dispelAlert ~= false and "开" or "关")
            .. ")｜增益消失(" .. (NS.DB.buffFadeAlert ~= false and "开" or "关") .. ")。")
        NS.Print("用法：/mytargets alerts on|off；hp 25|35|50|on|off；ot on|off；dispel on|off；buff on|off；test（8秒预览动画）。")
    end
end
