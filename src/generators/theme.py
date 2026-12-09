from __future__ import annotations

import html
from typing import Any, Dict


def esc(text: Any) -> str:
    return html.escape(str(text), quote=True)


def get_theme(config: Dict[str, Any]) -> Dict[str, str]:
    defaults = {
        "bg": "#0D1117",
        "surface": "#161B22",
        "tileBg": "#242938",
        "border": "#30363D",
        "textPrimary": "#F0F6FC",
        "textBody": "#C9D1D9",
        "textMuted": "#8B949E",
        "blue": "#58A6FF",
        "green": "#39D353",
        "purple": "#A371F7",
        "lavender": "#D2A8FF",
        "orange": "#F0883E",
        "coral": "#FF5E4F",
        "salmon": "#FF7B72",
        "fontSans": "-apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif",
        "fontMono": "ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace",
    }
    merged = dict(defaults)
    merged.update(config.get("theme", {}))
    return merged
