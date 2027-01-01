# AGENTS.md

Instructions for AI coding assistants working in this repository (Claude Code, Copilot, Cursor, Codex and others). People: see `README.md` and `CONTRIBUTING.md`.

## What this project is

A teleprompter for OBS Studio, written as one Lua script (`teleprompter.lua`) that OBS runs itself. It adds a Teleprompter source that scrolls text from a file, with hotkeys. Tested on Windows, and it should only use features OBS has on Windows, macOS and Linux. Release history: the repository's GitHub releases.

## Commands

Run from the repo root.

| Task | Command | Side effects |
| --- | --- | --- |
| Build | None: OBS loads `teleprompter.lua` as it is | |
| Test | `luajit tests/test_teleprompter.lua` | None |
| Lint and analysis | Lua: `luacheck .` Markdown: `rumdl check .` | None |
| Dependency audit | None: the script has no dependencies, and Dependabot covers the actions | |
| Secret scan | `gitleaks git --redact` | None |
| Hooks (once per clone) | `git config core.hooksPath .githooks` | None |
| Try it in OBS | `Tools > Scripts`, then add `teleprompter.lua`, or select it and reload it after a change | Adds the script to the user's own OBS |

Details:

- The tests use a stand-in for OBS, so they don't need OBS. They can't check how it looks: anything that changes the drawing needs a look in OBS.
- Use LuaJIT to run the tests, because OBS does. Newer versions of Lua differ: `unpack`, for example, is not a global there.
- The `pre-push` hook runs the tests and both linters on the working folder, and blocks the push if any fail or a tool is missing.
- `.luacheckrc` lists the globals OBS provides or calls. If the script defines another OBS function, such as `script_tick`, add it there.

## Must follow

<!-- Shared by every project that uses this template. Keep this block as it is; add project rules in the next section. -->

- **Commits:** Conventional Commits (`type(scope): description`; types feat, fix, refactor, test, docs, chore, build, ci; `!` for breaking changes), explaining why, not just what. One logical change per commit, with the build and tests green. The `commit-msg` hook checks the format.
- **Where work goes:** people, and AI sessions a person is watching, commit to `main` (unless "Branch strategy" below says otherwise). Autonomous agents with no one reviewing each step work on a short-lived `agent/<topic>` branch (in its own worktree when local), open a PR and stop. They never merge their own PR or push to `main`.
- **Tests first** for new logic and bug fixes: a failing test, then the code. Never delete or weaken a test to make it pass. Keep logic out of I/O, UI and framework code so it can be tested.
- **Zero warnings:** the build, analysers and lint run with warnings as errors.
- **Secrets:** never commit secrets, tokens, keys or personal data. The `pre-commit` hook runs gitleaks.
- **External input and APIs:** treat all external input as untrusted. Don't write an external API call or data model from memory: check it against the docs, a vendored spec or a real response.
- **Markdown** must pass `rumdl check .`: blank lines around headings, lists and code blocks; no bare URLs; generics such as `List<T>` in backticks; ordered lists that increment.
- **GitHub Actions:** pin every action to a commit SHA; a top-level `permissions: contents: read`; wider scopes only on the job that needs them.
- **Ask first** before breaking changes, new dependencies, schema or API changes, deleting code, authentication, cryptography, data storage, new network calls, or permission changes.
- **Docs:** when behaviour, architecture, dependencies or commands change, update the docs below in the same commit.

## Project rules

- Keep it to one script with nothing else to install. Users download `teleprompter.lua` on its own.
- Don't rename these, because users' OBS settings and other programs rely on them. Renaming one is a breaking change:
  - the source's ID, `furtiveloki_teleprompter`
  - the setting names, such as `speed`, `paused`, `show_speed` and `scroll_by`
  - the hotkey names, such as `teleprompter_back` and `teleprompter_top`
  - the file name, `teleprompter.lua`, which the download links use
- `scroll_by` is a running total of lines, not a step, because OBS can merge several quick changes into one update.
- Release everything you get from OBS: each `obs_data_create`, `obs_data_get_obj` and `obs_source_get_settings` needs its release. Lua doesn't free them.
- Use only sources and functions that OBS has on Windows, macOS and Linux. That's why the text uses the FreeType source, not GDI+.
- Draw only the visible part of the text. Drawing all of it would limit its length, because graphics cards limit a texture's height.
- Reload the text only when its settings change. OBS's text source gets much slower as the text gets longer, and the picture freezes while it works.
- Limit every number read from the settings, because other programs can set them to anything.
- When the script uses a new OBS function, add it to the stand-in in `tests/test_teleprompter.lua`, and check how it behaves in the [OBS scripting docs](https://docs.obsproject.com/scripting) first.
- Comments explain why, not what.

## Where to look

| When you are | Read |
| --- | --- |
| Changing settings, hotkeys or how other programs control it | "Setup" and "Controlling it from other programs" in `README.md` |
| Changing what other programs can control | The [TeleprompterForLogi](https://github.com/furtiveloki/TeleprompterForLogi) plugin, which relies on it |
| Changing CI | `.github/workflows/ci.yml` and the `house-rules` skill |

## Docs that must change with the code

<!-- docs-sync and pr-checker read this table. -->

| Doc | Must change when |
| --- | --- |
| `README.md` | Features, settings, hotkeys, setup or commands users see change |
| `assets/` | The properties or hotkeys shown in the screenshots change |
| `AGENTS.md` | Commands, rules or layout change |

## CI

- `.github/workflows/ci.yml`, on every push and pull request to `main`:
  - `Tests (LuaJIT)` runs the tests. This is the check that proves the tests passed.
  - `Lua lint` runs `luacheck`, and any warning fails it.
  - `Markdown lint` runs `rumdl`, pinned to the version in the workflow.
- Actions are pinned to commit SHAs. Dependabot raises one grouped pull request a month to bump them.
- Releases are made by hand: tag the commit `vX.Y.Z` and attach `teleprompter.lua` to the GitHub release, because the download links need it there.
