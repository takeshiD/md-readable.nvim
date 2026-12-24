# Verification

## Issue #51: minimap annotations (2026-11-21)

On Neovim 0.12.6, the baseline full suite passed **224 tests, 0 failures**;
after the change it passed **226 tests, 0 failures**. Changed Lua files pass
StyLua, `git diff --check` passes, and help tags generate successfully.

The baseline already removed the minimap Git/diagnostic providers, annotation
columns and highlights in `e1ca7de`. This change drops obsolete configuration
keys and locks that behavior down with a real reading-session regression test.
With the separate reader Git signs and source-file watcher disabled, opening,
refreshing, jumping, closing and reopening the Braille/ASCII minimap produces
zero Git process launches, filesystem poll handles or DiagnosticChanged
subscriptions. Current-position highlighting and native diagnostic data survive.
Existing tests also cover cursor following, floating windows, reader Git signs,
reading-only themes and the navigation/media diagnostics command.

The independent top-level `git.enable` feature still starts its own Git
processes/index watcher when enabled. The minimap default and cursor-sync
semantics are unchanged. No performance improvement is claimed; interactive
terminal appearance was not visually inspected in this headless verification.

Implementation and verification date: 2026-10-04. Neovim: 0.12.5 (LuaJIT).

## Automated checks

Run from the repository root:

```sh
nvim --headless -n -u NONE -i NONE -l tests/run.lua
```

The runner reports the exact number of executed tests and exits nonzero on a failure. Optional real Telescope/Snacks tests run when installed; protocol and lifecycle tests do not require an image terminal.

Latest full run in this environment: **150 tests, 0 failures**. StyLua checks, `git diff --check`, help-tag generation, `:checkhealth md-readable`, and an actual command-line `MdReadable` → Focus → source smoke flow also passed.

Covered behavior includes Markdown and static extensions, source byte ranges and copying, all seven SSG adapters, ambiguous detection and errors, real reading sessions in current/vertical/floating windows, unsaved changes, native jump history, missing anchors, original table edits, theme and Focus isolation, the minimap, narrow layouts, media conversion/caching/cancellation, and picker cleanup. Named/append/black-hole registers and UTF-8 rectangular copying are exercised through actual Neovim yank operations.

Real installed Telescope and Snacks APIs were exercised. ImageMagick was used to convert actual SVG/JPEG/WebP data. Media protocol tests intercept terminal output; Mermaid process tests use a controlled executable fixture.

## Issue #50 verification (2026-11-21)

Before removal: **224 tests, 0 failures**, including the original table formatting
and row/column editing tests. After removal: **221 tests, 0 failures**; obsolete
editing tests were removed and replaced with rejection and reader regressions.
The new tests cover all removed actions, completion, and current/vertical/floating
views of an unsaved quoted table: clipped rendering, full-cell inspection, source
copying, SourceMap byte positions, theme switching, refresh and the actual gs key.
Source content, changedtick and modified state remain unchanged.
StyLua, help-tag generation and git diff --check also pass. These checks are
headless; no interactive terminal visual inspection or performance improvement
measurement was performed for this removal.

## Performance observation

An actual mdBook fixture with 1,000 Markdown files and integrated sidebar took approximately 50 ms for initial Session.open and 47 ms for load_navigation + refresh on this environment, excluding fixture creation. These are observations, not latency guarantees. The fixture and measurement are in `tests/test_end_to_end.lua`; context is in `tests/fixtures/navigation/END_TO_END.md`.

## Still requiring environment verification

- Actual image pixels, scroll cropping, resize, split/floating overlap and cleanup on WezTerm and Ghostty. This execution environment has no attached graphical terminal for visual verification.
- Actual Mermaid CLI rendering. `mmdc` is not installed here. It was not automatically downloaded; absent-tool fallback and the renderer process contract are tested.

The image/Mermaid implementations are present, but these real-environment checks remain open in the corresponding GitHub issues and the final integration issue. Do not describe these checks as passed.

## Compatibility boundaries

See `tests/fixtures/navigation/SUPPORTED.md` for exact static parser/SSG subsets and limitations. HTML details and tab components are static multiline forms; arbitrary components are shown as source, never executed. Images need a compatible terminal and optional local converters. Missing tools leave readable alt text or code.

## Issue #52 verification (2026-11-21)

Integrated `origin/main` at `ea0ae0c` (#50 and #51 included). Neovim 0.12.6.

- `nvim --headless -n -u NONE -i NONE -l tests/run.lua`: **227 tests, 0 failures**.
- `nvim --headless -n -u NONE -i NONE -l tests/pty_navigation.lua`: PASS. A real
  Neovim TUI runs in a PTY, with terminal capability response and VimEnter wait.
  A heading selected before 120 → 60 → 120 → 60 column resizes stays selected
  and opens with Enter. Page selection, Escape, return to the reader, keeping
  closed contents closed and source preservation also pass.
- Unit/integration coverage includes one panel for both nav/outline, all legacy
  placement inputs, standalone headings, closed startup, no SSG load on startup,
  ordinary refresh, save or link movement, lazy previous/next, all seven adapters,
  fold/focus/selection preservation, missing-selection fallback and tiny screens.
- StyLua, `git diff --check`, and help-tag generation pass. LuaLS with Neovim's
  runtime library reports 12 warnings: 3 in the minimap migration inherited from main
  (config.lua), and 9 in image/display.lua, providers/image.lua and
  renderers/extensions.lua. No warnings point to the Issue #52 changes.
- Reviewer-provided selected-heading resize reproduction passes.

The headless resize round-trip regression uses actual split opening/closing to
supply stable geometry; the PTY test covers actual terminal resizing. This does
not constitute a visual review of fonts, colors or image protocols.

The 1,000-page fixture measured startup at 51.46 ms before this change. An
observed post-change run measured startup at 1.42 ms and the first contents
operation at 51.24 ms. Work is deferred to first use, not eliminated. These are
single-run observations, not performance guarantees; fixture setup is excluded.
Reading-only themes, source/reader modes and cursor synchronization are retained.

## Minimap removal (2026-12-24)

Neovim 0.13.0. Before: **232 tests, 0 failures**. After: **219 tests, 0 failures**;
the minimap tests were removed and one regression test covers the migration
(ignored `minimap` option, ignored `actions.toggle_minimap` / `actions.focus_minimap`
keys, no `go` key, no extra window, `:MdReadable minimap` reporting the removal).
`tests/pty_navigation.lua` passes, StyLua and `git diff --check` pass, and LuaLS
reports the same 2 deprecation warnings as `origin/main` (Neovim 0.13 API notes in
providers/image.lua and ui/navigation.lua). The reading view was inspected in a
real Neovim TUI (vhs) before and after; `assets/readable.gif` was recorded again.
