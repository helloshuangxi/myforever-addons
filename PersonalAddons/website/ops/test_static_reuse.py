#!/usr/bin/env python3
"""Local real-filesystem reuse regressions. Never connect to a server."""
from pathlib import Path
import contextlib
import copy
import io
import json
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace
import zipfile
import select

import static_reuse as reuse
import deploy
import sync_targets_release as sync


class StaticReuseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="static-reuse-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.releases = self.root / "releases"
        self.source = self.releases / "20261115T094105Z"
        self.source.mkdir(parents=True)
        self.write(self.source, "index.html", b"<html>old</html>")
        self.write(self.source, "style.css", b"old style")
        self.write(self.source, "downloads/Old-1.0.0.zip", b"immutable archive")
        self.write(self.source, "manager/downloads/Old-1.0.0.dmg", b"immutable dmg")
        self.write(self.source, "manager/downloads/Old-1.0.0.exe", b"immutable exe")
        self.write(self.source, "manager/updates/arm/Old-1.0.0.nupkg", b"immutable nupkg")
        self.current = self.root / "current"
        self.current.symlink_to("releases/" + self.source.name)
        self.public = self.root / "public"
        shutil.copytree(self.source, self.public)
        self.write(self.public, "index.html", b"<html>new</html>")
        self.write(self.public, "downloads/New-1.0.1.zip", b"new archive")
        self.baseline = {"release": self.source.name, "files": reuse.static_tree(self.source)}
        self.archive = self.root / "delta.tar.gz"
        reuse.build_static_delta(self.public, self.baseline, self.archive)
        self.target = self.releases / "20261115T120000Z"
        self.before = reuse.static_tree(self.source)

    @staticmethod
    def write(root, name, value):
        p = root / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(value)
        return p

    def manifest(self):
        return reuse.static_delta_plan(self.public, self.baseline)

    def craft(self, payloads=None, manifest=None, member_hook=None):
        dest = self.root / "crafted.tar.gz"
        manifest = self.manifest() if manifest is None else manifest
        payloads = {name: (self.public / name).read_bytes() for name in reuse.static_changed(self.manifest())} if payloads is None else payloads
        with tarfile.open(dest, "w:gz") as z:
            value = json.dumps(manifest).encode()
            meta = tarfile.TarInfo(reuse.MANIFEST_NAME);meta.size = len(value)
            z.addfile(meta, io.BytesIO(value))
            for name, value in payloads.items():
                meta = tarfile.TarInfo(name);meta.size = len(value)
                z.addfile(meta, io.BytesIO(value))
            if member_hook:
                member_hook(z)
        return dest

    def materialize(self, archive=None):
        return reuse.materialize_static_delta(archive or self.archive, self.target, self.releases, self.current)

    def unchanged(self):
        self.assertEqual(reuse.static_tree(self.source), self.before)
        self.assertEqual(os.readlink(self.current), "releases/" + self.source.name)

    def test_reuses_only_unchanged_immutable_inodes(self):
        self.assertEqual(self.materialize(), self.source.name)
        self.assertEqual(reuse.static_tree(self.target), reuse.static_tree(self.public))
        self.assertFalse((self.target / reuse.MANIFEST_NAME).exists())
        for name in self.before:
            original, new = self.source / name, self.target / name
            same_inode = original.stat().st_ino == new.stat().st_ino
            self.assertEqual(same_inode, original.suffix in reuse.IMMUTABLE_SUFFIXES, name)
        self.assertEqual((self.source / "index.html").read_bytes(), b"<html>old</html>")
        self.write(self.target, "style.css", b"new mutable copy")
        self.assertEqual((self.source / "style.css").read_bytes(), b"old style")
        self.unchanged()

    def test_archive_contains_only_delta_and_private_manifest(self):
        with tarfile.open(self.archive) as z:
            self.assertEqual(set(z.getnames()), {reuse.MANIFEST_NAME, "index.html", "downloads/New-1.0.1.zip"})
        self.assertLess(self.archive.stat().st_size, 4096)
        self.unchanged()

    def test_existing_target_is_never_modified(self):
        self.target.mkdir();self.write(self.target, "sentinel", b"keep")
        with self.assertRaises(ValueError):self.materialize()
        self.assertEqual((self.target / "sentinel").read_bytes(), b"keep")
        self.unchanged()

    def test_target_symlink_is_never_followed(self):
        self.target.symlink_to(self.source)
        with self.assertRaises(ValueError):self.materialize()
        self.assertTrue(self.target.is_symlink());self.unchanged()

    def test_wrong_current_release_rejected_without_target(self):
        other = self.releases / "20261115T100000Z";shutil.copytree(self.source, other)
        self.current.unlink();self.current.symlink_to(other)
        with self.assertRaises(ValueError):self.materialize()
        self.assertFalse(self.target.exists());self.assertEqual(self.current.resolve(), other.resolve())
        self.assertEqual(reuse.static_tree(self.source), self.before)

    def test_tampered_base_hash_rejected_before_creation(self):
        self.write(self.source, "style.css", b"someone changed base")
        with self.assertRaises(ValueError):self.materialize()
        self.assertFalse(self.target.exists())
        self.assertEqual((self.source / "style.css").read_bytes(), b"someone changed base")

    def test_base_symlinks_rejected(self):
        (self.source / "rogue").symlink_to(self.root)
        with self.assertRaises(ValueError):self.materialize()
        self.assertFalse(self.target.exists())

    def test_manifest_cannot_delete_prior_path(self):
        manifest = self.manifest();manifest["files"].pop("style.css")
        with self.assertRaises(ValueError):self.materialize(self.craft(manifest=manifest))
        self.assertFalse(self.target.exists());self.unchanged()

    def test_all_existing_binary_suffixes_are_immutable(self):
        for name in self.before:
            if Path(name).suffix not in reuse.IMMUTABLE_SUFFIXES:continue
            with self.subTest(name=name):
                manifest = self.manifest();manifest["files"][name] = "0" * 64
                with self.assertRaises(ValueError):self.materialize(self.craft(manifest=manifest))
        self.assertFalse(self.target.exists());self.unchanged()

    def test_unexpected_or_missing_members_rejected(self):
        for payload in ({"index.html": b"<html>new</html>"},
                        {"index.html": b"<html>new</html>", "downloads/New-1.0.1.zip": b"new archive", "extra.txt": b"x"}):
            with self.subTest(payload=list(payload)), self.assertRaises(ValueError):self.materialize(self.craft(payloads=payload))
        self.assertFalse(self.target.exists());self.unchanged()

    def test_bad_delta_hash_rejected_before_creation(self):
        payload = {"index.html": b"wrong", "downloads/New-1.0.1.zip": b"new archive"}
        with self.assertRaises(ValueError):self.materialize(self.craft(payloads=payload))
        self.assertFalse(self.target.exists());self.unchanged()

    def test_manifest_schema_digest_and_release_validation(self):
        for mutate in [lambda m: m.update(schema=2), lambda m: m.update(base_release="../../x"),
                       lambda m: m["files"].update({"style.css": "bad"}), lambda m: m.update(extra=True)]:
            manifest = self.manifest();mutate(manifest)
            with self.subTest(manifest=manifest), self.assertRaises(ValueError):self.materialize(self.craft(manifest=manifest))
        self.assertFalse(self.target.exists());self.unchanged()

    def test_bad_archive_paths(self):
        for name in ["../escape", "/absolute", "C:/windows", "./index.html", "a//b", "a\\b", "WTF/a.lua", ".private", "ops/a.json", "code.py"]:
            with self.subTest(name=name), self.assertRaises(ValueError):
                self.materialize(self.craft(payloads={name: b"x"}))
        self.assertFalse(self.target.exists());self.unchanged()

    def test_nonregular_and_duplicate_archive_members(self):
        for kind in [tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.DIRTYPE, tarfile.FIFOTYPE]:
            def add(z, kind=kind):
                m = tarfile.TarInfo("unsafe");m.type = kind;m.linkname = "index.html";z.addfile(m)
            with self.subTest(kind=kind), self.assertRaises(ValueError):self.materialize(self.craft(member_hook=add))
        def duplicate(z):
            m = tarfile.TarInfo("index.html");m.size = 1;z.addfile(m, io.BytesIO(b"x"))
        with self.assertRaises(ValueError):self.materialize(self.craft(member_hook=duplicate))
        self.assertFalse(self.target.exists());self.unchanged()

    def test_missing_and_duplicate_manifest_rejected(self):
        path = self.root / "no-manifest.tar.gz"
        with tarfile.open(path, "w:gz") as z:
            m = tarfile.TarInfo("index.html");m.size = 1;z.addfile(m, io.BytesIO(b"x"))
        with self.assertRaises(ValueError):self.materialize(path)
        def duplicate(z):
            value = b"{}";m = tarfile.TarInfo(reuse.MANIFEST_NAME);m.size = len(value);z.addfile(m, io.BytesIO(value))
        with self.assertRaises(ValueError):self.materialize(self.craft(member_hook=duplicate))
        self.unchanged()

    def test_duplicate_json_keys_rejected(self):
        path = self.root / "duplicate-json.tar.gz"
        value = b'{"schema":1,"schema":1}'
        with tarfile.open(path, "w:gz") as z:
            m = tarfile.TarInfo(reuse.MANIFEST_NAME);m.size = len(value);z.addfile(m, io.BytesIO(value))
        with self.assertRaises(ValueError):self.materialize(path)
        self.assertFalse(self.target.exists());self.unchanged()

    def test_read_bytes_is_not_used_to_hash_public_binary(self):
        with patch.object(Path, "read_bytes", side_effect=AssertionError("Use streaming hash")):
            self.materialize()
        self.unchanged()

    def test_failure_during_linking_removes_only_own_target(self):
        real_link = os.link
        def fail(origin, destination):
            real_link(origin, destination)
            raise OSError("fixture disk failure")
        with patch.object(reuse.os, "link", side_effect=fail), self.assertRaises(OSError):self.materialize()
        self.assertFalse(self.target.exists());self.unchanged()

    def test_concurrent_publish_is_preserved_and_partial_target_removed(self):
        other = self.releases / "20261115T110000Z";shutil.copytree(self.source, other)
        real_link = os.link;switched = False
        def publish(origin, destination):
            nonlocal switched
            real_link(origin, destination)
            if not switched:
                switched = True;self.current.unlink();self.current.symlink_to(other)
        with patch.object(reuse.os, "link", side_effect=publish), self.assertRaises(ValueError):self.materialize()
        self.assertFalse(self.target.exists());self.assertEqual(self.current.resolve(), other.resolve())
        self.assertEqual(reuse.static_tree(self.source), self.before)

    def test_local_preparation_has_no_remote_or_source_side_effects(self):
        with patch.object(subprocess, "run", side_effect=AssertionError("No network")):
            report = reuse.build_static_delta(self.public, self.baseline, self.root / "again.tar.gz")
        self.assertEqual(report["immutable_reused"], 4)
        self.assertEqual(report["changed_files"], ["downloads/New-1.0.1.zip", "index.html"])
        self.unchanged()

    def test_size_limit_is_checked_before_creation(self):
        with patch.object(reuse, "MAX_DELTA_BYTES", 1), self.assertRaises(ValueError):self.materialize()
        self.assertFalse(self.target.exists());self.unchanged()

    def remote_static_prefix(self, archive=None):
        community = self.root / "community.tar.gz";community.write_bytes(b"private fixture")
        caddy = self.root / "Caddyfile";caddy.write_text(deploy.BLOCK)
        code = deploy.REMOTE.split("backup=base/'backups'/release;")[0]
        code = code.replace("BLOCK_VALUE", repr(deploy.BLOCK))
        code = code.replace("'/var/www/myforeverchat-community'", repr(str(self.root / "community")))
        code = code.replace("'/var/www/myforeverchat'", repr(str(self.root)))
        code = code.replace("'/var/www/linzihan-v3/Caddyfile'", repr(str(caddy)))
        code = Path(reuse.__file__).read_text() + "\n" + code
        argv = ["remote.py", str(archive or self.archive), self.target.name, str(community), "reuse-current"]
        with patch.object(sys, "argv", argv):exec(compile(code, "<embedded-remote-static-phase>", "exec"), {})
        return caddy

    def test_embedded_remote_static_phase_materializes_before_service_actions(self):
        with patch.object(subprocess, "run", side_effect=AssertionError("Static preparation cannot run services")):
            caddy = self.remote_static_prefix()
        self.assertEqual(caddy.read_text(), deploy.BLOCK)
        self.assertEqual(reuse.static_tree(self.target), reuse.static_tree(self.public))
        self.unchanged()

    def test_embedded_remote_failure_cleans_only_its_incoming_archives(self):
        bad = self.craft(payloads={"index.html": b"wrong", "downloads/New-1.0.1.zip": b"new archive"})
        with self.assertRaises(ValueError):self.remote_static_prefix(bad)
        self.assertFalse(self.target.exists());self.assertFalse(bad.exists())
        self.assertFalse((self.root / "community.tar.gz").exists());self.unchanged()

    def test_shared_lock_blocks_full_reuse_interleave_at_final_assert_cutover_gap(self):
        # Run real local processes. The first is paused after the actual reuse
        # preparation/final base assertion, immediately before set_current.
        community = self.root / "community.tar.gz";community.write_bytes(b"fixture")
        caddy = self.root / "Caddyfile";caddy.write_text(deploy.BLOCK)
        code = deploy.REMOTE.split("backup=base/'backups'/release;")[0]
        code = code.replace("BLOCK_VALUE", repr(deploy.BLOCK))
        code = code.replace("'/var/www/myforeverchat-community'", repr(str(self.root / "community")))
        code = code.replace("'/var/www/myforeverchat'", repr(str(self.root)))
        code = code.replace("'/var/www/linzihan-v3/Caddyfile'", repr(str(caddy)))
        holder = Path(reuse.__file__).read_text() + "\n" + code + '''\nassert_static_base(base/'releases',base/'current',reuse_base_release)\nprint('READY',flush=True)\nsys.stdin.read(1)\nset_current('releases/'+release)\n'''
        args = [str(self.archive), self.target.name, str(community), "reuse-current"]
        process = subprocess.Popen([sys.executable, "-c", holder, *args], stdin=subprocess.PIPE,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.addCleanup(lambda: process.kill() if process.poll() is None else None)
        ready, _, _ = select.select([process.stdout], [], [], 5)
        self.assertTrue(ready, "local lock holder reached final assertion")
        self.assertEqual(process.stdout.readline().strip(), "READY")
        lock_path = self.root / ".deploy.lock";lock_inode = lock_path.stat().st_ino
        # The same early lock prefix is used even by default/full mode. If it
        # failed to lock, its absent archive would otherwise fail later instead.
        prefix = deploy.REMOTE.split("community_base=pathlib.Path")[0]
        prefix = prefix.replace("'/var/www/myforeverchat'", repr(str(self.root)))
        second = subprocess.run([sys.executable, "-c", prefix, str(self.root/'absent.tar.gz'),
                                 "20261115T121000Z", str(community)], capture_output=True, text=True)
        self.assertNotEqual(second.returncode, 0)
        self.assertIn("Another deployment is running", second.stderr)
        self.unchanged()
        process.stdin.write("x");process.stdin.flush()
        stdout, stderr = process.communicate(timeout=5)
        self.assertEqual(process.returncode, 0, stderr)
        self.assertEqual(self.current.resolve(), self.target.resolve())
        self.assertEqual(reuse.static_tree(self.source), self.before)
        self.assertEqual(lock_path.stat().st_ino, lock_inode)
        # Process exit releases the lock, not deletion/replacement of the inode.
        third = subprocess.run([sys.executable, "-c", prefix, str(self.root/'absent.tar.gz'),
                                "20261115T121000Z", str(community)], capture_output=True, text=True)
        self.assertEqual(third.returncode, 0, third.stderr)
        self.assertEqual(lock_path.stat().st_ino, lock_inode)


class DeployModeTests(unittest.TestCase):
    def test_default_mode_still_uploads_full_tree_without_helper(self):
        self.run_mode(False)

    def test_reuse_mode_uploads_delta_and_embeds_helper(self):
        self.run_mode(True)

    def run_mode(self, reuse_current):
        with tempfile.TemporaryDirectory(prefix="static-deploy-mode-") as td:
            root = Path(td);public = root / "public";public.mkdir()
            (public / "index.html").write_text("<html>new</html>")
            (public / "style.css").write_text("style")
            (root / "community").mkdir();(root / "ops").mkdir()
            for name in ["server.py", "admin.py"]:(root / "community" / name).write_text("# fixture")
            (root / "ops/static_reuse.py").write_text(Path(reuse.__file__).read_text())
            baseline = {"release": "20261115T094105Z", "files": reuse.static_tree(public)}
            baseline["files"]["index.html"] = __import__("hashlib").sha256(b"<html>old</html>").hexdigest()
            baseline_path = root / "ops/production-before.json";baseline_path.write_text(json.dumps(baseline))
            archives, remote_inputs, commands = [], [], []
            def upload(path, *args, **kwargs):
                with tarfile.open(path) as z:archives.append(set(z.getnames()))
            def run(command, **kwargs):
                commands.append(command)
                if kwargs.get("input"):remote_inputs.append(kwargs["input"])
                return SimpleNamespace(returncode=0, stdout='{"status":"deployed"}', stderr="")
            argv = ["deploy.py", "--public", str(public), "--execute"]
            if reuse_current:argv += ["--reuse-current", "--reuse-manifest", str(baseline_path)]
            with patch.object(deploy, "ROOT", root), patch.object(deploy, "upload_archive", side_effect=upload), \
                    patch.object(deploy.subprocess, "run", side_effect=run), patch.object(sys, "argv", argv), \
                    contextlib.redirect_stdout(io.StringIO()):deploy.main()
            self.assertEqual(archives[1], {"server.py", "admin.py"})
            self.assertEqual(len(remote_inputs), 1)
            compile(remote_inputs[0], "<remote-program>", "exec")
            if reuse_current:
                self.assertEqual(archives[0], {reuse.MANIFEST_NAME, "index.html"})
                self.assertIn("def materialize_static_delta", remote_inputs[0])
                self.assertTrue(commands[-1][-1].endswith(" reuse-current"))
            else:
                self.assertEqual(archives[0], {"index.html", "style.css"})
                self.assertNotIn("def materialize_static_delta", remote_inputs[0])
                self.assertFalse(commands[-1][-1].endswith(" reuse-current"))

    def test_sync_publish_forwards_explicit_mode_only_to_deploy(self):
        for mode in [False, True]:
            calls = []
            release = {"version": "0.2.2", "download": {"sha256": "0" * 64}}
            with tempfile.TemporaryDirectory(prefix="static-sync-forward-") as td:
                notes = Path(td) / "notes.json";notes.write_text("{}")
                argv = ["sync_targets_release.py", "--zip", "fixture.zip", "--notes", str(notes), "--publish"]
                if mode:argv.append("--reuse-current")
                with patch.object(sync, "prepare", return_value=({}, release)), patch.object(sync, "apply"), \
                        patch.object(sync.subprocess, "run", side_effect=lambda c, **kw: calls.append(c)), \
                        patch.object(sys, "argv", argv), contextlib.redirect_stdout(io.StringIO()):sync.main()
            self.assertEqual([Path(c[1]).name for c in calls], ["verify_site.py", "deploy.py", "verify_live.py"])
            self.assertEqual("--reuse-current" in calls[1], mode)
            self.assertNotIn("--reuse-current", calls[0]);self.assertNotIn("--reuse-current", calls[2])

    def test_sync_reuse_dry_run_still_has_no_network_or_apply(self):
        with tempfile.TemporaryDirectory(prefix="static-sync-dry-") as td:
            notes = Path(td) / "notes.json";notes.write_text("{}")
            release = {"version": "0.2.2", "download": {"sha256": "0" * 64}}
            argv = ["sync_targets_release.py", "--zip", "fixture.zip", "--notes", str(notes), "--dry-run", "--reuse-current"]
            with patch.object(sync, "prepare", return_value=({}, release)), \
                    patch.object(sync, "apply", side_effect=AssertionError("No writes")), \
                    patch.object(sync.subprocess, "run", side_effect=AssertionError("No network")), \
                    patch.object(sys, "argv", argv), contextlib.redirect_stdout(io.StringIO()):sync.main()


if __name__ == "__main__":
    unittest.main(verbosity=2)
