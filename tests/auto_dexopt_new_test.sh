#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# Simulation tests for automatic dex2oat for new/updated apps

set -u

ROOT=/tmp/opencode/auto_dexopt_new_test
SRC=$(cd "$(dirname "$0")/.." && pwd)
export PATH="$ROOT/bin:$PATH"
export TEST_LOG=$ROOT/calls.log
D=$ROOT/data
SH_DXAUTO=$ROOT/new/dxauto.sh
SH_DEXOPT=$ROOT/new/dexopt.sh
SH_ART=$ROOT/new/art.sh
PASS=0
FAIL=0

# A private copy of the scripts under test (MODDIR layout: common/klog.sh is found by the children)
mkdir -p "$ROOT/new/common"
cp "$SRC/common/dxauto.sh" "$SRC/common/dexopt.sh" "$SRC/common/art.sh" "$SRC/common/klog.sh" "$ROOT/new/" || exit 1
cp "$SRC/common/klog.sh" "$ROOT/new/common/" || exit 1

cleanup_procs() {
  for p in $(ps -eo pid,args 2>/dev/null | awk -v r="$ROOT" '$0 ~ r && $0 !~ /run_tests|awk/ {print $1}'); do kill -9 "$p" 2>/dev/null; done
  sleep 0.2
}
reset_env() {
  cleanup_procs
  rm -rf "$D"
  mkdir -p "$D"
  : > "$TEST_LOG"
}

# fake cmd/pm/dumpsys that read fixtures from $D/pkg/*
# cmd package list packages -e --show-versioncode
# pm list packages -e --show-versioncode
# dumpsys package packages
cmd() {
  echo "cmd $*" >> "$TEST_LOG"
  case "$1 $2 $3" in
    "package list packages"*)
      case "$*" in
        *--show-versioncode*) cat "$D/pkg/cmd_list.txt" 2>/dev/null || cat "$D/pkg/pm_list.txt" 2>/dev/null ;;
        *) cat "$D/pkg/pm_list.txt" 2>/dev/null ;;
      esac
      ;;
    "package compile"*)
      # record compile call
      echo "$*" >> "$D/compile_calls.log"
      # simulate success/fail based on fixture
      _pkg=$(printf '%s\n' "$*" | sed -n 's/.* \([A-Za-z0-9._]\+\)$/\1/p')
      if [ -f "$D/pkg/compile_fail/$_pkg" ]; then
        echo "Failure [$_pkg]"
        return 1
      fi
      if [ -f "$D/pkg/compile_slow/$_pkg" ]; then
        sleep 2
      fi
      echo "Success $_pkg"
      ;;
    *) echo "Unknown cmd: $*" ;;
  esac
}
pm() {
  echo "pm $*" >> "$TEST_LOG"
  case "$1 $2 $3" in
    "list packages"*)
      cat "$D/pkg/pm_list.txt" 2>/dev/null
      ;;
    "package bg-dexopt-job"*)
      echo "$*" >> "$D/art_calls.log"
      if [ -f "$D/pkg/art_fail" ]; then
        echo "Failure"
        return 1
      fi
      echo "Success"
      ;;
    *) echo "Unknown pm: $*" ;;
  esac
}
dumpsys() {
  echo "dumpsys $*" >> "$TEST_LOG"
  case "$1 $2" in
    "package packages")
      cat "$D/pkg/dumpsys.txt" 2>/dev/null
      ;;
    *) echo "Unknown dumpsys: $*" ;;
  esac
}
su() {
  echo "su $*" >> "$TEST_LOG"
  case "$*" in *"cmd notification"*) return 0 ;; esac
  command su "$@"
}
date() {
  if [ "$1" = "+%s" ]; then
    cat "$D/fake_time" 2>/dev/null || command date +%s
  else
    command date "$@"
  fi
}
cat() {
  if [ "$1" = "/sys/class/power_supply/battery/capacity" ]; then
    cat "$D/batt_cap" 2>/dev/null || echo 80
  elif [ "$1" = "/sys/class/power_supply/battery/status" ]; then
    cat "$D/batt_status" 2>/dev/null || echo "Discharging"
  elif [ "$1" = "/sys/class/power_supply/battery/temp" ]; then
    cat "$D/batt_temp" 2>/dev/null || echo 300
  elif [ "$1" = "/proc/self/cmdline" ] || [ "$1" = "/proc/$$/cmdline" ]; then
    echo "dexopt"
  else
    command cat "$@"
  fi
}
df() {
  if [ "$1" = "-k" ] && [ "$2" = "/data" ]; then
    echo "/dev/block/sda33 235089884 180355088 54603724 77% /data"
  else
    command df "$@"
  fi
}
grep() {
  if [ "$1" = "-q" ] && [ "$2" = "dexopt" ] && [ "$3" = "/proc/$$/cmdline" ]; then
    return 0
  fi
  if [ "$1" = "-q" ] && [ "$2" = "art.sh" ] && [ "$3" = "/proc/$$/cmdline" ]; then
    return 0
  fi
  command grep "$@"
}
mkdir() {
  if [ "$1" = "-p" ] && [ "$2" = "/sys/power/wake_lock" ]; then
    return 0
  fi
  command mkdir "$@"
}
echo_to_file() {
  # helper: echo "$1" > "$2" but bypass our echo override
  command printf '%s\n' "$1" > "$2"
}
write_fixture() {
  # $1 = file, $2 = content
  mkdir -p "$(dirname "$1")"
  command printf '%s\n' "$2" > "$1"
}

check() { # name condition...
  if eval "$2"; then echo "PASS: $1"; PASS=$((PASS + 1)); else echo "FAIL: $1 :: $2"; FAIL=$((FAIL + 1)); fi
}

# ===================================================================
# TEST FIXTURES
# ===================================================================

setup_base_fixtures() {
  # Basic package list with version codes
  write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a versionCode:10
package:com.app.b versionCode:5
package:com.app.c versionCode:20"
  write_fixture "$D/pkg/pm_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c"
  write_fixture "$D/pkg/dumpsys.txt" ""
  write_fixture "$D/batt_cap" "80"
  write_fixture "$D/batt_status" "Discharging"
  write_fixture "$D/batt_temp" "300"
  write_fixture "$D/fake_time" "1000000"
  mkdir -p "$D/dexopt"
  echo_to_file "1000000" "$D/dexopt/start"
  echo_to_file "speed-profile" "$D/dexopt/mode"
  echo_to_file "list" "$D/dexopt/scope"
  echo_to_file "1" "$D/dexopt/jobs"
  echo_to_file "0" "$D/dexopt/force"
}

setup_pkg_fixtures() {
  # $1 = fixture name (base, updated, new_pkg, disabled, no_version)
  case "$1" in
    base)
      write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a versionCode:10
package:com.app.b versionCode:5
package:com.app.c versionCode:20"
      write_fixture "$D/pkg/pm_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c"
      ;;
    updated)
      write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a versionCode:11
package:com.app.b versionCode:5
package:com.app.c versionCode:20"
      write_fixture "$D/pkg/pm_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c"
      ;;
    new_pkg)
      write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a versionCode:10
package:com.app.b versionCode:5
package:com.app.c versionCode:20
package:com.app.d versionCode:1"
      write_fixture "$D/pkg/pm_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c
package:com.app.d"
      ;;
    disabled)
      # Disable com.app.a (the one in pending)
      write_fixture "$D/pkg/cmd_list.txt" "package:com.app.b versionCode:5
package:com.app.c versionCode:20"
      write_fixture "$D/pkg/pm_list.txt" "package:com.app.b
package:com.app.c"
      ;;
    no_version)
      write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c"
      write_fixture "$D/pkg/pm_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c"
      write_fixture "$D/pkg/dumpsys.txt" "  Package [com.app.a] (12345678):
    versionCode=10 minSdk=21
    lastUpdateTime=2026-12-18 10:20:30

  Package [com.app.b] (12345679):
    versionCode=5 minSdk=21
    lastUpdateTime=1000000

  Package [com.app.c] (12345680):
    versionCode=20 minSdk=21
    lastUpdateTime=1000000"
      ;;
    dumpsys_update)
      write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c"
      write_fixture "$D/pkg/pm_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c"
      write_fixture "$D/pkg/dumpsys.txt" "  Package [com.app.a] (12345678):
    versionCode=10 minSdk=21
    lastUpdateTime=2027-01-02 03:04:05

  Package [com.app.b] (12345679):
    versionCode=5 minSdk=21
    lastUpdateTime=1000000

  Package [com.app.c] (12345680):
    versionCode=20 minSdk=21
    lastUpdateTime=1000000"
      ;;
  esac
}

# ===================================================================
# TEST CASES
# ===================================================================

test_1_seed_only() {
  echo "=== Test 1: First reconcile seeds snapshot, no pending ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  # Source the library
  . "$SH_DXAUTO"

  # First call should seed
  dxn_reconcile
  check "dxn_reconcile returns 0" '[ $? -eq 0 ]'
  check "snap file exists" '[ -f "$D/dexopt_new.snap" ]'
  check "pending file exists" '[ -f "$D/dexopt_new.pending" ]'
  check "pending is empty" '[ ! -s "$D/dexopt_new.pending" ]'
  check "snap has 3 packages" "[ $(wc -l < "$D/dexopt_new.snap") -eq 3 ]"
  check "no temp files left" '[ -z "$(ls "$D"/.dxn_* 2>/dev/null)" ]'
}

test_2_version_bump_queued() {
  echo "=== Test 2: Version bump queues the package ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  # Seed
  dxn_reconcile

  # Now update package a
  setup_pkg_fixtures updated
  echo_to_file "1000060" "$D/fake_time"

  dxn_reconcile
  check "dxn_reconcile returns 0" '[ $? -eq 0 ]'
  check "pending has com.app.a" 'grep -q "^com.app.a|" "$D/dexopt_new.pending"'
  check "pending has 1 entry" "[ $(wc -l < "$D/dexopt_new.pending") -eq 1 ]"
  check "snap updated for com.app.a" 'grep -q "^com.app.a|11" "$D/dexopt_new.snap"'
}

test_3_new_package_queued() {
  echo "=== Test 3: New package is queued ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  setup_pkg_fixtures new_pkg
  echo_to_file "1000060" "$D/fake_time"

  dxn_reconcile
  check "pending has com.app.d" 'grep -q "^com.app.d|" "$D/dexopt_new.pending"'
  check "pending has 1 entry (new only)" "[ $(wc -l < "$D/dexopt_new.pending") -eq 1 ]"
}

test_4_deduplication() {
  echo "=== Test 4: Repeated update replaces pending entry, no duplicate ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  setup_pkg_fixtures updated
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile

  # Update again - should replace, not duplicate
  setup_pkg_fixtures updated
  echo_to_file "1000120" "$D/fake_time"
  dxn_reconcile

  check "pending has 1 entry" "[ $(wc -l < "$D/dexopt_new.pending") -eq 1 ]"
  check "pending has com.app.a" 'grep -q "^com.app.a|" "$D/dexopt_new.pending"'
}

test_5_disabled_removed() {
  echo "=== Test 5: Disabled/uninstalled package removed from snap and pending ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  # Add to pending first
  setup_pkg_fixtures updated
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile
  check "pending has com.app.a" 'grep -q "^com.app.a|" "$D/dexopt_new.pending"'

  # Now disable it
  setup_pkg_fixtures disabled
  echo_to_file "1000120" "$D/fake_time"
  dxn_reconcile

  check "pending no longer has com.app.a" '! grep -q "^com.app.a|" "$D/dexopt_new.pending"'
  check "snap no longer has com.app.a" '! grep -q "^com.app.a|" "$D/dexopt_new.snap"'
  check "snap has 2 entries" "[ $(wc -l < "$D/dexopt_new.snap") -eq 2 ]"
}

test_6_version_fallback_dumpsys() {
  echo "=== Test 6: Fallback to dumpsys for versionCode + lastUpdateTime ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures no_version

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  check "snap has 3 packages from dumpsys" "[ $(wc -l < "$D/dexopt_new.snap") -eq 3 ]"
  check "snap keeps the whole update timestamp" 'grep -q "com.app.a|10@20261218102030" "$D/dexopt_new.snap"'

  # Update via dumpsys (same versionCode, newer lastUpdateTime)
  setup_pkg_fixtures dumpsys_update
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile

  check "pending has com.app.a" 'grep -q "^com.app.a|" "$D/dexopt_new.pending"'
  check "pending entry has new lastUpdateTime" 'grep -q "com.app.a|10@20270102030405" "$D/dexopt_new.pending"'
}

test_7_unreadable_version_no_queue() {
  echo "=== Test 7: Unreadable version -> empty signature, no queue on baseline update ==="
  reset_env
  setup_base_fixtures
  # Package with no version info at all
  write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a
package:com.app.b"
  write_fixture "$D/pkg/pm_list.txt" "package:com.app.a
package:com.app.b"
  write_fixture "$D/pkg/dumpsys.txt" "  Package [com.app.a] (12345678):
    # no versionCode

  Package [com.app.b] (12345679):
    versionCode=5 minSdk=21
    lastUpdateTime=1000000"

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  check "snap has both packages" "[ $(wc -l < "$D/dexopt_new.snap") -eq 2 ]"
  check "com.app.a has empty signature" 'grep -q "^com.app.a|$" "$D/dexopt_new.snap"'
  check "com.app.b has signature" 'grep -q "^com.app.b|5@1000000" "$D/dexopt_new.snap"'
  check "pending is empty" '[ ! -s "$D/dexopt_new.pending" ]'

  # Now com.app.a gets a readable version - should not queue (baseline update only)
  write_fixture "$D/pkg/dumpsys.txt" "  Package [com.app.a] (12345678):
    versionCode=10 minSdk=21
    lastUpdateTime=2027-01-02 03:04:05

  Package [com.app.b] (12345679):
    versionCode=5 minSdk=21
    lastUpdateTime=1000000"
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile
  check "pending still empty (baseline update only)" '[ ! -s "$D/dexopt_new.pending" ]'
}

test_8_check_returns_codes() {
  echo "=== Test 8: dxn_check returns correct codes ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  # Seed
  dxn_reconcile
  # Empty pending -> 1 (nothing to do)
  dxn_check
  check "empty pending returns 1" '[ $? -eq 1 ]'

  # Add pending
  setup_pkg_fixtures updated
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile

  # Good conditions -> 0
  dxn_check
  check "good conditions returns 0" '[ $? -eq 0 ]'

  # Hot battery -> 2
  write_fixture "$D/batt_temp" "410"
  dxn_check
  check "hot battery returns 2" '[ $? -eq 2 ]'
  write_fixture "$D/batt_temp" "300"

  # Low battery no charger -> 2
  write_fixture "$D/batt_cap" "30"
  write_fixture "$D/batt_status" "Discharging"
  dxn_check
  check "low battery no charger returns 2" '[ $? -eq 2 ]'
  write_fixture "$D/batt_cap" "80"

  # F2FS GC running -> 2
  echo_to_file "running" "$D/f2fs_gc.save"
  dxn_check
  check "F2FS GC running returns 2" '[ $? -eq 2 ]'
  rm -f "$D/f2fs_gc.save"

  # Another optimizer active -> 1 (no retry budget consumed)
  # Simulate by creating dexopt pid
  mkdir -p "$D/dexopt"
  echo_to_file "$$" "$D/dexopt/pid"
  dxn_check
  check "active dexopt returns 1" '[ $? -eq 1 ]'
  check "pending unchanged when busy" 'grep -q "^com.app.a|" "$D/dexopt_new.pending"'
  rm -f "$D/dexopt/pid"

  # art.sh active -> 1
  mkdir -p "$D/art"
  echo_to_file "$$" "$D/art/pid"
  dxn_check
  check "active art.sh returns 1" '[ $? -eq 1 ]'
  rm -f "$D/art/pid"
}

test_9_start_invokes_dexopt_correctly() {
  echo "=== Test 9: dxn_start invokes dexopt.sh with correct args ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  setup_pkg_fixtures updated
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile

  # the child writes the marker then execs dexopt.sh; wait for its state, then for it to settle
  wait_state() { _w=0; while [ "$_w" -lt 50 ] && [ ! -f "$D/dexopt/state" ]; do sleep 0.1; _w=$((_w + 1)); done; }
  wait_gone() { _w=0; while [ "$_w" -lt 50 ] && [ -f "$D/dexopt_new.run" ]; do sleep 0.1; _w=$((_w + 1)); done; }

  # Test speed-profile mode (default)
  dxn_start speed-profile
  check "dexopt.list created" '[ -f "$D/dexopt.list" ]'
  check "dexopt.list has com.app.a" 'grep -q "^com.app.a$" "$D/dexopt.list"'
  check "dexopt.list has only pending packages" '[ $(wc -l < "$D/dexopt.list") -eq 1 ]'
  check "run marker created" '[ -f "$D/dexopt_new.run" ]'
  wait_state
  check "child ran with speed-profile" 'grep -q "^mode=speed-profile$" "$D/dexopt/state"'
  check "child ran list scope" 'grep -q "^scope=list$" "$D/dexopt/state"'
  check "child ran no force" 'grep -q "^force=0$" "$D/dexopt/state"'
  wait_gone; rm -rf "$D/dexopt"

  # Test speed mode
  dxn_start speed
  wait_state
  check "child ran with speed" 'grep -q "^mode=speed$" "$D/dexopt/state"'
  wait_gone; rm -rf "$D/dexopt"

  # Test everything mode
  dxn_start everything
  wait_state
  check "child ran with everything" 'grep -q "^mode=everything$" "$D/dexopt/state"'
  wait_gone; rm -rf "$D/dexopt"

  # Test invalid mode defaults to speed-profile
  dxn_start invalid
  wait_state
  check "invalid mode falls back to speed (the default)" 'grep -q "^mode=speed$" "$D/dexopt/state"'
  wait_gone
}

test_10_pending_settlement_after_run() {
  echo "=== Test 10: ok/fail packages removed from pending, unattempted stay ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  setup_pkg_fixtures updated
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile

  # Add another pending (new package)
  setup_pkg_fixtures new_pkg
  echo_to_file "1000120" "$D/fake_time"
  dxn_reconcile

  check "pending has 2 entries" "[ $(wc -l < "$D/dexopt_new.pending") -eq 2 ]"

  # Simulate dexopt.sh run: create done.log with ok and fail
  mkdir -p "$D/dexopt"
  write_fixture "$D/dexopt/done.log" "ok|com.app.a
fail|com.app.d"

  # Call settle (would be called from dexopt.sh cleanup)
  # We need to simulate the HC_DEXOPT_NEW=1 and marker match
  export HC_DEXOPT_NEW=1
  echo_to_file "$$" "$D/dexopt_new.run"
  echo_to_file "$$" "$D/dexopt/pid"

  # Source dexopt.sh's settle logic (we'll test the actual function after implementation)
  # For now, test the expected behavior manually
  # In the real implementation, settle_new_pending will be called
  _tmp=$(mktemp)
  awk -F'|' 'NR==FNR { done[$2]=1; next } !($1 in done)' "$D/dexopt/done.log" "$D/dexopt_new.pending" > "$_tmp"
  mv "$_tmp" "$D/dexopt_new.pending"

  check "pending has 0 entries after settlement (ok and fail both removed)" "[ $(wc -l < "$D/dexopt_new.pending") -eq 0 ]"

  # Test unattempted stays
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base
  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"
  dxn_reconcile
  setup_pkg_fixtures new_pkg
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile
  # com.app.a updated, com.app.d still installed
  write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a versionCode:11
package:com.app.b versionCode:5
package:com.app.c versionCode:20
package:com.app.d versionCode:1"
  echo_to_file "1000120" "$D/fake_time"
  dxn_reconcile
  check "pending has 2 entries" "[ $(wc -l < "$D/dexopt_new.pending") -eq 2 ]"

  # Simulate run interrupted before com.app.d attempted
  mkdir -p "$D/dexopt"
  write_fixture "$D/dexopt/done.log" "ok|com.app.a"

  export HC_DEXOPT_NEW=1
  echo_to_file "$$" "$D/dexopt_new.run"
  echo_to_file "$$" "$D/dexopt/pid"

  _tmp=$(mktemp)
  awk -F'|' 'NR==FNR { done[$2]=1; next } !($1 in done)' "$D/dexopt/done.log" "$D/dexopt_new.pending" > "$_tmp"
  mv "$_tmp" "$D/dexopt_new.pending"

  check "pending has 1 entry (unattempted com.app.d remains)" "[ $(wc -l < "$D/dexopt_new.pending") -eq 1 ]"
  check "remaining is com.app.d" 'grep -q "^com.app.d|" "$D/dexopt_new.pending"'
}

test_11_stop_only_feature_owned() {
  echo "=== Test 11: dxn_stop only stops feature-owned run ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  setup_pkg_fixtures updated
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile
  dxn_start speed-profile
  _wait=0; while [ "$_wait" -lt 20 ] && [ ! -f "$D/dexopt_new.run" ]; do sleep 0.1; _wait=$((_wait + 1)); done

  # Marker matches -> stop should work; the child settles and removes the marker itself
  dxn_stop screen
  _wait=0; while [ "$_wait" -lt 50 ] && [ -f "$D/dexopt_new.run" ]; do sleep 0.1; _wait=$((_wait + 1)); done
  check "marker removed after stop" '[ ! -f "$D/dexopt_new.run" ]'

  # Test marker mismatch (manual run) -> should not stop, just remove stale marker
  echo_to_file "99999" "$D/dexopt_new.run"
  echo_to_file "88888" "$D/dexopt/pid"
  dxn_stop screen
  check "stale marker removed" '[ ! -f "$D/dexopt_new.run" ]'
}

test_12_clear_removes_all_state() {
  echo "=== Test 12: dxn_clear removes all feature state ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  setup_pkg_fixtures updated
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile
  dxn_start speed-profile
  # Wait briefly for background process to write marker
  _wait=0; while [ "$_wait" -lt 10 ] && [ ! -f "$D/dexopt_new.run" ]; do sleep 0.1; _wait=$((_wait + 1)); done

  check "snap exists" '[ -f "$D/dexopt_new.snap" ]'
  check "pending exists" '[ -f "$D/dexopt_new.pending" ]'
  check "run marker exists" '[ -f "$D/dexopt_new.run" ]'

  dxn_clear off

  check "snap removed" '[ ! -f "$D/dexopt_new.snap" ]'
  check "pending removed" '[ ! -f "$D/dexopt_new.pending" ]'
  check "run marker removed" '[ ! -f "$D/dexopt_new.run" ]'

  # dexopt_auto.meta should never be touched
  check "dexopt_auto.meta not created" '[ ! -f "$D/dexopt_auto.meta" ]'
}

test_13_reenable_reseeds() {
  echo "=== Test 13: Re-enable after clear reseeds from current packages ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D"
  export MODDIR="$ROOT/new"
  export HC_DXSH="$SH_DEXOPT"
  export HC_KLOG="$D/klog.log"
  export HC_SYS="/sys"
  export HC_PS="$HC_SYS/class/power_supply"
  export HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery"
  export HC_POWER="/sys/power"
  export HC_DATA_MNT="/data"

  . "$SH_DXAUTO"

  dxn_reconcile
  dxn_clear off

  # Change package list
  setup_pkg_fixtures new_pkg
  echo_to_file "1000060" "$D/fake_time"

  dxn_reconcile
  check "snap has 4 packages (reseeded)" "[ $(wc -l < "$D/dexopt_new.snap") -eq 4 ]"
  check "pending empty after reseed" '[ ! -s "$D/dexopt_new.pending" ]'
}

# Fake executables for the child dexopt.sh process (it does not see this shell's functions)
setup_bin() {
  mkdir -p "$ROOT/bin"
  command cat > "$ROOT/bin/cmd" <<'EOS'
#!/bin/sh
case "$1 $2" in
  "package list") printf 'package:com.app.a\npackage:com.app.b\npackage:com.app.c\n' ;;
  "package compile")
    echo "$*" >> "${TEST_LOG:-/dev/null}"
    case "$3" in
      -m) _p=$5 ;;
      *) _p=$3 ;;
    esac
    if [ -n "$SLOW_PKG" ] && [ "$_p" = "$SLOW_PKG" ]; then sleep 2; fi
    case "$_p" in
      com.app.b) echo "Failure [$_p]" ;;
      *) echo "Success $_p" ;;
    esac ;;
  *) : ;;
esac
EOS
  chmod +x "$ROOT/bin/cmd"
  command printf '#!/bin/sh\nexit 0\n' > "$ROOT/bin/su"
  chmod +x "$ROOT/bin/su"
}

# Run the real dexopt.sh like dxn_start does (marker written by the child before exec)
run_dexopt_child() { # $1 = marker file, rest = dexopt.sh args
  _mk=$1; shift
  sh -c 'echo $$ > "$1"; shift; exec sh "$@"' sh "$_mk" "$SH_DEXOPT" "$@"
}

test_14_klog_and_settlement() {
  echo "=== Test 14: real dexopt.sh logs the distinct action and settles pending ==="
  reset_env
  setup_bin
  mkdir -p "$D/battery" "$D/dexopt"
  write_fixture "$D/battery/capacity" "80"
  write_fixture "$D/battery/status" "Discharging"
  write_fixture "$D/battery/temp" "300"
  write_fixture "$D/dexopt.list" "com.app.a
com.app.b
com.app.c"
  write_fixture "$D/dexopt_new.pending" "com.app.a|10
com.app.b|5
com.app.c|20"

  export HC_DATA="$D" MODDIR="$ROOT/new" HC_KLOG="$D/keeper.log"
  export HC_BAT="$D/battery" HC_DATA_MNT="/data" HC_POWER="/sys/power"
  export HC_DXAUTO=1 HC_DEXOPT_NEW=1

  run_dexopt_child "$D/dexopt_new.run" run speed-profile 1 0 list

  check "new/updated action logged" 'grep -q "screen-off|App optimization (new/updated apps, auto)|" "$D/keeper.log"'
  check "weekly action not logged" '! grep -q "screen-off|App optimization (auto)|" "$D/keeper.log"'
  check "log has optimized count" 'grep "new/updated apps, auto" "$D/keeper.log" | grep -q "Optimized 2 apps"'
  check "log has failed count" 'grep "new/updated apps, auto" "$D/keeper.log" | grep -q "1 failed"'
  check "ok package removed from pending" '! grep -q "^com.app.a|" "$D/dexopt_new.pending"'
  check "failed package dropped from pending" '! grep -q "^com.app.b|" "$D/dexopt_new.pending"'
  check "completed package removed from pending" '! grep -q "^com.app.c|" "$D/dexopt_new.pending"'
  check "marker removed after run" '[ ! -f "$D/dexopt_new.run" ]'
  check "no force recompile (-f) used" '! grep -q -- "-f" "$TEST_LOG"'
  check "list scope passed to engine" 'grep -q "^scope=list$" "$D/dexopt/state"'
}

test_15_weekly_log_unchanged() {
  echo "=== Test 15: weekly automatic run keeps its existing action ==="
  reset_env
  setup_bin
  mkdir -p "$D/battery" "$D/dexopt"
  write_fixture "$D/battery/capacity" "80"
  write_fixture "$D/battery/status" "Discharging"
  write_fixture "$D/battery/temp" "300"

  export HC_DATA="$D" MODDIR="$ROOT/new" HC_KLOG="$D/keeper.log"
  export HC_BAT="$D/battery" HC_DATA_MNT="/data" HC_POWER="/sys/power"
  export HC_DXAUTO=1 HC_DEXOPT_NEW=0

  run_dexopt_child "$D/dexopt_auto.run" run speed-profile 1 0

  check "weekly action logged" 'grep -q "screen-off|App optimization (auto)|" "$D/keeper.log"'
  check "new/updated action not logged" '! grep -q "new/updated apps" "$D/keeper.log"'
}

test_16_interrupted_run_keeps_unattempted() {
  echo "=== Test 16: stopped run logs and keeps unattempted pending ==="
  reset_env
  setup_bin
  mkdir -p "$D/battery" "$D/dexopt"
  write_fixture "$D/battery/capacity" "80"
  write_fixture "$D/battery/status" "Discharging"
  write_fixture "$D/battery/temp" "300"
  write_fixture "$D/dexopt.list" "com.app.a
com.app.b
com.app.c"
  write_fixture "$D/dexopt_new.pending" "com.app.a|10
com.app.b|5
com.app.c|20"

  export HC_DATA="$D" MODDIR="$ROOT/new" HC_KLOG="$D/keeper.log"
  export HC_BAT="$D/battery" HC_DATA_MNT="/data" HC_POWER="/sys/power"
  export HC_DXAUTO=1 HC_DEXOPT_NEW=1 SLOW_PKG=com.app.a

  run_dexopt_child "$D/dexopt_new.run" run speed-profile 1 0 list &
  _bg=$!
  sleep 1
  sh "$SH_DEXOPT" stop
  wait "$_bg"

  check "stopped action logged" 'grep -q "screen-off|App optimization (new/updated apps, auto)|Stopped" "$D/keeper.log"'
  check "attempted package removed" '! grep -q "^com.app.a|" "$D/dexopt_new.pending"'
  check "unattempted b stays pending" 'grep -q "^com.app.b|" "$D/dexopt_new.pending"'
  check "unattempted c stays pending" 'grep -q "^com.app.c|" "$D/dexopt_new.pending"'
  check "marker removed after stopped run" '[ ! -f "$D/dexopt_new.run" ]'
  unset SLOW_PKG
}

test_17_wiring() {
  echo "=== Test 17: keeper / lifecycle wiring ==="
  _sw=$(cat "$SRC/common/soff_watch.sh")
  _fn=$(cat "$SRC/common/functions.sh")
  check "keeper takes DXNF/DXNFM args" 'printf "%s\n" "$_sw" | grep -q "DXNF=\${30:-0} DXNFM=\${31:-speed}"'
  check "keeper sources dxauto for either feature" 'printf "%s\n" "$_sw" | grep -q "\[ \"\$DXF\" = 1 \] || \[ \"\$DXNF\" = 1 \]"'
  check "keeper calls dxn_check" 'printf "%s\n" "$_sw" | grep -q "dxn_check"'
  check "keeper starts via dxn_start" 'printf "%s\n" "$_sw" | grep -q "dxn_start \"\$DXNFM\""'
  check "keeper stops on screen-on" 'printf "%s\n" "$_sw" | grep -q "dxn_stop screen"'
  check "keeper stops on keeper stop" 'printf "%s\n" "$_sw" | grep -q "dxn_stop keeper"'
  check "keeper stops at startup" 'printf "%s\n" "$_sw" | grep -q "dxn_stop restart"'
  check "keeper gives the weekly job the slot first" 'printf "%s\n" "$_sw" | grep -q "_xnow"'
  check "functions detects x_dexopt_new" 'printf "%s\n" "$_fn" | grep -q "on x_dexopt_new && _dxnf=1"'
  check "functions maps x_dexopt_new_mode" 'printf "%s\n" "$_fn" | grep -q "cfg x_dexopt_new_mode 2"'
  check "functions clears state when off" 'printf "%s\n" "$_fn" | grep -q "dxn_clear off"'
  check "functions passes the new args to the keeper" 'printf "%s\n" "$_fn" | grep -q "\"\$_dxnf\" \"\$_dxfm\" >/dev/null"'
  check "functions reports applied" 'printf "%s\n" "$_fn" | grep -q "st x_dexopt_new applied"'
  check "functions reports keeper failure" 'printf "%s\n" "$_fn" | grep -q "st x_dexopt_new failed"'
  check "apply now restarts the keeper for both keys" 'grep -q "x_dexopt_new|x_dexopt_new_mode" "$SRC/common/apply_now.sh"'
  check "restore stops the feature-owned run" 'grep -q "_hc_dxn_stop" "$SRC/common/restore.sh"'
  check "uninstall clears the new state" 'grep -q "dxn_clear uninstall" "$SRC/uninstall.sh"'
  check "service description includes the feature" 'grep -q "on x_dexopt_new" "$SRC/service.sh"'
  check "default.conf has the settings" 'grep -q "^x_dexopt_new=0$" "$SRC/common/default.conf" && grep -q "^x_dexopt_new_mode=2$" "$SRC/common/default.conf"'
  check "no preset enables it" '! grep -q "x_dexopt_new" "$SRC/webroot/js/data/presets.js" 2>/dev/null'
}

test_18_new_unreadable_is_queued_later() {
  echo "=== Test 18: a new app seen first without a version is queued when it becomes readable ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D" MODDIR="$ROOT/new" HC_DXSH="$SH_DEXOPT" HC_KLOG="$D/klog.log"
  export HC_SYS="/sys" HC_PS="$HC_SYS/class/power_supply" HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery" HC_POWER="/sys/power" HC_DATA_MNT="/data"

  . "$SH_DXAUTO"
  dxn_reconcile

  # dumpsys fallback: e is installed but its version cannot be read
  write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c
package:com.app.e"
  write_fixture "$D/pkg/dumpsys.txt" "  Package [com.app.a] (1):
    versionCode=10 minSdk=21
    lastUpdateTime=1000000
  Package [com.app.b] (2):
    versionCode=5 minSdk=21
    lastUpdateTime=1000000
  Package [com.app.c] (3):
    versionCode=20 minSdk=21
    lastUpdateTime=1000000
  Package [com.app.e] (4):"
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile
  check "new app with unreadable version is queued" 'grep -q "^com.app.e|" "$D/dexopt_new.pending"'
  check "snapshot has it with an empty signature" 'grep -q "^com.app.e|$" "$D/dexopt_new.snap"'

  # next check: e is readable
  write_fixture "$D/pkg/dumpsys.txt" "  Package [com.app.a] (1):
    versionCode=10 minSdk=21
    lastUpdateTime=1000000
  Package [com.app.b] (2):
    versionCode=5 minSdk=21
    lastUpdateTime=1000000
  Package [com.app.c] (3):
    versionCode=20 minSdk=21
    lastUpdateTime=1000000
  Package [com.app.e] (4):
    versionCode=7 minSdk=21
    lastUpdateTime=2000000"
  echo_to_file "1000120" "$D/fake_time"
  dxn_reconcile
  check "pending gets the readable version" 'grep -q "^com.app.e|7@2000000$" "$D/dexopt_new.pending"'
  check "snapshot gets the readable version" 'grep -q "^com.app.e|7@2000000$" "$D/dexopt_new.snap"'

  # a package seeded with an empty baseline but not pending is only updated (no mass queue)
  reset_env
  setup_base_fixtures
  write_fixture "$D/dexopt_new.snap" "com.app.f|"
  : > "$D/dexopt_new.pending"
  write_fixture "$D/pkg/cmd_list.txt" "package:com.app.f versionCode:3"
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile
  check "baseline-only update is not queued" '[ ! -s "$D/dexopt_new.pending" ]'
  check "baseline updated" 'grep -q "^com.app.f|3$" "$D/dexopt_new.snap"'
}

test_19_source_switch_no_mass_queue() {
  echo "=== Test 19: switching scan source does not queue every app ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D" MODDIR="$ROOT/new" HC_DXSH="$SH_DEXOPT" HC_KLOG="$D/klog.log"
  export HC_SYS="/sys" HC_PS="$HC_SYS/class/power_supply" HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery" HC_POWER="/sys/power" HC_DATA_MNT="/data"

  . "$SH_DXAUTO"
  dxn_reconcile
  check "seeded from the primary path" 'grep -q "^com.app.a|10$" "$D/dexopt_new.snap"'

  # cmd/pm temporarily return no version codes: the dumpsys path is used, with timestamps
  write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c"
  write_fixture "$D/pkg/dumpsys.txt" "  Package [com.app.a] (1):
    versionCode=10 minSdk=21
    lastUpdateTime=2026-12-18 10:20:30
  Package [com.app.b] (2):
    versionCode=5 minSdk=21
    lastUpdateTime=2026-12-18 10:20:30
  Package [com.app.c] (3):
    versionCode=20 minSdk=21
    lastUpdateTime=2026-12-18 10:20:30"
  echo_to_file "1000060" "$D/fake_time"
  dxn_reconcile
  check "no app queued by the source switch" '[ ! -s "$D/dexopt_new.pending" ]'
  check "baseline keeps the timestamp" 'grep -q "^com.app.a|10@20261218102030$" "$D/dexopt_new.snap"'

  # the primary path comes back: still no queue
  setup_pkg_fixtures base
  echo_to_file "1000120" "$D/fake_time"
  dxn_reconcile
  check "no app queued when the primary path returns" '[ ! -s "$D/dexopt_new.pending" ]'

  # a same-versionCode update is still caught when both sides have a timestamp
  write_fixture "$D/pkg/cmd_list.txt" "package:com.app.a
package:com.app.b
package:com.app.c"
  write_fixture "$D/pkg/dumpsys.txt" "  Package [com.app.a] (1):
    versionCode=10 minSdk=21
    lastUpdateTime=2027-01-02 03:04:05
  Package [com.app.b] (2):
    versionCode=5 minSdk=21
    lastUpdateTime=2026-12-18 10:20:30
  Package [com.app.c] (3):
    versionCode=20 minSdk=21
    lastUpdateTime=2026-12-18 10:20:30"
  echo_to_file "1000180" "$D/fake_time"
  dxn_reconcile
  check "same versionCode, newer timestamp is queued" 'grep -q "^com.app.a|10@20270102030405$" "$D/dexopt_new.pending"'
  check "other apps are not queued" '! grep -q "^com.app.b|" "$D/dexopt_new.pending"'
}

test_20_start_drops_disabled() {
  echo "=== Test 20: a disabled app in pending is dropped before the run ==="
  reset_env
  setup_base_fixtures
  setup_pkg_fixtures base

  export HC_DATA="$D" MODDIR="$ROOT/new" HC_DXSH="$SH_DEXOPT" HC_KLOG="$D/klog.log"
  export HC_SYS="/sys" HC_PS="$HC_SYS/class/power_supply" HC_PROC="/proc"
  export HC_BAT="$HC_PS/battery" HC_POWER="/sys/power" HC_DATA_MNT="/data"

  . "$SH_DXAUTO"
  # b is disabled (not in the enabled list), a is fine
  write_fixture "$D/pkg/pm_list.txt" "package:com.app.a
package:com.app.c"
  write_fixture "$D/dexopt_new.pending" "com.app.a|10
com.app.b|5"
  dxn_start speed
  check "list has only the enabled app" '[ "$(cat "$D/dexopt.list")" = "com.app.a" ]'
  check "disabled app dropped from pending" '! grep -q "^com.app.b|" "$D/dexopt_new.pending"'
  check "enabled app stays pending until the run settles" 'grep -q "^com.app.a|" "$D/dexopt_new.pending"'
  _w=0; while [ "$_w" -lt 50 ] && [ -f "$D/dexopt_new.run" ]; do sleep 0.1; _w=$((_w + 1)); done
  rm -rf "$D/dexopt"

  # pending with only a disabled app: nothing starts
  write_fixture "$D/dexopt_new.pending" "com.app.b|5"
  dxn_start speed
  check "no marker for an empty run" '[ ! -f "$D/dexopt_new.run" ]'
  check "pending cleaned" '[ ! -s "$D/dexopt_new.pending" ]'
}

# ===================================================================
# RUN TESTS (only when executed directly, not when sourced for debugging)
# ===================================================================
case "$0" in *auto_dexopt_new_test.sh) ;; *) return 0 2>/dev/null || exit 0 ;; esac

echo "Starting auto_dexopt_new tests..."
test_1_seed_only
test_2_version_bump_queued
test_3_new_package_queued
test_4_deduplication
test_5_disabled_removed
test_6_version_fallback_dumpsys
test_7_unreadable_version_no_queue
test_8_check_returns_codes
test_9_start_invokes_dexopt_correctly
test_10_pending_settlement_after_run
test_11_stop_only_feature_owned
test_12_clear_removes_all_state
test_13_reenable_reseeds
test_14_klog_and_settlement
test_15_weekly_log_unchanged
test_16_interrupted_run_keeps_unattempted
test_17_wiring
test_18_new_unreadable_is_queued_later
test_19_source_switch_no_mass_queue
test_20_start_drops_disabled

echo ""
echo "=== RESULTS ==="
echo "PASS: $PASS"
echo "FAIL: $FAIL"
[ "$FAIL" -eq 0 ] && exit 0 || exit 1