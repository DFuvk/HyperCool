# Automatic dex2oat for newly installed and updated apps

Date: 2026-12-18  
Status: Approved design (pending builder check and implementation plan)

## Intent

HyperCool already has two ways to run `dex2oat`:

- A manual **Optimize apps (dex2oat)** card with a choice of modes, scope, and force.
- The opt-in weekly **Auto optimize apps (dex2oat)** keeper, which compiles all enabled apps
  once a week while the screen is off.

This feature adds an opt-in way to compile **only apps that were installed or updated**
after the feature was enabled, without forcing recompilation and without recompiling the
whole app list. It uses the same screen-off keeper and `common/dexopt.sh` engine as the
weekly optimizer, so it inherits the existing heat, battery, storage, screen-on, wake-lock,
and notification behavior.

## Goals

- Add a WebUI feature **“Optimize new and updated apps (dex2oat)”** with its own on/off
  setting and compile-mode selector.
- Detect newly installed and updated apps with a lightweight snapshot of package version
  information.
- Compile only pending changed apps, using the existing dexopt engine, without `-f`.
- Keep interrupted work pending for a later screen-off; never loop forever on failed apps.
- Reuse the existing screen-off safety guards and notification setting.
- Show the result of automatic new/updated-app optimization in **Recent activity**
  (`keeper.log`), clearly distinguishable from the weekly automatic run.
- Show the result of **Android's own optimizer → Run now** in Recent activity when it
  finishes, fails, or is stopped.
- Integrate with the keeper lifecycle, Apply now, restore, and uninstall.
- Translate every new WebUI string in `template.json` and all supported languages.
- Show the WebUI **New** tag on the new feature until its details are opened once, matching
  existing new-feature behavior.

## Non-goals

- No immediate compile while the user is actively using the phone.
- No compile of the entire existing app list when the feature is first enabled.
- No change to Android's own install-time dexopt behavior.
- No new notification tag or notification text system; use the existing automatic-result
  notification.
- No separate Recent activity screen or log format change; use `common/klog.sh` and the
  existing Recent activity UI.
- No tag or GitHub release is created as part of implementation.

## Constraints

- Runs as a shell module using `/system/bin/sh` and Android tooling already available to
  the module (`pm`/`cmd package`, `dumpsys package`, `date`, standard toybox tools).
- Must coexist with the weekly optimizer and manual **Optimize apps** runs; only one
  dexopt job may run at a time.
- The shared keeper starts only when at least one screen-off feature is enabled.
- Existing configurations may not contain the new keys; missing keys must behave as
  documented defaults (`x_dexopt_new=0`, `x_dexopt_new_mode=1`).
- WebUI changes must follow existing `features.js` / `app.js` patterns and translation
  lookup key conventions.
- Current phone-side tests are shell-based simulations; new shell behavior should be
  testable in the same style without requiring a real Android device.

## Approaches considered

### 1. Screen-off keeper with package snapshot (chosen)

The existing shared keeper (`common/soff_watch.sh`, backed by `common/dxauto.sh` and the
optimizer engine in `common/dexopt.sh`) keeps a snapshot of enabled packages with their
version code and update time. On screen-off it compares the current package state with the
snapshot, queues changed packages, and schedules a normal automatic dexopt run scoped to
that pending list.

Tradeoffs: compilation waits for a screen-off period, but detection is cheap and robust,
runs only under the existing safe conditions, and reuses proven engine behavior.

### 2. Immediate event-driven compile after install/update

Trigger dex2oat as soon as a package is installed or updated, even while the screen is on.

Tradeoffs: faster, but competes with Android's own install/update optimization, can add
heat and drain during active use, and reliable event detection is much harder and more
fragile in this shell module.

### 3. Fold updates into the weekly all-app run

Change the weekly automatic run to include changed apps, or rely on its all-app pass.

Tradeoffs: simplest, but updates can wait up to 7 days and the weekly job still walks the
whole app list. It does not give users a dedicated lightweight option.

## Chosen design

### Feature settings and WebUI

Add two configuration keys and one feature definition:

- `x_dexopt_new`: off (default `0`) / on (`1`). Controls the new optimizer.
- `x_dexopt_new_mode`: `1` = speed-profile (default), `2` = speed, `3` = everything.
  Same three mode labels as the existing `x_dexopt_mode` selector. Mode changes apply to
  the next new/updated-app run; an active run keeps the mode it started with.
- The existing `x_dexopt_notify` setting controls result notifications for both automatic
  optimizers. No separate notification toggle is added.
- The feature belongs in the same WebUI section/group as the existing
  `x_dexopt_auto` feature, as a separate toggle with its own compile-mode field.
- Add `x_dexopt_new` to `NEW_KEYS` and a `NEW_VER_OF` entry for this feature's version so
  the existing **New** tag appears on the card until the feature's detail view is opened
  once. The tag uses the existing translated “New” string.
- Add `HC.CHANGES` technical detail text for the new key so the “What it changes
  (technical)” view documents the snapshot behavior, engine reuse, guards, pending queue,
  and notification behavior.
- Update `common/default.conf` comments/defaults and the feature search/status wiring so
  the feature appears and can be enabled/configured like other features.

### Package tracking and state

State lives under the module state directory (`/data/adb/hypercool`, `$HC_DATA`):

- Snapshot file (for example `dexopt_new.snap`): one entry per currently installed,
  enabled package with the package name and a version signature built from its version
  code and, when available, last update time.
- Pending file (for example `dexopt_new.pending`): changed package entries not yet
  successfully compiled, each carrying its package name and pending version signature.
- Active-feature marker (for example `dexopt_new.run`): identifies a run started by this
  feature, analogously to `dexopt_auto.run`, so stopping and status handling never touch a
  manual WebUI run.
- Enabled/seed marker (for example `dexopt_new.on` or equivalent): distinguishes the first
  enabled cycle from later cycles.

Package state collection should prefer a lightweight `pm list packages` variant that can
include version codes when supported, with a documented fallback to parsing `dumpsys
package` output for version codes / last update time on ROMs lacking that option. It runs
only during screen-off keeper checks, not while the user is using the phone.

First-enable behavior:

- When the feature transitions to enabled (including after being off), the next check only
  seeds the snapshot from the current package list and creates an empty pending list.
- Existing apps are never queued merely because the feature was turned on.
- After the initial seed, any installed or updated package whose signature differs from the
  snapshot is added to pending and the snapshot is updated so the same change is not
  queued repeatedly.

Only enabled packages are included, matching `dexopt.sh`'s queue source. Disabled or
uninstalled packages are removed from pending when detected. System apps are not excluded:
they are included just like in the existing engine, provided they are enabled.

### Scheduling and guards

Extend the shared screen-off keeper so it serves the new optimizer even when the weekly
`x_dexopt_auto` is off, and so the keeper starts when either optimizer is enabled.

At screen-off after the existing 10-minute delay:

- If no pending apps exist, do nothing. Do not run a periodic scan unless the keeper's
  normal screen-off check is active.
- When the snapshot comparison finds changed packages, queue them and attempt a run.
- Use the same start conditions as the weekly automatic optimizer: no dexopt run already
  active, no F2FS GC running, battery temperature under 40 °C, and either charging or at
  least 40% battery. Low battery / high temperature / GC busy retries on the same 5-minute
  cadence and per-screen-off try limit used by the weekly job.
- Attempt at most one new-app run per screen-off period, like the weekly job. A run
  interrupted by screen-on or a guard leaves remaining pending apps for the next
  screen-off.

The actual run reuses `common/dexopt.sh` with automatic mode (`HC_DXAUTO=1`), one worker,
no force (`0`), and list scope (`list`), reading the pending package names through the
existing `$HC_DATA/dexopt.list` mechanism. Runtime guards therefore remain unchanged:
screen-on stops scheduling new apps, 45 °C stops the automatic run, battery under 15%
without charging stops, under 1 GB free storage stops, and the 3-hour automatic wake lock
expires on its own. A manual run is never stopped by the keeper.

Arbitration and bookkeeping (review decisions):

- The new optimizer keeps its own small metadata/state and never reads or updates the
  weekly `dexopt_auto.meta`. The weekly 7-day `last` gap and 20-hour `try` gap do not apply
  to it, and new-app runs do not delay the weekly pass or count as weekly tries.
- If any optimizer job is already active at check time (weekly, manual, or Android's own
  optimizer), the new-app check skips this screen-off and leaves pending untouched without
  consuming its retry budget; it looks again at the next screen-off.
- When both automatic jobs are eligible at the same screen-off, the weekly job gets the
  slot first; the new-app job waits for a later screen-off. If only the new-app job is
  eligible, it runs immediately. Each job still gets at most one attempt per screen-off.

### Pending lifecycle

- Before starting, write pending package names to the existing list input file. Ensure the
  pending list is deduplicated by package name and only contains currently installed,
  enabled packages.
- After the feature-started run ends (success, partial failure, or stopped), read the
  engine's `done.log`:
  - `ok|<package>` entries are removed from pending.
  - `fail|<package>` entries are removed from pending so a permanently failing compile is
    not retried every screen-off; they are counted as failed in the existing result
    notification.
  - Packages not listed in `done.log` (interrupted before being attempted) stay pending for
    the next screen-off.
- If an app is updated again while pending, its pending entry is replaced with the newest
  signature; deduplication keeps one entry per package name.
- If an app is uninstalled/disabled while pending, drop it.
- If the pending list becomes empty, clean up the active marker and avoid starting an
  empty run.
- A failed run start or a run killed before writing `done.log` leaves pending intact so it
  can be retried later.

### Disable / enable / cleanup behavior

- Turning `x_dexopt_new` off stops only a run started by this feature (never a manual or
  weekly run), removes its active marker, and clears feature snapshot/pending/seed state so
  re-enabling starts fresh and does not backfill updates made while disabled.
- Turning it on again reseeds from the current package list.
- Uninstall stops an active new-app run just like the weekly optimizer stops its own run,
  and removes its state markers.
- Restore/system apply paths that stop the shared keeper must also stop the new-app run.
- Apply now restarts the screen-off keeper when any related key changes, including
  `x_dexopt_new` and `x_dexopt_new_mode`; live-key handling in the WebUI must include both
  keys so the UI marks them as applying without a reboot.
- The status text produced by `common/functions.sh` for the shared keeper must mention the
  new optimizer when enabled, and skip/fail reporting must cover missing engine files or
  unsupported `cmd package compile` just as the weekly feature does.

### Notifications

Use the existing `common/dexopt.sh` automatic notification behavior (controlled live by
`x_dexopt_notify`), including stopped runs. No new notification tag is introduced. If the
engine's result wording needs to distinguish the scope, preserve existing weekly text and
tests; otherwise reuse current wording for list-scoped automatic runs.

### Recent activity

Two log sources are added/updated via `common/klog.sh`:

1. **New/updated-app automatic dex2oat**: the new feature marks its `dexopt.sh` run (for
   example with an environment flag) so the engine writes a `screen-off` entry with an
   action that identifies the new/updated-app optimizer, separate from the weekly
   **App optimization (auto)** entry. Log the same terminal result details already built
   for notifications: optimized count, failed count when nonzero, duration, and for
   stopped runs the stop reason and completed/total count. It must appear for completed,
   partial/failed, and stopped runs. Runs started manually from the Optimize apps card keep
   their existing manual log.
2. **Android's own optimizer**: `common/art.sh run` writes a Recent activity entry through
   `common/klog.sh` using the existing manual `tools` source when the job it started
   reaches a terminal state:
   - completed: action **“Android optimizer”** with result including elapsed time;
   - failed: action **“Android optimizer failed”** with the captured reason/first output
     line;
   - stopped: action **“Android optimizer stopped”** with the stop reason (user, battery,
     storage, temperature, timeout) and elapsed time when known.
   Write the entry exactly once per run, after the final state is recorded; do not log for
   early rejections before a run starts (`busy`, `unsupported`) unless they already produce
   their own UI feedback. Keep the log call optional/guarded like other scripts so a
   missing `klog.sh` never breaks the run.

These log lines use concise English result text like other `keeper.log` entries; Recent
activity already shows them under the existing manual/keeper sources with translated
labels.

### Translations

Add every new user-visible WebUI string (feature title, description, helper/explanation
text, and any new labels not already translated) to:

- `webroot/lang/template.json` (source English keys)
- `webroot/lang/ar.json`, `es.json`, `fr.json`, `id.json`, `pl.json`, `ru.json`,
  `tr.json`, `vi.json`, `zh.json`

Reuse existing translated keys where the wording is identical (for example “Compile mode”
and the three mode labels) rather than creating near-duplicate keys. Keep the technical
`HC.CHANGES` text consistent with actual behavior. Add a changelog entry if the repository
convention for feature commits requires one, without bumping release tags or creating a
release.

## Verification expectations

- Shell simulation tests covering:
  - first enable seeds without queueing existing packages;
  - install/update detection, deduplication, disabled/uninstalled cleanup;
  - no run when pending is empty or another optimizer is active;
  - guards and retry behavior matching weekly start conditions;
  - `ok` clears pending, `fail` drops the entry without retry loop, interrupted entries
    remain pending;
  - disable stops only feature-owned runs and clears state; uninstall/restore cleanup;
  - mode selection passed through to `dexopt.sh`.
- Existing art/dexopt tests continue to pass where relevant.
- WebUI JavaScript/Python-style syntax checks for JS and JSON validity of all language
  files, plus a check that every new English key exists in every language file.
- Recent activity tests:
  - new/updated automatic run writes its distinct `screen-off` entry for done, failed, and
    stopped outcomes with count/time/reason details;
  - weekly automatic run keeps its existing log action;
  - `art.sh run` writes exactly one manual entry for completed, failed, and stopped runs,
    including the captured failure reason or stop reason, and does not crash when
    `klog.sh` is missing.
- Manual code review of keeper start/stop wiring, apply-now live-key behavior, and existing
  `art.sh` simulation tests.

## Left to the implementation plan

- Choose exact state filenames and function names that fit existing conventions.
- Choose the most compatible package version/update-time parser and its fallback path,
  including behavior when version information cannot be read (do not queue everything).
- Choose exactly where to place the new feature row/ordering and New-version identifier
  within existing UI conventions.
- Decide whether to add the feature to any preset (default: do not add it; it stays off
  unless the user enables it).
- Decide the exact changelog/news wording if included, consistent with repository style.
- Confirm whether `art.sh` needs a small non-UI log helper hook alongside its existing
  cleanup trap so each terminal path logs exactly once.
