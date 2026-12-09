# Skills in this repo

Claude Code loads each folder here that holds a `SKILL.md` as a skill for any session started in
this repo. `CLAUDE.md` ("Design work" and "Development skills") says when they must be used.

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

## Development skills (Joshua, 9 Dec 2026)

Joshua asked on 9 Dec 2026 for skills from two more repos to be used while building the app.
`CLAUDE.md` ("Development skills") says when each one is used. Copied in as text only, each folder
with its source's `LICENSE` (all MIT).

### From Ponytail

- Source: https://github.com/DietrichGebert/ponytail, release 5.3.3, commit
  `ebd8654c2c627f721eb8f9c0d1bd4090a29f9e10` (22 Nov 2026).

| Folder | Covers |
| --- | --- |
| `ponytail/` | The smallest change that fully solves the task; a reply that names what was skipped |
| `ponytail-review/` | Plain-English review of a change: bugs, safety, load, missing tests, what to cut |
| `ponytail-audit/` | The same review for a whole folder or the repo, ranked |
| `ponytail-debt/` | Lists every `shortcut:` comment so a deferred limit does not rot |

Left out: `ponytail-gain` (a benchmark scoreboard), `ponytail-help` (help for the plugin's
installer, status band and config file), and all hooks, scripts and the npm installer. Without
the hooks Ponytail does not switch itself on; `CLAUDE.md` turns it on instead.

### From Cursor's plugins repo

- Source: https://github.com/cursor/plugins, commit `cdc384e8db8b16cd19717e2d12ed5597c10eaeeb`
  (8 Dec 2026). Three of its plugins: `cursor-team-kit` 1.2.0, `thermos` 1.0.0 and the
  Claude Code edition of `pstack` (`harness/pstack/claude-code`) 0.15.51.

| Folder | From | Covers |
| --- | --- | --- |
| `fix-ci/` | cursor-team-kit | Read failing pull request checks and fix one failure at a time |
| `fix-merge-conflicts/` | cursor-team-kit | Resolve conflicts, then build and test |
| `get-pr-comments/` | cursor-team-kit | Summarise review comments as an action list |
| `make-pr-easy-to-review/` | cursor-team-kit | Pull request description and commit tidy-up, no code change |
| `deslop/` | cursor-team-kit | Remove AI-style clutter from a branch's code |
| `verify-this/` | cursor-team-kit | Prove or disprove a claim with before and after evidence |
| `thermo-nuclear-review/` | thermos | Deep bug and security audit of a branch (only when asked) |
| `blast-radius/` | pstack | What a change could break outside its diff, with one fact proven by running code |
| `how/`, `why/` | pstack | How a part of the code works; why it was built that way, from commits and pull requests |
| `unslop/` | pstack | Cut AI-style wording from pull request text, docs and hand-overs |
| `bro/` | pstack | Say the last answer again in plain words (only when asked) |
| `principle-*/` (5) | pstack | Fix root causes, prove it works, test behaviour, validate at boundaries, model the domain |

Changes from the source:

- `disable-model-invocation: true` removed from `blast-radius`, `how`, `why`, `unslop` and the five
  `principle-*` skills, so Claude can use them without being asked. `bro` and
  `thermo-nuclear-review` keep it and run only when typed (`/bro`, `/thermo-nuclear-review`).
- `how`: the line pointing at pstack's Cursor-to-Claude adapter file is removed, and the Cursor
  subagent call is now the Claude Code `Explore` subagent.
- `blast-radius`: the React and Solid example is now Rails and Flutter, and the step that used the
  `arena` skill (not copied) now asks a second reviewer subagent.

Left out: the rest of the repo's ~170 skills. Most drive Cursor itself, Slack bots, Figma, Google
files, crypto or voice features, or repeat what is above. Nothing from it (hooks, scripts, agents)
is run here.

To update either source: read the new text first, copy the same `SKILL.md` and `LICENSE` files
over these, keep the changes listed above, and update the commit in this file.
