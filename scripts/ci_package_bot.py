"""CI/local packager for Tomoe Bot Windows x64 Release.

Produces:
- `dist/tomoe-bot-<version>-win64/` (unpacked release tree + `manifest.json`)
- `dist/tomoe-bot-<version>-win64.zip`
- `dist/manifest.json` (enriched with `tag`, `archive_filename`, `archive_sha256`,
  `archive_size_bytes`, `download_url`, `hub_download_url`, `fallback_download_urls`
  for GitHub Releases + Tomoe Bot in-app one-click self-updater).
"""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import re
import shutil
import sys
import urllib.parse
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TZ = timezone(timedelta(hours=8))
DEFAULT_REPO = "tomoe1-1/tomoe-bot"
DEFAULT_HUB_URL = "https://tomoe-ai-hub.tomoe-ai.workers.dev"


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def read_pubspec_version(pubspec_path: Path) -> str:
    txt = pubspec_path.read_text(encoding="utf-8-sig")
    m = re.search(r"^\s*version:\s*([^\s#]+)", txt, flags=re.MULTILINE)
    if not m:
        raise ValueError(f"Could not find version in {pubspec_path}")
    return m.group(1).strip().lstrip("vV")


def package_bot(
    *,
    release_bin_dir: Path,
    out_dir: Path,
    version: str,
    repo: str = DEFAULT_REPO,
    hub_url: str = DEFAULT_HUB_URL,
) -> dict:
    if not (release_bin_dir / "tomoe-bot.exe").is_file():
        raise FileNotFoundError(f"Missing release binary: {release_bin_dir / 'tomoe-bot.exe'}")

    clean_ver = version.strip().lstrip("vV")
    tag = f"v{clean_ver.split('+', 1)[0]}"
    stage_dir = out_dir / f"tomoe-bot-{clean_ver}-win64"
    zip_name = f"tomoe-bot-{clean_ver}-win64.zip"
    zip_path = out_dir / zip_name

    if stage_dir.exists():
        shutil.rmtree(stage_dir)
    stage_dir.mkdir(parents=True, exist_ok=True)

    for item in release_bin_dir.iterdir():
        dst = stage_dir / item.name
        if item.is_dir():
            shutil.copytree(item, dst)
        else:
            shutil.copy2(item, dst)

    for src in (
        ROOT / "scripts" / "deploy.ps1",
        ROOT / "scripts" / "start_model.py",
        ROOT / "scripts" / "启动-tomoe-bot.bat",
        ROOT / "README.md",
        ROOT / "DEPLOY.md",
        ROOT / "LICENSE",
    ):
        if not src.is_file():
            raise FileNotFoundError(f"Missing package file: {src}")
        shutil.copy2(src, stage_dir / src.name)

    files_meta = []
    total_bytes = 0
    for p in sorted(stage_dir.rglob("*"), key=lambda x: x.relative_to(stage_dir).as_posix()):
        if not p.is_file():
            continue
        rel = p.relative_to(stage_dir).as_posix()
        sz = p.stat().st_size
        total_bytes += sz
        files_meta.append({
            "relative_path": rel,
            "bytes": sz,
            "sha256": _sha256_file(p),
        })

    enc_tag = urllib.parse.quote(tag, safe="")
    enc_zip = urllib.parse.quote(zip_name, safe="")
    gh_dl = f"https://github.com/{repo}/releases/download/{enc_tag}/{enc_zip}"
    hub_clean = hub_url.strip().rstrip("/")
    hub_dl = f"{hub_clean}/api/v1/bot/releases/download/{enc_tag}/{enc_zip}" if hub_clean else ""
    fallbacks = [u for u in (hub_dl, gh_dl) if u]

    base_manifest = {
        "name": "tomoe-bot",
        "version": clean_ver,
        "tag": tag,
        "platform": "windows-x64",
        "built_at": datetime.now(TZ).replace(microsecond=0).isoformat(),
        "archive_filename": zip_name,
        "download_url": gh_dl,
        "hub_download_url": hub_dl,
        "fallback_download_urls": fallbacks,
        "aligned_tomoe_ai": {
            "control_port_env": "TOMOE_PORT",
            "default_control_port": 22271,
            "chat_port": 22300,
            "ocr_integrated": True,
            "ocr_engine": "tomoe-local-ppocrv6-onnx-cv",
            "ocr_version": "PP-OCRv6_medium",
            "opencv_ocr_fusion": True,
            "uses_oas_22268": False,
            "bot_screen_method": "GET",
            "contribution_sync": True,
            "pull_update_rollback": True,
            "async_update_progress": True,
            "in_app_bot_self_update": True,
            "unified_release_layout": True,
            "cfc_acceptance_tasks": 43,
        },
        "file_count": len(files_meta),
        "total_bytes": total_bytes,
        "files": files_meta,
    }
    (stage_dir / "manifest.json").write_text(
        json.dumps(base_manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    if zip_path.exists():
        zip_path.unlink()
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for p in sorted(stage_dir.rglob("*"), key=lambda x: x.relative_to(stage_dir).as_posix()):
            if not p.is_file():
                continue
            arc = f"{stage_dir.name}/{p.relative_to(stage_dir).as_posix()}"
            zf.write(p, arc)

    zip_sha = _sha256_file(zip_path)
    zip_size = zip_path.stat().st_size

    release_manifest = dict(base_manifest)
    release_manifest["archive_sha256"] = zip_sha
    release_manifest["archive_size_bytes"] = zip_size
    (out_dir / "manifest.json").write_text(
        json.dumps(release_manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    return release_manifest


def _bump_and_sync_version(cur_full: str, target_full: str) -> None:
    for rel_path in ("src/pubspec.yaml", "scripts/deploy.ps1", "DEPLOY.md", "README.md"):
        fp = ROOT / rel_path
        if not fp.is_file():
            continue
        content = fp.read_text(encoding="utf-8-sig")
        updated = content.replace(cur_full, target_full)
        if rel_path == "scripts/deploy.ps1":
            fp.write_text(updated, encoding="utf-8-sig")
        else:
            fp.write_text(updated, encoding="utf-8")


def resolve_ci_version(override: str, out_dir: Path, github_output: str) -> dict:
    import subprocess

    cur_full = read_pubspec_version(ROOT / "src" / "pubspec.yaml")
    m = re.match(r"^(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?$", cur_full)
    if not m:
        raise ValueError(f"Unsupported version format: {cur_full}")
    maj, mino, pat, bld = int(m.group(1)), int(m.group(2)), int(m.group(3)), int(m.group(4) or 1)
    cur_tag = f"v{maj}.{mino}.{pat}"

    clean_override = override.strip().lstrip("vV")
    auto_bumped = False
    if clean_override:
        target_full = clean_override
        target_tag = f"v{clean_override.split('+', 1)[0]}"
        auto_bumped = target_full != cur_full
    else:
        chk = subprocess.run(["gh", "release", "view", cur_tag], cwd=str(ROOT), capture_output=True, text=True)
        if chk.returncode == 0:
            pat += 1
            bld += 1
            target_full = f"{maj}.{mino}.{pat}+{bld}"
            target_tag = f"v{maj}.{mino}.{pat}"
            auto_bumped = True
        else:
            target_full = cur_full
            target_tag = cur_tag

    if auto_bumped:
        _bump_and_sync_version(cur_full, target_full)

    prev_tag = ""
    rl = subprocess.run(
        ["gh", "release", "list", "--limit", "5", "--json", "tagName"],
        cwd=str(ROOT),
        capture_output=True,
        text=True,
    )
    if rl.returncode == 0 and rl.stdout.strip():
        for item in json.loads(rl.stdout):
            tn = str(item.get("tagName") or "")
            if tn and tn != target_tag:
                prev_tag = tn
                break

    cmd = ["git", "log", "--no-merges", "--pretty=format:- %s"]
    cmd.append(f"{prev_tag}..HEAD" if prev_tag else "-n 8")
    gl = subprocess.run(cmd, cwd=str(ROOT), capture_output=True, text=True, encoding="utf-8", errors="replace")
    commits = [ln for ln in gl.stdout.splitlines() if ln.strip() and "[skip ci]" not in ln][:12]
    notes_md = "\n".join(commits) if commits else f"- Tomoe Bot {target_tag} 自动构建更新"

    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "commits.md").write_text(notes_md + "\n", encoding="utf-8")

    if github_output:
        with Path(github_output).open("a", encoding="utf-8") as fh:
            fh.write(f"version={target_full}\n")
            fh.write(f"tag={target_tag}\n")
            fh.write(f"auto_bumped={'true' if auto_bumped else 'false'}\n")
    return {"version": target_full, "tag": target_tag, "auto_bumped": auto_bumped}


def write_release_body(out_dir: Path) -> Path:
    m = json.loads((out_dir / "manifest.json").read_text(encoding="utf-8"))
    commits_file = out_dir / "commits.md"
    commits = commits_file.read_text(encoding="utf-8").strip() if commits_file.is_file() else f"- Tomoe Bot {m['tag']} 自动构建更新"
    mb = m["archive_size_bytes"] / (1024 * 1024)
    body = (
        f"## Tomoe Bot `{m['tag']}`（Windows x64 · `{m['version']}`）\n\n"
        f"### 本次更新要点\n{commits}\n\n"
        f"### 下载与自更新\n"
        f"- **软件内一键更新**：在 Tomoe Bot 左侧栏点击 **「检查 Bot 更新」→「一键下载并更新」**（自动校验 SHA-256、自动备份并重启切换，支持 GitHub / Cloudflare 中转双源加速）；\n"
        f"- **压缩包**：`{m['archive_filename']}`（{mb:.1f} MB，SHA256 `{m['archive_sha256']}`）\n"
        f"- **校验清单**：`manifest.json`\n"
        f"- 配套后端引擎：[**tomoe-ai Releases**](https://github.com/tomoe1-1/tomoe-ai/releases/latest)\n"
    )
    body_path = out_dir / "release_body.md"
    body_path.write_text(body, encoding="utf-8")
    return body_path


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description="Package Tomoe Bot Windows Release zip + manifest.json")
    ap.add_argument("--resolve-version", action="store_true", help="Resolve/auto-bump version for CI")
    ap.add_argument("--write-release-body", action="store_true", help="Write release_body.md from manifest.json")
    ap.add_argument("--override-version", default="")
    ap.add_argument("--github-output", default="")
    ap.add_argument("--release-dir", type=Path, default=ROOT / "src" / "build" / "windows" / "x64" / "runner" / "Release")
    ap.add_argument("--out-dir", type=Path, default=ROOT / "dist_ci")
    ap.add_argument("--version", default="")
    ap.add_argument("--repo", default=DEFAULT_REPO)
    ap.add_argument("--hub-url", default=DEFAULT_HUB_URL)
    args = ap.parse_args()

    if args.resolve_version:
        info = resolve_ci_version(args.override_version, args.out_dir, args.github_output)
        print(json.dumps(info, ensure_ascii=False, indent=2))
        return 0
    if args.write_release_body:
        bp = write_release_body(args.out_dir)
        print(f"Wrote {bp}")
        return 0

    ver = args.version.strip() or read_pubspec_version(ROOT / "src" / "pubspec.yaml")
    manifest = package_bot(
        release_bin_dir=args.release_dir,
        out_dir=args.out_dir,
        version=ver,
        repo=args.repo,
        hub_url=args.hub_url,
    )
    print(json.dumps({
        "version": manifest["version"],
        "tag": manifest["tag"],
        "archive_filename": manifest["archive_filename"],
        "archive_size_mb": round(manifest["archive_size_bytes"] / (1024 * 1024), 2),
        "archive_sha256": manifest["archive_sha256"],
        "file_count": manifest["file_count"],
    }, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
