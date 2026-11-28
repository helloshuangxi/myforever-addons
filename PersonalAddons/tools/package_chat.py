"""Build an immutable Chat trial ZIP from the add-on directory; never package user data."""
from pathlib import Path
import hashlib, json, re, zipfile

root = Path(__file__).resolve().parents[2]
addon = root / "_forever_/Interface/AddOns/MyForeverChat"
version = re.search(r"^## Version: ([0-9.]+)$", (addon / "MyForeverChat.toc").read_text(), re.M).group(1)
dest = root / "PersonalAddons/dist" / f"MyForeverChat-{version}-Trial.zip"
payload = {}
for path in sorted(addon.rglob("*")):
    rel = path.relative_to(addon).as_posix()
    if path.is_file() and not path.name.startswith(".") and "__MACOSX" not in rel:
        payload[rel] = path.read_bytes()
assert not any(n.startswith(("WTF", "SavedVariables")) for n in payload)
toc = payload["MyForeverChat.toc"].decode()
assert {l.strip() for l in toc.splitlines() if l.strip().endswith(".lua")} <= set(payload), "TOC file missing"
if dest.exists():
    raise SystemExit("Refusing to overwrite a versioned ZIP. Use a new version.")
with zipfile.ZipFile(dest, "x", compression=zipfile.ZIP_DEFLATED) as archive:
    for name, content in payload.items():
        info = zipfile.ZipInfo(f"MyForeverChat/{name}", (2026, 11, 28, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        info.external_attr = 0o644 << 16
        archive.writestr(info, content)
digest = hashlib.sha256(dest.read_bytes()).hexdigest()
dest.with_suffix(".zip.sha256").write_text(f"{digest}  {dest.name}\n")
print(f"Built {dest.name}: {dest.stat().st_size} bytes; {len(payload)} files; SHA-256 {digest}")
