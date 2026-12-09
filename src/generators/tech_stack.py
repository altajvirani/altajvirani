from __future__ import annotations

import re
from pathlib import Path
from typing import Any, Dict, List, Optional

from .theme import esc, get_theme


def _namespace_ids(svg_content: str, prefix: str) -> str:
    ids = set(re.findall(r'\bid="([^"]+)"', svg_content))
    patched = svg_content
    for gid in sorted(ids, key=len, reverse=True):
        new_id = f"{prefix}_{gid}"
        patched = patched.replace(f'id="{gid}"', f'id="{new_id}"')
        patched = patched.replace(f"url(#{gid})", f"url(#{new_id})")
        patched = patched.replace(f'href="#{gid}"', f'href="#{new_id}"')
    return patched


def _load_tile(item: Dict[str, Any], idx: int, icons_dir: Path, tile_bg: str) -> str:
    icon_name = item["icon"]
    source = item.get("source", "skillicons")

    if source == "skillicons":
        candidate = icons_dir / "skillicons" / f"{icon_name}.svg"
        if candidate.is_file():
            raw = candidate.read_text(encoding="utf-8")
            patched = _namespace_ids(raw, f"sk_{idx}")
            inner = re.sub(r"^<svg[^>]*>", "", patched.strip()).rsplit("</svg>", 1)[0]
            return inner

    custom_path = icons_dir / "custom" / f"{icon_name}.svg"
    if not custom_path.is_file():
        raise FileNotFoundError(f"Icon '{icon_name}' not found under {icons_dir / 'skillicons'} or {icons_dir / 'custom'}")

    raw = custom_path.read_text(encoding="utf-8")
    raw = re.sub(r"<title>.*?</title>", "", raw, flags=re.S)
    inner = re.sub(r"^<svg[^>]*>", "", raw.strip()).rsplit("</svg>", 1)[0]
    inner = _namespace_ids(inner, f"cu_{idx}")

    grad_def = ""
    gradient = item.get("gradient")
    if isinstance(gradient, list) and len(gradient) >= 2:
        grad_id = f"cu_{idx}_grad"
        grad_def = (
            f'<defs><linearGradient id="{grad_id}" x1="0" y1="0" x2="256" y2="256" gradientUnits="userSpaceOnUse">'
            f'<stop offset="0%" stop-color="{esc(gradient[0])}"/>'
            f'<stop offset="100%" stop-color="{esc(gradient[1])}"/>'
            f"</linearGradient></defs>"
        )
        inner = inner.replace("<path ", f'<path fill="url(#{grad_id})" ')
    elif item.get("monoFill"):
        fill = esc(item["monoFill"])
        inner = inner.replace("<path ", f'<path fill="{fill}" ')

    return (
        f'<rect width="256" height="256" fill="{tile_bg}" rx="60"/>\n'
        f"{grad_def}\n"
        f'<g transform="translate(44, 44) scale(7.0)">\n{inner}\n</g>'
    )


def generate_tech_stack_svg(config: Dict[str, Any], icons_dir: Path, assets_root: Path) -> List[Path]:
    rows: List[Dict[str, Any]] = config.get("techStack", [])
    written: List[Path] = []

    for mode in ("dark", "light"):
        theme = get_theme(config, mode)
        mono = theme["fontMono"]

        width = 1200
        tile_px = 62.0
        scale = tile_px / 256.0
        top_pad = 30
        row_pitch = 144
        height = max(180, top_pad + len(rows) * row_pitch - 16)

        body: List[str] = []
        all_labels: List[str] = []
        global_idx = 0

        for row_idx, row in enumerate(rows):
            ry = top_pad + row_idx * row_pitch
            items: List[Dict[str, Any]] = row.get("items", [])
            if not items:
                continue

            accent_key = "accentDark" if mode == "dark" else "accentLight"
            accent = row.get(accent_key, row.get("accent", theme["blue"]))

            body.append(
                f'<text x="600" y="{ry + 14}" text-anchor="middle" font-family="{mono}" '
                f'font-size="13.5" font-weight="700" letter-spacing="1.4" fill="{esc(accent)}">'
                f'{esc(row["title"])}</text>'
            )

            n = len(items)
            step = 132 if n <= 8 else (112 if n == 9 else max(84, min(104, int(1060 / max(1, n - 1)))))
            total_w = (n - 1) * step + tile_px
            x0 = (width - total_w) / 2.0
            ty = ry + 28

            for col_idx, item in enumerate(items):
                ix = x0 + col_idx * step
                tile_svg = _load_tile(item, global_idx, icons_dir, theme["tileBg"])
                global_idx += 1
                all_labels.append(item["label"])
                body.append(f'<g transform="translate({ix:.1f}, {ty:.1f}) scale({scale:.5})">')
                body.append(tile_svg)
                body.append("</g>")
                body.append(
                    f'<text x="{ix + tile_px / 2:.1f}" y="{ty + tile_px + 20:.1f}" text-anchor="middle" '
                    f'font-family="{mono}" font-size="12.5" font-weight="600" fill="{theme["textBody"]}">'
                    f'{esc(item["label"])}</text>'
                )

        pattern_id = f"stack-grid-{mode}"
        svg = f'''<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{width}" height="{height}" viewBox="0 0 {width} {height}" role="img" aria-labelledby="title desc">
  <title id="title">Tech Stack</title>
  <desc id="desc">Unified icon board covering {esc(", ".join(all_labels))}.</desc>
  <defs>
    <pattern id="{pattern_id}" width="28" height="28" patternUnits="userSpaceOnUse">
      <circle cx="14" cy="14" r="1" fill="{theme["border"]}"/>
    </pattern>
  </defs>
  <rect x="2" y="2" width="{width - 4}" height="{height - 4}" rx="22" fill="{theme["bg"]}" stroke="{theme["border"]}" stroke-width="2"/>
  <rect x="2" y="2" width="{width - 4}" height="{height - 4}" rx="22" fill="url(#{pattern_id})"/>
  {chr(10).join(body)}
</svg>
'''
        out_dir = assets_root / mode
        out_dir.mkdir(parents=True, exist_ok=True)
        out = out_dir / "tech-stack.svg"
        out.write_text(svg, encoding="utf-8")
        written.append(out)

    return written
