local addonName, NS = ...
local Core = NS.Core
local Secure = NS.Secure
local HUD = NS.HUD
local Config = NS.Config

local Main = {}
NS.Main = Main

local POLL_INTERVAL = 0.12
local REPLAN_INTERVAL = 1.0

local function fullRefresh()
    Core.CompileProfile()
    if Secure and Secure.Sync then
        Secure.Sync()
    end
    if HUD and HUD.Refresh then
        HUD.Refresh()
    end
    if Config and Config.Refresh then
        Config.Refresh()
    end
end
Main.FullRefresh = fullRefresh

-- 轻量重排：圣印、蓝量、目标、武器等状态变化后，脱战时重写按键内容
local function replan(force)
    if not Core.state.inWorld then return false end
    if Core.Replan(force) then
        if Secure and Secure.Sync then Secure.Sync() end
        if Core.Log then pcall(Core.Log.OnPlan) end
        if HUD and HUD.Refresh then HUD.Refresh() end
        if Config and Config.Refresh then Config.Refresh() end
        return true
    end
    return false
end
Main.Replan = replan

local ON_WORDS = { on = true, ["1"] = true, ["开"] = true, ["开启"] = true, yes = true }
local OFF_WORDS = { off = true, ["0"] = true, ["关"] = true, ["关闭"] = true, no = true }

local function toggleOption(db, key, word, label)
    word = (word or ""):lower()
    if ON_WORDS[word] then db[key] = true
    elseif OFF_WORDS[word] then db[key] = false
    else db[key] = not db[key] end
    fullRefresh()
    Core.Print(label .. "：" .. (db[key] and "开" or "关") .. (Core.state.pendingSync and "（脱战后生效）" or ""))
end

local BRANCH_NAMES = { normal = "单按", shift = "Shift", ctrl = "Ctrl", alt = "Alt" }
for i = 2, 5 do BRANCH_NAMES["normal" .. i] = "第" .. i .. "条链" end

local function printMacro(branch)
    local list = (Core.state.macros and Core.state.macros[branch]) or {}
    if #list == 0 then
        Core.Print(BRANCH_NAMES[branch] .. " 分支目前没有可用技能。")
        return
    end
    local mode = Core.state.modes and Core.state.modes[branch]
    Core.Print(string.format("%s 分支（%s）：", BRANCH_NAMES[branch],
        mode == "steps" and ("一按一招，共 " .. #list .. " 招") or ("优先级宏，" .. #list[1] .. "/" .. Core.MACRO_LIMIT .. " 字节")))
    for i, text in ipairs(list) do
        for line in tostring(text):gmatch("[^\n]+") do
            Core.Print((mode == "steps" and ("  [" .. i .. "] ") or "  ") .. line)
        end
    end
    local cut = Core.state.truncated and Core.state.truncated[branch]
    if cut and #cut > 0 then
        Core.Print("  宏太长，已省略优先级最低的：" .. table.concat(cut, "、"))
    end
end

local function handleSlash(msg)
    local raw = tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = raw:match("^(%S+)%s*(.-)$")
    cmd = (cmd or ""):lower()

    local db = Core.EnsureDB()

    if cmd == "" or cmd == "config" or cmd == "ui" then
        Config.Toggle()
    elseif cmd == "on" then
        db.enabled = true
        fullRefresh()
        Core.Print("已启用。当前快捷键：" .. Core.FormatHotkey(db.hotkey) .. "（支持 Shift/Ctrl/Alt 情景分支）。")
    elseif cmd == "off" then
        db.enabled = false
        fullRefresh()
        Core.Print("已暂停。输入 /ok on 重新启用。")
    elseif cmd == "key" then
        if rest == "" then
            Core.Print("当前快捷键：" .. Core.FormatHotkey(db.hotkey) .. "。示例：/ok key r、/ok key f、/ok key button4、/ok key clear")
            return
        end
        if rest:lower() == "clear" or rest:lower() == "none" then
            db.hotkey = ""
            fullRefresh()
            Core.Print("已清除快捷键。")
            return
        end
        local parsed = Core.ParseHotkey(rest)
        if not parsed then
            Core.Print("不支持该快捷键（请用字母/数字/功能键或鼠标侧键）：" .. rest)
            return
        end
        db.hotkey = parsed.raw
        fullRefresh()
        Core.Print("快捷键已设为：" .. parsed.display .. (Core.state.pendingSync and "（脱战后生效）" or "。"))
    elseif cmd == "hp" then
        local num = tonumber(rest)
        if not num or num < 0 then
            Core.Print("当前目标绝对血量收尾线：" .. Core.GetEffectiveTargetAbsHp() .. " HP（输入 /ok hp 1500 自定义，/ok hp 0 恢复自动）。")
            return
        end
        db.targetLowAbsHp = math.floor(num)
        if HUD and HUD.Refresh then HUD.Refresh() end
        if Config and Config.Refresh then Config.Refresh() end
        Core.Print(num == 0 and ("已恢复自动目标绝对血量线（" .. Core.GetEffectiveTargetAbsHp() .. " HP）。")
            or ("目标绝对血量收尾线已设为：" .. math.floor(num) .. " HP。"))
    elseif cmd == "show" then
        db.enabled = true
        db.hudMode = "always"
        HUD.ResetPosition()
        fullRefresh()
        Core.Print("已强制常驻显示「即将施放法术图标」并复位到屏幕中下方。")
    elseif cmd == "test" or cmd == "preview" then
        HUD.SetPreview(not HUD.IsPreviewing())
        Core.Print(HUD.IsPreviewing() and "已开启提示条预览（可拖动位置），再次输入 /ok test 关闭。" or "已关闭预览。")
    elseif cmd == "reset" then
        HUD.ResetPosition()
        Core.Print("已还原提示条默认位置。")
    elseif cmd == "spells" then
        Core.ScanSpellBook()
        local list = Core.GetKnownSpellList()
        local names = {}
        for _, entry in ipairs(list) do names[#names + 1] = entry.name end
        Core.Print("从本角色法术本读取到 " .. #names .. " 个主动技能：" .. (#names > 0 and table.concat(names, "、") or "无"))
    elseif cmd == "add" or cmd == "del" or cmd == "remove" then
        local first, tail = rest:match("^(%S+)%s*(.-)$")
        local branch = "normal"
        local spellQuery = rest
        if first then
            local fl = first:lower()
            if (fl == "normal" or fl == "shift" or fl == "ctrl" or fl == "alt") and tail ~= "" then
                branch = fl
                spellQuery = tail
            end
        end
        Core.CompileProfile()
        local ok, result
        if cmd == "add" then
            ok, result = Core.AddBranchSpell(branch, spellQuery)
        else
            ok, result = Core.RemoveBranchSpell(branch, spellQuery)
        end
        if ok then
            fullRefresh()
            Core.Print((cmd == "add" and "已加入 " or "已移除 ") .. branch .. " 分支：" .. result)
        else
            Core.Print(result)
        end
    elseif cmd == "resetspells" then
        Core.ResetBranchSpells()
        fullRefresh()
        Core.Print("已恢复当前天赋默认技能循环。")
    elseif cmd == "twist" then
        local v = rest:lower()
        if ON_WORDS[v] then db.sealTwist = "on"
        elseif OFF_WORDS[v] then db.sealTwist = "off"
        elseif v == "auto" or v == "自动" then db.sealTwist = "auto"
        else
            Core.Print("圣印舞当前：" .. db.sealTwist .. "。用法：/ok twist auto（点了解封之怒且蓝量够才切）、/ok twist on、/ok twist off")
            return
        end
        fullRefresh()
        Core.Print("圣印舞：" .. db.sealTwist .. (Core.state.pendingSync and "（脱战后生效）" or ""))
    elseif cmd == "seal" then
        local v = rest
        if v == "auto" or v == "自动" then db.mainSeal = "auto"
        elseif v:find("命令", 1, true) then db.mainSeal = "命令圣印"
        elseif v:find("正义", 1, true) then db.mainSeal = "正义圣印"
        else
            Core.Print("主圣印当前：" .. db.mainSeal .. "。用法：/ok seal auto、/ok seal 命令、/ok seal 正义")
            return
        end
        fullRefresh()
        Core.Print("主圣印：" .. db.mainSeal .. (Core.state.pendingSync and "（脱战后生效）" or ""))
    elseif cmd == "opener" then
        local v = rest:lower()
        local raw = rest
        if v == "all" or v == "全部" or ON_WORDS[v] then db.openerScope = "all"
        elseif v == "elite" or v == "精英" then db.openerScope = "elite"
        elseif OFF_WORDS[v] then db.openerScope = "off"
        elseif raw:find("十字军", 1, true) then db.openerSealPref = "十字军圣印"
        elseif raw:find("智慧", 1, true) then db.openerSealPref = "智慧圣印"
        elseif v == "auto" or v == "自动" then db.openerSealPref = "auto"
        else
            Core.Print("起手当前：范围 " .. db.openerScope .. "，圣印 " .. db.openerSealPref
                .. "。用法：/ok opener all|elite|off（对哪些怪起手）；/ok opener 十字军|智慧|auto（起手用哪个圣印，auto=十字军，蓝不够时智慧）")
            return
        end
        fullRefresh()
        Core.Print("起手：范围 " .. db.openerScope .. "，圣印 " .. db.openerSealPref .. (Core.state.pendingSync and "（脱战后生效）" or ""))
    elseif cmd == "lightseal" then
        toggleOption(db, "lightSeal", rest, "血量低时起手光明圣印→审判")
    elseif cmd == "manaseal" then
        toggleOption(db, "manaSeal", rest, "蓝量低时起手智慧圣印→审判")
    elseif cmd == "autotarget" then
        toggleOption(db, "autoTarget", rest, "没有目标时自动选最近的敌人")
    elseif cmd == "quiet" then
        toggleOption(db, "quietErrors", rest, "连按时屏蔽报错红字与语音")
        if not db.quietErrors and Secure.QuietRestore then Secure.QuietRestore() end
    elseif cmd == "buff" then
        toggleOption(db, "preBuff", rest, "脱战缺祝福时先补祝福")
    elseif cmd == "dual" then
        toggleOption(db, "dualChain", rest, "每场两条链（切换键来回切）")
    elseif cmd == "switchkey" or cmd == "switch" then
        local v = rest:gsub("^%s+", ""):gsub("%s+$", "")
        local lv = v:lower()
        if lv == "auto" or v == "自动" then
            db.switchKey = nil
        elseif OFF_WORDS[lv] or v == "不用" then
            db.switchKey = ""
        elseif v ~= "" then
            local parsed = Core.ParseHotkey(v)
            if not parsed then
                Core.Print("这个键不能用：" .. v)
                return
            end
            db.switchKey = parsed.raw
        end
        fullRefresh()
        local sk = Core.GetSwitchKey()
        Core.Print("切换键：" .. (sk and sk.display or "没有绑定")
            .. (db.switchKey == nil and "（自动：Shift + 主键）" or "")
            .. "。用法：/ok switchkey G、/ok switchkey auto、/ok switchkey off")
    elseif cmd == "branches" or cmd == "chain" then
        local v = rest:lower()
        if v == "single" or v == "one" or v == "1" or v == "单" or v == "一条" then db.singleChain = true
        elseif v == "all" or v == "多" or v == "全部" then db.singleChain = false
        else
            Core.Print("当前：" .. (db.singleChain and "只用一条输出链（只绑主键）" or "主键 + Shift/Ctrl/Alt 分支")
                .. "。用法：/ok branches single、/ok branches all")
            return
        end
        fullRefresh()
        Core.Print((db.singleChain and "只用一条输出链：只绑主键，不再占用 Shift/Ctrl/Alt 组合键" or "已启用 Shift/Ctrl/Alt 分支")
            .. (Core.state.pendingSync and "（脱战后生效）" or "。"))
    elseif cmd == "log" then
        local Log = Core.Log
        local v = rest:lower()
        local fights = Log.Store().fights
        if v == "on" or v == "off" then
            db.logEnabled = (v == "on")
            Core.Print("战斗日志：" .. (db.logEnabled and "开" or "关"))
        elseif v == "auto" or v == "auto on" or v == "auto off" then
            if v == "auto" then db.logAutoPrint = not db.logAutoPrint else db.logAutoPrint = (v == "auto on") end
            Core.Print("每场打完自动打印问题：" .. (db.logAutoPrint and "开" or "关"))
        elseif v == "clear" then
            Log.Clear()
            Core.Print("已清空战斗日志。")
        elseif v == "ev" or v:match("^ev%s+%d+$") then
            local k = tonumber(v:match("(%d+)")) or 1
            local f = fights[#fights - k + 1]
            if f then Log.PrintEvents(f) else Core.Print("没有这一场的记录。") end
        elseif v == "" then
            if #fights == 0 then
                Core.Print("还没有战斗记录（日志" .. (db.logEnabled and "已开" or "已关，/ok log on 打开") .. "）。打几只怪后再看。")
            else
                Log.PrintFight(fights[#fights])
                if #fights > 1 then Log.PrintStats(math.min(10, #fights)) end
            end
        elseif tonumber(v) then
            local k = math.max(1, math.floor(tonumber(v)))
            local f = fights[#fights - k + 1]
            if f then Log.PrintFight(f) else Core.Print("没有这一场的记录（共 " .. #fights .. " 场）。") end
        elseif v == "stats" or v:match("^stats%s+%d+$") then
            Log.PrintStats(tonumber(v:match("(%d+)")) or 10)
        else
            Core.Print("/ok log 最近一场 + 汇总；/ok log 3 倒数第 3 场；/ok log ev 事件明细；/ok log stats 20 最近 20 场汇总；/ok log auto 每场自动打印；/ok log clear 清空；/ok log off 关闭")
        end
    elseif cmd == "diag" then
        Core.Log.PrintReadCheck()
        do
            local pts = Core.TalentTabPoints()
            local parts = {}
            for tab = 1, 3 do parts[#parts + 1] = tostring(pts[tab] or 0) end
            local spec = Core.state.activeSpec
            Core.Print(string.format("天赋点：%s ｜ 识别为：%s（%s）", table.concat(parts, " / "),
                spec and spec.name or "?", tostring(Core.state.detectWhy or (db.specId ~= "auto" and "手动指定" or "?"))))
        end
        local plan = Core.state.plan
        if plan then Core.Print("当前方案：" .. tostring(plan.label) .. (plan.notes and plan.notes[1] and ("；" .. plan.notes[1]) or "")) end
    elseif cmd == "macro" then
        local b = rest:lower()
        if b == "shift" or b == "ctrl" or b == "alt" or b == "normal" then
            printMacro(b)
        else
            for _, branch in ipairs(Core.BRANCH_ORDER) do printMacro(branch) end
        end
        if Core.HasAltChain() and (b == "" or b == "normal" or tonumber(b)) then
            for i = 2, Core.ChainCount() do
                if b == "" or b == "normal" or tonumber(b) == i then
                    local c = Core.ChainInfo(i)
                    if c then BRANCH_NAMES[c.key] = (c.name or ("第" .. i .. "条")) .. "链"; printMacro(c.key) end
                end
            end
        end
    elseif cmd == "plan" then
        local plan = Core.state.plan
        if not plan then
            Core.Print("当前天赋使用固定优先级方案，输入 /ok macro 查看每个分支的宏。")
        else
            Core.Print("当前方案：" .. (plan.name and (plan.name .. "链 · ") or "") .. tostring(plan.label))
            for _, note in ipairs(plan.notes or {}) do Core.Print("  · " .. note) end
            if Core.HasAltChain() then
                local sk = Core.GetSwitchKey()
                for i = 2, Core.ChainCount() do
                    local c = Core.ChainInfo(i)
                    Core.Print(string.format("第 %d 条：%s", i, tostring(c and c.plan and c.plan.label or c and c.name)))
                end
                Core.Print(string.format("现在用：%s链（默认 %s；点提示条上的页签或按 %s 换）",
                    tostring(Core.ChainName()), tostring(Core.ChainName(Core.state.homeChain)), sk and sk.display or "切换键"))
            end
        end
    elseif cmd == "status" then
        local spec = Core.state.activeSpec
        local cp = Core.state.classProfile
        Core.Print(string.format("状态=%s | 职业=%s%s | 快捷键=%s | 主力技能数=%d | 目标绝对血量线=%d HP",
            db.enabled and "启用" or "暂停",
            spec and spec.name or "?",
            cp and cp.label or "?",
            Core.FormatHotkey(db.hotkey),
            #(Core.state.compiled.normal or {}),
            Core.GetEffectiveTargetAbsHp()))
        if Core.state.plan then
            Core.Print("方案：" .. tostring(Core.state.plan.label))
        end
        if (db.specId or "auto") == "auto" and Core.state.detectWhy then
            Core.Print("天赋自动识别：" .. Core.state.detectWhy)
        end
        if Core.state.plannerError then
            Core.Print("规划器出错，已退回固定方案：" .. tostring(Core.state.plannerError))
        end
    else
        Core.Print("/ok 打开设置；/ok key <键> 设键；/ok macro 看每个分支的宏；/ok plan 看当前方案；/ok add/del <技能名> 增删技能；/ok spells 查法术本；/ok show 显示图标。")
        Core.Print("开关：/ok twist auto|on|off 圣印舞；/ok seal auto|命令|正义；/ok opener all|elite|off 起手十字军审判；/ok lightseal 低血光明审判；/ok manaseal 低蓝智慧审判；/ok autotarget 自动选敌；/ok quiet 屏蔽报错；/ok buff 补祝福；/ok branches single|all 只用一条输出链 / 启用组合键分支；/ok dual 两条链开关；/ok switchkey <键>|auto|off 切换键。")
        Core.Print("日志：/ok log 看最近一场和汇总；/ok log ev 看事件明细；/ok log auto 每场自动打印问题。")
    end
end
Main.HandleSlash = handleSlash

SLASH_MYFOREVERONEKEY1 = "/ok"
SLASH_MYFOREVERONEKEY2 = "/onekey"
SLASH_MYFOREVERONEKEY3 = "/myonekey"
SlashCmdList.MYFOREVERONEKEY = handleSlash

if type(CreateFrame) == "function" then
    local events = CreateFrame("Frame")
    local function safeRegister(ev, ...)
        if select("#", ...) > 0 and events.RegisterUnitEvent then
            pcall(events.RegisterUnitEvent, events, ev, ...)
        else
            pcall(events.RegisterEvent, events, ev)
        end
    end

    safeRegister("ADDON_LOADED")
    safeRegister("PLAYER_ENTERING_WORLD")
    safeRegister("PLAYER_LEAVING_WORLD")
    safeRegister("SPELLS_CHANGED")
    safeRegister("PLAYER_TALENT_UPDATE")
    safeRegister("CHARACTER_POINTS_CHANGED")
    safeRegister("UPDATE_SHAPESHIFT_FORM")
    safeRegister("PLAYER_REGEN_DISABLED")
    safeRegister("PLAYER_REGEN_ENABLED")
    safeRegister("PLAYER_TARGET_CHANGED")
    safeRegister("SPELL_UPDATE_COOLDOWN")
    safeRegister("MODIFIER_STATE_CHANGED")
    safeRegister("UNIT_HEALTH", "player", "target")
    safeRegister("UNIT_POWER_UPDATE", "player")
    safeRegister("UNIT_AURA", "player")
    safeRegister("UNIT_SPELLCAST_SUCCEEDED", "player")
    safeRegister("UNIT_SPELLCAST_FAILED", "player")
    safeRegister("PLAYER_EQUIPMENT_CHANGED")
    safeRegister("GROUP_ROSTER_UPDATE")
    safeRegister("CHARACTER_POINTS_CHANGED")

    local elapsedAcc = 0
    local replanAcc = 0
    local replanDirty = false
    Main.MarkDirty = function() replanDirty = true end
    events:SetScript("OnUpdate", function(_, dt)
        dt = tonumber(dt) or 0
        elapsedAcc = elapsedAcc + dt
        replanAcc = replanAcc + dt
        if elapsedAcc < POLL_INTERVAL then return end
        elapsedAcc = 0
        if not Core.state.inWorld then return end
        -- 脱战时：有事件就马上重排，否则每秒看一次（圣印剩余时间、蓝量会随时间变化）
        if not Core.InCombat() and (replanDirty or replanAcc >= REPLAN_INTERVAL) then
            replanDirty = false
            replanAcc = 0
            replan()
        end
        if HUD and HUD.Refresh then
            HUD.Refresh()
        end
    end)

    events:SetScript("OnEvent", function(_, event, ...)
        local arg1 = ...
        if event == "ADDON_LOADED" then
            if arg1 == addonName then
                Core.EnsureDB()
            end
            return
        end

        if event == "PLAYER_ENTERING_WORLD" then
            Core.state.inWorld = true
            if Secure.QuietRecover then Secure.QuietRecover() end
            fullRefresh()
            local db = Core.EnsureDB()
            if not db.announced and Core.state.activeSpec and Core.state.classProfile then
                db.announced = true
                local sp = Core.state.activeSpec
                if Core.ModBranchesEnabled() then
                    Core.Print(string.format("已加载（%s%s）。当前快捷键 %s（单按主力 / Shift %s / Ctrl %s / Alt %s），输入 /ok 打开设置。",
                        sp.name, Core.state.classProfile.label, Core.FormatHotkey(db.hotkey),
                        sp.shiftLabel or "爆发", sp.ctrlLabel or "保命", sp.altLabel or "辅助"))
                else
                    Core.Print(string.format("已加载（%s%s）。快捷键 %s：一条输出链，一直按它就行。输入 /ok 打开设置。",
                        sp.name, Core.state.classProfile.label, Core.FormatHotkey(db.hotkey)))
                end
            end
            if db.migratedCustom then
                db.migratedCustom = nil
                Core.Print("0.2 改成优先级出招：旧版手动增删的技能含义变了，已清空一次。需要的话用 /ok add、/ok del 重新调整，/ok macro 可以看现在的宏。")
            end
            if C_Timer and type(C_Timer.After) == "function" then
                C_Timer.After(0.5, function()
                    if Core.state.inWorld and #(Core.state.compiled.normal or {}) == 0 then
                        fullRefresh()
                    end
                end)
            end
        elseif event == "PLAYER_LEAVING_WORLD" then
            Core.state.inWorld = false
        elseif event == "SPELLS_CHANGED" or event == "PLAYER_TALENT_UPDATE"
            or event == "CHARACTER_POINTS_CHANGED" then
            fullRefresh()
        elseif event == "UPDATE_SHAPESHIFT_FORM" then
            -- 德鲁伊：脱战时变熊 / 变猫，自动换成对应的那套链
            if Core.state.classFile == "DRUID" and not Core.InCombat() then
                local db = Core.EnsureDB()
                if (db.specId or "auto") == "auto" then
                    local before = Core.state.activeSpec and Core.state.activeSpec.id
                    local spec = Core.DetectSpec("DRUID", Core.state.knownSpells or {})
                    if spec and spec.id ~= before then fullRefresh() end
                end
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if Core.Log then pcall(Core.Log.OnCombatEnd) end
            Core.ResetSequenceMirror("combat")
            if Core.state.pendingSync then
                Secure.Sync()
            else
                Secure.ResetSteps()
            end
            if not replan() then
                if HUD and HUD.Refresh then HUD.Refresh() end
                if Config and Config.Refresh then Config.Refresh() end
            end
        elseif event == "PLAYER_REGEN_DISABLED" then
            -- 进战斗前的最后一刻（此时还没锁定）：按当下状态定稿这一场的宏
            if not replan() then
                if HUD and HUD.Refresh then HUD.Refresh() end
            end
            if Core.Log then pcall(Core.Log.OnCombatStart) end
        elseif event == "PLAYER_TARGET_CHANGED" then
            if Core.Log then pcall(Core.Log.OnTarget) end
            Core.ResetSequenceMirror("target")
            if not Core.InCombat() then
                Secure.ResetSteps()
                if not replan() then
                    if HUD and HUD.Refresh then HUD.Refresh() end
                end
            else
                if HUD and HUD.Refresh then HUD.Refresh() end
            end
        elseif event == "UNIT_AURA" or event == "PLAYER_EQUIPMENT_CHANGED" or event == "GROUP_ROSTER_UPDATE" then
            replanDirty = true
            if event == "UNIT_AURA" and Core.Log then pcall(Core.Log.OnAura) end
        elseif event == "UNIT_SPELLCAST_FAILED" then
            local spellID = select(3, ...)
            if type(spellID) == "number" and not Core.IsSecret(spellID)
                and C_Spell and type(C_Spell.GetSpellName) == "function" and Core.Log then
                local ok, n = pcall(C_Spell.GetSpellName, spellID)
                if ok and Core.SafeString(n) then pcall(Core.Log.OnFail, n) end
            end
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            -- arg1 = unit, 第三个参数 = spellID
            local spellID = select(3, ...)
            local name
            if type(spellID) == "number" and not Core.IsSecret(spellID)
                and C_Spell and type(C_Spell.GetSpellName) == "function" then
                local ok, n = pcall(C_Spell.GetSpellName, spellID)
                if ok then name = Core.SafeString(n) end
            end
            if name then
                if Core.IsOwnCast(name, spellID) then
                    Core.NoteSpellCast(name)
                    if Core.Log then pcall(Core.Log.OnCast, name, spellID) end
                elseif Core.Log then
                    pcall(Core.Log.OnProc, name)       -- 命令圣印触发的伤害之类，不是自己按的
                end
            end
            if HUD and HUD.Refresh then HUD.Refresh() end
        elseif event == "UNIT_HEALTH" or event == "UNIT_POWER_UPDATE"
            or event == "SPELL_UPDATE_COOLDOWN" or event == "MODIFIER_STATE_CHANGED" then
            if HUD and HUD.Refresh then HUD.Refresh() end
        end
    end)
end
