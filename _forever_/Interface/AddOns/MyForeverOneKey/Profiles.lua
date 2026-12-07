local _, NS = ...

local Profiles = {}
NS.Profiles = Profiles

-- All 9 Classic / Forever (1.60.1) classes with mainstream specs.
--
-- v0.2 写法（按网上「一键输出宏」的思路）：
--   每次按键执行一段「优先级宏」，从上往下逐行尝试，由游戏自己判断哪一行放得出来
--   （冷却、怒气/能量/法力、斩杀线、目标类型、距离、姿态、背后等）。第一个放得出的技能生效，
--   后面占公共冷却的技能自然失败。需要「按顺序」或「一个目标只上一次」的技能
--   （DoT、圣印、连击点终结技）写成 /castsequence：只有真正放出来才前进到下一格。
--
-- 分支语义（唯一快捷键 <KEY>）：
--   normal : <KEY>          主力输出（优先级宏）
--   shift  : Shift + <KEY>  群怪 / 爆发 / 收尾（优先级宏）
--   ctrl   : Ctrl  + <KEY>  保命 / 自疗（默认「一按一招」逐个轮换，避免一次按键连开多个保命技能）
--   alt    : Alt   + <KEY>  控蓝 / 辅助（默认「一按一招」）
--
-- 条目写法：
--   "技能名"                      -> /cast 技能名
--   "甲|乙"                       -> 取法术本里第一个学会的
--   "!自动射击"                   -> /cast !自动射击（重复按不会关掉）
--   { "技能名", cond = "[nocombat]", self = true }
--   { seq = { "甲", "乙", "乙" }, reset = "target" }   -> /castsequence reset=target 甲,乙,乙
--   { raw = "/petattack" }  { stop = "[channeling]" }  -> 原样 / /stopmacro
--
-- 所有技能名都会先和角色法术本比对，没学会的自动剔除，低等级角色也能直接用。

-- 默认哪些分支保持「一按一招」轮换；职业方案可用 spec.steps 覆盖。
Profiles.DEFAULT_STEPS = { ctrl = true, alt = true }

Profiles.CLASSES = {
    WARRIOR = {
        label = "战士",
        resource = "RAGE",
        usesMana = false,
        defaultSpec = "fury",
        specs = {
            {
                id = "arms",
                roles = { shift = "aoe" },
                name = "武器",
                tabIndex = 1,
                signature = { "致死打击", "横扫攻击" },
                autoAttack = true,
                executePct = 20,
                executeSpell = "斩杀",
                shiftLabel = "群怪 / 爆发",
                ctrlLabel = "保命 / 减伤",
                altLabel = "怒吼 / 起手辅助",
                branches = {
                    -- 斩杀、压制由游戏判断能不能放；撕裂每个目标只在序列开头上一次
                    normal = { "斩杀", "压制", "致死打击", "旋风斩",
                        { seq = { "撕裂", "英勇打击", "英勇打击", "英勇打击" }, reset = "target" } },
                    shift  = { "斩杀", "横扫攻击", "旋风斩", "致死打击", "顺劈斩" },
                    ctrl   = { "破釜沉舟", "盾墙", "狂暴回复", "反击风暴", "挫志怒吼", "雷霆一击" },
                    alt    = { "战斗怒吼", "血性狂暴", "冲锋", "断筋", "破甲攻击" },
                },
            },
            {
                id = "fury",
                roles = { shift = "aoe" },
                name = "狂暴",
                tabIndex = 2,
                signature = { "嗜血", "死愿" },
                autoAttack = true,
                executePct = 20,
                executeSpell = "斩杀",
                shiftLabel = "群怪 / 爆发",
                ctrlLabel = "保命 / 回复",
                altLabel = "怒吼 / 打断辅助",
                branches = {
                    normal = { "斩杀", "嗜血", "旋风斩", "英勇打击" },
                    shift  = { { "死愿", cond = "[combat]" }, "斩杀", "旋风斩", "嗜血", "顺劈斩" },
                    ctrl   = { "破釜沉舟", "狂暴回复", "盾墙", "挫志怒吼", "雷霆一击" },
                    alt    = { "战斗怒吼", "血性狂暴", "狂暴之怒", "破甲攻击", "拳击" },
                },
            },
            {
                id = "prot",
                roles = { shift = "aoe" },
                name = "防护",
                tabIndex = 3,
                signature = { "盾牌猛击", "震荡猛击" },
                autoAttack = true,
                executePct = 20,
                executeSpell = "斩杀",
                shiftLabel = "群体仇恨",
                ctrlLabel = "保命 / 格挡",
                altLabel = "嘲讽 / 怒吼打断",
                branches = {
                    normal = { "复仇", "盾牌猛击", "盾牌格挡", "破甲攻击" },
                    shift  = { "复仇", "雷霆一击", "顺劈斩", "盾牌猛击",
                        { seq = { "挫志怒吼", "破甲攻击", "破甲攻击", "破甲攻击", "破甲攻击", "破甲攻击" }, reset = "combat" } },
                    ctrl   = { "破釜沉舟", "盾墙", "盾牌格挡", "狂暴回复" },
                    alt    = { "战斗怒吼", "嘲讽", "血性狂暴", "盾击", "惩戒痛击" },
                },
            },
        },
    },

    -- 圣骑士三系由本文件末尾的规划器按「自己状态 + 目标状态」动态生成（见 planner）。
    -- 这里的 branches 只是规划器不可用时的静态兜底，同样是优先级写法。
    PALADIN = {
        label = "圣骑士",
        resource = "MANA",
        usesMana = true,
        defaultSpec = "ret",
        specs = {
            {
                id = "ret",
                name = "惩戒",
                tabIndex = 3,
                signature = { "命令圣印", "忏悔" },
                planner = "paladin",
                autoAttack = true,
                executePct = 20,
                executeSpell = "愤怒之锤",
                roles = { shift = "aoe", ctrl = "heal", alt = "none" },
                steps = {},
                shiftLabel = "群怪 AOE",
                ctrlLabel = "自疗",
                altLabel = "不使用",
                branches = {
                    normal = { "审判", "愤怒之锤",
                        { seq = { "命令圣印|正义圣印", "神圣打击", "神圣打击" }, reset = "combat", min = 2 }, "驱邪术" },
                    shift  = { "审判", "奉献", "神圣愤怒", "愤怒之锤",
                        { seq = { "命令圣印|正义圣印", "神圣打击", "神圣打击" }, reset = "combat", min = 2 }, "驱邪术" },
                    ctrl   = { { "圣光术", cond = "[nocombat]", self = true }, { "圣光闪现", self = true }, { "圣光术", self = true } },
                    alt    = {},   -- 不放保命链：无敌、圣疗自己按
                },
            },
            {
                id = "prot",
                name = "防护",
                tabIndex = 2,
                signature = { "神圣之盾", "庇护祝福" },
                planner = "paladin",
                autoAttack = true,
                executePct = 20,
                executeSpell = "愤怒之锤",
                roles = { shift = "aoe", ctrl = "heal", alt = "none" },
                steps = {},
                shiftLabel = "群拉 AOE",
                ctrlLabel = "自疗",
                altLabel = "不使用",
                branches = {
                    normal = { "审判", "神圣之盾",
                        { seq = { "愤怒圣印|正义圣印", "神圣打击", "神圣打击" }, reset = "combat", min = 2 }, "驱邪术", "愤怒之锤" },
                    shift  = { "审判", "奉献", "神圣之盾", "神圣愤怒",
                        { seq = { "愤怒圣印|正义圣印", "神圣打击", "神圣打击" }, reset = "combat", min = 2 }, "驱邪术" },
                    ctrl   = { { "圣光术", cond = "[nocombat]", self = true }, { "圣光闪现", self = true }, { "圣光术", self = true } },
                    alt    = {},   -- 不放保命链：无敌、圣疗自己按
                },
            },
            {
                id = "holy",
                name = "神圣",
                tabIndex = 1,
                signature = { "神圣震击", "神恩术" },
                planner = "paladin",
                autoAttack = true,
                executePct = 20,
                executeSpell = "愤怒之锤",
                roles = { shift = "aoe", ctrl = "heal", alt = "none" },
                steps = {},
                shiftLabel = "群怪 AOE",
                ctrlLabel = "自疗",
                altLabel = "不使用",
                branches = {
                    normal = { "审判", { "神圣震击", cond = "[harm]" },
                        { seq = { "正义圣印", "神圣打击", "神圣打击" }, reset = "combat", min = 2 }, "驱邪术", "愤怒之锤" },
                    shift  = { "审判", "奉献", { "神圣震击", cond = "[harm]" }, "神圣愤怒",
                        { seq = { "正义圣印", "神圣打击", "神圣打击" }, reset = "combat", min = 2 } },
                    ctrl   = { { "圣光术", cond = "[nocombat]", self = true }, { "圣光闪现", self = true }, { "圣光术", self = true } },
                    alt    = {},   -- 不放保命链：无敌、圣疗自己按
                },
            },
        },
    },

    MAGE = {
        label = "法师",
        resource = "MANA",
        usesMana = true,
        wandConserve = true,
        defaultSpec = "frost",
        specs = {
            {
                id = "frost",
                name = "冰霜",
                tabIndex = 3,
                signature = { "寒冰护体", "急速冷却", "寒冰屏障" },
                autoAttack = false,
                executePct = 20,
                executeSpell = "火焰冲击",
                shiftLabel = "瞬发收尾 / AOE",
                ctrlLabel = "护盾 / 冰箱保命",
                altLabel = "唤醒 / 魔杖控蓝",
                branches = {
                    -- 读条时连按不会打断；寒冰箭放不出（移动/没蓝）时才落到瞬发火焰冲击
                    normal = { "寒冰箭", "火焰冲击" },
                    shift  = { "火焰冲击", "冰锥术", "魔爆术" },
                    ctrl   = { "寒冰护体", "寒冰屏障", "法力护盾", "冰霜新星", "闪现术" },
                    alt    = { "唤醒", "射击", "法术反制", "解除次级诅咒", "冰甲术", "霜甲术" },
                },
            },
            {
                id = "fire",
                name = "火焰",
                tabIndex = 2,
                signature = { "炎爆术", "燃烧", "冲击波" },
                autoAttack = false,
                executePct = 20,
                executeSpell = "火焰冲击",
                shiftLabel = "瞬发爆发 / AOE",
                ctrlLabel = "冰箱 / 冰环保命",
                altLabel = "唤醒 / 魔杖控蓝",
                branches = {
                    -- 炎爆术只在脱战时当起手
                    normal = { { "炎爆术", cond = "[nocombat]" }, "火球术", "火焰冲击" },
                    shift  = { { "燃烧", cond = "[combat]" }, "火焰冲击", "冲击波", "魔爆术" },
                    ctrl   = { "寒冰屏障", "法力护盾", "冰霜新星", "闪现术" },
                    alt    = { "唤醒", "射击", "法术反制", "魔甲术", "冰甲术" },
                },
            },
            {
                id = "arcane",
                name = "奥术",
                tabIndex = 1,
                signature = { "奥术强化", "气定神闲" },
                autoAttack = false,
                protectChannel = true,
                executePct = 20,
                executeSpell = "火焰冲击",
                shiftLabel = "气定爆发 / AOE",
                ctrlLabel = "护盾 / 闪现保命",
                altLabel = "唤醒 / 魔杖控蓝",
                branches = {
                    normal = { "奥术飞弹", "寒冰箭|火球术", "火焰冲击" },
                    shift  = { { "气定神闲", cond = "[combat]" }, { "奥术强化", cond = "[combat]" }, "火焰冲击", "魔爆术" },
                    ctrl   = { "法力护盾", "寒冰护体", "冰霜新星", "闪现术" },
                    alt    = { "唤醒", "射击", "法术反制", "魔甲术" },
                },
            },
        },
    },

    HUNTER = {
        label = "猎人",
        resource = "MANA",
        usesMana = true,
        defaultSpec = "mm",
        specs = {
            {
                id = "mm",
                roles = { shift = "aoe" },
                name = "射击",
                tabIndex = 2,
                signature = { "瞄准射击", "强击光环", "驱散射击" },
                petAttack = true,
                executePct = 20,
                executeSpell = "奥术射击",
                shiftLabel = "爆发 / 多重",
                ctrlLabel = "假死 / 威慑治疗宠物",
                altLabel = "印记 / 钉刺控蓝",
                branches = {
                    -- 远程技能贴脸放不出时，自动落到近战的猫鼬撕咬 / 猛禽一击
                    normal = { "!自动射击", "瞄准射击", "多重射击",
                        { seq = { "毒蛇钉刺", "奥术射击", "奥术射击" }, reset = "target" },
                        "猫鼬撕咬", "猛禽一击" },
                    shift  = { { "急速射击", cond = "[combat]" }, "!自动射击", "多重射击", "奥术射击", "猛禽一击" },
                    ctrl   = { "假死", "威慑", "治疗宠物", "摔绊", "逃脱" },
                    alt    = { "猎人印记", "毒蛇钉刺", "蝰蛇钉刺", "震荡射击", "宁神射击" },
                },
            },
            {
                id = "bm",
                roles = { shift = "aoe" },
                name = "野兽控制",
                tabIndex = 1,
                signature = { "狂野怒火", "胁迫" },
                petAttack = true,
                executePct = 20,
                executeSpell = "奥术射击",
                shiftLabel = "红人爆发 / 多重",
                ctrlLabel = "假死 / 治疗宠物",
                altLabel = "印记 / 震荡辅助",
                branches = {
                    normal = { "!自动射击", "多重射击",
                        { seq = { "毒蛇钉刺", "奥术射击", "奥术射击" }, reset = "target" },
                        "猫鼬撕咬", "猛禽一击" },
                    shift  = { { "狂野怒火", cond = "[combat]" }, "!自动射击", "多重射击", "奥术射击", "猛禽一击" },
                    ctrl   = { "假死", "治疗宠物", "威慑", "摔绊" },
                    alt    = { "猎人印记", "震荡射击", "雄鹰守护", "灵猴守护" },
                },
            },
            {
                id = "surv",
                roles = { shift = "aoe" },
                name = "生存",
                tabIndex = 3,
                signature = { "翼龙钉刺", "反击" },
                petAttack = true,
                executePct = 20,
                executeSpell = "奥术射击",
                shiftLabel = "多重 / 近战爆发",
                ctrlLabel = "威慑 / 假死保命",
                altLabel = "印记 / 陷阱控制",
                branches = {
                    normal = { "!自动射击", "多重射击",
                        { seq = { "毒蛇钉刺", "奥术射击", "奥术射击" }, reset = "target" },
                        "反击", "猫鼬撕咬", "猛禽一击" },
                    shift  = { "!自动射击", "多重射击", "奥术射击", "反击", "猫鼬撕咬", "猛禽一击" },
                    ctrl   = { "威慑", "假死", "治疗宠物", "摔绊", "翼龙钉刺" },
                    alt    = { "猎人印记", "震荡射击", "冰冻陷阱", "驱散射击" },
                },
            },
        },
    },

    ROGUE = {
        label = "盗贼",
        resource = "ENERGY",
        usesMana = false,
        defaultSpec = "combat",
        specs = {
            {
                id = "combat",
                name = "战斗",
                tabIndex = 2,
                signature = { "剑刃乱舞", "冲动", "还击" },
                autoAttack = true,
                stealth = true,
                executePct = 25,
                executeSpell = "剔骨",
                shiftLabel = "立刻终结 / 乱舞",
                ctrlLabel = "闪避 / 消失保命",
                altLabel = "脚踢打断 / 切割",
                branches = {
                    -- 潜行时先偷袭；还击由游戏判断；连击点用序列攒：两刀切割，再三刀剔骨
                    normal = { { "偷袭", cond = "[stealth]" }, "还击",
                        { seq = { "邪恶攻击", "邪恶攻击", "切割", "邪恶攻击", "邪恶攻击", "邪恶攻击", "剔骨" }, reset = "target" } },
                    shift  = { { "剑刃乱舞", cond = "[combat]" }, "剔骨", "邪恶攻击" },
                    ctrl   = { "闪避", "消失", "疾跑", "凿击", "致盲" },
                    alt    = { "脚踢", "切割", "还击", "潜行" },
                },
            },
            {
                id = "assassination",
                name = "刺杀",
                tabIndex = 1,
                signature = { "冷血" },
                autoAttack = true,
                stealth = true,
                executePct = 25,
                executeSpell = "剔骨",
                shiftLabel = "冷血剔骨",
                ctrlLabel = "闪避 / 消失保命",
                altLabel = "脚踢 / 破甲切割",
                branches = {
                    -- 背刺只有在背后且拿匕首时才放得出，放不出自动落到序列
                    normal = { { "偷袭", cond = "[stealth]" }, "还击", "背刺",
                        { seq = { "邪恶攻击", "邪恶攻击", "切割", "邪恶攻击", "邪恶攻击", "邪恶攻击", "剔骨" }, reset = "target" } },
                    shift  = { { "冷血", cond = "[combat]" }, "剔骨", "邪恶攻击" },
                    ctrl   = { "闪避", "消失", "疾跑", "凿击", "肾击" },
                    alt    = { "脚踢", "切割", "破甲", "潜行" },
                },
            },
            {
                id = "subtlety",
                name = "敏锐",
                tabIndex = 3,
                signature = { "出血", "预谋", "鬼魅攻击" },
                autoAttack = true,
                stealth = true,
                executePct = 25,
                executeSpell = "剔骨",
                shiftLabel = "剔骨 / 鬼魅爆发",
                ctrlLabel = "闪避 / 消失保命",
                altLabel = "脚踢 / 预谋凿击",
                branches = {
                    normal = { { "偷袭", cond = "[stealth]" }, "鬼魅攻击",
                        { seq = { "出血|邪恶攻击", "出血|邪恶攻击", "切割", "出血|邪恶攻击", "出血|邪恶攻击", "出血|邪恶攻击", "剔骨" }, reset = "target" } },
                    shift  = { "鬼魅攻击", "剔骨", "出血|邪恶攻击" },
                    ctrl   = { "闪避", "消失", "疾跑", "伺机待发", "致盲" },
                    alt    = { "脚踢", "预谋", "凿击", "潜行" },
                },
            },
        },
    },

    PRIEST = {
        label = "牧师",
        resource = "MANA",
        usesMana = true,
        wandConserve = true,
        defaultSpec = "shadow",
        specs = {
            {
                id = "shadow",
                name = "暗影",
                tabIndex = 3,
                signature = { "暗影形态", "精神鞭笞", "吸血鬼的拥抱" },
                autoAttack = false,
                protectChannel = true,
                executePct = 20,
                executeSpell = "心灵震爆",
                shiftLabel = "震爆收尾 / 魔杖",
                ctrlLabel = "套盾 / 快速自疗",
                altLabel = "魔杖控蓝 / 驱散",
                branches = {
                    -- 引导鞭笞时连按不会掐断；震爆冷却好就打；痛每个目标约 18 秒补一次
                    normal = { "心灵震爆",
                        { seq = { "暗言术：痛", "精神鞭笞|惩击", "精神鞭笞|惩击", "精神鞭笞|惩击", "精神鞭笞|惩击", "精神鞭笞|惩击" }, reset = "target" } },
                    shift  = { "心灵震爆", "!射击" },
                    ctrl   = { "真言术：盾", "快速治疗", "强效治疗术", "恢复", "渐隐术", "心灵尖啸" },
                    alt    = { "射击", "心灵专注", "驱散魔法", "真言术：韧", "暗影形态" },
                },
            },
            {
                id = "holy_disc",
                name = "神圣 / 戒律",
                tabIndex = 2,
                signature = { "神圣新星", "能量灌注" },
                autoAttack = false,
                executePct = 20,
                executeSpell = "心灵震爆",
                shiftLabel = "震爆 / 神圣新星",
                ctrlLabel = "套盾 / 紧急自疗",
                altLabel = "魔杖控蓝 / 驱散",
                branches = {
                    normal = { { "神圣之火", cond = "[nocombat]" }, "心灵震爆",
                        { seq = { "暗言术：痛", "惩击", "惩击", "惩击", "惩击", "惩击" }, reset = "target" } },
                    shift  = { "心灵震爆", "神圣新星", "!射击" },
                    ctrl   = { "真言术：盾", "快速治疗", "强效治疗术", "恢复", "绝望祷言" },
                    alt    = { "射击", "能量灌注", "心灵专注", "驱散魔法" },
                },
            },
        },
    },

    WARLOCK = {
        label = "术士",
        resource = "MANA",
        usesMana = true,
        wandConserve = true,
        defaultSpec = "affliction",
        specs = {
            {
                id = "affliction",
                name = "痛苦",
                tabIndex = 1,
                signature = { "虹吸生命", "黑暗契约" },
                petAttack = true,
                protectChannel = true,
                executePct = 20,
                executeSpell = "暗影灼烧",
                shiftLabel = "灼烧 / 吸魂收尾",
                ctrlLabel = "死缠 / 吸血保命",
                altLabel = "生命分流 / 魔杖控蓝",
                branches = {
                    -- 每个目标先上一轮 DoT，再用暗影箭填充，一轮下来刚好补 DoT
                    normal = { { seq = { "腐蚀术", "痛苦诅咒", "虹吸生命", "暗影箭", "暗影箭", "暗影箭", "暗影箭" }, reset = "target" } },
                    shift  = { "暗影灼烧", "吸取灵魂" },
                    ctrl   = { "死亡缠绕", "吸取生命", "暗影防护结界", "恐惧术" },
                    alt    = { "生命分流", "黑暗契约", "射击", "虚弱诅咒", "鲁莽诅咒" },
                },
            },
            {
                id = "destruction",
                name = "毁灭",
                tabIndex = 3,
                signature = { "暗影灼烧", "燃烧" },
                petAttack = true,
                protectChannel = true,
                executePct = 20,
                executeSpell = "暗影灼烧",
                shiftLabel = "暗灼 / 吸魂收尾",
                ctrlLabel = "死缠 / 吸血保命",
                altLabel = "生命分流 / 诅咒魔杖",
                branches = {
                    -- 燃烧要目标身上有献祭才放得出，由游戏判断
                    normal = { "燃烧",
                        { seq = { "献祭", "腐蚀术", "暗影箭", "暗影箭", "暗影箭", "暗影箭" }, reset = "target" } },
                    shift  = { "暗影灼烧", "燃烧", "吸取灵魂" },
                    ctrl   = { "死亡缠绕", "吸取生命", "暗影防护结界", "恐惧术" },
                    alt    = { "生命分流", "射击", "元素诅咒", "暗影诅咒" },
                },
            },
            {
                id = "demonology",
                name = "恶魔",
                tabIndex = 2,
                signature = { "灵魂链接", "恶魔支配" },
                petAttack = true,
                protectChannel = true,
                executePct = 20,
                executeSpell = "暗影灼烧",
                shiftLabel = "灼烧 / 吸魂收尾",
                ctrlLabel = "死缠 / 吸血保命",
                altLabel = "生命分流 / 魔杖控蓝",
                branches = {
                    normal = { { seq = { "腐蚀术", "痛苦诅咒", "献祭", "暗影箭", "暗影箭", "暗影箭", "暗影箭" }, reset = "target" } },
                    shift  = { "暗影灼烧", "吸取灵魂" },
                    ctrl   = { "死亡缠绕", "吸取生命", "灵魂链接", "通道治疗", "恐惧术" },
                    alt    = { "生命分流", "射击", "恶魔支配", "魔甲术" },
                },
            },
        },
    },

    DRUID = {
        label = "德鲁伊",
        resource = "ENERGY",
        usesMana = true,
        defaultSpec = "feral_cat",
        specs = {
            {
                id = "feral_cat",
                name = "野性（猫德）",
                tabIndex = 2,
                signature = { "精灵之火（野性）", "野性冲锋" },
                autoAttack = true,
                stealth = true,
                usesMana = false,
                executePct = 25,
                executeSpell = "凶猛撕咬",
                shiftLabel = "立刻撕咬 / 猛虎",
                ctrlLabel = "树皮 / 切人自疗",
                altLabel = "野性精灵火 / 激活形态",
                branches = {
                    -- 人形态时先变猫；潜行时先突袭；撕碎只有在背后才放得出
                    normal = { { "猎豹形态", cond = "[noform]" }, { "突袭|毁灭", cond = "[stealth]" }, "撕碎",
                        { seq = { "斜掠", "爪击", "爪击", "爪击", "凶猛撕咬" }, reset = "target" } },
                    shift  = { { "猛虎之怒", cond = "[combat]" }, "凶猛撕咬", "爪击" },
                    ctrl   = { "树皮术", "回春术", "治疗之触", "愈合", "自然迅捷" },
                    alt    = { "精灵之火（野性）", "猎豹形态", "激活", "野性印记" },
                },
            },
            {
                id = "feral_bear",
                roles = { shift = "aoe" },
                name = "野性（熊坦）",
                tabIndex = 2,
                signature = { "野性冲锋" },
                autoAttack = true,
                usesMana = false,
                executePct = 20,
                executeSpell = "重殴",
                shiftLabel = "横扫群体 / 激怒",
                ctrlLabel = "狂暴回复 / 树皮自疗",
                altLabel = "低吼嘲讽 / 冲锋变熊",
                branches = {
                    normal = { { "巨熊形态|熊形态", cond = "[noform]" }, "重殴",
                        { seq = { "挫志咆哮", "横扫", "横扫", "横扫", "横扫", "横扫", "横扫", "横扫" }, reset = "combat" } },
                    shift  = { { "激怒", cond = "[combat]" }, "横扫", "重殴" },
                    ctrl   = { "狂暴回复", "树皮术", "回春术", "治疗之触" },
                    alt    = { "低吼", "挑战咆哮", "野性冲锋", "巨熊形态", "熊形态" },
                },
            },
            {
                id = "balance",
                name = "平衡（鸟德）",
                tabIndex = 1,
                signature = { "枭兽形态", "虫群" },
                autoAttack = false,
                usesMana = true,
                executePct = 20,
                executeSpell = "月火术",
                shiftLabel = "月火瞬发收尾",
                ctrlLabel = "树皮 / 回春自疗",
                altLabel = "激活回蓝 / 精灵火",
                branches = {
                    normal = { { "星火术", cond = "[nocombat]" },
                        { seq = { "月火术", "虫群", "愤怒", "愤怒", "愤怒", "愤怒", "愤怒" }, reset = "target" } },
                    shift  = { "月火术" },
                    ctrl   = { "树皮术", "回春术", "治疗之触", "愈合", "纠缠根须" },
                    alt    = { "激活", "精灵之火", "枭兽形态", "野性印记" },
                },
            },
        },
    },

    SHAMAN = {
        label = "萨满祭司",
        resource = "MANA",
        usesMana = true,
        defaultSpec = "elemental",
        specs = {
            {
                id = "elemental",
                name = "元素",
                tabIndex = 1,
                signature = { "元素掌握" },
                autoAttack = false,
                executePct = 20,
                executeSpell = "大地震击",
                shiftLabel = "元素爆发 / 闪电链",
                ctrlLabel = "次级治疗 / 石爪保命",
                altLabel = "回蓝图腾 / 净化电盾",
                branches = {
                    normal = { { seq = { "烈焰震击", "闪电箭", "闪电箭", "闪电箭", "闪电箭" }, reset = "target" } },
                    shift  = { { "元素掌握", cond = "[combat]" }, "闪电链", "大地震击" },
                    ctrl   = { "次级治疗波", "治疗波", "石爪图腾", "自然迅捷", "治疗之泉图腾" },
                    alt    = { "法力之泉图腾", "大地震击", "净化术", "闪电之盾", "冰霜震击" },
                },
            },
            {
                id = "enhancement",
                name = "增强",
                tabIndex = 2,
                signature = { "风暴打击" },
                autoAttack = true,
                executePct = 20,
                executeSpell = "大地震击",
                shiftLabel = "震击爆发 / 火图腾",
                ctrlLabel = "治疗波 / 石爪保命",
                altLabel = "回蓝图腾 / 风怒净化",
                branches = {
                    normal = { "风暴打击",
                        { seq = { "烈焰震击", "大地震击", "大地震击" }, reset = "target" } },
                    shift  = { "风暴打击", "大地震击", "火焰新星图腾", "闪电链" },
                    ctrl   = { "次级治疗波", "治疗波", "石爪图腾", "幽魂之狼" },
                    alt    = { "法力之泉图腾", "风怒图腾", "大地之力图腾", "净化术", "闪电之盾" },
                },
            },
            {
                id = "restoration",
                name = "恢复",
                tabIndex = 3,
                signature = { "法力之潮图腾", "自然迅捷" },
                autoAttack = false,
                executePct = 20,
                executeSpell = "大地震击",
                shiftLabel = "闪电链 / 震击收尾",
                ctrlLabel = "自然迅捷 / 治疗波",
                altLabel = "法潮法泉 / 净化驱散",
                branches = {
                    normal = { { seq = { "烈焰震击", "闪电箭", "闪电箭", "闪电箭", "闪电箭" }, reset = "target" } },
                    shift  = { "闪电链", "大地震击" },
                    ctrl   = { "自然迅捷", "次级治疗波", "治疗波", "治疗链", "治疗之泉图腾" },
                    alt    = { "法力之潮图腾", "法力之泉图腾", "净化术", "消毒术", "祛病术" },
                },
            },
        },
    },
}

-- 规划器注册表：specs[].planner = "paladin" -> Profiles.PLANNERS.paladin(ctx, spec)
Profiles.PLANNERS = {}

function Profiles.GetClassProfile(classFile)
    return Profiles.CLASSES[classFile]
end

function Profiles.GetSpec(classFile, specId)
    local cp = Profiles.CLASSES[classFile]
    if not cp then return nil end
    if specId then
        for _, spec in ipairs(cp.specs) do
            if spec.id == specId then return spec end
        end
    end
    for _, spec in ipairs(cp.specs) do
        if spec.id == cp.defaultSpec then return spec end
    end
    return cp.specs[1]
end

-- 某分支是否保持「一按一招」轮换
function Profiles.IsStepBranch(spec, branch)
    local steps = spec and spec.steps
    if type(steps) == "table" then
        return steps[branch] == true
    end
    return Profiles.DEFAULT_STEPS[branch] == true
end

-- ===========================================================================
-- 圣骑士规划器（放在本文件里：只改已有文件，游戏内 /reload 就能生效，不必重启客户端）
-- ===========================================================================

-- 圣骑士规划器：脱战时看「自己 + 目标」的状态，决定这一场的宏怎么写。
--
-- 无限服惩戒骑的要点（1.60.1）：
--   * 审判不再消耗圣印、不占公共冷却 -> 冷却好就打，放在最前面。
--   * 神圣打击 10 秒冷却 -> 冷却好就打。
--   * 愤怒之锤（目标 20% 以下）、驱邪术（亡灵/恶魔）能不能放由游戏判断，放不出自动跳过。
--   * 圣印持续 30 秒，重复补印既浪费蓝又浪费公共冷却 -> 圣印绝不能写成普通 /cast。
--     这里把圣印和神圣打击写进同一条 /castsequence，用神圣打击的 10 秒冷却当节拍：
--       不切圣印：  主圣印 → 神圣打击 → 神圣打击      （约 20 秒补一次印）
--       圣印舞：    主圣印 → 神圣打击 → 神圣打击 → 副圣印 → 神圣打击（主圣印两拍、副圣印一拍引爆）
--     序列只有技能真正放出去才前进，所以连按不会重复补印。
--   * 开打前身上已经有主圣印且时间还长 -> 序列改成从神圣打击开始，不重复补印。
--   * 起手审判：脱战先挂一个功能圣印 → 审判（给怪挂效果），进战斗后再换主圣印。
--     自己血量低用光明圣印，蓝量低用智慧圣印，都不低用十字军圣印；怪血量本来就低则不起手。
--   * 开打前选中的是亡灵/恶魔：驱邪术提到神圣打击前面。
--   * 主圣印剩余超过 4 秒时，脱战不提前补印。

local Paladin = {}
NS.Paladin = Paladin

local SOC, SOR, SOTC, SOF, SOW, SOL = "命令圣印", "正义圣印", "十字军圣印", "愤怒圣印", "智慧圣印", "光明圣印"
local HS, JUDGE = "神圣打击", "审判"
local TWIST_TALENTS = { "解封之怒", "圣光扭转", "光之扭转" }

Paladin.TWIST_MANA_PCT = 50     -- auto 模式下，开打前蓝量不低于此值才切圣印
Paladin.KEEP_SEAL_TWIST = 13    -- 圣印舞：现有圣印剩余秒数不低于此值就先打神圣打击
Paladin.KEEP_SEAL_PLAIN = 16    -- 不切圣印：现有主圣印剩余秒数不低于此值就先打两轮神圣打击
Paladin.SEAL_REFRESH_AT = 4     -- 脱战时主圣印剩余超过这么多秒就不提前补

local SEAL_SUFFIX = "圣印"

-- 身上的圣印名字和剩余秒数；读不到返回 nil
local function findSeal(buffs)
    for name, info in pairs(buffs or {}) do
        if #name > #SEAL_SUFFIX and name:sub(-#SEAL_SUFFIX) == SEAL_SUFFIX then
            return name, info.remaining
        end
    end
    return nil, nil
end
Paladin.FindSeal = findSeal

local function hasBlessing(buffs)
    for name in pairs(buffs or {}) do
        if name:find("祝福", 1, true) then return true end
    end
    return false
end

-- 目标身上是否已经有这种圣印的审判效果（十字军审判 / 光明审判 / 智慧审判）
local function hasJudgementOf(debuffs, seal)
    local stem = seal:sub(1, #seal - #SEAL_SUFFIX)
    for name in pairs(debuffs or {}) do
        if name:find(stem, 1, true) then return true end
    end
    return false
end

local UNDEAD_TYPES = { ["亡灵"] = true, ["恶魔"] = true, Undead = true, Demon = true }

local function copyList(list)
    local out = {}
    for i, v in ipairs(list or {}) do out[i] = v end
    return out
end

-- mode：nil = 按当前状态规划（主链）；"mana" = 强制缺蓝链（第二条链用）
local function planCore(ctx, spec, mode)
    local known = ctx.known or {}
    local db = ctx.db or {}
    local t = ctx.target or {}
    local removed = ctx.removed or {}
    local function has(name) return known[name] ~= nil and not removed[name] end
    local notes = {}

    local lowManaLine = db.selfLowManaPct or 25
    local lowMana = ctx.manaPct ~= nil and ctx.manaPct < lowManaLine
    -- 法力被加密时的替代：蓝不够放一次圣光术，就当作蓝量低
    local noManaHL = (ctx.manaPct == nil and ctx.noManaFor) and ctx.noManaFor("圣光术") or nil
    if noManaHL == true then lowMana = true end
    local lowManaDetected = lowMana
    if mode == "mana" then lowMana = true end
    -- 输出链：不因为蓝低改打法（蓝低时由「回蓝」链负责，开打前默认选中回蓝链）
    if mode == "full" then lowMana = false end

    -- 1. 主圣印 -----------------------------------------------------------
    local main
    if spec.id == "prot" then
        main = (has(SOF) and ctx.hasShield ~= false and SOF) or (has(SOR) and SOR) or (has(SOC) and SOC) or nil
    elseif spec.id == "holy" then
        main = (has(SOR) and SOR) or (has(SOC) and SOC) or nil
    else
        if db.mainSeal and db.mainSeal ~= "auto" and has(db.mainSeal) then
            main = db.mainSeal
        elseif has(SOC) then
            main = SOC       -- 学了命令圣印就用命令圣印（不再按武器速度自动改成正义；要正义用 /ok seal 正义）
        elseif has(SOR) then
            main = SOR       -- 还没学命令圣印（20 级前）：正义圣印
        elseif has(SOC) then
            main = SOC
        end
    end

    -- 蓝量低：这一场省着打（不切圣印；目标不是亡灵/恶魔就不放驱邪术）。主圣印不变。
    local manaSave = lowMana
    local lowHpLine = db.selfLowHpPct or 35
    local lowHp = ctx.hpPct ~= nil and ctx.hpPct < lowHpLine
    local undead = t.exists and t.hostile and t.creatureType ~= nil and UNDEAD_TYPES[t.creatureType] == true

    -- 2. 节拍技能 ---------------------------------------------------------
    local clock = (has(HS) and HS) or (has(JUDGE) and JUDGE) or nil

    -- 3. 圣印舞 -----------------------------------------------------------
    local other = (main == SOC) and SOR or SOC
    local twistTalent = false
    for _, name in ipairs(TWIST_TALENTS) do
        if ctx.hasTalent and ctx.hasTalent(name) then twistTalent = true; break end
    end
    local twist = false
    if spec.id == "ret" and (main == SOC or main == SOR) and has(other)
        and clock == HS and db.sealTwist ~= "off" and mode ~= "mana" then
        if db.sealTwist == "on" and not manaSave then
            twist = true
        elseif twistTalent or db.sealTwist == "on" then
            if ctx.manaPct ~= nil and ctx.manaPct < Paladin.TWIST_MANA_PCT then
                notes[#notes + 1] = string.format("蓝量 %d%% 不到 %d%%：本场不切圣印", math.floor(ctx.manaPct + 0.5), Paladin.TWIST_MANA_PCT)
            elseif t.exists and t.hostile and t.trivial then
                notes[#notes + 1] = "目标太弱：不切圣印，省蓝"
            else
                twist = true
            end
        end
    end

    -- 4. 起手审判：先用一个功能圣印审判给怪挂上效果，进战斗后再换主圣印 --------
    --    自己血量低 -> 光明圣印（打它回血）；蓝量低 -> 智慧圣印（打它回蓝）；
    --    都不低 -> 十字军圣印（它受到的神圣伤害提高）。怪本身血量就低：不起手，直接主圣印。
    local scope = db.openerScope or "all"
    local hudNote = nil
    local openerSeal, openerWhy = nil, nil
    -- 没有选中目标时也安排起手（默认十字军）：怪先打你、上一只死后目标清空，都是这种情况。
    -- 选中了目标时才看它的血量和强弱。
    local hasLiveTarget = t.exists and t.hostile and not t.dead
    local canOpen = spec.id == "ret" and main ~= nil and has(JUDGE)
        and not ctx.inCombat and scope ~= "off"
    local pref = db.openerSealPref or "auto"
    if mode == "mana" then
        -- 缺蓝链：战斗中手动切过来时用，不看目标血量、强弱和起手范围
        canOpen = false
        if spec.id == "ret" and main ~= nil and has(JUDGE) and has(SOW) then
            openerSeal, openerWhy = SOW, "缺蓝链"
        end
    end
    if canOpen then
        if hasLiveTarget and t.lowHp then
            local hpText = t.hpPct and string.format("%d%%", math.floor(t.hpPct + 0.5))
                or (t.hp and tostring(math.floor(t.hp))) or "低"
            notes[#notes + 1] = string.format("目标血量 %s，已低于收尾线：不起手审判，直接%s", hpText, main)
            hudNote = "目标残血：直接" .. main
        elseif hasLiveTarget and t.trivial then
            -- 怪太弱（低 8 级以上，或血量上限不到你的四分之一）：几下就死，挂审判不划算
            notes[#notes + 1] = string.format("目标太弱（%s）：不起手审判，直接%s", t.trivialWhy or "低等级", main)
            hudNote = "目标太弱（" .. (t.trivialWhy or "低等级") .. "）：直接" .. main
        else
            if pref == "智慧圣印" and has(SOW) then
                openerSeal, openerWhy = SOW, "设置为智慧"
            elseif pref == "十字军圣印" and has(SOTC) then
                openerSeal = SOTC
            elseif lowHp and db.lightSeal ~= false and has(SOL) then
                openerSeal = SOL
                openerWhy = string.format("血量 %d%%", math.floor(ctx.hpPct + 0.5))
            elseif lowMana and db.manaSeal ~= false and has(SOW) then
                openerSeal = SOW
                openerWhy = ctx.manaPct and string.format("蓝量 %d%%", math.floor(ctx.manaPct + 0.5)) or "蓝不够放圣光术"
            elseif has(SOTC) and (scope == "all" or (hasLiveTarget and (t.elite == true or t.isPlayer))) then
                openerSeal = SOTC       -- 「只对精英」时普通怪不起手十字军（低血光明、低蓝智慧不受影响）
            end
            if openerSeal and hasLiveTarget and hasJudgementOf(t.debuffs, openerSeal) then
                openerSeal = nil        -- 目标身上已经有这个审判效果
            end
        end
    end
    local opener = openerSeal ~= nil
    if opener then
        notes[#notes + 1] = string.format("起手%s：%s → 审判 → %s；战斗中换目标从%s重新开始",
            openerWhy and ("（" .. openerWhy .. "）") or "", openerSeal, main, openerSeal)
    end

    -- 5. 圣印序列从哪一格开始 --------------------------------------------
    local active, remaining = nil, nil
    if not ctx.buffsRestricted then
        active, remaining = findSeal(ctx.buffs)
    end
    -- 刚放过主圣印却读不到任何圣印光环：说明光环名字对不上或读取受限，
    -- 这种情况下不能再写「脱战补印」行，否则脱战连按会反复补印。
    local sealUnreadable = ctx.buffsRestricted == true
    if not sealUnreadable and active == nil and main ~= nil
        and ctx.lastCastSpell == main and ctx.lastCastAge ~= nil and ctx.lastCastAge < 20 then
        sealUnreadable = true
    end
    local canPreCast = not sealUnreadable and not ctx.inCombat

    local seq, variant
    local preSeal = nil
    if spec.id == "ret" and opener then
        variant = "chain"        -- 起手链：圣印和审判写在一条序列里（见下方逐行优先级）
    elseif main and clock then
        if twist then
            -- 圣印舞：主圣印挂两拍（两次神圣打击，约 20 秒），副圣印挂一拍（约 10 秒）引爆，再换回来。
            -- 主圣印始终是主角；换印只发生在神圣打击之后。
            if opener then
                -- 起手审判之后：先神圣打击（给审判落地的时间），再挂主圣印
                seq, variant = { clock, main, clock, clock, other }, "t4"
            elseif active == main and remaining and remaining >= Paladin.KEEP_SEAL_PLAIN then
                seq, variant = { clock, clock, other, clock, main }, "t2"   -- 主圣印还很长：直接接着打
            elseif not opener and remaining and remaining > Paladin.SEAL_REFRESH_AT
                and (active == other or active == main) then
                seq, variant = { clock, main, clock, clock, other }, "t3"   -- 开打后第一次神圣打击之后挂主圣印
            else
                seq, variant = { main, clock, clock, other, clock }, "t1"   -- 没圣印 / 起手审判之后：先挂主圣印
            end
        else
            if not opener and active == main and remaining and remaining >= Paladin.KEEP_SEAL_PLAIN then
                seq, variant = { clock, clock, main }, "k2"
                notes[#notes + 1] = string.format("%s还剩 %d 秒：先打%s，不重复补印", active, math.floor(remaining), clock)
            elseif not opener and active == main and remaining and remaining > Paladin.SEAL_REFRESH_AT then
                -- 还没到 4 秒：脱战不提前补，进战斗后第一次节拍技能之后再补
                seq, variant = { clock, main, clock }, "k3"
                notes[#notes + 1] = string.format("%s还剩 %d 秒：脱战不提前补，开打后第一次%s之后补", active, math.floor(remaining), clock)
            elseif opener or (active ~= nil and active ~= main) then
                -- 起手审判之后（身上挂着十字军 / 光明 / 智慧）：开打时神圣打击是好的，先打它再换主圣印。
                -- 如果主圣印放在最前面，第一轮两次神圣打击 13 秒就打完，主圣印还剩 17 秒就会被重放一次。
                seq, variant = { clock, main, clock }, "k4"
            else
                seq, variant = { main, clock, clock }, "k1"
            end
        end
    elseif main and canPreCast then
        -- 没有节拍技能（4 级前）：只在脱战且身上没有主圣印时补一次
        if active ~= main or (remaining ~= nil and remaining < 10) then
            preSeal = { main, cond = "[nocombat]" }
        end
    end

    -- 脱战补祝福（可选）
    local preBuff = nil
    if db.preBuff == true and not ctx.inCombat and not ctx.buffsRestricted and not hasBlessing(ctx.buffs) then
        local token = (spec.id == "holy") and "智慧祝福|力量祝福" or "力量祝福|王者祝福|智慧祝福"
        preBuff = { token, cond = "[nocombat]", self = true }
    end

    -- 6. 方案签名与序列标签 ----------------------------------------------
    local baseKey = table.concat({
        spec.id, main or "-", twist and other or "-", clock or "-", variant or "-",
        openerSeal or "", manaSave and "ms" or "", preSeal and "ps" or "", preBuff and "pb" or "",
        undead and "ud" or "",
    }, "|")
    -- 第二条链（mode="mana"）走的是起手链，不用标签；不能动主链的标签状态
    local tag = ((mode == nil or mode == "full") and ctx.seqTag) and ctx.seqTag(baseKey) or 900
    local seqItem = seq and { seq = seq, reset = "combat/" .. tostring(tag), min = 2 } or nil
    local judgeLine = (clock ~= JUDGE) and JUDGE or nil   -- 审判当节拍时已经在序列里了

    -- 7. 逐行优先级 -------------------------------------------------------
    local normal, shift = {}, {}
    local function add(list, item) if item ~= nil then list[#list + 1] = item end end

    add(normal, preBuff)
    add(normal, preSeal)

    -- 惩戒起手链（0.2.7）：起手圣印、审判、主圣印写进同一条序列，用审判当节拍。
    --   起手圣印 → 审判 → 主圣印 → 审判 → 审判 → 主圣印 → …
    --   * 主圣印一定排在一次「成功的审判」后面：起手圣印没审判出去之前，绝不会被主圣印顶掉；
    --     审判还在冷却时就挂着起手圣印等，神圣打击照常打。
    --   * 只对活着的敌对目标生效（[harm,nodead]）；换目标从头开始（reset=target），
    --     所以战斗中切到下一只怪，也是 起手圣印 → 审判 → 主圣印。
    --   * 不单独写「/cast 审判」：免得换目标时先把旧圣印审判掉，起手圣印反而要等 8 秒。
    --   * 神圣打击单独一行排在序列后面，冷却好就打，不再被序列卡住。
    if spec.id == "ret" and opener then
        local chain = { openerSeal, JUDGE, main }
        if twist then
            for _ = 1, 2 do
                chain[#chain + 1] = JUDGE; chain[#chain + 1] = JUDGE; chain[#chain + 1] = other
                chain[#chain + 1] = JUDGE; chain[#chain + 1] = main
            end
        else
            -- 每审判三次补一次主圣印（用户 12-06 23:13）：审判冷却 8 秒，约 24 秒补一次，补时圣印还剩 6 秒左右
            for _ = 1, 3 do
                chain[#chain + 1] = JUDGE; chain[#chain + 1] = JUDGE; chain[#chain + 1] = JUDGE; chain[#chain + 1] = main
            end
        end
        -- reset=target/20：换目标从头开始；另外整整 20 秒序列一招都没放出（没蓝、追不上怪、圣印过期后
        -- 审判放不出而卡住）也从头开始，先补起手圣印，审判就又能放了。正常打的时候序列最多隔 10 秒就放一招。
        -- 换目标不重来（用户 12-06 21:17：每换一个目标就重挂一套圣印，蓝扛不住）。
        -- 打完一场（脱战）或 12 秒没放出任何一招才从起手圣印重新开始：正常打时序列最多隔 8 秒（审判冷却）就放一招；
        -- 补印只留 6 秒余量，审判被耽误、圣印掉了时审判放不出会卡住，12 秒后先补起手圣印恢复。
        local chainItem = { seq = chain, reset = "combat/12", cond = "[harm,nodead]", min = 2 }
        add(normal, "愤怒之锤")
        if undead then add(normal, "驱邪术") end
        add(normal, chainItem)
        add(normal, HS)
        if not undead and not manaSave then add(normal, "驱邪术") end
        add(shift, "愤怒之锤"); add(shift, "奉献"); add(shift, "神圣愤怒")
        if undead then add(shift, "驱邪术") end
        add(shift, chainItem); add(shift, HS)
        if not undead then add(shift, "驱邪术") end
        seqItem, judgeLine = nil, nil
    end

    if spec.id == "prot" then
        add(normal, judgeLine); add(normal, "神圣之盾"); add(normal, seqItem)
        add(normal, "驱邪术"); add(normal, "愤怒之锤")
        add(shift, judgeLine); add(shift, "奉献"); add(shift, "神圣之盾"); add(shift, "神圣愤怒")
        add(shift, seqItem); add(shift, "驱邪术")
    elseif spec.id == "holy" then
        add(normal, judgeLine); add(normal, { "神圣震击", cond = "[harm]" }); add(normal, seqItem)
        if not manaSave then add(normal, "驱邪术") end
        add(normal, "愤怒之锤")
        add(shift, judgeLine); add(shift, "奉献"); add(shift, { "神圣震击", cond = "[harm]" })
        add(shift, "神圣愤怒"); add(shift, seqItem)
    elseif #normal > 0 and opener then
        -- 惩戒起手链已经写好
    else
        -- 惩戒：审判 > 愤怒之锤 > 神圣打击/圣印序列 > 驱邪术
        -- 开打前选中的是亡灵/恶魔：驱邪术提到神圣打击前面，蓝量低也照放。
        -- 其它目标：驱邪术垫底（战斗中换到亡灵目标时游戏会放行），蓝量低时不写。
        add(normal, judgeLine)
        add(normal, "愤怒之锤")
        if undead then add(normal, "驱邪术") end
        add(normal, seqItem)
        if not undead and not manaSave then add(normal, "驱邪术") end
        -- 群怪：审判后先铺奉献
        add(shift, judgeLine); add(shift, "奉献"); add(shift, "神圣愤怒"); add(shift, "愤怒之锤")
        if undead then add(shift, "驱邪术") end
        add(shift, seqItem)
        if not undead then add(shift, "驱邪术") end
    end

    -- 8. 说明文字 ---------------------------------------------------------
    local label
    local function shortSeal(n) return ((n or ""):gsub("圣印$", "")) end
    if spec.id == "ret" and opener then
        label = string.format("%s起手：%s → 审判 → %s", shortSeal(openerSeal), shortSeal(openerSeal), shortSeal(main))
            .. (twist and ("，与" .. shortSeal(other) .. "交替") or "")
    elseif not main then
        label = "还没学会圣印：只做普通攻击"
    elseif twist then
        label = string.format("圣印舞：%s两拍、%s一拍（跟着%s换印）", main, other, clock)
    elseif clock then
        label = string.format("常驻%s（两次%s后补印）", main, clock)
    else
        label = "常驻" .. main
    end

    return {
        key = baseKey .. "|" .. tostring(tag),
        label = label,
        hud = hudNote or label,     -- 提示条底部一行用的短说明
        notes = notes,
        branches = {
            normal = normal,
            shift = shift,
            ctrl = copyList(spec.branches.ctrl),
            alt = copyList(spec.branches.alt),
        },
        info = {
            main = main, other = twist and other or nil, twist = twist, clock = clock,
            opener = opener, openerSeal = openerSeal, manaSave = manaSave, lowHp = lowHp,
            lowManaDetected = lowManaDetected,
            undead = undead, variant = variant,
            twistTalent = twistTalent, seals = { SOC, SOR, SOTC, SOF, SOW, SOL },
        },
    }
end

-- 极缺蓝链：一直挂智慧圣印，只放审判（目标挂上智慧审判，平砍回蓝）。
-- 神圣打击、驱邪术、愤怒之锤都花蓝，这条链里不放。
-- 各套天赋的附加行：防护先放神圣之盾（冷却好就放，挡伤害、加仇恨）
local function specLines(spec, has)
    local out = {}
    if spec.id == "prot" and has("神圣之盾") then out[#out + 1] = "神圣之盾" end
    return out
end

local function withTail(spec, has, lead, seqItem)
    local list = {}
    for _, v in ipairs(specLines(spec, has)) do list[#list + 1] = v end
    for _, v in ipairs(lead or {}) do list[#list + 1] = v end
    list[#list + 1] = seqItem
    if has(HS) then list[#list + 1] = HS end
    return list
end

-- 常驻某个圣印：圣印, 审判, 审判, 审判 ×3（只回蓝 = 智慧，回血 / 保命 = 光明）
local function steadySealChain(ctx, spec, seal, name, kind, label)
    local known, removed = ctx.known or {}, ctx.removed or {}
    local function has(n) return known[n] ~= nil and not removed[n] end
    if not has(seal) or not has(JUDGE) then return nil end
    local chain = {}
    for _ = 1, 3 do
        chain[#chain + 1] = seal; chain[#chain + 1] = JUDGE; chain[#chain + 1] = JUDGE; chain[#chain + 1] = JUDGE
    end
    local icons = { seal, JUDGE }
    if spec.id == "prot" and has("神圣之盾") then table.insert(icons, 1, "神圣之盾") elseif has(HS) then icons[3] = HS end
    return {
        name = name, kind = kind, label = label, key = kind .. ":" .. seal,
        info = { main = seal, opener = false, variant = kind, icons = icons },
        branches = { normal = withTail(spec, has, nil, { seq = chain, reset = "combat/12", cond = "[harm,nodead]", min = 2 }) },
    }
end

-- 起手圣印审判一次，之后主圣印 + 审判节拍（防护 / 神圣的回蓝链：智慧 → 审判 → 主圣印）
local function openerSealChain(ctx, spec, openSeal, main, name, kind, label)
    local known, removed = ctx.known or {}, ctx.removed or {}
    local function has(n) return known[n] ~= nil and not removed[n] end
    if not has(openSeal) or not main or not has(JUDGE) then return nil end
    local chain = { openSeal, JUDGE, main }
    for _ = 1, 3 do chain[#chain + 1] = JUDGE; chain[#chain + 1] = JUDGE; chain[#chain + 1] = JUDGE; chain[#chain + 1] = main end
    return {
        name = name, kind = kind, label = label, key = kind .. ":" .. openSeal .. ">" .. main,
        info = { main = main, opener = true, openerSeal = openSeal, variant = kind, icons = { openSeal, JUDGE, main } },
        branches = { normal = withTail(spec, has, nil, { seq = chain, reset = "combat/12", cond = "[harm,nodead]", min = 2 }) },
    }
end

-- 群怪：奉献（天赋）+ 主圣印审判节拍（防护再加神圣之盾）+ 神圣打击
local function aoeChain(ctx, spec, main)
    local known, removed = ctx.known or {}, ctx.removed or {}
    local function has(n) return known[n] ~= nil and not removed[n] end
    if not has("奉献") or not main or not has(JUDGE) then return nil end
    local chain = {}
    for _ = 1, 3 do
        chain[#chain + 1] = main; chain[#chain + 1] = JUDGE; chain[#chain + 1] = JUDGE; chain[#chain + 1] = JUDGE
    end
    return {
        name = "群怪", kind = "aoe",
        label = "群怪：奉献 + " .. main .. " → 审判" .. (spec.id == "prot" and " + 神圣之盾" or " + 神圣打击"),
        key = "aoe:" .. main,
        info = { main = main, opener = false, variant = "aoe", icons = { "奉献", main, JUDGE } },
        branches = { normal = withTail(spec, has, { "奉献" }, { seq = chain, reset = "combat/12", cond = "[harm,nodead]", min = 2 }) },
    }
end

-- 圣骑士按天赋备几条链（按会的技能决定有几条），战斗中点提示条上的页签或按切换键换：
--   惩戒：输出（十字军 → 审判 → 命令）/ 回蓝（智慧 → 审判 → 命令）/ 只回蓝（常驻智慧 + 审判 + 神圣打击）
--         / 回血（常驻光明 + 审判 + 神圣打击）/ 群怪（奉献，学了才有）
--   防护：仇恨（主圣印 + 审判 + 神圣之盾）/ 群怪（奉献 + 神圣之盾）/ 回蓝（智慧 → 审判 → 主圣印）
--         / 保命（常驻光明 + 审判 + 神圣之盾）
--   神圣：输出 / 回蓝（智慧 → 审判 → 主圣印）/ 只回蓝 / 回血
-- 开打前蓝量低时默认选中「回蓝」，其余默认第一条；每场打完回到默认那条（玩家自己切过的不动）。
function Paladin.Plan(ctx, spec)
    local db = ctx.db or {}
    local multi = db.dualChain ~= false
    local plan = planCore(ctx, spec, multi and "full" or nil)
    plan.name = (spec.id == "prot") and "仇恨" or "输出"
    plan.kind = "main"
    if not multi then
        if plan.info and plan.info.manaSave then plan.name = "回蓝" end
        return plan
    end
    local main = plan.info and plan.info.main
    local extra = {}
    local function add(ch) if ch then extra[#extra + 1] = ch end end
    if spec.id == "ret" then
        local ok, p = pcall(planCore, ctx, spec, "mana")
        if ok and type(p) == "table" and p.info and p.info.opener then
            add({ name = "回蓝", kind = "low", label = p.label, key = p.key, info = p.info,
                branches = { normal = p.branches.normal } })
        end
        add(steadySealChain(ctx, spec, SOW, "只回蓝", "low", "只回蓝：常驻智慧 → 审判 + 神圣打击"))
        add(steadySealChain(ctx, spec, SOL, "回血", "heal", "回血：常驻光明 → 审判 + 神圣打击"))
        add(aoeChain(ctx, spec, main))
    elseif spec.id == "prot" then
        add(aoeChain(ctx, spec, main))
        add(openerSealChain(ctx, spec, SOW, main, "回蓝", "low",
            "回蓝：智慧 → 审判 → " .. tostring(main) .. "，神圣之盾照放"))
        add(steadySealChain(ctx, spec, SOL, "保命", "heal", "保命：常驻光明 → 审判 + 神圣之盾"))
    else
        add(openerSealChain(ctx, spec, SOW, main, "回蓝", "low", "回蓝：智慧 → 审判 → " .. tostring(main)))
        add(steadySealChain(ctx, spec, SOW, "只回蓝", "low", "只回蓝：常驻智慧 → 审判 + 神圣打击"))
        add(steadySealChain(ctx, spec, SOL, "回血", "heal", "回血：常驻光明 → 审判 + 神圣打击"))
    end
    local keys = {}
    for _, ch in ipairs(extra) do keys[#keys + 1] = tostring(ch.key) end
    plan.extra = extra
    plan.alt = extra[1]
    plan.home = 1
    if plan.info and plan.info.lowManaDetected then
        for i, ch in ipairs(extra) do
            if ch.kind == "low" then
                plan.home = i + 1
                plan.notes = plan.notes or {}
                table.insert(plan.notes, 1, "开打前蓝量偏低：默认用" .. ch.name .. "链")
                break
            end
        end
    end
    plan.key = plan.key .. "|extra:" .. table.concat(keys, ",") .. "|home:" .. plan.home
    return plan
end

Profiles.PLANNERS.paladin = Paladin.Plan

-- ===========================================================================
-- 通用规划器（0.5）：圣骑士以外的 8 个职业
-- ===========================================================================
-- 每套天赋写一份「链」的说明（下面的 CHAINS），规划器在脱战时按
--   * 法术本里学会了什么（天赋技能没点就自动跳过：虹吸生命、吸血鬼的拥抱、预谋、虫群…）
--   * 天赋（{ "技能", talent = "天赋名" }）、主手武器（匕首才用伏击 / 背刺）
--   * 目标状态（残血 / 太弱不上 DoT 和流血；机械、元素生物不上流血和毒）
--   * 自己的法力（开打前就缺蓝时，第一条直接用缺蓝链）
-- 生成两条链：第一条按开打前的状态定，第二条用切换键切过去。
--
-- 链的写法：
--   pre    : 每次按键先试的技能（触发技、斩杀、潜行起手、变形、冷却好就放的大招）
--   opener : 每个目标只放一次的起手（换目标从头开始）
--   body   : 起手之后循环维持的部分（DoT、流血、连击点终结技 + 填充），重复到宏写满为止
--   filler : 填充技能（序列等冷却时、或者目标残血不上 DoT 时用）
--   quick  : 目标残血 / 太弱时代替起手和维持（默认就是 filler）
--   post   : 最后才试的（近战兜底等）
--   second : 第二条链 { kind = "low"（缺蓝，法力职业）| "aoe"（群怪）| "burst"（爆发，带上主链）, name = … }

local Generic = {}
NS.GenericPlanner = Generic

local MACRO_BUDGET = 255
local NO_BLEED = { ["机械"] = true, ["元素生物"] = true, Mechanical = true, Elemental = true }

local function stealthOpen(cond)
    -- 匕首：伏击；否则偷袭。预谋（天赋）先放。
    return {
        { "预谋", talent = "预谋", cond = cond or "[stealth]" },
        { "伏击", dagger = true, cond = cond or "[stealth]" },
        { "偷袭", cond = cond or "[stealth]" },
    }
end

local function rep(name, n)
    local out = {}
    for i = 1, n do out[i] = name end
    return out
end

local function join(...)
    local out = {}
    for _, list in ipairs({ ... }) do
        for _, v in ipairs(list) do out[#out + 1] = v end
    end
    return out
end

-- 0.8：按《魔兽世界：无限》的职业改动重写（17173 职业解析、11 月 5 日蓝贴）：
--   战士 乘胜追击（20 级新技能）、猛击有 15 秒冷却、雷霆一击防御姿态可用、嗜血前置死亡之愿、盾墙
--   法师 霜火之箭（40 级）、冰枪术（8 秒冷却，与火焰冲击共享）、奥术冲击（奥术 11 点，叠层）
--   猎人 瞄准射击 20 级人人会、与多重射击共享冷却；召唤雄鹰（兽王 16 点，与奥术射击共享冷却）；狙击（射击 31 点）
--   盗贼 捅刺（24 级，5 能量 10 秒冷却）、毁伤（奇袭 21 点，双匕首）、毒针（奇袭 31 点终结技）、死亡印记；
--        剔骨在新客户端可能叫「刺骨」，两个名字都写上
--   牧师 吸血鬼的拥抱改成 30 秒 / 1 分钟冷却、噬灵瘟疫人人会；治疗天赋不做
--   术士 痛苦诅咒并进「灾祸」（名字未定，几个写法都试）；折磨（痛苦 31 点持续伤害）、烧尽（毁灭 31 点）
--   德鲁伊 精灵之火变形后也能放；割伤（42 级熊）、裂伤（天赋）；枭兽形态可放所有非治疗法术；日月之蚀：愤怒缩短星火术
--   萨满 风暴打击 16 点（冷却 6 秒）、先知之怒（增强 31 点）、火焰新星改成法术；恢复不做
local SINISTER = "邪恶攻击"
local EVISCERATE = "剔骨|刺骨"
local CURSE = "痛苦诅咒|灾祸：痛苦|痛苦灾祸"
local MUTILATE = { "毁伤", dagger = true, orElse = "邪恶攻击" }

Generic.CHAINS = {
    ["WARRIOR/arms"] = {
        pre = { { "冲锋", cond = "[nocombat]" }, "乘胜追击", "斩杀", "压制", "致死打击", "猛击", "旋风斩" },
        opener = { { "撕裂", noBleed = true } },
        body = { "英勇打击", "英勇打击", "英勇打击" },
        filler = "英勇打击", fillerLine = false,
        extras = {
            { kind = "aoe", name = "群怪", pre = { "乘胜追击", "斩杀", "横扫攻击", "旋风斩", "顺劈斩", "雷霆一击", "致死打击" } },
            { kind = "burst", name = "爆发", pre = { { "鲁莽", cond = "[combat]" }, { "死亡之愿", cond = "[combat]" } } },
        },
    },
    ["WARRIOR/fury"] = {
        pre = { { "冲锋", cond = "[nocombat]" }, "乘胜追击", "斩杀", "嗜血", "怒击", "旋风斩" },
        filler = "英勇打击",
        extras = {
            { kind = "aoe", name = "群怪", pre = { "乘胜追击", "斩杀", "旋风斩", "顺劈斩", "嗜血" } },
            { kind = "burst", name = "爆发", pre = { { "死亡之愿", cond = "[combat]" }, { "鲁莽", cond = "[combat]" } } },
        },
    },
    ["WARRIOR/prot"] = {
        mainName = "仇恨",
        pre = { "复仇", "盾牌猛击", "盾牌格挡", "乘胜追击" },
        opener = { "挫志怒吼" },
        body = { "破甲攻击", "破甲攻击", "破甲攻击", "破甲攻击", "破甲攻击" },
        filler = "破甲攻击", fillerLine = false,
        extras = {
            { kind = "aoe", name = "群怪", pre = { "复仇", "雷霆一击", "挫志怒吼", "顺劈斩", "盾牌猛击" } },
            { kind = "defense", name = "保命", inherit = true,
                pre = { { "盾墙|盾牌墙", cond = "[combat]" }, { "破釜沉舟", cond = "[combat]" }, "盾牌格挡" } },
        },
    },

    ["MAGE/frost"] = {
        opener = { "霜火之箭" },
        filler = "寒冰箭", post = { "冰枪术", "火焰冲击" },
        extras = {
            { kind = "low", name = "回蓝", filler = "!射击" },
            { kind = "aoe", name = "群怪", pre = { "冰霜新星", "魔爆术" } },
        },
    },
    ["MAGE/fire"] = {
        pre = { { "炎爆术", cond = "[nocombat]" } },
        filler = "火球术", post = { "火焰冲击" },
        extras = {
            { kind = "low", name = "回蓝", filler = "!射击" },
            { kind = "aoe", name = "群怪", pre = { "冲击波", "魔爆术" } },
        },
    },
    ["MAGE/arcane"] = {
        -- 奥术冲击叠到三层再用奥术飞弹；没学奥术冲击（11 点前）就是奥术飞弹 + 寒冰箭
        body = { "奥术冲击", "奥术冲击", "奥术冲击", "奥术飞弹" },
        filler = "奥术飞弹", post = { "寒冰箭|火球术", "火焰冲击" },
        extras = {
            { kind = "low", name = "回蓝", filler = "!射击" },
            { kind = "aoe", name = "群怪", pre = { "冰霜新星", "魔爆术" } },
        },
    },

    ["HUNTER/mm"] = {
        pre = { "!自动射击", "瞄准射击", "狙击|狙击射击" },
        opener = { "猎人印记" },
        body = { { "毒蛇钉刺", noBleed = true }, "奥术射击", "奥术射击" },
        filler = "奥术射击", fillerLine = false,
        post = { "猫鼬撕咬", "猛禽一击" },
        extras = {
            { kind = "low", name = "回蓝", pre = { "!自动射击" }, post = { "猫鼬撕咬", "猛禽一击" } },
            { kind = "aoe", name = "群怪", pre = { "!自动射击", "多重射击", "乱射" } },
        },
    },
    ["HUNTER/bm"] = {
        pre = { "!自动射击", "召唤雄鹰", "瞄准射击" },
        opener = { "猎人印记" },
        body = { { "毒蛇钉刺", noBleed = true }, "奥术射击", "奥术射击" },
        filler = "奥术射击", fillerLine = false,
        post = { "猫鼬撕咬", "猛禽一击" },
        extras = {
            { kind = "low", name = "回蓝", pre = { "!自动射击" }, post = { "猫鼬撕咬", "猛禽一击" } },
            { kind = "aoe", name = "群怪", pre = { "!自动射击", "多重射击", "乱射" } },
        },
    },
    ["HUNTER/surv"] = {
        pre = { "!自动射击", "反击", "瞄准射击" },
        opener = { "猎人印记" },
        body = { { "毒蛇钉刺", noBleed = true }, "奥术射击", "奥术射击" },
        filler = "奥术射击", fillerLine = false,
        post = { "陆行鸟踢击", "猫鼬撕咬", "猛禽一击" },
        extras = {
            { kind = "low", name = "回蓝", pre = { "!自动射击", "反击" }, post = { "陆行鸟踢击", "猫鼬撕咬", "猛禽一击" } },
            { kind = "aoe", name = "群怪", pre = { "!自动射击", "多重射击", "乱射" } },
        },
    },

    ["ROGUE/combat"] = {
        pre = join(stealthOpen(), { "还击", "捅刺" }),
        body = { SINISTER, SINISTER, "切割", SINISTER, SINISTER, SINISTER, EVISCERATE },
        loops = 1, filler = SINISTER, fillerLine = false,
        quick = { EVISCERATE, SINISTER },
        extras = {
            { kind = "burst", name = "爆发", pre = { { "剑刃乱舞", cond = "[combat]" }, { "冲动", cond = "[combat]" }, { "死亡印记", cond = "[combat]" } } },
            { kind = "boss", name = "首领", inherit = true,
                body = { SINISTER, SINISTER, "切割", SINISTER, SINISTER, SINISTER, "割裂", SINISTER, SINISTER, SINISTER, SINISTER, SINISTER, EVISCERATE } },
        },
    },
    ["ROGUE/assassination"] = {
        pre = join(stealthOpen(), { "还击", "捅刺" }),
        -- 毁伤（双匕首，一次 2 连击点）；没有匕首就用邪恶攻击。毒针（31 点）在切割之后补
        body = { MUTILATE, MUTILATE, "切割", MUTILATE, "毒针", MUTILATE, MUTILATE, EVISCERATE },
        loops = 1, filler = SINISTER, fillerLine = false,
        quick = { EVISCERATE, MUTILATE },
        extras = {
            { kind = "burst", name = "爆发", pre = { { "冷血", cond = "[combat]" }, { "死亡印记", cond = "[combat]" } } },
            { kind = "boss", name = "首领", inherit = true,
                body = { MUTILATE, MUTILATE, "切割", MUTILATE, MUTILATE, "割裂", MUTILATE, "毒针", MUTILATE, MUTILATE, EVISCERATE } },
        },
    },
    ["ROGUE/subtlety"] = {
        pre = join(stealthOpen(), { "鬼魅攻击", "捅刺" }),
        body = { "出血|邪恶攻击", "出血|邪恶攻击", "切割", "出血|邪恶攻击", "出血|邪恶攻击", "出血|邪恶攻击", EVISCERATE },
        loops = 1, filler = "出血|邪恶攻击", fillerLine = false,
        quick = { EVISCERATE, "出血|邪恶攻击" },
        extras = {
            { kind = "burst", name = "爆发", pre = { { "冷血", cond = "[combat]" }, { "死亡印记", cond = "[combat]" } } },
            { kind = "boss", name = "首领", inherit = true,
                body = { "出血|邪恶攻击", "出血|邪恶攻击", "切割", "出血|邪恶攻击", "出血|邪恶攻击", "出血|邪恶攻击", "割裂",
                    "出血|邪恶攻击", "出血|邪恶攻击", "出血|邪恶攻击", "出血|邪恶攻击", "出血|邪恶攻击", EVISCERATE } },
        },
    },

    ["PRIEST/shadow"] = {
        -- 吸血鬼的拥抱：无限改成 30 秒效果、1 分钟冷却，冷却好就放；噬灵瘟疫人人会，冷却好就放
        pre = { { "暗影形态", cond = "[noform]" }, "吸血鬼的拥抱", "心灵震爆", "噬灵瘟疫" },
        body = { "暗言术：痛", "精神鞭笞|惩击", "精神鞭笞|惩击", "精神鞭笞|惩击", "精神鞭笞|惩击" },
        filler = "精神鞭笞|惩击",
        extras = {
            { kind = "low", name = "回蓝", filler = "!射击" },
            { kind = "defense", name = "保命", inherit = true, pre = { { "真言术：盾", cond = "[@player]" } } },
        },
    },

    ["WARLOCK/affliction"] = {
        opener = { CURSE, "虹吸生命" },
        body = { "腐蚀术", "折磨", "暗影箭", "暗影箭", "暗影箭", "暗影箭", "暗影箭" },
        filler = "暗影箭",
        extras = {
            { kind = "low", name = "回蓝", filler = "!射击" },
            { kind = "heal", name = "回血", body = { "腐蚀术", "吸取生命", "吸取生命", "吸取生命" }, filler = "吸取生命", fillerLine = false },
        },
    },
    ["WARLOCK/destruction"] = {
        pre = { "燃烧" },
        body = { "献祭", "烧尽|暗影箭", "烧尽|暗影箭", "烧尽|暗影箭", "烧尽|暗影箭" },
        filler = "烧尽|暗影箭",
        extras = {
            { kind = "low", name = "回蓝", filler = "!射击" },
            { kind = "heal", name = "回血", body = { "腐蚀术", "吸取生命", "吸取生命", "吸取生命" }, filler = "吸取生命", fillerLine = false },
        },
    },
    ["WARLOCK/demonology"] = {
        opener = { CURSE },
        body = { "腐蚀术", "献祭", "暗影箭", "暗影箭", "暗影箭", "暗影箭" },
        filler = "暗影箭",
        extras = {
            { kind = "low", name = "回蓝", filler = "!射击" },
            { kind = "heal", name = "回血", body = { "腐蚀术", "吸取生命", "吸取生命", "吸取生命" }, filler = "吸取生命", fillerLine = false },
        },
    },

    ["DRUID/feral_cat"] = {
        pre = { { "猎豹形态", cond = "[noform]" }, { "突袭|毁灭", cond = "[stealth]" } },
        opener = { "精灵之火（野性）|精灵之火" },
        body = { { "斜掠", noBleed = true }, "爪击", "爪击", "爪击", "凶猛撕咬" },
        filler = "爪击", fillerLine = false,
        quick = { "凶猛撕咬", "爪击" },
        extras = {
            { kind = "burst", name = "爆发", pre = { { "猛虎之怒", cond = "[combat]" } } },
            { kind = "boss", name = "首领", inherit = true,
                body = { { "斜掠", noBleed = true }, "爪击", "爪击", "爪击", { "撕扯", noBleed = true }, "爪击", "爪击", "爪击", "凶猛撕咬" } },
        },
    },
    ["DRUID/feral_bear"] = {
        mainName = "仇恨",
        pre = { { "巨熊形态|熊形态", cond = "[noform]" }, "裂伤", "原始撕咬", "重殴" },
        opener = { "挫志咆哮", "精灵之火（野性）|精灵之火" },
        body = { "割伤", "割伤", "割伤", "横扫", "横扫" },
        loops = 2, filler = "横扫", fillerLine = false,
        extras = {
            { kind = "aoe", name = "群怪", pre = { { "巨熊形态|熊形态", cond = "[noform]" }, "横扫", "挫志咆哮", "原始撕咬", "重殴" } },
            { kind = "defense", name = "保命", inherit = true, pre = { { "狂暴回复", cond = "[combat]" } } },
        },
    },
    ["DRUID/balance"] = {
        -- 日月之蚀：愤怒缩短星火术施法时间，所以愤怒、星火术交替
        pre = { { "枭兽形态", cond = "[noform]" }, { "星火术", cond = "[nocombat]" } },
        body = { "月火术", "虫群", "愤怒", "星火术", "愤怒", "星火术" },
        filler = "愤怒",
        extras = {
            { kind = "low", name = "回蓝", filler = "愤怒" },
            { kind = "defense", name = "保命", inherit = true, pre = { { "树皮术", cond = "[combat]" } } },
        },
    },

    ["SHAMAN/elemental"] = {
        body = { "烈焰震击", "闪电箭", "闪电箭", "闪电箭", "闪电箭" },
        filler = "闪电箭",
        extras = {
            { kind = "aoe", name = "群怪", pre = { "闪电链" }, filler = "闪电箭" },
        },
    },
    ["SHAMAN/enhancement"] = {
        pre = { "风暴打击" },
        body = { "烈焰震击", "大地震击", "大地震击" },
        filler = "大地震击", fillerLine = false,
        extras = {
            { kind = "aoe", name = "群怪", pre = { "风暴打击", "火焰新星|火焰新星图腾", "闪电链", "大地震击" } },
            { kind = "burst", name = "爆发", pre = { { "先知之怒", cond = "[combat]" } } },
        },
    },
}

-- 一个条目在这个角色、这个目标身上能不能用；能用返回技能名（"甲|乙" 取第一个学会的），不能用返回 nil
local function resolve(tok, ctx)
    local t = ctx.target or {}
    local known, removed = ctx.known or {}, ctx.removed or {}
    local name = type(tok) == "table" and tok[1] or tok
    if type(name) ~= "string" then return nil end
    if type(tok) == "table" then
        local ok = true
        if tok.talent and not (ctx.hasTalent and ctx.hasTalent(tok.talent)) then ok = false end
        if tok.noTalent and ctx.hasTalent and ctx.hasTalent(tok.noTalent) then ok = false end
        if tok.dagger and ctx.mainDagger == false then ok = false end
        if tok.noBleed and t.exists and t.hostile and t.creatureType and NO_BLEED[t.creatureType] then ok = false end
        if not ok then
            -- 条件不满足：有备选就用备选（比如没匕首时毁伤换成邪恶攻击）
            if tok.orElse then return resolve(tok.orElse, ctx) end
            return nil
        end
    end
    local bang = name:sub(1, 1) == "!" and "!" or ""
    for alt in name:gsub("^!", ""):gmatch("[^|]+") do
        if known[alt] and not removed[alt] then return alt, bang end
    end
    if type(tok) == "table" and tok.orElse then return resolve(tok.orElse, ctx) end
    return nil
end

-- 把一组条目变成宏条目（没学会的去掉）
local function lineItems(list, ctx, out, names)
    for _, tok in ipairs(list or {}) do
        local name, bang = resolve(tok, ctx)
        if name then
            local cond = type(tok) == "table" and tok.cond or nil
            out[#out + 1] = cond and { bang .. name, cond = cond } or (bang .. name)
            if names then names[#names + 1] = name end
        end
    end
end

local function seqNames(list, ctx)
    local out = {}
    for _, tok in ipairs(list or {}) do
        local name = resolve(tok, ctx)
        if name then out[#out + 1] = name end
    end
    return out
end

-- 估算一段宏的字节数（和 Core.BuildPriorityBranch 的写法一致），用来决定维持部分能重复几轮
local function lineBytes(item)
    if type(item) == "string" then return #"/cast " + #item + 1 end
    if item.seq then
        local n = #"/castsequence " + #(item.cond or "") + 1 + #("reset=" .. tostring(item.reset or "")) + 1
        for _, s in ipairs(item.seq) do n = n + #s + 1 end
        return n
    end
    return #"/cast " + #(item.cond or "") + 1 + #(item[1] or "") + 1
end

local function rawBytes(spec, db)
    local n = 0
    if db.autoTarget then n = n + #"/targetenemy [noharm][dead]" + 1 end
    if spec.autoAttack then n = n + (spec.stealth and #"/startattack [nostealth]" or #"/startattack") + 1 end
    if spec.petAttack then n = n + #"/petattack" + 1 end
    if spec.protectChannel then n = n + #"/stopmacro [channeling]" + 1 end
    return n
end

local function distinct(list, max)
    local out, seen = {}, {}
    for _, n in ipairs(list) do
        if not seen[n] then seen[n] = true; out[#out + 1] = n end
        if max and #out >= max then break end
    end
    return out
end

-- 按一份链说明生成主力分支的条目
--   opts.skip : true = 目标残血 / 太弱，不上起手和维持
local function buildChain(def, spec, ctx, opts)
    local db = ctx.db or {}
    local items, shown = {}, {}
    -- 说明和图标只取「真正在打」的技能：带 [nocombat] / [stealth] / [noform] 的准备动作不算
    local preNames = {}
    lineItems(def.pre, ctx, items, preNames)
    local k = 0
    for _, tok in ipairs(def.pre or {}) do
        if resolve(tok, ctx) then
            k = k + 1
            local cond = type(tok) == "table" and tok.cond or ""
            if not (cond:find("nocombat", 1, true) or cond:find("stealth", 1, true) or cond:find("noform", 1, true)) then
                shown[#shown + 1] = preNames[k]
            end
        end
    end
    local head = seqNames(def.opener, ctx)
    local body = seqNames(def.body, ctx)
    local filler = def.filler and resolve(def.filler, ctx) or nil
    -- 只有起手、没有循环部分（比如冰法的霜火之箭）：后面接填充技能，不然起手那招会被一直重复
    if #body == 0 and #head > 0 and filler then
        body = { filler, filler, filler, filler }
    end
    local usedSeq = false

    if not opts.skip and (#head + #body) > 0 then
        -- 维持部分尽量多重复几轮（宏写得下就行），起手只在最前面一次
        local before = rawBytes(spec, db)
        for _, it in ipairs(items) do before = before + lineBytes(it) end
        local after = 0
        if filler and def.fillerLine ~= false then after = after + lineBytes(filler) end
        local postItems = {}
        lineItems(def.post, ctx, postItems)
        for _, it in ipairs(postItems) do after = after + lineBytes(it) end

        local loops = def.loops or 4
        local seq
        while loops >= 1 do
            seq = {}
            for _, n in ipairs(head) do seq[#seq + 1] = n end
            for _ = 1, (#body > 0 and loops or 0) do
                for _, n in ipairs(body) do seq[#seq + 1] = n end
            end
            local item = { seq = seq, reset = "target/20", cond = "[harm,nodead]", min = 2 }
            if before + lineBytes(item) + after <= MACRO_BUDGET or loops == 1 then break end
            loops = loops - 1
        end
        -- 一轮都写不下、填充技能又已经在循环里：单独那行填充就不要了
        local dropFiller = false
        if filler and def.fillerLine ~= false then
            local item = { seq = seq, reset = "target/20", cond = "[harm,nodead]", min = 2 }
            if before + lineBytes(item) + after > MACRO_BUDGET then
                for _, n in ipairs(body) do if n == filler then dropFiller = true end end
            end
        end
        if #distinct(seq) >= 2 then
            items[#items + 1] = { seq = seq, reset = "target/20", cond = "[harm,nodead]", min = 2 }
            -- 有起手链时说明写起手链本身
            shown = distinct(seq, 3)
            usedSeq = true
        elseif #seq >= 1 then
            items[#items + 1] = seq[1]
            shown[#shown + 1] = seq[1]
        end
        if filler and def.fillerLine ~= false and not dropFiller then items[#items + 1] = (type(def.filler) == "string" and def.filler:sub(1, 1) == "!" and "!" or "") .. filler end
    else
        local quick = def.quick or (def.filler and { def.filler }) or {}
        lineItems(quick, ctx, items, shown)
    end
    lineItems(def.post, ctx, items, shown)
    if not usedSeq and filler and #items == 0 then items[1] = filler; shown[1] = filler end
    return items, distinct(shown, 3), usedSeq, head
end

local function serialize(items)
    local parts = {}
    for _, it in ipairs(items) do
        if type(it) == "string" then parts[#parts + 1] = it
        elseif it.seq then parts[#parts + 1] = "{" .. (it.reset or "") .. ":" .. table.concat(it.seq, ",") .. "}"
        else parts[#parts + 1] = (it.cond or "") .. (it[1] or "") end
    end
    return table.concat(parts, ";")
end

local function copyBranch(list)
    local out = {}
    for i, v in ipairs(list or {}) do out[i] = v end
    return out
end

function Generic.Plan(ctx, spec)
    local def = spec.chains
    if not def then return nil end
    local db = ctx.db or {}
    local t = ctx.target or {}
    local notes = {}
    local hasLiveTarget = t.exists and t.hostile and not t.dead

    -- 目标残血 / 太弱：不上起手和 DoT，直接打
    local skip, why = false, nil
    if hasLiveTarget and t.lowHp then
        skip, why = true, "目标残血"
    elseif hasLiveTarget and t.trivial then
        skip, why = true, "目标太弱（" .. (t.trivialWhy or "低等级") .. "）"
    end

    -- 开打前就缺蓝：第一条直接用缺蓝链
    local usesMana = spec.usesManaResolved == true
    local fillerName = def.filler and resolve(def.filler, ctx) or nil
    local lowMana = false
    if usesMana then
        local line = db.selfLowManaPct or 25
        lowMana = (ctx.manaPct ~= nil and ctx.manaPct < line)
            or (ctx.manaPct == nil and fillerName and ctx.noManaFor and ctx.noManaFor(fillerName) == true) or false
    end

    local items, shown, usedSeq, head = buildChain(def, spec, ctx, { skip = skip })
    local extrasDef = def.extras or (def.second and { def.second }) or {}
    local sk = extrasDef[1] and extrasDef[1].kind
    local main = { items = items, shown = shown, usedSeq = usedSeq, kind = "main",
        name = def.mainName or ((sk == "low") and "输出" or (sk == "burst") and "常规" or "单体") }

    local extras = {}
    if db.dualChain ~= false then
        for _, sd in ipairs(extrasDef) do
            local sdef
            if sd.kind == "burst" or sd.inherit then
                -- 爆发：先开爆发技能，其余和主链一样
                sdef = {}
                for k, v in pairs(def) do sdef[k] = v end
                -- 爆发是战斗中切过去用的：潜行起手那几行不要，省出宏长度
                local rest, seen = {}, {}
                for _, tok in ipairs(sd.pre or {}) do seen[type(tok) == "table" and tok[1] or tok] = true end
                for _, tok in ipairs(def.pre or {}) do
                    local cond = type(tok) == "table" and tok.cond or ""
                    local nm = type(tok) == "table" and tok[1] or tok
                    -- 战斗中切过去用的链：脱战 / 潜行才有用的行（冲锋、炎爆、潜行起手）不要，省出宏长度
                    if not cond:find("stealth", 1, true) and not cond:find("nocombat", 1, true)
                        and not (cond:find("noform", 1, true) and spec.usesManaResolved)
                        and not seen[nm] then rest[#rest + 1] = tok end
                end
                sdef.pre = join(sd.pre or {}, rest)
                -- 链说明里另写了的部分覆盖主链（比如首领链换成带割裂的循环）
                for _, k in ipairs({ "opener", "body", "filler", "quick", "post", "loops" }) do
                    if sd[k] ~= nil then sdef[k] = sd[k] end
                end
            else
                sdef = { pre = sd.pre, opener = sd.opener, body = sd.body, filler = sd.filler, post = sd.post, quick = sd.quick,
                    fillerLine = sd.fillerLine, loops = sd.loops }
            end
            local sItems, sShown, sSeq = buildChain(sdef, spec, ctx,
                { skip = skip or ((sd.kind == "low" or sd.kind == "aoe") and not sd.body and not sd.opener) })
            if #sItems > 0 then
                extras[#extras + 1] = { items = sItems, shown = sShown, name = sd.name or "其它", usedSeq = sSeq, kind = sd.kind }
            end
        end
    end
    -- 开打前就缺蓝：默认选中回蓝链（每场打完也回到它）
    local home = 1
    if lowMana then
        for i, ch in ipairs(extras) do
            if ch.kind == "low" then
                home = i + 1
                notes[#notes + 1] = "开打前蓝量偏低：默认用" .. ch.name .. "链"
                break
            end
        end
    end

    local function labelOf(chain)
        local names = table.concat(chain.shown or {}, " → ")
        if chain.usedSeq then return chain.name .. "：" .. names end
        return chain.name .. "：" .. (names ~= "" and names or "普通攻击")
    end
    local label = labelOf(main)
    local hud = label
    if skip then
        notes[#notes + 1] = why .. "：不上起手和持续伤害，直接打"
        hud = why .. "：直接" .. (main.shown[1] or "打")
    elseif main.usedSeq and #head > 0 then
        notes[#notes + 1] = "每个目标起手一次：" .. table.concat(head, " → ") .. "；换目标从头开始"
    end

    local extraKeys = {}
    for _, ch in ipairs(extras) do extraKeys[#extraKeys + 1] = serialize(ch.items) end
    local plan = {
        key = "generic|" .. spec.id .. "|" .. serialize(main.items) .. "|extra:" .. table.concat(extraKeys, "/") .. "|home:" .. home,
        name = main.name,
        kind = "main",
        home = home,
        label = label,
        hud = hud,
        notes = notes,
        branches = {
            normal = main.items,
            shift = copyBranch(spec.branches.shift),
            ctrl = copyBranch(spec.branches.ctrl),
            alt = copyBranch(spec.branches.alt),
        },
        info = { icons = main.shown, opener = main.usedSeq and #head > 0, variant = "generic", lowMana = lowMana, skip = skip },
    }
    plan.extra = {}
    for _, ch in ipairs(extras) do
        plan.extra[#plan.extra + 1] = {
            name = ch.name, label = labelOf(ch), key = serialize(ch.items), kind = ch.kind or "low",
            info = { icons = ch.shown },
            branches = { normal = ch.items },
        }
    end
    plan.alt = plan.extra[1]
    return plan
end

Profiles.PLANNERS.generic = Generic.Plan

-- 治疗天赋不做（用户 12-07）：去掉神圣骑、神圣 / 戒律牧、恢复萨满；点了治疗天赋的号自动识别成点数第二多的那套，
-- 都没有就用这个职业的默认（惩戒 / 暗影 / 元素）
local HEALER_SPECS = { PALADIN = { holy = true }, PRIEST = { holy_disc = true }, SHAMAN = { restoration = true } }
for classFile, cp in pairs(Profiles.CLASSES) do
    local drop = HEALER_SPECS[classFile]
    if drop then
        for i = #cp.specs, 1, -1 do
            if drop[cp.specs[i].id] then table.remove(cp.specs, i) end
        end
    end
end

-- 把链说明挂到各套天赋上；法力职业标记（德鲁伊猫熊不用蓝）
for classFile, cp in pairs(Profiles.CLASSES) do
    for _, spec in ipairs(cp.specs) do
        if spec.usesMana ~= nil then
            spec.usesManaResolved = spec.usesMana
        else
            spec.usesManaResolved = cp.usesMana == true
        end
        local def = Generic.CHAINS[classFile .. "/" .. spec.id]
        if def and not spec.planner then
            spec.chains = def
            spec.planner = "generic"
        end
    end
end
