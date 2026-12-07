"""Build an immutable, allowlisted trial ZIP for add-ons without their own packager.

Usage: python3 tools/package_addon.py MyForeverOneKey [MyForeverSealWheel ...]

Only the TOC, the Lua files the TOC lists, allowlisted assets, a public README,
the MIT licence and the batch validation scope are packaged. Never WTF,
SavedVariables, logs or personal configuration. A versioned ZIP that already
exists is never overwritten with different content.
"""
from pathlib import Path, PurePosixPath
import hashlib
import json
import re
import sys
import zipfile

root = Path(__file__).resolve().parents[2]
docs = root / "PersonalAddons"
addons = root / "_forever_/Interface/AddOns"
VALIDATION = docs / "releases" / "suite-20261207-VALIDATION.md"
LICENSE = docs / "website/public/LICENSE.txt"
STAMP = (2026, 12, 7, 0, 0, 0)
INSTALL = "完整退出游戏后，仅将 {addon} 文件夹复制到 _forever_/Interface/AddOns/，保留 WTF，重新启动游戏。"

README = {
    "MyForeverProfessions": ("商业技能助手", [
        "查看专业进度、训练推荐与材料缺口，用不同专业图标寻找附近训练师；采集提醒、近距离矿草闪光与声音按原设置保留。",
        "0.5.1 新增全区巡矿路线（/myprof route）：读取本机已安装 QuestieDB 的无限服参考矿点并合并自己采过的位置，规划环线；不读取、移动或遮挡原生小地图。参考矿点不等于当前刷新。",
        "0.5.1 所有窗口跟随「我的无限」界面层级，默认低，不挡背包和系统菜单；/myui layer 切换 低 / 中 / 高。",
        "命令：/myprof。"]),
    "MyForeverCoach": ("玩家行为采集", [
        "在本机累计当前角色可观察的公开游戏行为（经验、死亡、进入战斗、技能与区域分布），不联网、不上传，不操作角色、键位、镜头或小地图。",
        "0.2.2 窗口跟随「我的无限」界面层级，默认低；/myui layer 切换。",
        "命令：/mybehavior（旧 /mycoach、/mfcoach 仍可用）。"]),
    "MyForeverMacros": ("个人宏工坊", [
        "常用宏模板、牧师辅助与圣骑士圣印缺失淡出提醒；只提供宏正文与提醒，不替玩家施法，不修改已有宏或动作条。",
        "0.2.4 窗口与圣印提醒跟随「我的无限」界面层级，默认低；/myui layer 切换。",
        "命令：/mymacro、/mypriest、/myseal。"]),
    "MyForeverFieldKit": ("随身手册", [
        "旅途随身记录与常用信息小手册，可选联动微信式聊天记录交易收支。",
        "0.1.2 窗口跟随「我的无限」界面层级，默认低；/myui layer 切换。",
        "命令：/myfield。"]),
    "MyForeverOneKey": ("一键输出", [
        "全职业一键输出：设一个按键，每次按下执行当前天赋的优先级宏，由游戏判断哪个技能放得出；脱战时按自己和目标的状态重写按键（圣骑士：圣印、审判节拍、精英起手、低蓝回蓝链）。",
        "按天赋点数自动识别输出天赋（治疗天赋不做，自动改用点数第二多的输出天赋），共 23 套输出天赋，每套可备多条链（输出 / 回蓝 / 群怪 / 爆发 / 保命等），提示条上方页签可点选，Shift + 主键轮换。",
        "按键用临时覆盖绑定交给插件的安全按钮执行宏，不改写你保存的按键设置；宏只在脱战时重写，不自动移动角色。",
        "命令：/ok 打开设置；/ok diag 查看天赋识别；/ok plan 查看各条链；/ok macro 查看宏正文。",
        "反馈时请附职业、天赋、等级与 /ok plan、/ok macro 的输出截图。"]),
    "MyForeverSealWheel": ("滚轮圣印", [
        "圣骑士专用：按住设定的快捷键再滚动鼠标滚轮，在已学会的圣印之间切换并施放（修饰键模式每滚一格施放；普通键/侧键模式松开时施放所选圣印），支持战斗中安全切换（通过安全按钮，由游戏执行施法）。",
        "命令：/sw 打开设置；/sw key <键名> 设快捷键（如 alt / f / button4）；/sw on | off 开关；/sw test 拖动预览；/sw reset 还原位置。"]),
}
ASSETS = {"MyForeverProfessions": ["Textures/EmptyMask.tga"]}


def build(name):
    addon = addons / name
    toc_path = addon / f"{name}.toc"
    toc = toc_path.read_text(encoding="utf-8")
    version = re.search(r"^## Version: ([0-9.]+)\s*$", toc, re.M).group(1)
    entries = [l.strip().replace("\\", "/") for l in toc.splitlines() if l.strip() and not l.lstrip().startswith("#")]
    assert len(entries) == len(set(entries)), "duplicate TOC entry"
    assert all(e.endswith(".lua") for e in entries), entries
    on_disk = {p.relative_to(addon).as_posix() for p in addon.rglob("*.lua")}
    assert on_disk == set(entries), f"Lua files differ from TOC: {sorted(on_disk ^ set(entries))}"
    payload = {}
    for rel in [f"{name}.toc", *entries, *ASSETS.get(name, [])]:
        path = PurePosixPath(rel)
        source = addon / path
        assert not path.is_absolute() and ".." not in path.parts and rel not in payload, rel
        assert source.is_file() and not source.is_symlink(), rel
        assert source.resolve().is_relative_to(addon.resolve()), rel
        payload[rel] = source.read_bytes()
    title, lines = README[name]
    readme = f"# 我的无限 · {title} {version} 试用版\n\n适配国服《魔兽世界：无限》1.60.1，Interface 16001。作者 Hyder，MIT 许可证。\n\n"
    readme += "\n".join("- " + l for l in lines) + "\n\n" + INSTALL.format(addon=name) + "\n共享样式随插件内嵌，无需额外安装。验证范围见 VALIDATION.md。\n"
    payload["README.md"] = readme.encode()
    payload["LICENSE.txt"] = (addon / "LICENSE.txt").read_bytes() if (addon / "LICENSE.txt").is_file() else LICENSE.read_bytes()
    payload["VALIDATION.md"] = VALIDATION.read_bytes()
    for rel in payload:
        low = rel.lower()
        assert not any(bad in low for bad in ("wtf", "savedvariables", ".bak", ".log", "account")), rel
    assert all(b"\0" not in v for k, v in payload.items() if not k.endswith(".tga"))
    dest = docs / "dist" / f"{name}-{version}-Trial.zip"
    members = {f"{name}/{k}": v for k, v in payload.items()}
    if dest.exists():
        with zipfile.ZipFile(dest) as archive:
            existing = {n: archive.read(n) for n in archive.namelist()}
        if existing != members:
            raise SystemExit(f"{dest.name} already exists with different content; use a new version.")
    else:
        with zipfile.ZipFile(dest, "x", compression=zipfile.ZIP_DEFLATED) as archive:
            for member, data in sorted(members.items()):
                info = zipfile.ZipInfo(member, STAMP)
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o100644 << 16
                archive.writestr(info, data)
    with zipfile.ZipFile(dest) as archive:
        assert archive.testzip() is None
        assert {n: archive.read(n) for n in archive.namelist()} == members
    digest = hashlib.sha256(dest.read_bytes()).hexdigest()
    dest.with_suffix(".zip.sha256").write_text(f"{digest}  {dest.name}\n")
    manifest = {"version": version, "sha256": digest, "size_bytes": dest.stat().st_size,
                "files": {k: hashlib.sha256(v).hexdigest() for k, v in sorted(payload.items())}}
    dest.with_suffix(".manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    return {"package": dest.name, "files": len(members), "size_bytes": dest.stat().st_size, "sha256": digest}


if __name__ == "__main__":
    for arg in sys.argv[1:] or sorted(README):
        print(json.dumps(build(arg), ensure_ascii=False))
