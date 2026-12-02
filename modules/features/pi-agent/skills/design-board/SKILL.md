---
name: design-board
description: Build a live design-picker board as a local HTML page with 3-4 interactive mock-up options per question, browser-saved picks and notes, a "Together" preview, and a Copy prompt button. Use when exploring or choosing UI, visual, or motion designs ("draft some designs", "let me pick", "design board", "give me alternatives", "go ham on design first", "round 2 of the drafts").
---

# Design board

A local HTML page of decisions the user clicks through instead of reading screenshots in the terminal. Each question offers 3-4 **live** mock-ups (drag, click, toggle, play); the user picks one per question, adds notes, and copies a generated prompt back to you. Subsequent rounds edit the same board until the user asks to implement.

All paths below are relative to this skill's directory.

## Files

- `engine/`: page chrome (`index.html`, `engine.css`) and runtime (`engine.js`: `localStorage` picks/notes, scenario bar, Together preview, prompt builder, dock, Copy, and helpers). Fix engine issues here; never edit a board's copied files.
- `starter/board.js`, `starter/board.css`: minimal one-question starter for the board-specific layer you author.
- `new-board.sh SLUG` (lowercase letters, digits, `-`): creates `~/.local/share/design-board/SLUG/`, refreshes the engine files while keeping existing `board.js`/`board.css`, and prints the path.
- `check.mjs BOARD_DIR [--shots DIR] [--eval EXPR|FILE]`: loads the board in headless Chromium in real time and prints JSON with page errors (missing `BOARD` or zero questions counts as an error), option counts, empty or horizontally overflowing mocks, an `--eval` result, and one PNG per question under `--shots`. Exits 1 on any page error.
- `examples/toggle-menus/`: reference motion board on the current engine (Quickshell control centre menus: open, swap, hand-off, timing; Play/Click fast controls; speed chips) plus `motion-check.js` for `--eval` transition sampling.
- `examples/control-centre-round-1.html`: older single-file board (bar, glyphs, sliders, pills, menus, media card, open/close motion, pill feedback); reuse its renderers and CSS, not its engine.

## Workflow

1. **Ground it in the real thing.** Read the project's actual theme (palette, fonts, radii, spacing, sizes) and component code; copy real values into `--m-*` tokens in `board.css`. For motion, read current durations and easings (cite their source) and measure current frame-by-frame behavior first when possible — the complaint usually shows up in the numbers.
2. **List the decisions.** Put already-settled choices in `DECIDED`. Turn open questions into grouped (`group`) sections with 3-4 genuinely distinct options, including today's design labeled "(today)" and one `rec: true` recommendation (default for unanswered questions). Keep option names short and each `desc` a single actionable sentence.
3. **Scaffold, then edit only the board.** Run `sh new-board.sh SLUG`, then write `board.js` and `board.css` in that directory:
   - Define `BOARD` (`name`, `slug`, `round`, `eyebrow`, `headline`, `footnote` noting what stands in for what), `DECIDED`, `SECTIONS`, `renderTogether()`, `onAct(act, x, y, e)`, and optionally `SCENARIOS`, `NEXT`, and scenario keys on `S` (`Object.assign(S, {...})`).
   - Render each option `k` as `render: k => W({ [id]: k }, () => mock(...))` and read picks via `P(id)` so every mock reflects the user's other picks and `Together` composes them automatically.
   - Mark interactive controls with `data-act="verb:arg:arg"` (split on `:`, so avoid `:` inside args; scope names like `open-A`). Every verb except `noop` reaches `onAct`; engine chips use separate attributes. Return `true` from `onAct` to re-render all mocks, or `false` when animating the DOM directly.
   - Use single capital letters (`A`, `B`, `C`, `D`) as option keys (shown in the pick badge) and map them to variant names in the renderer.
   - Style mock buttons as `.stage .cls` because the engine resets `.stage button`.
4. **Check, inspect, open.** Run `node check.mjs DIR --shots /tmp/SLUG-shots`, fix every error, empty mock, or overflow, and inspect two or three section shots. For motion boards, pass an `--eval` script that drives and samples transitions (see `examples/toggle-menus/motion-check.js`) and check the measured numbers against each option's description. Open with `xdg-open DIR/index.html` (`open` on macOS), share the path, and tell the user to paste the copied prompt back. (If the browser blocks clipboard access, Copy selects the prompt textarea for Ctrl+C.)
5. **Iterate across rounds.** When the copied prompt comes back, increment `BOARD.round` (fresh `localStorage` key so old picks do not preselect), move answered items into `DECIDED`, drop settled sections, add new questions from the notes, edit `board.js` in place, re-run `check.mjs`, and reopen.

## Motion questions

The engine includes a motion kit; a motion board only supplies its state and transitions:

- `tween(el, to, ms, EASE.outQuad)` animates from `el`'s current computed state and leaves `to` applied; `EASE` maps Qt/Clutter easing names (`outQuad`, `outCubic`, `inOutCubic`, `outBack`, …) to CSS curves.
- Before starting a transition, call `settle(root)` to freeze running Web Animations in place (leaving CSS transitions like chevrons untouched), and `const alive = generation(scope)` to claim ownership: check `alive()` after every `await` so superseded sequences stop cleanly.
- Add `SPEED` to `SCENARIOS` (`×1`, `×3`, `×8`; `tween` and `speed()` obey it) and give each mock both **Play** (scripted sequence with pauses) and **Click fast** (~160 ms cadence): mid-transition interruptions expose motion flaws.
- Store per-mock state (e.g. which panel is open) in a module-level map so re-renders after a pick restore it.
- Do not use `--virtual-time-budget` or `--dump-dom` to test motion — neither advances Web Animations; `check.mjs` runs in real time.

## Rules

- Keep mocks faithful: real tokens, real scale-1 sizes, real copy, and realistic data — never lorem ipsum or the user's private data.
- Make options differ in kind, not by a pixel; every option must be a real candidate.
- Respect the user's standing UI preferences (`AGENTS.md`, earlier boards) in the options and recommendations.
- No Print, no file downloads, no `alert`.
- Never kill a browser with `pkill -f` (it matches your own shell); `check.mjs` closes its own browser.
