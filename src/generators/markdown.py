from __future__ import annotations

import html
from pathlib import Path
from typing import Any, Dict, List
from urllib.parse import quote


def _shield_badge(item: Dict[str, Any]) -> str:
    label = quote(str(item["label"]).replace("-", "--").replace("_", "__").replace(" ", "_"), safe="")
    value = quote(str(item["value"]).replace("-", "--").replace("_", "__").replace(" ", "_"), safe="")
    color = item.get("color", "0D1117")
    logo = item.get("logo", "")
    logo_color = item.get("logoColor", "white")
    img_url = f"https://img.shields.io/badge/{label}-{value}-{color}?style=for-the-badge"
    if logo:
        img_url += f"&logo={quote(logo)}&logoColor={quote(logo_color)}"
    return f'<a href="{item["url"]}" target="_blank" rel="noopener noreferrer"><img src="{img_url}" alt="{html.escape(item["label"], quote=True)}" /></a>'


def _resolve_dotted(config: Dict[str, Any], dotted: str, default: str = "") -> str:
    cur: Any = config
    for part in dotted.split("."):
        if isinstance(cur, dict) and part in cur:
            cur = cur[part]
        else:
            return default
    return str(cur)


def _picture_tag(
    rel_path: str,
    width: Any,
    alt: str,
    assets_dir: str = "assets/readme",
    align: str = "",
    indent: str = "",
) -> str:
    esc_alt = html.escape(alt, quote=True)
    align_attr = f'align="{align}" ' if align else ""
    lines = [
        f"{indent}<picture>",
        f'{indent}  <source media="(prefers-color-scheme: dark)" srcset="./{assets_dir}/dark/{rel_path}" />',
        f'{indent}  <source media="(prefers-color-scheme: light)" srcset="./{assets_dir}/light/{rel_path}" />',
        f'{indent}  <img {align_attr}src="./{assets_dir}/dark/{rel_path}" width="{width}" alt="{esc_alt}" />',
        f"{indent}</picture>",
    ]
    return "\n".join(lines)


def _render_hero_masthead(config: Dict[str, Any]) -> str:
    hero = config["hero"]
    role = config["roleCard"]
    ai = config["aiEcosystem"]
    assets_dir = config["meta"]["assetsDir"]
    socials = "\n".join(_shield_badge(s) for s in config.get("socials", []))

    hero_media = (
        _picture_tag(hero["themedImage"], "100%", hero["alt"], assets_dir=assets_dir, indent="  ")
        if hero.get("themedImage")
        else f'  <img src="{hero["image"]}" width="100%" alt="{html.escape(hero["alt"], quote=True)}" />'
    )
    role_media = (
        _picture_tag(role["themedImage"], "49%", role["alt"], assets_dir=assets_dir)
        if role.get("themedImage")
        else f'<img src="{role["image"]}" width="49%" alt="{html.escape(role["alt"], quote=True)}" />'
    )
    ai_media = (
        _picture_tag(ai["themedImage"], "49%", ai["alt"], assets_dir=assets_dir)
        if ai.get("themedImage")
        else f'<img src="{ai["image"]}" width="49%" alt="{html.escape(ai["alt"], quote=True)}" />'
    )

    lines = [
        '<div align="center">',
        "",
        f'<a href="{hero["url"]}" target="_blank" rel="noopener noreferrer">',
        hero_media,
        "</a>",
        "",
        "<br /><br />",
        "",
        socials,
    ]

    quick_nav = config.get("quickNav", [])
    if quick_nav:
        anchors = " · ".join(
            f'<a href="{item["href"]}">{html.escape(item["label"])}</a>' for item in quick_nav
        )
        lines.extend(["", f"<sub>{anchors}</sub>"])

    lines.extend([
        "",
        "<br />",
        "",
        role_media,
        ai_media,
        "",
        "</div>",
    ])
    return "\n".join(lines)


def _render_split_bullets(sec: Dict[str, Any], config: Dict[str, Any]) -> str:
    parts: List[str] = []
    assets_dir = config["meta"]["assetsDir"]
    side = sec.get("sideImage")
    if side:
        align = side.get("align", "right")
        width = side.get("width", 320)
        if side.get("themedImage"):
            parts.append(
                _picture_tag(side["themedImage"], width, side["alt"], assets_dir=assets_dir, align=align)
            )
        else:
            parts.append(
                f'<img align="{align}" width="{width}" src="{side["src"]}" alt="{html.escape(side["alt"], quote=True)}" />'
            )
        parts.append("")

    if sec.get("heading"):
        parts.append(f'### {sec["heading"]}')
        parts.append("")

    for bullet in sec.get("bullets", []):
        if isinstance(bullet, dict) and bullet.get("label"):
            parts.append(f'* **{bullet["label"]}**: {bullet["text"]}')
        elif isinstance(bullet, dict):
            parts.append(f'* {bullet["text"]}')
        else:
            parts.append(f"* {bullet}")

    if side:
        parts.append("")
        parts.append(f'<br clear="{side.get("align", "right")}" />')

    admon = sec.get("admonition")
    if admon:
        kind = str(admon.get("kind", "TIP")).upper()
        parts.append("")
        parts.append(f"> [!{kind}]")
        if admon.get("title"):
            parts.append(f'> **{admon["title"]}**')
        for b_line in str(admon.get("body", "")).splitlines():
            parts.append(f"> {b_line}")

    return "\n".join(parts)


def _render_media_banner(sec: Dict[str, Any], config: Dict[str, Any]) -> str:
    alt = sec.get("alt") or _resolve_dotted(config, sec.get("altFrom", ""), "")
    width = sec.get("width", "100%")
    assets_dir = config["meta"]["assetsDir"]
    if sec.get("themedImage"):
        img_tag = _picture_tag(sec["themedImage"], width, alt, assets_dir=assets_dir, indent="  ")
    else:
        img_tag = f'  <img src="{sec["image"]}" width="{width}" alt="{html.escape(alt, quote=True)}" />'

    if sec.get("url"):
        inner = f'  <a href="{sec["url"]}" target="_blank" rel="noopener noreferrer">\n{img_tag}\n  </a>'
    else:
        inner = img_tag
    lines = ['<p align="center">', inner, "</p>"]
    return "\n".join(lines)


def _render_project_grid(sec: Dict[str, Any], config: Dict[str, Any]) -> str:
    lines: List[str] = []
    if sec.get("heading"):
        lines.append(f'### {sec["heading"]}')
        lines.append("")

    projects = config.get("projects", [])
    assets_dir = config["meta"]["assetsDir"]
    lines.append('<p align="center">')
    for proj in projects:
        pic = _picture_tag(
            f'repo-{proj["id"]}.svg',
            "49%",
            proj.get("alt", proj["name"]),
            assets_dir=assets_dir,
            indent="    ",
        )
        lines.append(f'  <a href="{proj["url"]}">\n{pic}\n  </a>')
    lines.append("</p>")

    more_links = sec.get("moreLinks", [])
    if more_links:
        label = sec.get("moreLinksLabel", "More:")
        anchors = " · ".join(f'<a href="{l["url"]}">{html.escape(l["label"])}</a>' for l in more_links)
        lines.extend(["", '<p align="center">', f"  <sub>{html.escape(label)} {anchors}</sub>", "</p>"])

    return "\n".join(lines)


def _render_cards_section(sec: Dict[str, Any], config: Dict[str, Any]) -> str:
    lines: List[str] = []
    if sec.get("heading"):
        lines.append(f'### {sec["heading"]}')
        lines.append("")

    assets_dir = config["meta"]["assetsDir"]
    cols = int(sec.get("columns", 2))
    img_width = "32%" if cols >= 3 else "49%"
    lines.append('<p align="center">')
    for card in sec.get("cards", []):
        pic = _picture_tag(
            f'card-{sec["id"]}-{card["id"]}.svg',
            img_width,
            card.get("alt", card["name"]),
            assets_dir=assets_dir,
            indent="    " if card.get("url") else "  ",
        )
        if card.get("url"):
            lines.append(f'  <a href="{card["url"]}" target="_blank" rel="noopener noreferrer">\n{pic}\n  </a>')
        else:
            lines.append(pic)
    lines.append("</p>")
    return "\n".join(lines)


def _render_tech_stack(sec: Dict[str, Any], config: Dict[str, Any]) -> str:
    labels = [item["label"] for row in config.get("techStack", []) for item in row.get("items", [])]
    alt = f"Tech stack: {', '.join(labels)}"
    assets_dir = config["meta"]["assetsDir"]
    lines: List[str] = []
    if sec.get("heading"):
        lines.append(f'### {sec["heading"]}')
        lines.append("")
    if sec.get("themedImage"):
        media = _picture_tag(sec["themedImage"], "100%", alt, assets_dir=assets_dir, indent="  ")
    else:
        media = f'  <img src="{sec["image"]}" width="100%" alt="{html.escape(alt, quote=True)}" />'
    lines.extend([
        '<p align="center">',
        media,
        "</p>",
    ])
    return "\n".join(lines)


def _render_markdown_section(sec: Dict[str, Any]) -> str:
    lines: List[str] = []
    if sec.get("heading"):
        lines.append(f'### {sec["heading"]}')
        lines.append("")
    if sec.get("body"):
        lines.append(sec["body"])
        lines.append("")
    for item in sec.get("bullets", []):
        if isinstance(item, dict) and item.get("label"):
            lines.append(f'* **{item["label"]}**: {item["text"]}')
        elif isinstance(item, dict):
            lines.append(f'* {item["text"]}')
        else:
            lines.append(f"* {item}")
    admon = sec.get("admonition")
    if admon:
        kind = str(admon.get("kind", "NOTE")).upper()
        lines.append("")
        lines.append(f"> [!{kind}]")
        if admon.get("title"):
            lines.append(f'> **{admon["title"]}**')
        for b_line in str(admon.get("body", "")).splitlines():
            lines.append(f"> {b_line}")
    return "\n".join(lines).rstrip()


def _render_include_section(sec: Dict[str, Any], root: Path, config: Dict[str, Any]) -> str:
    partial_path = (root / sec["file"]).resolve()
    content = partial_path.read_text(encoding="utf-8").strip()
    # Lightweight {{key.subkey}} variable interpolation from config/profile.json
    import re
    content = re.sub(
        r"\{\{\s*([a-zA-Z0-9_.]+)\s*\}\}",
        lambda m: _resolve_dotted(config, m.group(1), m.group(0)),
        content,
    )
    return content


def compile_readme(config: Dict[str, Any], root: Path) -> str:
    rendered_blocks: List[str] = []

    for sec in config.get("sections", []):
        if not sec.get("enabled", True):
            continue

        sec_type = sec["type"]
        if sec_type == "hero_masthead":
            block = _render_hero_masthead(config)
        elif sec_type == "split_bullets":
            block = _render_split_bullets(sec, config)
        elif sec_type == "media_banner":
            block = _render_media_banner(sec, config)
        elif sec_type == "project_grid":
            block = _render_project_grid(sec, config)
        elif sec_type == "cards":
            block = _render_cards_section(sec, config)
        elif sec_type == "tech_stack":
            block = _render_tech_stack(sec, config)
        elif sec_type == "markdown":
            block = _render_markdown_section(sec)
        elif sec_type == "include":
            block = _render_include_section(sec, root, config)
        else:
            raise ValueError(f"Unsupported section type '{sec_type}' in section '{sec.get('id')}'")

        if rendered_blocks and sec.get("dividerBefore", True):
            rendered_blocks.append("---")
        rendered_blocks.append(block)

    header = "<!-- Generated by scripts/build.py from config/profile.json. Do not edit manually. -->\n\n"
    return header + "\n\n".join(rendered_blocks) + "\n"
