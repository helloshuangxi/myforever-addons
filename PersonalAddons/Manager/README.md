# 我的无限 · 插件管理器

面向 afabiaoge.xyz 的 Windows / macOS 轻量桌面程序，专注于插件下载与更新管理。支持微信式聊天、商业技能助手、世界向导、目标选择、战场防御者和一键输出（骑士专版）。仅一键输出骑士专版需要 Key。

当前为 **0.10.0 试用版**。战场防御者独立读取 `/bgdefender/latest.json`。旧版升级后保留游戏目录、插件勾选和自动更新设置，要安装战场防御者请在列表中勾选。

## 玩家使用

1. Mac 打开匹配 Apple Silicon / Intel 的 DMG，将 `MyForeverManager.app` 拖入“应用程序”，再从那里启动。Windows 运行 x64 `Setup.exe`，安装后从开始菜单启动。首次替换前退出旧管理器。
2. 第一次启动，选择 `World of Warcraft` 总目录、其中的 `_forever_` 目录，或它的 `Interface/AddOns` 目录。程序只接受国服《魔兽世界：无限》目录。
3. 勾选要管理的插件，选择是否自动更新，然后保存。之后不必重复选择目录。
4. 程序运行时每 30 分钟检查更新。自动更新开启时自动下载并安装所选插件；关闭窗口即退出。游戏运行期间暂缓安装，退出游戏后自动重试。
5. 可随时手动检查、下载/更新、查看更新说明或恢复上次备份。恢复后会自动关闭自动更新，避免立刻重新升级。

仅替换已勾选的受管理插件自己的目录；不改动 `WTF`、`SavedVariables` 或其他插件。更新前校验 HTTPS 来源、下载大小、SHA-256 与 TOC 版本，先完整下载并校验，再替换旧文件。备份位于对应游戏目录 `Interface/.MyForeverManager`。

Windows 包未做 Authenticode 签名；Mac 包为本地临时签名，未做 Apple Developer ID 签名及公证。Mac 确认来源与校验值后，可按 Apple 官方说明，在尝试打开后进入“系统设置 → 隐私与安全性 → 仍要打开”确认例外（https://support.apple.com/zh-cn/102445）。

### 客户端自身更新

“自动更新客户端”与“自动更新已勾选插件”分别设置。自身更新默认开启，启动及运行中每 30 分钟检查，只下载当前操作系统/架构的新版本；正常退出时安装，也可点击“重启更新”。正在安装/恢复插件时先安全结束操作。

自身更新源位于官网 `/manager/updates/<rid>/`，分别服务当前系统与架构。Windows 安装到当前用户 `%LocalAppData%/MyForeverManagerApp`，设置保留在 `%LocalAppData%/MyForeverManager`；Mac 设置保留在 `~/Library/Application Support/MyForeverManager`。

## 项目结构

- `Core/`：跨平台版本查询、设置、安装、备份、恢复与自身更新状态机。
- `Desktop/`：Avalonia 轻量桌面界面。
- `Tests/`：使用临时目录和构造包的更新回归，以及隔离的真实官网包检查。
- `SelfUpdateTests/`：客户端自身更新的状态、失败、取消、数据迁移和更新来源测试。
- `packaging/`：跨平台编译、Mac 应用打包、安装器构建与签名脚本。
- `artifacts/`：本地构建产物，不混入游戏安装或个人数据。

## 编译

需要 .NET 10 SDK。在 macOS 构建安装器（使用固定版本 Velopack 1.2.161）：

```bash
dotnet tool install vpk --version 1.2.161 --tool-path /path/to/vpk-tools
python3 packaging/build_installers.py --dotnet /path/to/dotnet --vpk /path/to/vpk-tools/vpk
python3 ../../tools/restore_release_assets.py
dotnet run --project Tests/MyForeverManager.Tests.csproj -c Release -- --site-root ../website/public
dotnet run --project SelfUpdateTests/MyForeverManager.SelfUpdateTests.csproj -c Release
```

在本目录运行测试。网站目录有 `bgdefender/latest.json` 时，测试读取配套的正式下载包。缺少该清单时，隔离测试使用临时样例并标注 `offline fixture`。运行 `dotnet run --project Tests -c Release -- --live` 可从官网检查免费插件的实际下载，在临时游戏目录验证安装、更新和恢复。

完整验证与发布顺序见 [安装器与自身更新说明](packaging/INSTALLERS.md)。
