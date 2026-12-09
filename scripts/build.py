#!/usr/bin/env python3
"""Build modular GitHub profile README.md and visual assets from config/profile.json."""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from src.generators.markdown import compile_readme  # noqa: E402
from src.generators.svgs import generate_all_svgs  # noqa: E402
from src.generators.tech_stack import generate_tech_stack_svg  # noqa: E402


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Compile config-driven GitHub profile README and assets.")
    parser.add_argument("--config", type=Path, default=ROOT / "config" / "profile.json", help="Path to profile JSON config")
    parser.add_argument("--gifs", action="store_true", help="Also re-render animated GIFs using Swift CoreGraphics/ImageIO (macOS)")
    parser.add_argument(
        "--only-gif",
        choices=["all", "hero", "radar", "desk", "notes", "footer"],
        help="Re-render only a single animated GIF target (implies --gifs)",
    )
    parser.add_argument("--clean", action="store_true", help="Remove orphaned repo-*.svg and card-*.svg files not in config")
    parser.add_argument("--no-audit", action="store_true", help="Skip running audit_readme.py after build")
    return parser.parse_args()


def render_gifs(config_path: Path, assets_dir: Path, target: str) -> None:
    if sys.platform != "darwin":
        raise SystemExit("GIF compilation requires macOS (CoreGraphics + ImageIO).")

    swift_src = ROOT / "src" / "generators" / "render_gifs.swift"
    build_dir = ROOT / ".swift-build"
    cache_dir = build_dir / "module-cache"
    bin_path = build_dir / "render_gifs"
    build_dir.mkdir(parents=True, exist_ok=True)
    cache_dir.mkdir(parents=True, exist_ok=True)

    if not bin_path.exists() or swift_src.stat().st_mtime > bin_path.stat().st_mtime:
        print("Compiling render_gifs.swift...")
        subprocess.run(
            ["swiftc", "-O", "-module-cache-path", str(cache_dir), str(swift_src), "-o", str(bin_path)],
            check=True,
        )

    subprocess.run([str(bin_path), str(config_path), str(assets_dir), target], check=True)


def clean_orphans(config: dict, assets_dir: Path) -> None:
    expected_repos = {f"repo-{p['id']}.svg" for p in config.get("projects", [])}
    expected_cards = {
        f"card-{sec['id']}-{card['id']}.svg"
        for sec in config.get("sections", [])
        if sec.get("enabled", True) and sec.get("type") == "cards"
        for card in sec.get("cards", [])
    }
    for mode in ("dark", "light"):
        mode_dir = assets_dir / mode
        if not mode_dir.is_dir():
            continue
        for path in mode_dir.glob("repo-*.svg"):
            if path.name not in expected_repos:
                path.unlink()
                print(f"Removed orphaned {mode}/{path.name}")
        for path in mode_dir.glob("card-*.svg"):
            if path.name not in expected_cards:
                path.unlink()
                print(f"Removed orphaned {mode}/{path.name}")
        stale_snake = mode_dir / "contrib-snake.gif"
        if stale_snake.exists():
            stale_snake.unlink()
            print(f"Removed retired {mode}/contrib-snake.gif")
    for legacy in list(assets_dir.glob("*.svg")) + list(assets_dir.glob("*.gif")):
        legacy.unlink()
        print(f"Removed legacy flat asset {legacy.name}")


def main() -> int:
    args = parse_args()
    config_path = args.config.resolve()
    config = json.loads(config_path.read_text(encoding="utf-8"))

    assets_dir = (ROOT / config["meta"]["assetsDir"]).resolve()
    readme_path = (ROOT / config["meta"]["outputReadme"]).resolve()
    icons_dir = ROOT / "src" / "icons"

    svgs = generate_all_svgs(config, assets_dir)
    stack_svgs = generate_tech_stack_svg(config, icons_dir, assets_dir)
    print(f"Generated {len(svgs) + len(stack_svgs)} SVGs in {assets_dir.relative_to(ROOT)}/{{dark,light}}")

    if args.clean:
        clean_orphans(config, assets_dir)

    if args.gifs or args.only_gif:
        target = args.only_gif or "all"
        render_gifs(config_path, assets_dir, target)

    readme_md = compile_readme(config, ROOT)
    readme_path.write_text(readme_md, encoding="utf-8")
    print(f"Wrote {readme_path.relative_to(ROOT)} ({len(readme_md.splitlines())} lines)")

    if not args.no_audit:
        subprocess.run([sys.executable, str(ROOT / "scripts" / "audit_readme.py"), str(readme_path)], check=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
