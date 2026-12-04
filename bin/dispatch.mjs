#!/usr/bin/env node
// PreToolUse(Bash) hook: delegate the rewrite to RTK's own Claude Code hook
// processor (`rtk hook claude`), the upstream single source of truth. It handles
// chains, pipes and redirections, and only emits `permissionDecision: "allow"`
// when one of the user's allow rules already matches.
// The binary is published next to this file by bootstrap-rtk.mjs; Claude Code
// puts the plugin's bin/ on the Bash tool's PATH, so the bare `rtk ...` it emits
// resolves. Any failure: write nothing, exit 0 (passthrough).

import { readFileSync, existsSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const binDir = dirname(fileURLToPath(import.meta.url));
const rtk = ["rtk.exe", "rtk"].map((name) => join(binDir, name)).find(existsSync);
if (!rtk) process.exit(0);

let input;
try { input = readFileSync(0, "utf8"); } catch { process.exit(0); }

const res = spawnSync(rtk, ["hook", "claude"], { input, encoding: "utf8", timeout: 5000 });
if (res.status === 0 && res.stdout) process.stdout.write(res.stdout);
process.exit(0);
