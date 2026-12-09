# Modular Profile README Architecture

Edit `config/profile.json` to update content, reorder sections, toggle modules on/off, or add new dynamic sections without touching Python or Swift code.

## Commands

```bash
# Rebuild README.md + all SVGs + run link/SVG audit (< 1s)
python3 scripts/build.py --clean

# Rebuild everything including animated GIFs (macOS)
python3 scripts/build.py --clean --gifs

# Re-render a single GIF after tweaking hero/radar/desk/snake/footer
python3 scripts/build.py --only-gif hero
```

## Supported Dynamic Section Types in `config/profile.json`

Add any object inside `"sections": [ ... ]` with `"enabled": true` and `"dividerBefore": true|false`:

1. **`markdown`** — Inline heading, body text, bullet list, and optional GitHub `[!NOTE]` / `[!TIP]` admonition right in JSON.
2. **`include`** — Pulls any `.md` partial from `src/sections/` (supports `{{hero.subtitle}}`-style variable interpolation from `profile.json`).
3. **`cards`** — Auto-generates clickable 2-column SVG cards (`card-<sectionId>-<cardId>.svg`) from a `cards[]` array in JSON.
4. **`media_banner`** — Centered GIF/SVG banner with optional outbound `url`.
5. **`split_bullets`** — Bulleted section paired with a floating left/right image.
6. **`project_grid`** / **`tech_stack`** / **`hero_masthead`** — Core data-driven blocks backed by `projects[]`, `techStack[]`, `hero`, `socials[]`, `roleCard`, and `aiEcosystem`.

## Adding a Tech Stack Icon

1. Drop any `.svg` into `src/icons/custom/<name>.svg`.
2. Add `{ "icon": "<name>", "label": "Display Name", "source": "custom" }` inside any row in `config/profile.json -> techStack`.
3. Run `python3 scripts/build.py`.
