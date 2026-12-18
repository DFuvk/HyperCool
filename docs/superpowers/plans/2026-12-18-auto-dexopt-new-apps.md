# Automatic dex2oat for new and updated apps — Implementation Plan

> **For an engineer:** follow this plan task by task. Write or extend the simulation
> tests first, watch them fail, then implement until they pass. Keep shell POSIX-compatible
> (`/system/bin/sh`), reuse existing helpers and wording, and do not create tags/releases.

**Goal:** Add an opt-in screen-off optimizer that compiles only apps installed or updated
after the feature was enabled, show its result and Android's own optimizer result in
Recent activity, give the new feature the existing WebUI **New** tag, and translate all
new WebUI strings.

**Architecture:** Extend the existing screen-off keeper (`common/soff_watch.sh`) and its
sourced library (`common/dxauto.sh`) with a separate state machine (`dexopt_new.*`) that
drives the existing `common/dexopt.sh run <mode> 1 0 list` engine without force. The engine
marks runs with `HC_DEXOPT_NEW=1`, writes a distinct Recent activity action, and removes
attempted (`ok`/`fail`) entries from the pending list. `common/art.sh` logs one terminal
`klog tools` entry per optimizer run. The WebUI adds one feature card with its own mode
selector and the existing `New` tag mechanism.

**Tech stack:** Android `/system/bin/sh`, toybox/awk/sed/grep/sort, existing `common/klog.sh`,
vanilla WebUI JS/JSON translations.

**Spec:** `docs/superpowers/specs/2026-12-18-auto-dexopt-new-apps-design.md`.

---

## Conventions and exact interfaces

### State files under `$HC_DATA` (`/data/adb/hypercool`)

- `dexopt_new.snap`: snapshot, one `package|signature` line per currently enabled package.
  Signature is `versionCode`, or `versionCode@lastUpdateTime` when the ROM needs the
  `dumpsys package` fallback; empty signature (`pkg|`) means the version could not be read.
- `dexopt_new.pending`: pending changes, one `package|signature` line per package,
  deduplicated by package name.
- `dexopt_new.run`: PID of the feature-owned `dexopt.sh` run (written by the child before
  `exec`, so there is no parent/child marker race).
- `dexopt.list`: existing engine input for scope `list`; only overwritten by
  `dxn_start`, never used for weekly runs.
- Temporary files during reconcile use `$HC_DATA/.dxn_*` and are removed by `dxn_clear`.

### New functions in `common/dxauto.sh` (sourced by the keeper, `functions.sh`, uninstall)

- `dxn_scan`: print `package|signature` for all enabled packages; fail (`return 1`) when the
  enabled package list is empty/unreadable. Prefer `cmd package list packages -e
  --show-versioncode` (fallback `pm ...`) for signatures; if that yields no version codes,
  parse `dumpsys package packages` for `versionCode` and `lastUpdateTime`. Packages whose
  version cannot be read are emitted with an empty signature, never omitted.
- `dxn_reconcile`: seed on first call (snapshot absent): write the scan to
  `dexopt_new.snap`, create empty `dexopt_new.pending`, return 0 without queueing existing
  apps. On later calls merge current scan + old snapshot + pending:
  - absent from scan (disabled/uninstalled) -> dropped from snapshot and pending;
  - new package with readable signature, or signature changed from non-empty old value ->
    add/update pending with the newest signature;
  - old signature empty -> new readable signature is only a baseline update, no queue;
  - current signature empty -> keep old baseline and do not queue;
  - unchanged and already pending -> keep pending;
  - unreadable/empty scan -> return 1 and leave all files untouched.
- `dxn_check`: return codes:
  - `0` = start now (pending non-empty, no other optimizer active, guards pass);
  - `1` = nothing to do / another optimizer (dexopt or `art.sh`) active -> skip this
    screen-off without consuming retry budget (do not reconcile while another optimizer is
    active);
  - `2` = F2FS GC active, battery temp >= 40 °C or battery under 40% without charger ->
    retry on the keeper's 5-minute cadence.
  It calls `dxn_reconcile` after the active-optimizer check and before guard checks.
- `dxn_start <mode>`: write pending package names to `$HC_DATA/dexopt.list` atomically,
  normalize mode (`1`/`speed-profile`, `2`/`speed`, `3`/`everything`), launch
  `HC_DXAUTO=1 HC_DEXOPT_NEW=1 HC_DATA="$DXA" sh -c 'echo $$ > "$1"; shift; exec sh "$@"' sh
  "$DXN_RUN" "$DXSH" run "$mode" 1 0 list ... &`.
- `dxn_stop [reason]`: stop only when `dexopt_new.run` PID matches the current
  `$HC_DATA/dexopt/pid` and `/proc/<pid>/cmdline` contains `dexopt`; set
  `$HC_DATA/dexopt/reason` to the reason if absent and call `dexopt.sh stop`. Remove a
  stale marker otherwise. Never touch a manual/weekly run without this marker.
- `dxn_clear [reason]`: call `dxn_stop`, remove `dexopt_new.run`, `dexopt_new.snap`,
  `dexopt_new.pending`, temp `.dxn_*` files. Used when the feature is off/disabled or
  uninstalled.
- Add `dxa_art_alive` and use it in both `dxa_check` and `dxn_check` (one optimizer job at a
  time). Weekly `dxa_check` keeps its existing metadata (`dexopt_auto.meta`); the new
  optimizer never reads or writes `dexopt_auto.meta`.

### `common/dexopt.sh`

- Make runtime paths defaultable for simulation tests: `HC_DATA=${HC_DATA:-/data/adb/hypercool}`,
  `MODDIR=${MODDIR:-/data/adb/modules/hypercool}`, `B=${HC_BAT:-/sys/class/power_supply/battery}`,
  `POWER=${HC_POWER:-/sys/power}`, `DATA_MNT=${HC_DATA_MNT:-/data}`; defaults stay unchanged.
- Read `HC_DEXOPT_NEW=${HC_DEXOPT_NEW:-0}` and treat `AUTO=1` when `HC_DXAUTO=1`.
- Add `settle_new_pending`: only when `HC_DEXOPT_NEW=1` and marker PID equals `$$`, filter
  `dexopt_new.pending` to remove packages listed as `ok|pkg` or `fail|pkg` in `$D/done.log`,
  keeping unattempted entries. Call it before final logging and from cleanup for interrupted
  exits (idempotent); remove the marker if it belongs to `$$`.
- Terminal `klog` action:
  - weekly auto: unchanged `screen-off` / `App optimization (auto)`;
  - new auto: `screen-off` / `App optimization (new/updated apps, auto)`;
  - manual: unchanged `tools` / `App optimization (manual)`.
  Results keep existing counts, failed count, duration, and stopped reason/count text.

### `common/art.sh`

- Make paths defaultable similarly: `HC_DATA=${HC_DATA:-/data/adb/hypercool}`,
  `MODDIR=${MODDIR:-/data/adb/modules/hypercool}` and `HC_ART_MAX_SEC=${HC_ART_MAX_SEC:-10800}`,
  `HC_ART_POLL=${HC_ART_POLL:-5}` for timeout tests.
- Add guarded `klog` helper sourcing `$MODDIR/common/klog.sh` if present; never fail when
  missing. Write exactly one `tools` entry on terminal states:
  - completed: action `Android optimizer`, result `Finished in <duration>` (e.g. `Finished in 2 min` or `Finished in 12 s`);
  - failed: action `Android optimizer failed`, result = captured reason (`$D/reason`, fallback `failed`);
  - stopped (including initial guard failure or in-run guard/timeout/user stop): action
    `Android optimizer stopped`, result = human reason + elapsed, e.g.
    `stopped by you (elapsed 12 s)`, `battery low or not charging (elapsed 2 min)`,
    `less than 1 GB free storage (elapsed 12 s)`, `battery too warm (elapsed 12 s)`,
    `3-hour limit reached (elapsed 3 hours)`, `interrupted (elapsed 12 s)`.
  Do not log `busy` or `unsupported` early rejections. Ensure each terminal path logs once
  after `wstate` writes the final state.

---

## Task 1 — Test harness and failing tests for the new optimizer

**Files:**
- Create: `tests/auto_dexopt_new_test.sh`
- Optionally create `tests/run.sh` to run all committed tests.

Write a self-contained POSIX sh simulation test (use `/tmp/opencode` temp dirs, clean up
children and files on exit) that:
- creates fake `cmd`, `pm`, `dumpsys`, `su` commands in a temp `PATH`;
- sets `HC_DATA`, `HC_SYS`, `HC_PS`, `HC_BAT`, `HC_POWER`, `HC_DATA_MNT`, `MODDIR`,
  `HC_DXSH`, `HC_KLOG`, and fake battery/package fixtures;
- tests with fake `cmd package compile` recording each compile call and supporting
  success/fail/slow behavior.

Required assertions:
1. First `dxn_reconcile`/`dxn_check` seeds `dexopt_new.snap`, leaves `dexopt_new.pending`
   empty, and starts no compile.
2. Version bump and newly installed package are queued only for changed/new packages;
   repeated update replaces pending entry instead of duplicating; disabled/uninstalled
   package is removed from snapshot and pending.
3. `pm --show-versioncode` path is used when supported; fallback parses
   `dumpsys package packages` `versionCode` + `lastUpdateTime`, detecting an update with
   the same versionCode but newer `lastUpdateTime`. Unreadable version does not queue a
   baseline update.
4. `dxn_check` returns `0` under good conditions, `2` for F2FS GC / hot / low battery, and
   `1` while a dexopt or `art.sh` process is active; active check leaves pending untouched.
5. `dxn_start` uses the chosen mode (test speed and speed-profile/everything mapping),
   writes only pending packages to `dexopt.list`, invokes `dexopt.sh` with `1 0 list`, and
   never passes `-f`.
6. After a completed run, `ok` and `fail` packages are removed from pending; a failing
   package is dropped and not retried; `dexopt.sh` writes the distinct
   `screen-off|App optimization (new/updated apps, auto)|...` log with counts/time; weekly
   log remains `App optimization (auto)`.
7. Interrupted/stopped run keeps unattempted pending entries; attempted `ok` entries are
   removed. `dxn_stop` only stops the feature-owned run (marker mismatch does not stop a
   manual `dexopt` process).
8. `dxn_clear` removes snapshot/pending/marker and stops only the feature-owned run;
   `dexopt_auto.meta` is never created or modified by the new optimizer.

Run the test and confirm failures before implementing Task 2. Commit test harness with the
implementation or before, using a clear `test:`/`feat:` commit message.

## Task 2 — Implement `dxauto.sh` new state machine + `dexopt.sh` support

**Files:**
- Modify: `common/dxauto.sh`
- Modify: `common/dexopt.sh`

Implement the exact interfaces above. Use awk with `FILENAME` comparisons (not `NR==FNR`)
so empty pending files are handled; write temp files then `mv -f` atomically. Ensure all
`sh "$DXSH" ...` calls pass `HC_DATA="$DXA"` and preserve the existing weekly behavior.
In `dexopt.sh` use only existing notification text for weekly; keep guard/stop messages and
add the new action string plus pending settlement. Check `sh -n common/dxauto.sh
common/dexopt.sh` and run `tests/auto_dexopt_new_test.sh` until all assertions pass.

## Task 3 — Implement `art.sh` Recent activity logging with tests

**Files:**
- Create: `tests/art_activity_test.sh`
- Modify: `common/art.sh`

Reuse the simulation style from the existing `/tmp/opencode/arttest` harness (fake
`pm`/`cmd`, fake battery, slow/fail/fast modes). Tests must verify:
1. completed run writes exactly one `tools|Android optimizer|Finished in ...` line after
   `phase=done`;
2. failed run writes exactly one `tools|Android optimizer failed|<captured reason>` line;
3. stopped run (user stop, initial guard rejection battery/hot/storage, in-run timeout with
   `HC_ART_MAX_SEC=1` and `HC_ART_POLL=0.1`) writes exactly one stopped line with reason
   and elapsed time;
4. `busy` and `unsupported` early exits write no line;
5. missing `$MODDIR/common/klog.sh` does not crash or alter terminal state;
6. the pipe-fd fix remains intact (`pm`/`cmd` output fds are pipes; no under-data-dir fds).

Run tests, implement, re-run, then commit shell changes.

## Task 4 — Wire the screen-off keeper and lifecycle

**Files:**
- Modify: `common/soff_watch.sh`
- Modify: `common/functions.sh`
- Modify: `common/default.conf`
- Modify: `common/apply_now.sh`
- Modify: `common/restore.sh`
- Modify: `uninstall.sh`
- Modify: `service.sh`

Implement:
- `soff_watch.sh`: accept appended args `DXNF=${30:-0}` and `DXNFM=${31:-speed-profile}`
  (after existing `SNS`/`SNMIN`); source `dxauto.sh` when either `DXF` or `DXNF` is on.
  Track `_xnnext`, `_xndone`, `_xntries`, and reset `_xstarted=0` at screen-off. Evaluate
  weekly block first; if weekly starts in the same screen-off, mark new job done for this
  screen-off without consuming tries. Otherwise call `dxn_check` after `DXDELAY`; code 0
  sets `_xstarted=1`, `dxn_start "$DXNFM"`; code 2 increments tries and retries every
  `DXRETRY` up to `DXTRIES`; code 1 marks done for this screen-off (no retry budget).
  On screen-on call `dxn_stop screen`; `jobs_stop` calls `dxn_stop keeper`; startup calls
  `dxn_stop restart`. Extend keeper state/status output if appropriate without changing
  existing keys.
- `functions.sh`: detect `_dxnf` via `on x_dexopt_new`, map `x_dexopt_new_mode` to
  `speed-profile|speed|everything`, clear feature state with `dxn_clear off` when off,
  include `_dxnf` in all "any keeper active" checks and in both nohup argument lists
  (append after `_snm`). Add missing-files and `cmd package compile` capability checks
  with `st x_dexopt_new skipped ...`, `st x_dexopt_new off`, applied status text, and
  failed status `keeper did not start`. `service.sh` boot description includes
  `on x_dexopt_new`.
- `default.conf`: add commented `x_dexopt_new=0`, `x_dexopt_new_mode=1` and concise comment
  block (first enable snapshots existing apps; 10-min screen-off; mode; shared notify;
  guards; failed apps not retried).
- `apply_now.sh`: add `x_dexopt_new|x_dexopt_new_mode` to the `_run_soff` case.
- `restore.sh`: add `_hc_dxn_stop` helper sourcing `dxauto.sh` and stopping the
  feature-owned run, called in `--all` after `_hc_stop_soff` (covers keeper killed with -9).
- `uninstall.sh`: call `dxn_clear uninstall` (or stop + remove state when `dxauto.sh`
  unavailable) for `dexopt_new.run/snap/pending` and remove temp files; preserve weekly
  stop behavior.
- Add any small static wiring test to `tests/` or verify with `bash -n`/`sh -n` and grep
  assertions. Commit wiring after tests/syntax pass.

## Task 5 — WebUI feature, New tag, Recent activity and technical details

**Files:**
- Modify: `webroot/js/data/features.js`
- Modify: `webroot/js/data/changes.js`
- Modify: `webroot/js/data/news.js`
- Modify: `webroot/js/app.js`
- Modify: `CHANGELOG.md`
- Modify: `webroot/lang/template.json` and all language files (Task 6)

Add feature object immediately after `x_dexopt_auto` in `xstore`:
```js
{ k: 'x_dexopt_new', s: 'xstore', src: 'rom', risk: 'moderate', type: 'toggle', def: '0',
  t: 'Optimize new and updated apps (dex2oat)',
  d: 'Newly installed or updated apps are compiled while the screen is off, one at a time, without force.',
  x: 'After you turn it on, only apps installed or updated from then on are compiled. Runs 10 min after screen-off, one app at a time, using Compile mode; skips while another optimizer or F2FS GC runs. Same start limits as Auto optimize apps: under 40°C with the charger or 40% battery; stops at 45°C, 15%, screen-on or under 1 GB free storage. Failed apps are not retried. Uses the result notification setting of Auto optimize apps.',
  fields: [{ k: 'x_dexopt_new_mode', label: 'Compile mode', def: '1', sel: [['1', 'Speed-profile (recommended, light)'], ['2', 'Speed (more storage and time)'], ['3', 'Everything (heaviest, most storage)']] }] },
```
Reuse existing translated keys for `Compile mode` and the three mode labels (do not add
near-duplicate translations). Do not add a second `x_dexopt_notify` field because its DOM
id would collide with the existing card and notifications are shared.

In `app.js`:
- Add `x_dexopt_new` and `x_dexopt_new_mode` to `LIVE_KEYS`.
- Add `x_dexopt_new` to `NEW_KEYS` and `x_dexopt_new: '2.6.1'` to `NEW_VER_OF`, so the
  existing `New` tag appears on the new feature card and disappears after its details are
  opened once.
- Add `x_dexopt_new: 'disk'` (or existing appropriate icon) to `F_ICON`.
- Add `x_dexopt_new`, `x_dexopt_new_mode` to the `More: storage` ORDER list and
  `x_dexopt_new` to the screen-off keeper `KS` `on` list; include new state files in the
  bug-report cat list near `dexopt_auto.meta` if consistent.
- `KP_SRC`/`kpGroup` need no new source because the new action is logged as `screen-off`
  and Android optimizer as `tools`; verify both render under Recent activity.
- Add `x_dexopt_new` technical detail entry in `changes.js` describing snapshot/pending
  files, first-enable seeding, mode/list scope, weekly-first and busy skip, same guards,
  ok/fail pending settlement, separate metadata, shared notification and distinct
  Recent activity action; mention off clears state.
- Add two `2.6.1` entries to `news.js`:
  - `Automatic dex2oat for new and updated apps` / description from design;
  - `Recent activity for automatic runs` / description covering new-app optimizer and
    Android's own optimizer Run now results.
- Add matching CHANGELOG bullets under existing `v2.6.1` section (do not bump version or
  create tag).
- Keep no preset changes: feature remains off by default.

Commit WebUI/code after validations.

## Task 6 — Complete translations and validation

**Files:**
- Modify: `webroot/lang/template.json`
- Modify: `webroot/lang/ar.json`, `es.json`, `fr.json`, `id.json`, `pl.json`, `ru.json`,
  `tr.json`, `vi.json`, `zh.json`
- Create: `tests/check_webui.py` (or equivalent)

Add every new WebUI English string to `template.json` with `""` values and to every nine
language files with a real translation:
1. `Optimize new and updated apps (dex2oat)`
2. `Newly installed or updated apps are compiled while the screen is off, one at a time, without force.`
3. long feature detail `x` string above
4. `Automatic dex2oat for new and updated apps`
5. news body 1
6. `Recent activity for automatic runs`
7. news body 2

Reuse existing translations for `Compile mode`, mode option labels and `New`; do not
duplicate. Ensure valid JSON, no empty values for these keys in any language file, and
no missing keys. Write a validation script that:
- loads all language JSON files and checks JSON validity and all seven new keys are
  present/nonempty in all nine languages and present in `template.json`;
- checks `x_dexopt_new` is in `NEW_KEYS`, `NEW_VER_OF` has `x_dexopt_new: '2.6.1'`,
  `LIVE_KEYS` includes both keys, `features.js` has the card and reused labels;
- run `node --check` on modified JS files (and all webroot JS) and `python3` JSON parse.

## Task 7 — Full verification and delivery

Run on this phone/Ubuntu, avoiding long/heavy processes:
1. `sh -n`/`bash -n` all modified/new shell scripts (or all `*.sh` as CI does).
2. `tests/auto_dexopt_new_test.sh` — all pass.
3. `tests/art_activity_test.sh` — all pass.
4. `python3 tests/check_webui.py` — all pass; `node --check` all JS.
5. Re-run existing `/tmp/opencode/arttest/run_tests.sh` if present (adapt path only if needed)
   and ensure 16/16 still pass.
6. `git diff --check`, review `git diff` for unintended changes; ensure no tag/release and
   module.prop/update.json unchanged.
7. Commit in logical commits (shell/tests, WebUI/translations/news/changelog; plan doc may be
   committed first). Push `master` only; do not create a tag or GitHub release.

**Expected final deliverable:** all tests green, WebUI card shows localized **New** tag until
opened, new/updated-app optimizer result and Android optimizer Run now result appear in
Recent activity, all translations complete, work pushed to `master` without tag/release.
