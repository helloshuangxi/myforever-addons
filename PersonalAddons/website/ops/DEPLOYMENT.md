# 我的无限双插件官网部署

## 2026-12-07 MyForeverChat 0.10.14

点击附近说话／喊话泡泡改为打开发言者私聊；插件内输入框支持 `/` 指令（受保护指令放入原生聊天框由玩家回车执行）。用户本机试用后确认发布。首次 `sync_release.py --publish --reuse-current` 因 `ops/production-before.json` 仍指向旧版 `20261205T102238Z` 被服务器拒绝并自动回滚（线上未变）；按服务器 `20261207T062446Z` 当前发布目录的逐文件 SHA-256 刷新基线后，仅 6 个变更文件，`deploy.py --reuse-current` 部署标识 `20261207T074043Z`。新包 `MyForeverChat-0.10.14-Trial.zip` 153,537 字节、38 个白名单文件，SHA-256 `4f8274f8815c2fac48d188b861c22f65b7efaf748673588deccf7878d4ef47f4`。`verify_live.py` 公网核验通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口）；本机外网另核对 `/latest.json` 为 0.10.14、`/chat/` 显示新版本、新 ZIP 下载 SHA-256 一致、旧 0.10.13 包仍可下载。Lua 5.1 编译与聊天界面 793 项模拟检查通过；泡泡私聊与各类指令未在游戏中逐项实测。

## 2026-12-07 全插件界面层级批次与管理器 0.8.0 发布

所有插件加入共享界面层级设置（默认低，不挡背包和系统菜单；`/myui layer` 切换），修复聊天与世界向导在 Lua 5.1 下超过 60 个上值的进游戏报错。官网同步微信式聊天 `0.10.13`、商业技能助手 `0.5.1`、世界向导 `0.9.1`、目标选择 `0.3.3`，新增一键输出 `/onekey/`（`0.8.1`，首次公开，新脚本 `ops/sync_addon_release.py --addon onekey`）；玩家行为采集 `0.2.2`、个人宏工坊 `0.2.4`、随身手册 `0.1.2` 走 GitHub 预发行 `suite-2026.12.07`。管理器 `0.8.0` 新增一键输出，三平台安装器与自身更新源同步。滚轮圣印按用户要求未纳入本批。

部署与 GitHub 发行因本机自动权限检查拦截，由用户执行 `PersonalAddons/releases/suite-20261207-publish.sh` 完成。117 个 MyForever Lua 文件 Lua 5.1 编译 0 失败，97 套离线模拟 96 套通过（Details 未安装除外），网站发布回归全过，管理器 62 + 18 项回归通过。部署后 `verify_live.py` 逐字节核对 207 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口）；GitHub 发行 22 个资产大小与 SHA-256 与本地一致。旧包全部保留。功能未逐项游戏实测；Windows 与 Intel Mac 未真机测试。

## 2026-12-05 目标选择 0.3.1 同步发布

强化友方增益 Buff 即将消失提示（`Alerts.lua`）：将最后 3 秒纯净无边框大图标放大至常规 `68×68` / 40 人紧凑 `46×46`（同步覆盖常规、秘密值与战斗原生槽位），抬升图标图层至相邻格子上层（`+20`）避免遮挡，并微调逐帧缩放呼吸曲线；同期核对微信式聊天本地源码与已上线 `0.10.12` 包逐字节一致，保持 `0.10.12` 不变。升版目标选择至 `0.3.1`，通过 `ops/sync_targets_release.py` 同步并在刷新线上基线 `20261205T100102Z` 后执行 `ops/deploy.py --public public --execute --reuse-current` 增量部署，部署标识 `20261205T102238Z`（复用 70 个不可变历史包，增量上传 7 个变更文件、306,205 字节）。

32 个 Lua 5.1 文件语法检查、全部 33 组目标选择离线模拟回归（含报警动画 136 项）与 10 项目标选择官网发布同步回归通过。新包 `MyForeverTargets-0.3.1-Trial.zip` 281,013 字节、38 个白名单文件，SHA-256 `f80e54937daa57a52e7107524d773164ebbd4e1c43e208f1a19b3cdc02cba775`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 185 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/targets/`、`/targets/latest.json`、`/targets/releases.json`、`/chat/`、`/latest.json` 与 `MyForeverTargets-0.3.1-Trial.zip` / `MyForeverChat-0.10.12-Trial.zip` 及校验文件共 9 项通过。旧版 0.3.0 及全部历史包、聊天 0.10.12、商业技能 0.5.0、世界向导 0.9.0 与管理器 0.7.0 保持原字节不变。真实游戏内放大图标的溢出观感与层级表现待进游戏验收。

## 2026-12-05 聊天插件 0.10.12 同步发布

强化快捷聊天窗口的频道颜色区分（避免多窗同时打开时发错频道）：团队（橙）、小队（蓝）、公会（绿）、私聊（粉紫）、战网（天青）、群聊（靛紫）；每个快捷窗均渲染纯频道色外边框、5px 左侧色条、染色顶栏、微染底色与聚焦输入区、同频道色底部聚焦条与「发送」按钮，以及 `[团队]` / `[小队]` / `[公会]` / `[私聊] 角色名` 标题标签，并通过深浅主题对比度保护（>= 4.5）。升版至 `0.10.12`，通过 `ops/sync_release.py` 同步与 `ops/deploy.py --public public --reuse-current --execute` 增量部署，部署标识 `20261205T100102Z`（基于 `20261205T095602Z` 增量复用部署，复用 69 个不可变历史包，增量上传 6 个变更文件、186,343 字节）。

16 个 Lua 5.1 文件语法检查与 16 套聊天模拟回归（共 2,385 项断言）通过。新包 `MyForeverChat-0.10.12-Trial.zip` 146,205 字节、37 个白名单文件，SHA-256 `c8ce3317ab7a68b047d4b414034edb8aafa19dbbb8cd075f11271fc0f59448fe`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 183 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/chat/`、`/latest.json`、`/releases.json` 与新 ZIP/SHA-256 共 6 项通过。旧版 0.10.11 及全部历史包、商业技能 0.5.0、世界向导 0.9.0、目标选择 0.3.0 与管理器 0.7.0 保持原字节不变。真实游戏内色彩视觉观感待进游戏验收。

## 2026-12-05 聊天插件 0.10.11 同步发布

因游戏客户端占用 `Ctrl+G`，将公会快捷聊天快捷键调整为 `Ctrl+Q`（`CTRL-Q` -> `MYFOREVERCHAT_QUICKGUILD`），同步更新会话内低优先级快捷键接管、插件输入框 `OnKeyDown`、公会提醒泡泡提示与登录提示；`Ctrl+P`（小队）、`Ctrl+T`（团队）、`Ctrl+X`（私聊按栈叠加）、`Ctrl+C`（按栈逐个关闭）保持不变。升版至 `0.10.11`，通过 `ops/sync_release.py` 同步与 `ops/deploy.py --public public --reuse-current --execute` 增量部署，部署标识 `20261205T095602Z`（基于 `20261205T092739Z` 增量复用部署，复用 68 个不可变历史包，增量上传 6 个变更文件、184,641 字节）。

16 个 Lua 5.1 文件语法检查与 16 套聊天模拟回归（共 2,334 项断言）通过。新包 `MyForeverChat-0.10.11-Trial.zip` 145,185 字节、37 个白名单文件，SHA-256 `8f437eb5f578e3e46d88080d37ccf4ebbd22f6c6dd432e59aa776bac750d8f1e`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 181 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/chat/`、`/latest.json`、`/releases.json` 与新 ZIP/SHA-256 共 6 项通过。旧版 0.10.10 及全部历史包、商业技能 0.5.0、世界向导 0.9.0、目标选择 0.3.0 与管理器 0.7.0 保持原字节不变。真实游戏内 `Ctrl+Q` 触发手感待进游戏验收。

## 2026-12-05 聊天插件 0.10.10 同步发布

按用户要求新增频道专用快捷聊天快捷键并重构私聊堆栈快捷键：`Ctrl+P` 打开小队快捷聊天、`Ctrl+G` 打开公会快捷聊天、`Ctrl+T` 打开团队快捷聊天（会话内低优先级临时接管，不修改保存的按键设置，窗口已开时聚焦置前不重复开窗）；`Ctrl+X` 调整为仅打开私聊（角色私聊与战网私聊），多次按按堆栈依次打开多个不同人的未打开私聊窗口且不误关已开窗口；`Ctrl+C` 按后进先出（LIFO）堆栈逐个关闭快捷聊天窗口并保留草稿（复制窗保留原生 `Ctrl+C`），并同步更新提醒泡泡提示与登录提示。升版至 `0.10.10`，通过 `ops/sync_release.py` 同步与 `ops/deploy.py --public public --reuse-current --execute` 增量部署，部署标识 `20261205T092739Z`（基于 `20261203T142836Z` 增量复用部署，复用 67 个不可变历史包，增量上传 7 个变更文件、184,485 字节）。

16 个 Lua 5.1 文件语法检查与 16 套聊天模拟回归（共 2,334 项断言）通过。新包 `MyForeverChat-0.10.10-Trial.zip` 144,975 字节、37 个白名单文件，SHA-256 `41ac23c5aa72ebc93a75c16cfeefff9569c65fbd624fe4b266c90ee571f7045e`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 179 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/chat/`、`/latest.json`、`/releases.json` 与新 ZIP/SHA-256 共 6 项通过。旧版 0.10.9 及全部历史包、商业技能 0.5.0、世界向导 0.9.0、目标选择 0.3.0 与管理器 0.7.0 保持原字节不变。真实游戏内快捷键触发与多私聊窗口排布待进游戏验收。

## 2026-12-03 聊天插件 0.10.9 与目标选择 0.3.0 同步发布

同步发布今日完成的跨插件协作与团队助手升级：
- **微信式聊天 `0.10.9`**：新增本机微信式交易回执卡片（`TradeLog.lua`、`TRADE` 本地消息类型）及可选跨插件协作接口 `MyForeverChatAPI`（私聊直达、未读计数查询、交易记账，并可选联动随身手册 `MyForeverFieldKitAPI` 累加旅途交易收支）。
- **目标选择 `0.3.0`**：新增团队助手抽屉（`RaidTools.lua`，含 20/40 人模式、自动切页、超距变暗、就位/开怪倒计时与队伍巡检）、友方报警提示动画（`Alerts.lua`，含低血量、OT 仇恨、可驱散减益与本人限时增益最后 3 秒提示及战斗延续追踪）与脱战友方右键统一菜单（`SocialMenu.lua`，联动微信私聊与未读提示点）。

通过 `ops/sync_release.py` 与 `ops/sync_targets_release.py` 同步站点并在刷新线上基线 `20261202T121136Z` 后执行 `ops/deploy.py --public public --execute --reuse-current` 单次原子增量发布，部署标识 `20261203T142836Z`（复用 65 个不可变历史包，增量上传 12 个变更文件、473,063 字节）。

聊天 16 个 Lua 5.1 文件语法与 16 套模拟回归（2,314 项断言）、目标选择 32 个 Lua 5.1 文件语法与 33 组模拟回归、随身手册 2 个 Lua 文件语法与 43 项模拟断言，以及 17 项网站发布同步回归全部通过。新包 `MyForeverChat-0.10.9-Trial.zip` 143,912 字节、37 文件，SHA-256 `e7b4a97da96deda85cf82bd9f9aa3005d7830f900f3171860a7c4118052f5652`；`MyForeverTargets-0.3.0-Trial.zip` 281,698 字节、38 文件，SHA-256 `02ed3ff0491cc124e7794ce1e4d456dcaf698f94fada0577382e815f286c25c7`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 177 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/chat/`、`/targets/`、两套元数据及两个新 ZIP/SHA-256 共 11 项通过。旧版 `0.10.8`、`0.2.9` 及全部历史包、商业技能 `0.5.0`、世界向导 `0.9.0` 与管理器 `0.7.0` 保持原字节不变。新增交易回执、团队助手、报警动画与右键菜单均需真实游戏客户端验收。

## 2026-12-02 聊天插件 0.10.8 同步发布

修复多窗口聊天（及主窗口）中对方明明在线却误报「对方离线」导致回车与发送按钮被拦截的问题：不再因国服《无限》1.60.1 受限且不可刷新的 `C_RecentAllies` 过期离线缓存硬拦截发送；完善战网主账号在线及多游戏账号在线识别；新增会话级实时来信活跃判断（刚收到对方角色或战网私聊时覆盖旧离线缓存与隐身状态，随后好友真正下线或收到游戏原生离线事件时立即清除）；补充 `party1..4` / `raid1..40` 实时单位在线回退检查，并在登录及打开疑似离线小窗时主动请求刷新好友列表。升版至 `0.10.8`，通过 `ops/sync_release.py` 同步与 `ops/deploy.py --public public --reuse-current --execute` 增量部署，部署标识 `20261202T121136Z`（基于 `20261130T024119Z` 增量复用部署，复用 64 个不可变历史包，增量上传 7 个变更文件、177,606 字节）。

15 个 Lua 5.1 文件语法检查与 15 套聊天模拟回归（共 2,284 项断言）通过。新包 `MyForeverChat-0.10.8-Trial.zip` 139,917 字节、36 个白名单文件，SHA-256 `a37e2a3f66876ef1df5d186c00a74b91df264cca308c4101390d83786c5e684e`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 173 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/chat/`、`/latest.json`、`/releases.json` 与新 ZIP/SHA-256 共 6 项通过。旧版 0.10.7 及全部历史包、商业技能 0.5.0、世界向导 0.9.0、目标选择 0.2.9 与管理器 0.7.0 保持原字节不变。真实游戏内多窗口私聊、最近队友与战网好友回复待进游戏验收。

## 2026-11-30 聊天插件 0.10.7 同步发布

修复快捷回复（Ctrl+X）选中的会话不是最近弹窗的问题：`Notifications:NewestConversation` 改为在可见/排队泡泡与自然过期泡泡间统一按最大到达序号排序，不再让仍未过期的旧 60 秒泡泡盖过刚过期的较新 20 秒泡泡；已有小窗打开时同样统一检查可见与刚过期的最新未打开泡泡；已打开查看（`DismissConversation`）、右键手动关闭（`Dismiss`）与免打扰会话不再残留占用最近弹窗记录。升版至 `0.10.7`，刷新生产基线至 `20261130T015744Z` 后增量部署，部署标识 `20261130T024119Z`（复用 63 个不可变历史包，增量上传 6 个变更文件、173,505 字节）。

15 个 Lua 5.1 文件语法检查与 15 套聊天模拟回归（共 2,262 项断言）通过。新包 `MyForeverChat-0.10.7-Trial.zip` 137,583 字节、36 个白名单文件，SHA-256 `af881e67697b08396b1e6649b92ae7f87a37a6707bb573754258246ccd927b49`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 171 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/chat/`、`/latest.json`、`/releases.json` 与新 ZIP/SHA-256 共 6 项通过。旧版 0.10.6 及全部历史包、商业技能 0.5.0、世界向导 0.9.0、目标选择 0.2.9 与管理器 0.7.0 保持原字节不变。真实游戏内多会话来信与快捷回复顺序待进游戏验收。

## 2026-11-30 聊天插件 0.10.6 同步发布

按用户要求升级聊天插件：支持同时打开多个快速回复窗口并防止同一会话重复开窗、回车键自动激活上次聊天的窗口、新增 Ctrl+C 按后进先出（LIFO）堆栈关闭窗口、修复小队消息过多时无法回车发送的问题，并取消大窗口中公会/小队/团队的强制固定置顶改为用户自由置顶。升版至 `0.10.6`，通过 `ops/sync_release.py` 同步与 `ops/deploy.py --public public --reuse-current --execute` 增量发布，部署标识 `20261130T015744Z`（基于 `20261128T080033Z` 增量复用部署，复用 62 个不可变历史包，增量上传 7 个变更文件、172,551 字节）。

15 个 Lua 5.1 文件语法检查与 15 套聊天模拟回归（共 2,254 项断言）通过。新包 `MyForeverChat-0.10.6-Trial.zip` 137,056 字节、36 个白名单文件，SHA-256 `5ba3f3dcea9f5fe4617c08fd4506f6d9eecf11793c846194ef9a7e2082ba8f70`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 169 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/chat/`、`/latest.json`、`/releases.json` 与新 ZIP/SHA-256 共 6 项通过。旧版 0.10.5 及全部历史包、商业技能 0.5.0、世界向导 0.9.0、目标选择 0.2.9 与管理器 0.7.0 保持原字节不变。真实游戏内多小窗排布、Ctrl+C 手感与高并发小队发言待进游戏验收。

## 2026-11-28 目标选择 0.2.9 同步发布

为对外分发（NGA 与网易DD 收录申请）统一元数据与公开说明：将 `MyForeverTargets.toc` 作者字段规范为 `Hyder`、补充 `X-License: MIT` 与包内完整 `LICENSE.txt`（内嵌第三方库 `LibStub` 与 `LibRangeCheck-3.0` 保持原许可），整理包内 `README.md` 为清晰公开版说明，未改动 0.2.8 运行时业务逻辑。升版至 `0.2.9`，通过 `ops/sync_targets_release.py` 同步站点并在刷新线上基线 `20261128T072212Z` 后执行 `ops/deploy.py --public public --execute --reuse-current` 增量发布，部署标识 `20261128T080033Z`（复用 61 个历史不可变包，增量上传 7 个变更文件、261,785 字节）。

29 个 Lua 5.1 文件语法检查、30 组目标选择离线模拟回归与 10 项目标选择官网发布同步回归通过。新包 `MyForeverTargets-0.2.9-Trial.zip` 238,862 字节、35 个白名单文件，SHA-256 `8870895ccb50a958e9c93f7735946562aec3e062db0a60f0eb073db674c9f904`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 167 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/targets/`、`/targets/latest.json`、`/targets/releases.json`、`/latest.json` 与 `MyForeverTargets-0.2.9-Trial.zip` / `MyForeverChat-0.10.5-Trial.zip` 及校验文件共 8 项通过。旧版 0.2.8 及全部历史包、聊天 0.10.5、商业技能 0.5.0、世界向导 0.9.0 与管理器 0.7.0 保持原字节不变。0.2.8 引入的尸体原目标死亡保护修正、更多技能组合及 Windows 客户端仍待游戏实测。

## 2026-11-28 聊天插件 0.10.5 同步发布

按用户要求排除快捷回复中的喊话、普通说话（附近）与公共频道消息，并修复快速回复输入框无光标位置的问题。升版至 `0.10.5`，通过 `ops/sync_release.py --zip ../dist/MyForeverChat-0.10.5-Trial.zip --notes ops/release-chat-0.10.5.json --reuse-current --publish` 增量发布，部署标识 `20261128T072212Z`（基于 `20261126T082036Z` 增量复用部署，复用了 60 个不可变历史包，增量上传 7 个变更文件、167,790 字节）。

15 个 Lua 5.1 文件语法检查、15 套聊天模拟回归（共 2,221 项断言）与 7 项网站发布同步回归通过。新包 `MyForeverChat-0.10.5-Trial.zip` 133,888 字节、36 个白名单文件，SHA-256 `1a016933485e4f55df245269b1960dd00238c020a0f1d7d754db588de6713a98`。服务器就地公网 HTTPS `verify_live.py` 逐字节核对 165 个公开资源通过（含 www 跳转、chat 健康、studio 登录保护与建议只读接口），本机外网直接 HTTPS 逐字节核对首页、`/chat/`、`/latest.json`、`/releases.json` 与新 ZIP/SHA-256 共 6 项通过。旧版 0.10.4 及全部历史包、商业技能 0.5.0、世界向导 0.9.0、目标选择 0.2.8 与管理器 0.7.0 保持原字节不变。真实游戏内光标显示与中文输入法体验待进游戏验收。

## 2026-11-26 目标选择 0.2.8 同步发布

用户反馈其他设备更新的目标选择并非最新版本后，核对发现官网仍停留在 0.2.0，本机源码已包含 0.2.1–0.2.8 改进（友方战斗普通技能悬停接管、尸体原目标死亡保护修正、副本受限敌方原生只读显示及默认关闭的副本诊断模块）。按规范打包并增量发布 `0.2.8`，部署标识 `20261126T082036Z`（基于 `20261126T075449Z` 增量复用部署）。

29 个 Lua 5.1 文件语法检查、30 组离线模拟回归与管理器 65 项隔离安装/更新/备份恢复回归通过。新包 `MyForeverTargets-0.2.8-Trial.zip` 241,752 字节、34 个白名单文件，SHA-256 `102f49198a73fd72d399fb29925c04f9c3992444de7f34668be9b9f27ab2e915`；公网 HTTPS 全量 163 资源逐字节核对及本机直接下载 ZIP 校验全部通过。旧版 0.2.0 及历史包、聊天 0.10.4、商业技能 0.5.0、世界向导 0.9.0 与管理器 0.7.0 保持原字节不变。

## 2026-11-26 世界向导 0.9.0 半透明导航小地图

用户反馈其他设备更新的世界向导缺少半透明小地图后，核对发现 11-22 发布的 0.8.0 包尚未包含后续本地新增的 `ZoneMap.lua` 及配套改动。升版至 `0.9.0` 并按用户授权发布，部署标识 `20261126T075449Z`（基于 `20261125T155912Z` 增量复用部署）。

23 个 Lua 5.1 文件语法检查、22 组导航模拟测试（含小地图 83 项、界面 721 项、导航 256 项、路线 148 项、任务导航 7,083 项）与管理器 65 项隔离安装/更新/备份恢复回归通过。新包 `MyForeverNavigator-0.9.0-Trial.zip` 669,533 字节、27 个白名单文件，SHA-256 `8d62f7815543334bd8f712938046a3885a39c5189d90accf892d626e844a0921`；公网 HTTPS 全量 161 资源逐字节核对及本机直接下载 ZIP 校验（确认含 `ZoneMap.lua`）全部通过。旧版 0.8.0 及全部历史包、聊天 0.10.4、商业技能 0.5.0、目标选择 0.2.0 与管理器 0.7.0 保持原字节不变。

## 2026-11-25 管理器 0.7.0 极简插件版

用户确认精简客户端（移除行为统计、AI 复盘与游戏问路，仅保留单页插件下载与更新）后授权提交全部当日变更、上线官网并向已安装客户端推送更新。构建源码 `4e71969`；官网部署 `20261125T155912Z`（基于 `20261125T083842Z` 增量复用部署）。Mac 提供 Apple Silicon / Intel 独立 DMG，Windows x64 提供 Setup.exe，三个 `/manager/updates/<rid>/` 自身更新源已原子切换至 `0.7.0`。

使用 `sync_manager_installers.py` 同步经 `check_installers.py` 审计的三平台正式构建，再通过 `deploy.py --public public --reuse-current --execute` 增量上传 16 个变更文件并原子切换。服务器就地 `verify_live.py` 公网 HTTPS 逐字节核对 159 个公开资源通过，本机外网另核对 `/manager/`、两份管理器元数据、三平台更新索引及 6 个新包 Range/缓存头（共 12 项）通过；旧版安装包、四个游戏插件元数据（Chat 0.10.4、Professions 0.5.0、Navigator 0.8.0、Targets 0.2.0）、既有子域与社区服务源码不变。Windows/Intel Mac 仍未真机安装更新；Mac 为本地临时签名未公证、Windows 未 Authenticode。详情见 `manager-0.7.0-publication.json` 与 `live-verification.json`。

## 2026-11-15 管理器安装器与自身更新

用户验收 M 芯片 DMG 后授权发布。管理器 0.5.0 通过 PR #12 合并 main，构建源码 `08764ea`；官网部署 `20261115T073529Z`，GitHub `manager-v0.5.0` 试用发行。Mac 提供 ARM64/Intel DMG，Windows x64 提供 Setup；三个 `/manager/updates/<rid>/` 更新源上线。

使用 `sync_manager_installers.py` 同步经审计的发行构建，再用现有 `deploy.py --execute` 原子切换。索引 no-cache、版本包 immutable。144 资源完整公网回读、生产下载类三平台 feed/package 验证、真实浏览器 M 芯片下载及 GitHub 资产摘要通过；43 旧 ZIP、其他插件元数据、网站块外 Caddy 和社区源代码不变。Windows/Intel 原生安装更新仍待反馈；Mac 临时签名未公证、Windows 未 Authenticode。详情见 `manager-0.5.0-publication.json` 及 `../../releases/manager-0.5.0-RELEASE.md`。

## 2026-11-14 星辉套件与午夜管理器

用户进游戏接受本批 UI 后授权合并并发布。源码 `6ae77c6`，GitHub prerelease `suite-2026.11.14`；官网部署 `20261114T041752Z`。Chat 0.10.0、Professions/Navigator 0.5.0、Targets 0.2.0、Manager 0.4.0 同批上线，Coach/Macros/FieldKit 从管理器页面链接到 GitHub 手动包。全部旧包保留原哈希。

使用五个正常同步入口先冻结本站内容，再由 `sync_manager_release.py --publish` 单次部署。相同 `verify_live.py` 在服务器通过真实公网 HTTPS 核对 132 资源，本机另做 24 项外网检查与真实浏览器下载；重复的本机全历史大包校验在服务器等效完整校验通过后停止，不记为本机完整下载通过。36 个历史 ZIP 不变、现有子域健康与保护正常、无关 Caddy 及社区后端源码不变。未进行生产建议写入或付款测试。

详见 `ui-20261114-publication.json`、`ui-20261114-live-verification.json`、`ui-20261114-external-verification.json`、`ui-20261114-server-scope.json` 及 `../../releases/ui-20261114-RELEASE.md`。跨平台编译不替代 Windows/Intel Mac 真机验收；矿名/战斗桥接等专项继续 open。

2026-11-06 只读核验：Porkbun 权威 DNS 的 `afabiaoge.xyz` 与 `www.afabiaoge.xyz` 都指向现有新加坡服务器；无 AAAA 与 CAA 冲突。现有 Caddy 仅承担聊天网站与工作台各域名，主域尚无站点配置。根分区空闲约 8 GiB。现有聊天健康接口通过。

## 发布结构

- 本地发布目录：`../public`，仅放审计通过的公开网站内容与插件 ZIP。
- 服务器：`/var/www/myforeverchat/releases/<UTC timestamp>`。
- 入口：`/var/www/myforeverchat/current`，原子符号链接切换。
- 静态容器：`myforeverchat-site`，复用已存在的 `caddy:2.8-alpine` 镜像；只读文件系统、无宿主机端口、新增内存上限 96 MiB、`unless-stopped` 自动恢复。
- 主 Caddy 配置只添加标记块，既有 chat/studio 路由保留；`www` 永久跳转主域，HTTPS 自动签发。
- 私有配置备份与验签日志：`/var/www/myforeverchat/backups/<timestamp>`；不在公开站点根路径下。

## 执行

```bash
python3 ops/deploy.py --public public
python3 ops/deploy.py --public public --execute
```

第一条只检查目录与 ZIP 路径，没有远程写入。第二条上传白名单目录，验证 Caddy 配置，切换版本，热加载，检查原聊天健康、主域 TLS 与网页内容、www 跳转。失败则恢复入口与 Caddy 配置；初次创建的静态容器也会清除。不会拉取新镜像或重启现有服务。

发布前须逐张审查截图脱敏与下载包内容；脚本仅能阻止常见私密路径，不能替代内容审计。`ops`、源截图、原始聊天数据不能放入 public。

## 回滚

查对应 `backups/<timestamp>/previous.json` 中的旧 current 目标，恢复符号链接；将备份 Caddyfile **原位写回** `/var/www/linzihan-v3/Caddyfile`，再 `docker exec linzihan-v3-caddy-1 caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile`。必须原位写回，不能替换 inode，因为容器绑定挂载单文件。回滚后重复 TLS 与原服务健康验证。配置可能包含私有路由，读取和日志不得公开。

## 2026-11-06 上线记录

最终发布标识 `20261106T044236Z`，公开文件 12 个、总计 860030 字节。发布目录 `/var/www/myforeverchat/releases/20261106T044236Z`，Caddy 原配置备份在同标识 backups 目录。主域 HTTPS 严格证书校验与首页逐字节匹配通过；www 返回 301 永久跳转。

复用镜像中的 Caddy 二进制自带 `NET_BIND_SERVICE` 文件 capability，因此静态容器 drop ALL 后仅保留这一 capability，避免内核拒绝执行；仍使用只读文件系统、无新增宿主端口、no-new-privileges 与内存/PID 上限。首次初始化在建立 current 链接后再启动容器。

公网独立验证脚本 `verify_live.py` 核对首页、latest.json、插件 ZIP 的大小与 SHA-256、4 个 JPEG 图片的签名/类型/正文、www 重定向、chat 健康，以及 studio 未登录访问仍进入 `/login`。去敏结果见 `live-verification.json`。

## 后续发版同步入口

推荐使用对应插件的同步脚本并加 `--zip <已检查的ZIP> --notes <真实更新说明JSON> --publish`：聊天插件使用 `ops/sync_release.py`，商业技能助手使用 `ops/sync_professions_release.py`，世界向导使用 `ops/sync_navigator_release.py`，目标选择使用 `ops/sync_targets_release.py`。先同步，再校验/部署/公网验收。`--dry-run` 只展示待变更文件；不带模式只修改本地。字段与边界见上级 README。

官网首页并列展示四个插件，详情页分别是 `/chat/`、`/professions/`、`/navigator/` 和 `/targets/`。聊天插件的根 `releases.json`、`latest.json` 和原有下载地址继续保留；其他插件的元数据在各自目录。四套同步脚本都从各自数据源生成首页卡片，维护对应详情页和版本记录，不会覆盖其他插件版本。不要多处手改版本。

目标选择与管理器可先分别同步到本地，再冻结站点进行一次部署。发布目标选择时必须保留现有商业技能助手公开元数据及安装包，不得带出仍暂停上线的本机候选。所有旧版本包继续按原哈希保留。新增的 `/targets/` 页面、CSS、JSON 使用 `no-cache`，版本 ZIP 使用 immutable；`verify_live.py` 对全部登记包做真实 HTTPS 字节核验。部署标识与公网结果须在完成部署后记录，不能把本地接入视为已上线。

发布前须逐张审查截图脱敏与下载包内容。当前同范围插件发版和官网同步已有用户持续授权，无需为例行同步再次申请批准。

## 社区服务适配

新增 `/api/suggestions` 专用反向代理；其他主域路径继续走静态容器，chat/studio路由不变。`ops/deploy.py` 另传仅含server.py/admin.py的私有归档，创建带发布标识的社区容器，使用现有官方Python3.12 slim镜像、无宿主端口、只读代码/系统，固定命名卷 `myforeverchat-community-data` 存SQLite和反滥用密钥。可信转发来源取实际主Caddy容器IP，主入口覆盖X-Forwarded-For。

新容器通过内部健康检查后才切流量，随后以公开GET校验列表。候选失败回滚代码入口并保留数据；旧社区容器在成功后停止且保留。每次发布前对已有SQLite做一致性备份，位置 `/var/www/myforeverchat-community/backups/<标识>`。数据库不随静态版本切换，也不上传进public。今后重建主Caddy容器若其私网IP变化，应重新执行站点部署以刷新可信代理IP。

详细API、限流、私有删除工具及数据恢复边界见 `community/README.md`。上线验证不得在生产建议区发送测试垃圾；所有写入/分页/重试测试使用临时数据库。

## 已配置的真实收款素材

1、5、20、100元使用用户提供的四张独立支付宝截图；20元为PNG，其余为JPEG。`qr_presentation: "alipay-screenshot"` 是前端显示配置，后端无需转换。每次重复发布保留真实素材和金额映射，`verify_site.py` 在赞助启用时检查四档非空、安全路径与文件签名；`verify_live.py`逐字节核对四码及MIME，不做付款测试。


## v0.9.0 同步发布

2026-11-06 发布标识 `20261106T112815Z`。官网与所有下载入口已同步 v0.9.0 试用版，包 119961 字节、36 文件，SHA-256 `60081bc023fb0ef9cd0fdec97a7961da346686794093d213415d47a31599543b`。新增两张已复核脱敏的实机图；6 张截图及既有作者/收款素材均通过公网逐字节核对。HTTPS、版本历史、www 跳转、建议只读列表、chat 健康、studio 登录保护通过。证据见 release-0.9.0-validation.json 和 live-verification.json。

## 2026-11-07 商业技能助手首次公开发布

已将 MyForeverProfessions v0.3.1 试用版发布到 https://afabiaoge.xyz/professions/ ，首页导航和正文均提供入口。专业插件独立维护 latest.json/releases.json，聊天插件继续为 v0.9.0，所有既有发行包保持原字节。

最终部署标识 `20261106T162340Z`（北京时间 2026-11-07）。公开目录 36 文件、3936346 字节。专业包 39672 字节、11 文件，SHA-256 `1c432f96bfcd20b79804b642e2446718eb4fee7cd484ec17f1f856d49c094fea`。使用 `ops/sync_professions_release.py --zip ../dist/MyForeverProfessions-0.3.1-Trial.zip --notes ops/release-professions-0.3.1.json --publish`。

9 项专业发布回归与 7 项聊天发布回归通过；本地桌面与 390px 手机页面检查通过。公网 HTTPS、两个插件的全部登记包与校验文件、专业页面/元数据、www 跳转、建议只读列表、chat 健康与 studio 登录保护通过。浏览器从首页进入专业页后真实下载，SHA-256 与原包一致。

复查发现浏览器可能继续使用旧首页缓存，因此为首页、专业页和未带版本号的 CSS/JS/配置增加 `Cache-Control: no-cache`；版本化 ZIP 保持 immutable。公网检查现已验证重校验响应头。已有旧缓存可通过强制刷新重新获取页面。本次没有升级浏览器工具，也没有发送生产测试留言。

证据：`ops/release-professions-0.3.1-validation.json`、`ops/professions-publish-0.3.1.log`。页面如实标明试用状态，以及完整闪烁周期、实际拍卖框 Shift 点击等未独立实机验收范围。没有发布未经脱敏的游戏截图。

## 2026-11-07 双插件并列官网

用户要求两个插件并列展示，并将官网同步设为两者共同的持续交付规则。根首页已改为两张同等展示的插件卡片；聊天详情移至 `/chat/`，商业技能助手保留 `/professions/`。原聊天 JSON、ZIP 和旧根安装/更新锚点继续兼容。任一发布脚本均从两套元数据刷新首页，避免版本与下载入口遗漏更新。

部署标识 `20261106T163714Z`（北京时间 2026-11-07）；公开文件 39 个、3947872 字节。插件源码和发行包未变，聊天保持 v0.9.0、专业保持 v0.3.1。24 项发布/资产回归、站点校验、桌面 1440px 和手机 390px 布局检查通过。桌面两张卡片宽高一致，手机无横向溢出；嵌套详情页的图片、配置和作者素材路径正常。

公网校验于 `2026-11-06T16:38:10.618071+00:00` 通过：门户、两个详情页、资源、各版本下载包与校验文件逐字节一致，未版本化页面/资源的重校验头、www 跳转、chat 健康、studio 登录保护、建议只读列表正常。浏览器从新首页实际下载两个安装包，SHA-256 与已发布原包一致；旧 `/#updates` 跳至 `/chat/#updates` 正常。没有生产测试留言或付款操作。

证据：`ops/portal-publish-2026-11-07.log`、`ops/portal-release-2026-11-07-validation.json`、`ops/portal-desktop-20261107.png`、`ops/portal-mobile-20261107.png`。项目规则与 README 已同步。

## 2026-11-07 实机截图与作者头像

部署标识 `20261107T010942Z`。商业技能助手详情页新增首屏预览和三张实机截图：专业面板、熔炼铜锭的材料缺口、地图上的四种训练师图标。原始画面未上传；裁掉了角色名、聊天、战斗统计和无关界面，重新编码时移除了原图元数据。保留的训练师姓名和坐标是游戏内 NPC 数据。截图及放大交互不改变已有游戏内验证范围。

首页和聊天详情共用用户提供的新插画头像，公开文件为 `assets/hyder-avatar-illustration.jpg`，旧头像已移出公开目录。两套插件版本、版本记录和 ZIP 保持原样。站点校验、19 项发布回归和 5 项头像/社区资源回归通过；本地桌面和手机检查了三图放大与关闭，公网浏览器确认三图、新头像与地图截图放大可用。公网文件逐字节验证于 `2026-11-07T01:10:26.946821+00:00` 通过。

## 2026-11-07 MyForeverChat v0.9.1

通过 `sync_release.py --publish` 发布公共频道提醒总开关，部署标识 `20261107T012238Z`。公网 HTTPS、首页和详情页、新旧版本历史、ZIP 与校验文件、截图、建议读取及既有子域检查均通过。商业技能助手仍为 v0.3.1，版本和安装包已核对。详见 `release-0.9.1-publish.log` 和 `live-verification.json`。

证据：`ops/professions-gallery-screenshots.json`、`ops/professions-gallery-2026-11-07-validation.json`、`ops/professions-gallery-publish-2026-11-07.log`。


## 桌面插件管理器发布支持

管理器下载页为 `/manager/`；三平台不可变 ZIP 与 SHA-256 位于 `/manager/downloads/`，版本和历史位于 `/manager/latest.json`、`/manager/releases.json`。首页只增加指向管理器页的入口，两个游戏插件仍各自维护原有版本、详情页与下载路径。

使用 `sync_manager_release.py --windows <ZIP> --mac-arm64 <ZIP> --mac-x64 <ZIP> --notes <JSON> --publish` 发布；`--dry-run` 只核验和预览。本地校验器将管理器登记包加入 ZIP 白名单，仍拒绝未登记的额外 ZIP，逐一校验三个平台的身份、架构、哈希与页面信息。Caddy 对管理器未版本化页面 / CSS / JSON 使用 `no-cache`，版本 ZIP 使用 immutable 缓存。公网脚本逐字节核对管理器页、元数据、所有历史包和校验文件，并继续检查两个插件及既有子域。

桌面工具首次发布前须分别记录 Windows、Apple 芯片 Mac、Intel Mac 的编译与实机验证结果；交叉编译和核心模拟测试不等于系统实测。下载页签名提示须与实际 Windows 签名和 Apple 公证状态一致。

### 大归档上传与服务器就地公网验收

`deploy.py` 对大于等于 16 MiB 的站点归档使用 `upload_archive.py`：每块 2 MiB、最多 6 个并行 SCP 连接，每块失败最多尝试 3 次。复用既有 SSH 密钥与严格主机校验，不改变服务器服务。分块仅存于 `.incoming/upload-<随机标识>/`，服务器逐块核对大小 / SHA-256，再核对合并后的完整归档；验证完成后以原子硬链接创建原有 incoming 归档名，不覆盖已存在文件。成功与失败均只清理本次随机目录；上传或校验失败不会进入部署步骤。小型私有后端归档仍按原单次 SCP 上传。

`python3 ops/test_upload_archive.py` 使用模拟 SSH/SCP 传输和真实服务器组装脚本，在本地临时目录测试并发、失败重试、错块、漏块、最终哈希错误、已有文件保护与清理边界；不连接服务器。

本机跨境下载大包较慢时，可在服务器上对指定发布目录执行**同一份** `verify_live.py`。它仍通过真实 `https://afabiaoge.xyz/` 请求，检查 TLS、网页逐字节内容、全部新旧安装包的大小 / SHA-256、缓存头、www 跳转、建议读取、chat 健康与 studio 登录保护；没有改为只检查磁盘文件。`--output -` 仅将报告返回 stdout，避免在服务器写入路径依赖。

从网站目录执行以下示例，将发布标识换成部署结果中的实际标识：

```python
from pathlib import Path
import json, shlex, subprocess, sys
sys.path.insert(0, str(Path('ops').resolve()))
from deploy import SSH

release_dir = '/var/www/myforeverchat/releases/<UTC发布标识>'
command = 'python3 - --public ' + shlex.quote(release_dir) + ' --output -'
result = subprocess.run(SSH + [command], input=Path('ops/verify_live.py').read_text(),
                        text=True, capture_output=True, check=True)
report = json.loads(result.stdout)
assert report['status'] == 'passed'
Path('ops/live-verification-server.json').write_text(
    json.dumps(report, ensure_ascii=False, indent=2) + '\n')
```

服务器就地验收需同时保留本机对公网页面、元数据与下载入口的检查记录，分别标明两种验收位置，不能将服务器下载表述成本机浏览器完整下载。


## 2026-11-07 插件管理器 v0.1.0 试用版

部署标识 `20261107T045154Z`。新增 `/manager/` 及 Windows x64、Mac Apple 芯片、Mac Intel 下载包，首页提供独立入口。聊天 v0.9.1 与专业 v0.4.3 的代码、ZIP 和版本记录未变。管理器为外部桌面程序；插件 JSON 的 `automatic_install: false` 继续表示游戏内不自动安装。

管理器在 Apple 芯片 Mac 上通过 61 项核心回归，并实际操作目录设置、系统文件夹选择、手动/自动更新及备份恢复（隔离目录）。Linux 同源核心 60 项通过；官网与传输 47 项通过。Windows 和 Intel Mac 未做对应真机验证，30 分钟周期与退出游戏后 60 秒重试未做完整等待实测。Mac 包本地临时签名，未做 Developer ID 公证；Windows 未做 Authenticode 签名。

使用 sync_manager_release.py 先同步并通过 verify_site.py，再运行 deploy.py 分块上传；相同 verify_live.py 从服务器访问公网 HTTPS 逐字节检查 60 个文件，包含三个完整程序包及 SHA-256，同时核对已有子域。随后本机外网核对页面、元数据及三个下载的 Range/长度/缓存响应。证据：manager-0.1.0-publish.log、manager-0.1.0-live-verification.json、manager-0.1.0-external-verification.json。未发送生产测试留言。

## 2026-11-07 商业技能助手 v0.4.4 发布后复测结论修订

部署标识 `20261107T061924Z`。macOS 无限 1.60.1 build 70862 附近矿点复测仍未恢复；不同查询位置重复读到旧悬停内容，隔离其他插件后仍复现，原因未定位。已通过 `sync_professions_release.py --publish` 修订现有 v0.4.4 的专业详情页、latest.json 和 releases.json 中的验证说明，不将该现象标为已修复或已确认的客户端缺陷。

没有更换已发布 ZIP，也没有新建代码版本。商业技能助手仍为 v0.4.4，包 53269 字节，SHA-256 `cad46e8c6077d6f108e3a7cc3eb8c679a4bbe55782a761a82d70dac9066a0574`；聊天插件 v0.9.1、管理器 v0.1.0 与原下载包保留。

服务器执行同一 `verify_live.py`，通过真实公网 HTTPS 逐字节核对 62 个文件及全部登记包和校验文件，`2026-11-07T06:23:13.257752+00:00` 通过；www 跳转、chat 健康、studio 登录保护和建议只读检查正常。本机外网另核对专业页、两份专业 JSON、完整原 ZIP 与聊天/管理器元数据，共 6 项通过。证据：`professions-0.4.4-retest-publish.log`、`professions-0.4.4-retest-live-verification-server.json`、`professions-0.4.4-retest-external-verification.json`。


## 2026-11-08 商业技能助手 v0.4.5 近距离提示试用版

用户明确授权先发布附近提示范围。部署 `20261108T031537Z`，通过 `sync_professions_release.py --zip ../dist/MyForeverProfessions-0.4.5-Trial.zip --notes ops/release-professions-0.4.5.json --publish` 同步首页并列卡片、专业详情页、下载包、版本和历史。

新增近距离描边闪光、矿名文字与无定位线索，并修复主面板锁定时商字图标不能拖动。说明如实标注：可靠方向未恢复，当前近距文字/自动声音及新图标交互仍有游戏实测待办；1167 项模拟检查和 11 个 Lua 语法文件通过。

本机运行完整 verify_live.py，通过公网 HTTPS 逐字节核对 64 个文件及登记安装包、SHA-256，www 跳转、chat 健康、studio 登录保护和建议只读接口正常。另有本机 8 项重点核验。聊天 0.9.1、管理器 0.1.0 和旧包未更改。

新包 56,401 字节，SHA-256 `c6861f5b6ad9051a55c97dd83c7d92fb0012623b6bd6d79885dc5921f0ffa81c`。证据：`professions-0.4.5-publish.log`、`professions-0.4.5-live-verification.json`、`professions-0.4.5-external-verification.json`。


## 2026-11-08 商业技能助手 v0.4.6 近距离识别更新

用户明确以头顶提示实际出现作为本次验收标准。部署 `20261108T041158Z`，使用 `sync_professions_release.py --zip ../dist/MyForeverProfessions-0.4.6-Trial.zip --notes ops/release-professions-0.4.6.json --publish` 同步首页并列卡片、专业详情、下载、版本与历史。

补充原生交互目标在无姓名板时的文字/声音来源，改进声音身份去重。11 个 Lua 语法与 1254 项模拟检查通过，独立复核另 27 项断言通过。macOS 无限 1.60.1 build 70862 真实铜矿旁自动显示“铜矿／就在附近”和描边闪光，资源消失后清除；客户端声音调用成功计数为 3，实际听感未确认。无姓名板路径未隔离游戏实测，方向未恢复，官网如实说明。

新包 57,254 字节、15 个白名单文件，SHA-256 `6d1e93b4d9865216d46d532770813b38572692134a8dd16333f87d864cf62bb6`。本机完整公网 HTTPS 验证通过 66 文件，另有 8 项重点下载/元数据检查；www、chat、studio 和建议只读接口正常。聊天 0.9.1、管理器 0.1.0 和已发布旧 ZIP 保持不变。未新增原始游戏截图。

证据：`professions-0.4.6-publish.log`、`professions-0.4.6-live-verification.json`、`professions-0.4.6-external-verification.json`。

## 世界向导上线（2026-11-08）

新增 `/navigator/` 与独立 latest/releases 元数据，首页三插件等权展示。通过 `ops/sync_navigator_release.py` 发版，复用当前静态站与社区服务部署流程；导航 HTML/CSS/JSON 均采用 no-cache，带版本号 ZIP 保持 immutable。`verify_site.py`、`verify_live.py` 同时检查导航包身份、哈希和链接。

本次配套管理器 0.2.0 新增 Navigator 白名单，三个平台包通过 `ops/sync_manager_release.py` 先同步到本地，随导航的 `--publish` 一次部署。原有 Chat/Professions 版本接口保持兼容，已发布旧包不覆盖。具体部署标识、线上逐字节核验及管理器 HTTPS 回归结果见 `ops/navigator-0.1.2-manager-0.2.0-publish.log`、`ops/live-verification.json` 与本次发行验收记录。

最终部署标识 `20261108T043129Z`。公网 78 个资源逐字节／哈希校验通过；导航 ZIP 为 39076 字节，SHA-256 `650f657742b92d3a922cfff3a5aee6731ba03f7a92603fb5cf7a9e5334afbde5`，浏览器从真实首页点击下载的文件哈希一致。管理器 0.2.0 三平台包已上线，独立 HTTPS／隔离安装、升级和恢复回归 68 项通过。原 16 个公开 ZIP 哈希均未改变；www 跳转、chat 健康、studio 登录保护与建议只读接口正常。验收汇总见 `release-navigator-0.1.2-validation.json`。


## 世界向导 0.2.1 分类界面发布（2026-11-08）

版本 0.2.1 将查找 NPC、个人地点与当前导航分为三页，增加二级分类并默认收起筛选、表单和更多资料。7 个 Lua 文件、7 组模拟检查通过（导航 175 项、UI 274 项）；真实客户端通过本地命令调用实际控件处理器验证分类与原生追踪，未把它写成鼠标或行走测试。

发布使用独立冻结的 `PersonalAddons/work/navigator-0.2.1-site`，同时固定 public、发布脚本和两份私有服务源码，避免上传期间活动目录变更。部署标识 `20261108T052448Z`。ZIP 为 52,254 字节，SHA-256 `3487f3087aca631142ef9d5795ee7901f3ada6ec33a5c7c2895a779f5bda8f72`；真实浏览器下载哈希一致。管理器 0.2.0 公网 HTTPS 与隔离安装／更新／恢复检查 68 项通过，无需重新发布管理器。

公网 82 个资源逐字节／哈希校验通过，原有 21 个公开 ZIP 保持原哈希；www、chat、studio 登录保护与建议只读接口均正常。证据见 `navigator-0.2.1-publish.log`、`navigator-0.2.1-live-verification.json`、`release-navigator-0.2.1-validation.json`。


## 世界向导 0.2.2 职业训练师发布（2026-11-08）

新增独立职业训练师用途与九职业细分，加入195位训练师，总目录427点／427NPC、45地图；原232条逐字段与上一版发行ZIP一致。7组Lua 5.1模拟通过（导航175项、UI409项），网站同步7项检查与管理器0.2.0公网HTTPS／隔离安装、升级、恢复68项通过。本次客户端停在启动提示页，未把模拟检查写成训练师角色内实测。

发布采用独立冻结工作区 `PersonalAddons/work/navigator-0.2.2-site`，部署标识 `20261108T055300Z`。包为63,807字节，SHA-256 `0b3dbc687c00e3cedc35d094e635c6f5bb43d3334bdf947b9d32c0b164bf51c4`；公开导航页、latest接口与真实HTTPS下载一致。

公网84个资源逐字节／哈希校验通过，原有22个公开ZIP保持原哈希；www、chat、studio登录保护与建议只读接口正常。证据见 `navigator-0.2.2-publish.log`、`navigator-0.2.2-live-verification.json`、`release-navigator-0.2.2-validation.json`。


## 世界向导 0.3.0 任务列表导航（2026-11-08）

接入原生右侧追踪与日志的双击导航，支持任务NPC、物品来源、任务物件、指定区域与交付位置。原有427NPC／45图目录保持字节一致；另加入3817个至少有一处目标或交付参考的经典任务（3762交付、1365目标，集合重叠），不宣称全目标覆盖。临时目标不占个人地点；任务状态变化会停止旧目标，原生同阶段下一站只更新HUD、不重新抢追踪。

10个Lua文件、10组模拟通过：导航249、主界面409、任务解析／位置上下文7083、任务UI188个断言；任务参考累计核验831039个返回点。游戏未运行，物理双击与实际任务流程未游戏实测。发布脚本7项通过，固定测试ZIP时间戳以消除字节比较的时钟不确定性；管理器0.2.0公网HTTPS／隔离安装、更新、恢复68项通过。

使用当前已发布Chat0.9.2／Professions0.4.6／Manager0.2.0的public冻结为 `PersonalAddons/work/navigator-0.3.0-site`；与生产非Nav内容对照一致，没有发布暂停中的Professions候选。部署标识 `20261108T152846Z`。ZIP为566990字节，SHA-256 `62dc08d48a6c82049b206707c578bc9b4cb6b5e365596196ac4497fc2469fa83`；公开页面、版本接口与实际HTTPS下载哈希一致。

公网88个资源逐字节／哈希校验通过，原有24个公开ZIP哈希保持不变；www、chat、studio保护与建议只读接口正常。证据见 `navigator-0.3.0-publish.log`、`navigator-0.3.0-live-verification.json`、`release-navigator-0.3.0-validation.json`。


## 世界向导 0.3.1／0.3.2 界面更新（2026-11-09）

0.3.1 在大地图当前任务详情底栏原生“追踪”右侧新增“导航”，四按钮同排保留原操作；任务UI专项254项通过。部署 `20261109T054700Z`，包569000字节、SHA-256 `64175bd964ab862cc73e6f963fda7c82d265cd482bdecec97d7e211e144d8436`，公网92资源核验通过，26旧ZIP保持哈希，管理器隔离64项通过。

上传期间收到HUD新要求，以0.3.2独立版本加入角色相对八方向文字及主次层级，保留地图任务按钮；10个Lua文件／十组模拟通过，主界面HUD494、任务UI254、导航249、任务解析7083个断言，数据检查仍通过。独立检查16组角色朝向与目标方位、多圈／边界／无效角，字体在70862源定义中存在。游戏未运行，真实视觉、转向和物理点击仍未实测。

最终部署 `20261109T055424Z`，冻结目录 `PersonalAddons/work/navigator-0.3.2-site`。包570444字节、SHA-256 `291afa405730ef3db8be628fdd0bbb6cbeaf21c64d5b58441bb014c1b948b716`，实际HTTPS下载与公开latest一致；管理器0.2.0公网HTTPS／隔离安装、更新、恢复68项通过。保留Chat0.9.3、Professions0.4.6、Manager0.2.0，没有带出暂停中的专业候选。

最终公网94个资源逐字节／哈希通过，27个旧公开ZIP不变，www、chat、studio登录保护及建议只读接口正常。分别见 `navigator-0.3.1-live-verification.json`、`navigator-0.3.2-live-verification.json` 和对应release验收JSON。


## 世界向导 0.3.3 紧凑半透明导航浮窗（2026-11-09）

浮窗固定为300×84，背景不透明度56%，仅保留名称、箭头／相对方向、距离、地图和关闭；去除坐标、长说明、重复状态与悬停提示，到达和跨区状态均不扩展框体。名称和数字保持清晰，文字不随背景变淡；地图任务导航入口及原有目录、任务和导航数据保持不变。

10个Lua文件、10组模拟通过，主界面／HUD538、任务UI254、导航249、任务导航7083项，任务参考累计核验831039返回点。实际角色在非战斗状态重载后，观察威尔海姆修士16米已到达状态，确认小浮窗、透出背景与完整按钮字样；未把按钮物理点击、拖动、转向或跨区行走写为已实测。未发布原始游戏截图。

部署标识20261109T132825Z，冻结目录 `PersonalAddons/work/navigator-0.3.3-site`。包570598字节、14个白名单文件，SHA-256 `cef60b3f44b495baa13a8351525ab3ea2d3ad1ac277df4e68a50eda953a24ca9`；实际HTTPS包与latest、官网版本一致。管理器0.2.0隔离检查64项、公网HTTPS与隔离安装／更新／恢复68项通过。

公网96个资源逐字节／哈希通过，28个旧公开ZIP保持哈希；保留Chat0.9.3、Professions0.4.6及Manager0.2.0，未发布暂停中的专业候选。www、chat、studio登录保护和建议只读接口正常。证据见 `navigator-0.3.3-publish.log`、`navigator-0.3.3-live-verification.json`、`release-navigator-0.3.3-validation.json`。


## 2026-11-11 目标选择与管理器更新

按用户授权发布MyForeverTargets 0.1.37和公开管理器0.2.1，使用独立冻结目录 `PersonalAddons/work/targets-0.1.37-manager-0.2.1-site`，部署标识 `20261111T095854Z`。首页四插件等宽并列，目标选择独立页面、latest/releases、ZIP与校验文件上线。Chat0.9.3、Professions0.4.6、Navigator0.3.3的元数据与所有原29个ZIP保持哈希不变。

108项真实公网HTTPS资源核验通过，包含全部新旧包完整哈希；本机网页／JSON／目标包及大包Range检查通过，浏览器实际下载目标包与发行SHA一致。新版管理器74项真实HTTPS／隔离安装、更新和恢复测试通过，MacUI读到目标0.1.37。Windows与Intel Mac仍只完成交叉构建及包验证，未原生运行。www、chat健康、studio登录保护与建议只读接口正常，无生产留言写入。

详见 `release-targets-0.1.37-validation.json`、`targets-0.1.37-manager-0.2.1-publish.log` 及同名前缀的 `live-server.json`、`live-local.json`。公开管理器0.2.1仅插件管理；用户本机0.3.1保留原行为统计，没有上传到公共目录。


## 目标选择 0.1.46 公开试用版（2026-11-12）

用户明确授权发布当前可用功能。以已实测 0.1.44 源码为基线冻结 0.1.46，未纳入 0.1.45 的原生姓名板缩放探针或 Main/UI 实验接入；本机 0.1.45 继续保留，未用管理器改动运行中的游戏。公开源码在 `PersonalAddons/work/targets-0.1.46-release-root`。

通过冻结生产站点 `PersonalAddons/work/targets-0.1.46-site` 的 `ops/sync_targets_release.py --publish` 发布；部署标识 `20261112T093034Z`。包 179731 字节、28 个白名单文件，SHA-256 `5c5865a8dc8f850bde6b359f5729a7195c48eb49b4ea42c0812002ec521634bf`。23 个 Lua 语法、19 套 9820 项模拟、10 项发版同步回归及独立审查通过。

本机真实公网 HTTPS 逐字节核验 110 个资源，覆盖新旧 ZIP、校验、版本接口、页面、图片与缓存；另有 10 项本机重点核验。公开管理器 0.2.1 的真实 HTTPS／隔离安装、更新、备份和恢复 74 项通过，无需发布本机 0.3.1 管理器。33 个旧 ZIP 保留原字节；聊天 0.9.3、专业 0.4.6、导航 0.3.3 与管理器 0.2.1 保持原版本，私有社区源码沿用线上哈希。www、chat 健康、studio 登录保护、建议只读接口正常，无生产写入测试。

发布说明明确：友方普通技能悬停兼容仅脱战，通过临时选中和恢复完成；同名怪焦点仅脱战按提示多次右键逐次 GUID 核验；战斗中任意怪物自动匹配焦点仍未解决。空原目标合并模式、更多步恢复和敌方／子目标施法尚未完整实测，不将模拟或旧分步成功冒充这些场景通过。

证据：`ops/release-targets-0.1.46-validation.json`、`ops/targets-0.1.46-publish.log`、`ops/targets-0.1.46-live-verification.json`、`ops/targets-0.1.46-external-verification.json` 与 `ops/targets-0.1.46-manager-isolated-live.json`。


## 世界向导 0.4.0 Questie NPC 扩展（2026-11-13）

新增运行时只读 QuestieDB NPC 目录，等 Questie 完成语言和角色修正后分批读取，每 NPC／地图一条；去重保留 427 精选标识，新增任务／其他 NPC 和多种常用服务分类。支持中英文名、副标题、用途与 ID 搜索、收藏及导航；潜行者训练师归盗贼。过滤未知地图、副本区域及映射回室外图的副本别名；多刷新点在开始时固定，隐藏相位只释放自有追踪。保留 300×84、背景 alpha 0.56 HUD 和原有任务入口。未分发 Questie 数据库、私人配置或原始截图。

11 Lua 文件语法及12组模拟通过：Questie目录328、端到端44、UI540、导航249、任务导航7083、任务UI254项，任务参考831039返回点。安装的Questie12.8.0／QuestieDB1.1.0通过50文件真实数据库离线执行，四个缺失NPC样例的搜索、收藏、英文别名与潜行者分类通过；模型地图结果9902参考记录／9006NPC／50地图不作为原生地图覆盖承诺。实际客户端停在角色创建页，本版扩展显示、物理点击、站位、真实相位和导航行程未游戏实测。

部署 `20261113T102916Z`，冻结 `PersonalAddons/work/navigator-0.4.0-site`。包580740字节、15白名单文件，SHA-256 `d7f849601b9a2da73873c48e8960e0e95fdac47bf3ad68e132421b055d993b67`。公开0.2.1管理器冻结源码重新构建后，真实HTTPS与隔离安装／更新／备份恢复71项通过；当前工作区另有65本地／71公网检查，仅为附带证据，没有对真实游戏安装。

公网112资源逐字节／哈希通过，34旧ZIP不变；保留Chat0.9.3、Professions0.4.6、Targets0.1.46、Manager0.2.1，未发布专业实验候选或本机管理器候选。www、chat健康、studio登录保护及建议只读接口正常。证据为 `navigator-0.4.0-publish.log`、`navigator-0.4.0-live-verification.json`、`release-navigator-0.4.0-validation.json` 与work目录的DB／管理器验收记录。


## 世界向导 0.4.1 普通专业训练师（2026-11-13）

新增独立专业训练师用途，含采矿、草药学、剥皮、炼金、锻造、制皮、裁缝、工程学、附魔、急救、烹饪、钓鱼12细类。用Questie TRAINER标记与完整中英文头衔共同识别，兼容初中高级／大师／专精、Junior与NBSP，不将材料或技能书商人误作训练师。原精选6位保留ID、特殊主分类与旧细分，以副成员索引加入专业分类；目录与索引原子发布，不修改数据库。侧栏8用途排布通过，HUD构建及刷新段与0.4.0包一致。

11 Lua文件语法、13组模拟通过：专业训练师319、UI602、Questie目录328、端到端44、导航249、任务导航7083、任务UI254，任务参考831039返回点。真实DB中文/英文全库身份识别均311；模型地图专业305记录为299主分类+6精选副成员，12专业样例的搜索别名、收藏、开始导航、目标读取及源值不变通过；这些不是原生地图或站位承诺。当前角色在游戏中，仅只读截图观察，未重载或做新入口/物理点击/站位/可教技能验收。

部署 `20261113T105612Z`，冻结 `PersonalAddons/work/navigator-0.4.1-site`。包585107字节、15白名单文件，SHA-256 `6ad246ffc2d9505d4a72b8a8e0b72089860f19a6cc0b662e4085e1a23ce82414`。公开管理器0.2.1冻结源码重新构建后，公网HTTPS／fake目录安装、更新、备份恢复71项通过，未安装至真实游戏。

公网114资源逐字节／哈希通过，35旧ZIP不变；Chat0.9.3、Professions0.4.6、Targets0.1.46、Manager0.2.1与私有社区源码保留，未发布专业实验候选或本机管理器候选。www、chat健康、studio登录保护及建议只读接口正常。证据：`navigator-0.4.1-publish.log`、`navigator-0.4.1-live-verification.json`、`release-navigator-0.4.1-validation.json`及work中的专业/管理器检查记录。


## 目标选择 0.2.1 公开试用版（2026-11-15）

用户明确要求“上线吧”，授权发布本机友方战斗接管及日志候选。31文件ZIP、215547字节，SHA-256 `a86a002c87ffbf0a5dae0c096364be5522da6f5714ef542bff58d40a4c7db390`。26 Lua语法、22套10689模拟及独立复核通过；真实战斗受法者与恢复仍待用户验收，网站、包内说明均明确，不以模拟冒充游戏修复。源码冻结在 `PersonalAddons/work/targets-0.2.1-release-root`。

主工作目录public/ops落后于当前线上，因此从 `myforever-manager-050-release-20261115` 工作区取与生产全部146文件hash一致的完整快照及最新ops，冻结为 `PersonalAddons/work/targets-0.2.1-site`。仅目标页、目标JSON、首页生成卡片、sitemap及新增ZIP/校验改变；49个旧ZIP/安装器/nupkg、Chat0.10.0、Professions0.5.0、Navigator0.5.0、Manager0.5.0及其自身更新feed原字节保持。私有社区源码沿用生产hash。

用冻结目录的 `ops/sync_targets_release.py --dry-run`、`--publish` 发布，部署标识 `20261115T094105Z`。10项同步回归通过，公网HTTPS逐字节核验146资源通过；本机另10项页面/版本/新ZIP重点核验通过。公开管理器0.5.0同源Core/Tests独立构建，候选隔离68项、真实HTTPS隔离74项均0失败；无真实游戏/个人设置写入。www、chat健康、studio登录保护与建议只读接口正常，没有生产写入测试。

维护时请以已验证生产快照为基线，不直接用主目录的历史public覆盖新生产。证据：`ops/release-targets-0.2.1-validation.json`、`ops/targets-0.2.1-publish.log`、`ops/targets-0.2.1-live-verification.json`；管理器证据在 `PersonalAddons/local-logs/targets-0.2.1-release-20261115/manager050/`。


## 目标选择 0.2.2 公开试用版（2026-11-15）

用户明确授权官网及客户端同步。冻结源为 `PersonalAddons/work/targets-0.2.2-release-root`，31文件ZIP、217113字节，SHA-256 `28f17a2f21805f7aac5df6636ad6655044c1aa8339289b0be32cb9664e52751a`。本轮战斗单场景记录19次准确选中/恢复、4次正确对象发送及3次同施法编号成功，尚未确认buff实际附加或其他技能/边界。26 Lua语法、23套11423模拟及独立复核通过；不扩大敌方、子条或战斗同名怪GUID焦点范围。

从当前生产148文件逐字节快照构建 `PersonalAddons/work/targets-0.2.2-site`，使用该冻结目录的 `ops/sync_targets_release.py --zip ../../dist/MyForeverTargets-0.2.2-Trial.zip --notes ops/release-targets-0.2.2.json --publish --reuse-current`，部署 `20261115T115356Z`。这份冻结目录现为最新生产基线；主目录历史public/ops仍不能直接覆盖生产。

本次差量归档239623字节，新增2个文件并修改4个页面/元数据路径，150文件全树hash核对通过。50个旧ZIP/DMG/EXE/NUPKG与原148文件版本目录均保持原字节；不可变旧包复用硬链接，变更路径单独新建。没有删除历史发布或数据。Chat0.10.0、Professions0.5.0、Navigator0.5.0、Manager0.5.0及自身更新feed保留；社区源码hash保持。服务器空间不足以安全再全量复制历史包，因此使用显式复用模式。

复用模式仍遵循站点校验→部署→公网核验官方链；full/reuse共用远端持久flock，锁在读取旧状态前取得并持有至提交/回滚完成，切换前核验base，提交前核验current所有权。差量清单拒绝删除旧路径、改写旧不可变包、路径穿越、链接/重复成员及hash错配，核对完整新树后才切换。28项隔离测试及独立审查通过；不持同锁的旧外部脚本仍无法保证并发安全，未声称完整远端失败回滚已实测。

10项同步回归、148资源本机公网HTTPS逐字节/缓存核验、另10项重点核验通过；管理器0.5.0发行同源Core/Tests重新构建后，候选隔离68项及真实HTTPS隔离74项通过，不接触真实游戏或个人配置。www跳转、chat健康、studio登录保护、建议只读接口正常，无生产留言测试。证据见本冻结目录 `ops/release-targets-0.2.2-validation.json`、`targets-0.2.2-publish.log`、`targets-0.2.2-live-verification.json` 与 `targets-0.2.2-remote-tree-verification.json`；管理器回执在 `PersonalAddons/local-logs/targets-0.2.2-release-20261115/manager/`。

### 世界向导 0.6.0 · 2026-11-17

世界向导与网页问路已发布。生产 `20261117T025257Z`，冻结站位于 `PersonalAddons/work/navigator-0.6.0-site`。基于 `20261115T163629Z` 的增量发布更新 19 项，全部 168 个服务端文件与冻结站一致。53 个旧不可变文件保持原哈希，公开 HTTPS 校验通过。新 ZIP 有 22 项，624540 字节，SHA-256 为 `5659350990cca7e475b42c83237f05eb2cf54ab9f800f66dff5df89ddbe3a84f`。公开管理器 0.5.0 冻结源码的公网安装、升级与恢复回归在假游戏目录完成。网页模型与模型地图验证见 `PersonalAddons/work/navigator-0.6.0`，游戏角色实际行程待验。


## 2026-11-17 世界向导 0.7.0 与管理器 0.6.0

已部署 `20261117T034754Z`。基于 `20261117T025257Z` 更新 24 项，完整 180 个线上文件与 `PersonalAddons/work/navigator-0.7.0-site/public` 的 SHA-256 对齐。54 个旧不可变文件逐一核验。两款 Mac DMG、Windows Setup 和三平台 Velopack feed 与完整包在同批同步。管理器源提交 `567895f`，游戏端源 `3ac5785`。新增导航 ZIP 637146 字节，SHA-256 为 `313c864d40de97ae6a6264303a8626939f712f44e995b32b590caf8c7f972531`。原生模型实际应答、Lua/C# 双向回放、安装验证和生产文件清单见 `PersonalAddons/work/navigator-0.7.0/`。游戏内角色实际行程待验。

## 2026-11-18 世界向导 0.7.1 与管理器 0.6.2

生产发布号 `20261118T020837Z`，冻结站为 `PersonalAddons/work/navigator-0.7.1-site`。192 份线上文件的 SHA-256 与冻结站一致，61 个旧发行包保持原始哈希。插件 ZIP、三平台安装程序、更新源与校验文件在同一次部署切换。完整公网校验记录在 `PersonalAddons/work/navigator-0.7.1/remote-live-verification.json`，问路回放见同目录 `e2e.json`。

管理器与插件发版源码均为公开分支 `codex/navigator-client-bridge` 提交 `5154bbf`。新版游戏问路使用问题码和答复码在同一会话传递，真实 DeepSeek 答复与隔离桌面控件分别验证。真实角色键盘操作及任务交付待游戏内验证。
## 2026-11-14 星辉 UI / 午夜官网与管理器

用户已明确授权本批合并和发布。四插件与Manager使用各自同步脚本生成版本/历史/首页，单次部署完整冻结站点；可选三个插件由同批GitHub发行提供手动安装。theme.css显式设为no-cache，三份离线预览PNG加入verify_live；历史36个ZIP保持SHA-256。实际部署标识、公网结果见本批后续验证记录，不能只凭本地同步声明上线。
