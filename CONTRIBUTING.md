# Contributing

Thanks for helping. Bug reports and ideas go in [Issues](https://github.com/furtiveloki/obs-scroll-control/issues). For anything larger than a small fix, please open an issue first.

## Making a change

1. Fork the repository and clone your fork.
2. Install [LuaJIT](https://luajit.org/) and [gitleaks](https://github.com/gitleaks/gitleaks), then run `git config core.hooksPath .githooks` once.
3. Write a failing test first for new logic or a bug fix, then the code.
4. Run the tests with `luajit tests/test_teleprompter.lua`. They use a stand-in for OBS, so try your change in OBS as well.
5. Check the code with [luacheck](https://github.com/lunarmodules/luacheck), by running `luacheck .`. CI runs it too, and any warning fails.
6. Use [Conventional Commits](https://www.conventionalcommits.org/) for commit messages, for example `fix(hotkeys): keep the speed above zero`.
7. Update `README.md` when users would notice the change.
8. Open a pull request against `main`. CI must pass.

## AI assistants

- `AGENTS.md` holds the instructions for AI coding assistants, and `CLAUDE.md` points Claude Code at it. Most other assistants read `AGENTS.md` directly.
- Claude Code offers to install this project's plugin (listed in `.claude/settings.json`) when you trust the folder. Accept to get the project's house rules and review agents.
- Run `git config core.hooksPath .githooks` once after cloning. The hooks check commit messages and scan staged changes for secrets ([gitleaks](https://github.com/gitleaks/gitleaks) must be installed).
- Don't skip the hooks (`--no-verify`): CI doesn't repeat the secret scan or the commit message check.
