from __future__ import annotations

from pathlib import Path
from typing import Any, Dict, List

from .theme import esc, get_theme


def _pick(obj: Dict[str, Any], key_base: str, mode: str, fallback: str) -> str:
    suffix = "Dark" if mode == "dark" else "Light"
    return str(obj.get(f"{key_base}{suffix}") or obj.get(key_base) or fallback)


def render_role_card(config: Dict[str, Any], out_dir: Path, mode: str) -> Path:
    theme = get_theme(config, mode)
    role = config["roleCard"]
    sans = theme["fontSans"]
    mono = theme["fontMono"]

    tags = role.get("tags", [])
    tag_svgs: List[str] = []
    count = len(tags)
    if count > 0:
        gap = 10
        avail = 524 - gap * (count - 1)
        weights = [max(6, len(t["label"]) + 3) for t in tags]
        total_w = sum(weights)
        widths = [round(avail * w / total_w) for w in weights]
        widths[-1] += avail - sum(widths)
        cx = 0
        for tag, tw in zip(tags, widths):
            border_c = _pick(tag, "border", mode, theme["border"])
            text_c = _pick(tag, "color", mode, theme["blue"])
            tag_svgs.append(
                f'<rect x="{cx}" y="0" width="{tw}" height="30" rx="8" fill="{theme["surface"]}" stroke="{esc(border_c)}" stroke-width="1.2"/>\n'
                f'    <text x="{cx + tw / 2:.1f}" y="20" text-anchor="middle" font-family="{mono}" font-size="13" font-weight="600" fill="{esc(text_c)}">{esc(tag["label"])}</text>'
            )
            cx += tw + gap

    loc = role.get("location", "")
    loc_w = max(120, min(200, len(loc) * 8 + 42))
    loc_x = 580 - 28 - loc_w
    loc_cx = loc_x + loc_w / 2.0

    badge = role.get("badge", "CURRENT ROLE")
    badge_w = max(130, len(badge) * 8 + 56)

    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="580" height="192" viewBox="0 0 580 192" role="img" aria-labelledby="title desc">
  <title id="title">Current Role: {esc(role["title"])} at {esc(role["company"])} ({esc(role["unit"])})</title>
  <desc id="desc">{esc(role.get("alt", ""))}</desc>
  <defs>
    <clipPath id="clip-role-{mode}">
      <rect x="2" y="2" width="576" height="188" rx="18"/>
    </clipPath>
    <pattern id="role-grid-{mode}" width="24" height="24" patternUnits="userSpaceOnUse">
      <path d="M 24 0 L 0 0 0 24" fill="none" stroke="{theme["border"]}" stroke-opacity="0.45" stroke-width="1"/>
    </pattern>
  </defs>
  <g clip-path="url(#clip-role-{mode})">
    <rect x="2" y="2" width="576" height="188" rx="18" fill="{theme["bg"]}"/>
    <rect x="2" y="2" width="576" height="188" rx="18" fill="url(#role-grid-{mode})"/>
    <rect x="2" y="2" width="6" height="188" fill="{esc(role.get("accentRail", theme["coral"]))}"/>
  </g>
  <rect x="2" y="2" width="576" height="188" rx="18" fill="none" stroke="{theme["border"]}" stroke-width="2"/>

  <rect x="28" y="22" width="{badge_w}" height="28" rx="14" fill="{theme["surface"]}" stroke="{theme["border"]}" stroke-width="1.2"/>
  <circle cx="44" cy="36" r="4.5" fill="{theme["green"]}"/>
  <text x="56" y="41" font-family="{mono}" font-size="13" font-weight="700" fill="{theme["green"]}">{esc(badge)}</text>

  <rect x="{loc_x}" y="22" width="{loc_w}" height="28" rx="14" fill="{theme["surface"]}" stroke="{theme["border"]}" stroke-width="1.2"/>
  <text x="{loc_cx:.1f}" y="41" text-anchor="middle" font-family="{mono}" font-size="13" font-weight="600" fill="{theme["textMuted"]}">{esc(loc)}</text>

  <text x="28" y="88" font-family="{sans}" font-size="27" font-weight="800" fill="{theme["textPrimary"]}">{esc(role["title"])}</text>
  <text x="28" y="118" font-family="{sans}" font-size="19" font-weight="700" fill="{theme["salmon"]}">{esc(role["company"])} <tspan fill="{theme["textMuted"]}" font-weight="500">· {esc(role["unit"])}</tspan></text>

  <g transform="translate(28 138)">
    {chr(10) + "    ".join(tag_svgs)}
  </g>
</svg>
'''
    out = out_dir / "role-card.svg"
    out.write_text(svg, encoding="utf-8")
    return out


def render_card_svg(card: Dict[str, Any], filename: str, theme: Dict[str, Any], out_dir: Path, mode: str, footer_cta: str = "open repo ↗") -> Path:
    sans = theme["fontSans"]
    mono = theme["fontMono"]
    name = card["name"]
    tag = card["tag"]
    desc1 = card.get("desc1", "")
    desc2 = card.get("desc2", "")
    lang = card.get("lang", "")
    lang_col = card.get("langColor", theme["blue"])
    accent = card.get("accent", theme["blue"])
    title_size = 19 if len(name) > 16 else 24

    pill_w = max(140, min(190, len(tag) * 9 + 34))
    pill_x = 580 - 26 - pill_w
    pill_cx = pill_x + pill_w / 2.0
    clip_id = f"clip-{card['id']}-{mode}"

    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="580" height="184" viewBox="0 0 580 184" role="img" aria-labelledby="title desc">
  <title id="title">{esc(name)} · {esc(tag)}</title>
  <desc id="desc">{esc(desc1)} {esc(desc2)}</desc>
  <defs>
    <clipPath id="{esc(clip_id)}">
      <rect x="2" y="2" width="576" height="180" rx="16"/>
    </clipPath>
  </defs>
  <g clip-path="url(#{esc(clip_id)})">
    <rect x="2" y="2" width="576" height="180" rx="16" fill="{theme["bg"]}"/>
    <rect x="2" y="2" width="576" height="5" fill="{esc(accent)}"/>
  </g>
  <rect x="2" y="2" width="576" height="180" rx="16" fill="none" stroke="{theme["border"]}" stroke-width="2"/>

  <g transform="translate(26 30)" fill="none" stroke="{theme["textMuted"]}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
    <path d="M4 19.5v-15A2.5 2.5 0 0 1 6.5 2H20v20H6.5a2.5 2.5 0 0 1 0-5H20"/>
  </g>

  <text x="58" y="47" font-family="{sans}" font-size="{title_size}" font-weight="700" fill="{theme["blue"]}">{esc(name)}</text>

  <rect x="{pill_x}" y="25" width="{pill_w}" height="30" rx="15" fill="{theme["surface"]}" stroke="{theme["border"]}" stroke-width="1.2"/>
  <text x="{pill_cx:.1f}" y="45" text-anchor="middle" font-family="{mono}" font-size="13.5" font-weight="600" fill="{esc(accent)}">{esc(tag)}</text>

  <text x="26" y="92" font-family="{sans}" font-size="17" font-weight="500" fill="{theme["textBody"]}">{esc(desc1)}</text>
  <text x="26" y="117" font-family="{sans}" font-size="17" font-weight="500" fill="{theme["textMuted"]}">{esc(desc2)}</text>

  <circle cx="34" cy="152" r="6.5" fill="{esc(lang_col)}"/>
  <text x="49" y="158" font-family="{mono}" font-size="15.5" font-weight="600" fill="{theme["textBody"]}">{esc(lang)}</text>
  <text x="554" y="158" text-anchor="end" font-family="{mono}" font-size="15" font-weight="600" fill="{theme["blue"]}">{esc(footer_cta)}</text>
</svg>
'''
    out = out_dir / filename
    out.write_text(svg, encoding="utf-8")
    return out


def render_hero_fallback_svg(config: Dict[str, Any], out_dir: Path, mode: str) -> Path:
    theme = get_theme(config, mode)
    hero = config["hero"]
    sans = theme["fontSans"]
    mono = theme["fontMono"]
    first_line = hero["promptLines"][0] if hero.get("promptLines") else {"text": ""}
    line_col = _pick(first_line, "color", mode, theme["blue"])

    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="340" viewBox="0 0 1200 340" role="img" aria-labelledby="title desc">
  <title id="title">{esc(hero["headline"])} · {esc(hero["subtitle"])}</title>
  <desc id="desc">{esc(hero["alt"])}</desc>
  <defs>
    <pattern id="dot-grid-{mode}" width="24" height="24" patternUnits="userSpaceOnUse">
      <circle cx="12" cy="12" r="1" fill="{theme["gridDot"]}"/>
    </pattern>
  </defs>
  <rect x="2" y="2" width="1196" height="336" rx="22" fill="{theme["bg"]}" stroke="{theme["border"]}" stroke-width="2"/>
  <rect x="2" y="2" width="1196" height="336" rx="22" fill="url(#dot-grid-{mode})"/>

  <text x="58" y="64" font-family="{mono}" font-size="18" font-weight="700" fill="{theme["green"]}">{esc(hero["prompt"])}</text>
  <text x="58" y="138" font-family="{sans}" font-size="54" font-weight="800" fill="{theme["textPrimary"]}">{esc(hero["headline"])}</text>
  <rect x="58" y="168" width="656" height="54" rx="12" fill="{theme["surface"]}" stroke="{theme["border"]}" stroke-width="1.5"/>
  <text x="80" y="201" font-family="{mono}" font-size="17" font-weight="700" fill="{esc(line_col)}">&gt; {esc(first_line["text"])}</text>
  <text x="58" y="278" font-family="{mono}" font-size="16" font-weight="600" fill="{theme["textMuted"]}">{esc(hero["subtitle"])}</text>

  <g transform="translate(965 170)">
    <polygon points="0,-92 84,-12 0,80 -84,-12" fill="{theme["blue"]}" fill-opacity="0.14" stroke="{theme["blue"]}" stroke-width="2"/>
    <polygon points="0,-92 84,-12 22,18" fill="{theme["green"]}" fill-opacity="0.16" stroke="{theme["green"]}" stroke-width="1.8"/>
    <polygon points="0,-92 -84,-12 22,18" fill="{theme["purple"]}" fill-opacity="0.16" stroke="{theme["purple"]}" stroke-width="1.8"/>
    <circle cx="0" cy="-92" r="5" fill="{theme["blue"]}"/>
    <circle cx="84" cy="-12" r="5" fill="{theme["green"]}"/>
    <circle cx="-84" cy="-12" r="5" fill="{theme["purple"]}"/>
    <circle cx="0" cy="80" r="5" fill="{theme["coral"]}"/>
  </g>
</svg>
'''
    out = out_dir / "hero.svg"
    out.write_text(svg, encoding="utf-8")
    return out


def render_footer_svg(config: Dict[str, Any], out_dir: Path, mode: str) -> Path:
    theme = get_theme(config, mode)
    footer = config["footer"]
    mono = theme["fontMono"]
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="104" viewBox="0 0 1200 104" role="img" aria-labelledby="title desc">
  <title id="title">Profile Footer</title>
  <desc id="desc">{esc(footer["text"])}</desc>
  <defs>
    <linearGradient id="wave-{mode}" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0%" stop-color="{theme["blue"]}"/>
      <stop offset="50%" stop-color="{theme["green"]}"/>
      <stop offset="100%" stop-color="{theme["purple"]}"/>
    </linearGradient>
    <clipPath id="fclip-{mode}">
      <rect x="2" y="2" width="1196" height="100" rx="18"/>
    </clipPath>
  </defs>
  <g clip-path="url(#fclip-{mode})">
    <rect x="2" y="2" width="1196" height="100" rx="18" fill="{theme["bg"]}"/>
    <path d="M 0 74 Q 300 34 600 68 T 1200 60 L 1200 104 L 0 104 Z" fill="url(#wave-{mode})" fill-opacity="0.16"/>
    <path d="M 0 74 Q 300 34 600 68 T 1200 60" fill="none" stroke="url(#wave-{mode})" stroke-width="2.5"/>
  </g>
  <rect x="2" y="2" width="1196" height="100" rx="18" fill="none" stroke="{theme["border"]}" stroke-width="2"/>
  <text x="600" y="50" text-anchor="middle" font-family="{mono}" font-size="18" font-weight="700" fill="{theme["textBody"]}">{esc(footer["text"])}</text>
</svg>
'''
    out = out_dir / "footer.svg"
    out.write_text(svg, encoding="utf-8")
    return out


def generate_all_svgs(config: Dict[str, Any], assets_root: Path) -> List[Path]:
    generated: List[Path] = []
    for mode in ("dark", "light"):
        out_dir = assets_root / mode
        out_dir.mkdir(parents=True, exist_ok=True)
        theme = get_theme(config, mode)

        generated.append(render_role_card(config, out_dir, mode))
        generated.append(render_hero_fallback_svg(config, out_dir, mode))
        generated.append(render_footer_svg(config, out_dir, mode))

        for proj in config.get("projects", []):
            generated.append(render_card_svg(proj, f"repo-{proj['id']}.svg", theme, out_dir, mode, footer_cta="open repo ↗"))

        for sec in config.get("sections", []):
            if sec.get("enabled", True) and sec.get("type") == "cards":
                cta = sec.get("cardCta", "view →")
                for card in sec.get("cards", []):
                    generated.append(render_card_svg(card, f"card-{sec['id']}-{card['id']}.svg", theme, out_dir, mode, footer_cta=cta))

    return generated
