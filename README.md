# rtk-plugin

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Claude Code Plugin](https://img.shields.io/badge/Claude_Code-plugin-orange)](https://code.claude.com/docs/en/plugins)

Transparent token compression for Claude Code. Wraps [RTK](https://github.com/rtk-ai/rtk) with a lazy binary download so every supported `Bash` tool call returns 60–90% fewer tokens, automatically.

## Why

Every shell command Claude runs ends up in your context window. `git status` in a busy repo can easily cost 800 tokens. `pnpm install` output? Multiply. Across a long session you burn through your context (and your wallet) on noise that the model doesn't actually need to read line-by-line.

RTK already solves this — it compresses tool output to keep only what matters. This plugin wires RTK into Claude Code so you don't have to think about it. Install, restart, observe.

## Install

```text
/plugin marketplace add enixCode/plugins
/plugin install rtk-plugin@enix
```

Restart Claude Code. On first launch the `SessionStart` hook downloads the pinned RTK release into `${CLAUDE_PLUGIN_DATA}/rtk/` (about 5 MB, ~3 s on a normal connection) and copies the binary into the plugin's `bin/`, which Claude Code puts on the Bash tool's `PATH`. Subsequent sessions reuse the cached copy. Nothing is written to your `~/.claude/settings.json` or `~/.claude/CLAUDE.md`, and you don't need to run `rtk init -g` (see [How it works](#how-it-works)).

### Upgrading from 0.1.x

0.1.x ran `rtk init -g` at session start; 0.2.0 doesn't, and leaves your global config alone. If the old version added them, you can remove `~/.claude/RTK.md` and the `@RTK.md` line from `~/.claude/CLAUDE.md`. If `~/.claude/settings.json` has a hook entry running `rtk hook claude` (written by `rtk init -g`, for instance if you ran it yourself), remove it too, otherwise two hooks rewrite the same command.

## Observe the savings (example)

After a few sessions, type `/rtk-plugin:gain` in any Claude Code chat:

```
RTK Token Savings (Global Scope)
════════════════════════════════════════════════════════════
Total commands:    127
Input tokens:      48.2K
Output tokens:     19.7K
Tokens saved:      28.5K (59.1%)
```

The dashboard shows total commands routed through the compressor, input vs output tokens, total savings, and a per-command breakdown so you can see which programs save you the most. Data lives in a local SQLite database (`%LOCALAPPDATA%\rtk\history.db` on Windows, `~/.local/share/rtk/` on Linux/macOS). Telemetry is **off by default** — inspect with `rtk config`.

## What gets rewritten

| Input command               | Rewritten to                       | Why                                         |
| --------------------------- | ---------------------------------- | ------------------------------------------- |
| `git status`                | `rtk git status`                   | RTK collapses the long status output        |
| `cd sub && git log -5 2>&1` | `cd sub && rtk git log -5 2>&1`    | Chains and redirections rewritten in place  |
| `cat README.md`             | `rtk read README.md`               | RTK's own file reader                       |
| `whoami`                    | _passthrough_                      | No RTK filter for this program              |
| `rtk git status`            | _passthrough_                      | Already wrapped, no double-prefix           |

The rewrite rules are RTK's, not this plugin's: [`bin/dispatch.mjs`](bin/dispatch.mjs) pipes the hook event to `rtk hook claude` (RTK's native Claude Code hook processor) and relays its answer unchanged. RTK handles chains (`&&`, `||`, `;`), pipes and redirections. It only adds `permissionDecision: "allow"` when one of your own allow rules already matches, and it doesn't rewrite a command that matches one of your deny rules. If the binary is missing, RTK errors out, or the hook input isn't valid JSON, the dispatcher writes nothing and the command runs unchanged. To get a tool compressed that RTK doesn't cover yet, ask upstream in [`rtk-ai/rtk`](https://github.com/rtk-ai/rtk).

## How it works

```
SessionStart  ─►  node scripts/bootstrap-rtk.mjs
                  downloads RTK into ${CLAUDE_PLUGIN_DATA}/rtk/ (cache),
                  then copies it into the plugin's bin/ (on the Bash PATH)

PreToolUse    ─►  node bin/dispatch.mjs
on Bash           pipes the hook event to `rtk hook claude`,
                  relays its hookSpecificOutput JSON
```

Hooks use exec form (`command: "node"` + `args: [...]`) so the script is spawned directly without a shell. The `.sh` wrappers in `bin/` and `scripts/` exist for reference and direct shell invocation only; they are not wired into `hooks.json`.

Claude Code puts a plugin's `bin/` directory on the Bash tool's `PATH`, so the bare `rtk ...` that RTK emits resolves to the copied binary, and `rtk gain` works directly. The copy is redone at every session start when it is missing or its size differs, because the plugin's install directory is replaced on each plugin update; `${CLAUDE_PLUGIN_DATA}/rtk/` stays the download cache.

**Why no `rtk init -g`.** The plugin never runs it and writes nothing to `~/.claude/settings.json`, `~/.claude/CLAUDE.md` or `~/.claude/RTK.md`. `rtk init -g` injects `@RTK.md` into your global `CLAUDE.md` (context tokens spent on every session, config changed without asking) and can register its own `rtk hook claude` hook in `settings.json`: two hooks rewriting the same command then race each other non-deterministically in Claude Code ([anthropics/claude-code#83353](https://github.com/anthropics/claude-code/issues/83353)). The trade-off is a "No hook installed" warning from RTK, see [Troubleshooting](#troubleshooting).

## Requirements

| Component                | Required ? | Fallback if missing                                |
| ------------------------ | ---------- | -------------------------------------------------- |
| `bash`                   | Yes        | None — install Git for Windows on native Windows   |
| Node.js ≥ 18             | Yes        | Silent passthrough (no compression, no error)      |
| `tar` (Linux/macOS) or PowerShell `Expand-Archive` (Windows, built-in) | Yes for first run | Bootstrap fails silently, plugin falls back to passthrough |
| RTK binary               | Auto-downloaded by `SessionStart` | Silent passthrough until download succeeds |

Claude Code's own setup [recommends Git for Windows](https://code.claude.com/docs/en/setup#set-up-on-windows) on native Windows, so the `bash` requirement aligns with their default.

## Troubleshooting

**My commands look normal in the transcript, no `rtk` prefix.**
Check `node --version` reports `v18.0.0` or higher. The wrapper exits silently when Node is missing.

**"Could not spawn hook" errors on every command (Windows).**
You're on native Windows without [Git for Windows](https://git-scm.com/downloads/win). Install it, restart Claude Code.

**First session is slow.**
The `SessionStart` hook downloads RTK (~5 MB). Subsequent sessions are instant. If it fails repeatedly, check that `~/.claude/plugins/data/rtk-plugin-enix/rtk/` holds the binary and its `.version` file. The bootstrap writes no log file: run `node scripts/bootstrap-rtk.mjs` from a clone of this repo to see its `rtk-plugin: ...` messages on stderr.

**RTK prints "No hook installed".**
Expected: the plugin calls `rtk hook claude` from its own `PreToolUse` hook instead of letting `rtk init -g` register one, so RTK reports that no hook is installed. The warning goes to stderr, at most once a day. To silence it, set the environment variable `RTK_SUPPRESS_HOOK_WARNING=1`, or `hooks.suppress_hook_warning = true` in RTK's config. Don't run `rtk init -g` to make it go away: that adds a second hook rewriting the same commands.

**I want to disable the plugin for one session.**
`/plugin disable rtk-plugin@enix`. To uninstall completely, `/plugin uninstall rtk-plugin@enix`.

## Local development

```bash
# Run the plugin from this repo without installing it.
claude --plugin-dir ./

# End-to-end smoke test with the real RTK binary, the same script CI runs.
# Needs node, jq and network access to github.com. Deletes bin/rtk(.exe) in
# this checkout, bootstraps into a throwaway data dir, then re-publishes it.
bash scripts/smoke.sh

# Feed the dispatcher by hand (rewrites once bin/rtk exists, else passthrough).
echo '{"tool_input":{"command":"git status"}}' | node bin/dispatch.mjs
```

To test the install flow with a local marketplace, drop a `marketplace.json` into a gitignored `.marketplace-local/` and `/plugin marketplace add ./.marketplace-local`.

## Versioning

The pinned RTK release lives in `REQUIRED_RTK_VERSION` at the top of [`scripts/bootstrap-rtk.mjs`](scripts/bootstrap-rtk.mjs). A daily workflow ([`upstream-watch.yml`](.github/workflows/upstream-watch.yml)) checks `rtk-ai/rtk` for a new release, runs [`scripts/smoke.sh`](scripts/smoke.sh) with the new pin on Ubuntu, macOS and Windows, then commits the bump (pin + patch version in `plugin.json`) straight to `main`, tags `vX.Y.Z` and creates the GitHub Release in the same job. The `plugin.json` version bump is what Claude Code's plugin auto-update keys on. There is no bot PR: PRs opened with the workflow's `GITHUB_TOKEN` never trigger CI, so they used to pile up unmerged and users never got the update. Likewise, a tag pushed with `GITHUB_TOKEN` doesn't trigger `release.yml`, hence the release step inside the bot job.

Manual plugin releases are cut by pushing a `vX.Y.Z` tag that matches `plugin.json`. The [`release.yml`](.github/workflows/release.yml) workflow creates the GitHub Release with an auto-generated changelog.

> **Note on distribution.** Claude Code's marketplace doesn't download release assets — it `git clone`s this repository at the requested ref. The GitHub Release is metadata: a changelog and a discoverable version pointer. The actual code users run is whatever is in the repo at the tag commit. This is why the `vX.Y.Z` tag and `plugin.json` version must stay in sync (enforced by both the [`release.yml`](.github/workflows/release.yml) assertion and the local [`.githooks/pre-push`](.githooks/pre-push) hook).

## Project structure

```
.claude-plugin/plugin.json    Plugin manifest
hooks/hooks.json              SessionStart + PreToolUse(Bash) wiring
bin/dispatch.sh               Node-detecting wrapper for the PreToolUse hook
bin/dispatch.mjs              PreToolUse hook: relays the event to `rtk hook claude`
bin/rtk, bin/rtk.exe          RTK binary copied at session start (gitignored)
scripts/bootstrap-rtk.sh      Node-detecting wrapper for the SessionStart hook
scripts/bootstrap-rtk.mjs     Lazy RTK downloader, copies the binary into bin/
scripts/smoke.sh              End-to-end smoke test with the real RTK binary
commands/gain.md              Slash command (`/rtk-plugin:gain`) for the savings dashboard
.github/workflows/            CI: validate, upstream-watch, release
```

## Credits

Built on top of [`rtk-ai/rtk`](https://github.com/rtk-ai/rtk) by [Tarek Ould-Cheikh](https://github.com/rtk-ai). All the heavy lifting (the actual compression algorithms, the per-tool filters, the command rewriting behind `rtk hook claude`, the SQLite tracking) happens there. This plugin is just glue code that wires RTK into Claude Code's hook system. Thanks to the RTK team for shipping a binary that does one thing well.

## Contributing

This is a personal project maintained based on my own usage. I'm not actively soliciting external contributions — see [CONTRIBUTING.md](CONTRIBUTING.md) for context. Bug reports via Issues are still welcome.

## License

[MIT](LICENSE). The software is provided **"as is", without warranty of any kind** (see the LICENSE file for the full disclaimer). Token savings will vary by usage; the numbers in this README reflect typical sessions, not a guarantee. RTK itself is licensed under Apache-2.0; the plugin downloads its official release binary from GitHub at runtime and doesn't ship it in this repository.
