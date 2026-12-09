# Skills in this repo

Claude Code loads each folder here that holds a `SKILL.md` as a skill for any session started in
this repo. `CLAUDE.md` ("Design work") says when they must be used.

## antislop (design rules)

Joshua asked for this skill on 9 Dec 2026 for the design of the coach, student and admin pages.

- Source: https://github.com/miqdadbadjuber/anti-slop (MIT licence, `antislop/LICENSE`), release
  4.1.0, commit `aff9f88931fd0b168d4d350e6a94c17cd9682c7e` (6 Dec 2026).
- What it is: a rulebook that filters out generic AI-looking design. It sets no colours, fonts or
  layouts; those come from `docs/brand.md`.

Copied in, as text only:

| Folder | Covers |
| --- | --- |
| `antislop/` | The core: 40 rules, the three dials, the delivery check |
| `antislop-ui/` | Colour, layout, components, app and dashboard screens, motion |
| `antislop-human/` | Contrast, keyboard, focus, states, labels |
| `antislop-layoutmobile/` | How a page reflows from phone to desktop |

Left out on purpose:

- `antislop-copywriting` and `antislop-code`: Joshua asked for the design skills. UI copy follows
  `docs/brand.md` ("Voice and UI copy").
- `antislop-pixel` (copies another site's look from a screenshot) and every script in the source
  repo (the installer, `contrast-check.py`, the contrast MCP server). Nothing from the source repo
  is run here. Contrast is worked out with the formula in `antislop-human/SKILL.md`, and
  `docs/brand.md` lists the measured pairs.

One change from the source: `antislop-human/SKILL.md` no longer lists `Bash(python *)` in
`allowed-tools`. That line would let any Python command run without asking while the skill is
active, and the script it was for is not copied.

To update: read the new release's text files first, copy the same files over these, keep the
change above, and update the release and commit in this file. Do not run `npx antislop-ai`.
