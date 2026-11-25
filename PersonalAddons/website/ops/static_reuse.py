"""Build/materialize an audited static delta without copying immutable binaries.

This module never changes ``current`` or a service. The normal deploy caller
does that only after this complete tree has passed verification. Its source is
embedded into the existing SSH stdin program; no server module install occurs.
"""
from pathlib import Path, PurePosixPath
import hashlib
import io
import json
import os
import re
import shutil
import stat
import tarfile

MANIFEST_NAME = ".myforever-static-manifest.json"
IMMUTABLE_SUFFIXES = {".zip", ".dmg", ".exe", ".nupkg"}
MAX_MANIFEST_BYTES = 2 * 1024 * 1024
MAX_FILES = 5000
MAX_DELTA_BYTES = 512 * 1024 * 1024
_RELEASE = re.compile(r"[0-9]{8}T[0-9]{6}Z")
_DIGEST = re.compile(r"[0-9a-f]{64}")
_PRIVATE = re.compile(r"(?:WTF|SavedVariables|backups?|node_modules|ops)", re.I)


def static_digest(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def _static_path(name):
    if not isinstance(name, str) or not name or len(name) > 512:
        raise ValueError("Invalid static path")
    p = PurePosixPath(name)
    if (p.is_absolute() or p.as_posix() != name or "\\" in name
            or re.match(r"^[A-Za-z]:", name) or any(ord(c) < 32 for c in name)
            or any(part in {".", ".."} or part.startswith(".") or _PRIVATE.fullmatch(part)
                   for part in p.parts)
            or p.suffix.lower() in {".py", ".sqlite", ".sqlite3", ".db", ".key", ".pem", ".sql"}):
        raise ValueError("Unsafe static path: " + name)
    return name


def _static_map(value):
    if not isinstance(value, dict) or not value or len(value) > MAX_FILES:
        raise ValueError("Invalid static manifest file map")
    for name, digest in value.items():
        _static_path(name)
        if not isinstance(digest, str) or not _DIGEST.fullmatch(digest):
            raise ValueError("Invalid static digest")
        if any(parent.as_posix() in value for parent in PurePosixPath(name).parents if parent.as_posix() != "."):
            raise ValueError("Static manifest has conflicting file/parent paths")
    if "index.html" not in value:
        raise ValueError("Static manifest has no index.html")
    return dict(value)


def static_tree(root):
    root = Path(root)
    if root.is_symlink() or not root.is_dir():
        raise ValueError("Static root must be a real directory")
    result = {}
    for path in sorted(root.rglob("*")):
        if path.is_symlink():
            raise ValueError("Static tree contains a symlink")
        if path.is_dir():
            _static_path(path.relative_to(root).as_posix())
            continue
        if not stat.S_ISREG(path.stat().st_mode):
            raise ValueError("Static tree contains a special file")
        name = _static_path(path.relative_to(root).as_posix())
        result[name] = static_digest(path)
    return _static_map(result)


def _static_manifest(value):
    if not isinstance(value, dict) or set(value) != {"schema", "base_release", "base_files", "files"}:
        raise ValueError("Invalid static delta manifest fields")
    if value["schema"] != 1 or not isinstance(value["base_release"], str) or not _RELEASE.fullmatch(value["base_release"]):
        raise ValueError("Invalid static base release")
    base_files, files = _static_map(value["base_files"]), _static_map(value["files"])
    if not set(base_files).issubset(files):
        raise ValueError("Static reuse cannot delete existing public paths")
    for name, digest in base_files.items():
        if PurePosixPath(name).suffix.lower() in IMMUTABLE_SUFFIXES and files[name] != digest:
            raise ValueError("Refusing to replace an immutable public binary: " + name)
    return {"schema": 1, "base_release": value["base_release"], "base_files": base_files, "files": files}


def static_delta_plan(public, baseline):
    """Pure local preparation. No network and no public-file mutation."""
    if not isinstance(baseline, dict):
        raise ValueError("Invalid production baseline")
    return _static_manifest({"schema": 1, "base_release": baseline.get("release"),
                             "base_files": baseline.get("files"), "files": static_tree(public)})


def static_changed(manifest):
    return sorted(name for name, digest in manifest["files"].items()
                  if manifest["base_files"].get(name) != digest)


def build_static_delta(public, baseline, archive):
    manifest = static_delta_plan(public, baseline)
    changed = static_changed(manifest)
    raw = (json.dumps(manifest, ensure_ascii=False, sort_keys=True) + "\n").encode()
    if len(raw) > MAX_MANIFEST_BYTES:
        raise ValueError("Static delta manifest exceeds limit")
    if sum((Path(public) / name).stat().st_size for name in changed) > MAX_DELTA_BYTES:
        raise ValueError("Static delta exceeds size limit")
    archive = Path(archive)
    if archive.exists() or archive.is_symlink():
        raise ValueError("Static delta archive already exists")
    with tarfile.open(archive, "w:gz") as target:
        info = tarfile.TarInfo(MANIFEST_NAME)
        info.size, info.mode = len(raw), 0o600
        target.addfile(info, io.BytesIO(raw))
        for name in changed:
            path = Path(public) / name
            if path.is_symlink() or static_digest(path) != manifest["files"][name]:
                raise ValueError("Static source changed during preparation")
            target.add(path, arcname=name, recursive=False)
    return {"base_release": manifest["base_release"], "files": len(manifest["files"]),
            "changed_files": changed, "archive_bytes": archive.stat().st_size,
            "immutable_reused": sum(PurePosixPath(name).suffix.lower() in IMMUTABLE_SUFFIXES
                                    for name in manifest["base_files"])}


def _static_unique_pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate static manifest key")
        result[key] = value
    return result


def assert_static_base(releases_dir, current_link, expected_release):
    """Refuse a stale baseline; do not roll another publisher back."""
    releases_dir, current_link = Path(releases_dir), Path(current_link)
    if (releases_dir.is_symlink() or not releases_dir.is_dir()
            or not isinstance(expected_release, str) or not _RELEASE.fullmatch(expected_release)):
        raise ValueError("Unsafe release root or identifier")
    source = releases_dir / expected_release
    if source.is_symlink() or not source.is_dir() or source.resolve().parent != releases_dir.resolve():
        raise ValueError("Unsafe static base directory")
    if not current_link.is_symlink() or current_link.resolve(strict=True) != source.resolve():
        raise ValueError("Production changed since the static snapshot; refresh before publishing")
    return source


def materialize_static_delta(archive, target, releases_dir, current_link):
    """Validate then create a fresh release, without changing current or base."""
    archive, target, releases_dir, current_link = map(Path, (archive, target, releases_dir, current_link))
    if archive.is_symlink() or not stat.S_ISREG(archive.stat().st_mode):
        raise ValueError("Static delta must be a regular archive")
    if (target.exists() or target.is_symlink() or not _RELEASE.fullmatch(target.name)
            or target.parent.resolve() != releases_dir.resolve()):
        raise ValueError("Static release target already exists or is unsafe")
    made = False
    created_inode = None
    try:
        with tarfile.open(archive) as bundle:
            members, seen, manifest_member = {}, set(), None
            for member in bundle:
                if member.name in seen or not member.isfile() or member.size < 0:
                    raise ValueError("Duplicate or nonregular static delta member")
                seen.add(member.name)
                if len(seen) > MAX_FILES + 1:
                    raise ValueError("Static delta has too many members")
                if member.name == MANIFEST_NAME:
                    manifest_member = member
                    if member.size > MAX_MANIFEST_BYTES:
                        raise ValueError("Static manifest exceeds limit")
                else:
                    members[_static_path(member.name)] = member
            if manifest_member is None:
                raise ValueError("Missing private static manifest")
            source = bundle.extractfile(manifest_member)
            manifest = _static_manifest(json.loads(source.read(MAX_MANIFEST_BYTES + 1),
                                                    object_pairs_hook=_static_unique_pairs))
            changed = static_changed(manifest)
            if set(members) != set(changed):
                raise ValueError("Extra or missing static delta payload")
            if sum(m.size for m in members.values()) > MAX_DELTA_BYTES:
                raise ValueError("Static delta exceeds size limit")
            base_source = assert_static_base(releases_dir, current_link, manifest["base_release"])
            if static_tree(base_source) != manifest["base_files"]:
                raise ValueError("Production static tree differs from baseline hashes")
            # Verify all new payloads before creating even an unreferenced tree.
            for name, member in members.items():
                digest = hashlib.sha256()
                stream = bundle.extractfile(member)
                for block in iter(lambda: stream.read(1024 * 1024), b""):
                    digest.update(block)
                if digest.hexdigest() != manifest["files"][name]:
                    raise ValueError("Static delta payload hash mismatch: " + name)
            assert_static_base(releases_dir, current_link, manifest["base_release"])
            target.mkdir()
            made, created_inode = True, target.stat().st_ino
            for name in sorted(set(manifest["files"]) - set(changed)):
                origin, destination = base_source / name, target / name
                destination.parent.mkdir(parents=True, exist_ok=True)
                if PurePosixPath(name).suffix.lower() in IMMUTABLE_SUFFIXES:
                    os.link(origin, destination)
                else:
                    shutil.copy2(origin, destination)
            for name in changed:
                destination = target / name
                destination.parent.mkdir(parents=True, exist_ok=True)
                # Changed paths were never linked from base; xb cannot mutate a
                # shared inode even if a payload/path mistake slips past checks.
                with destination.open("xb") as output, bundle.extractfile(members[name]) as stream:
                    shutil.copyfileobj(stream, output, 1024 * 1024)
                destination.chmod(0o644)
            if static_tree(target) != manifest["files"]:
                raise ValueError("Materialized static tree failed final hash/path verification")
            assert_static_base(releases_dir, current_link, manifest["base_release"])
            return manifest["base_release"]
    except Exception:
        # Only the fresh directory created by this call is owned by cleanup.
        # In particular, never touch current or follow a swapped target symlink.
        if made and not target.is_symlink() and target.is_dir() and target.stat().st_ino == created_inode:
            shutil.rmtree(target)
        raise
