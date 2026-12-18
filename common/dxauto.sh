#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# HyperCool - automatic app optimization (dex2oat), sourced by soff_watch.sh and uninstall.sh
# Same job as the WebUI "Optimize apps" card, started by the screen-off keeper: mode of your choice (speed-profile by default), all apps,
# 1 app at a time, NO force recompile (apps that are already optimized are skipped by Android).
# Starts only when: screen off 10 min (keeper), last complete run at least 7 days ago, at most one try per 20 h,
# no other optimization running, no F2FS GC running, battery under 40 C, charging or battery at least 40%.
# Stops (common/dexopt.sh finishes the apps now compiling) when the screen turns on, at 45 C (dexopt.sh), under 15%
# battery or when storage is under 1 GB. Result as a notification (config x_dexopt_notify).
# dxa_check : 0 = start now, 1 = nothing to do this screen-off period, 2 = battery low / too warm / GC running, retry later
# dxa_start [mode] : start the run (background); mode speed-profile (default), speed or everything
# dxa_stop [reason] : ask the run this keeper started to stop (a manual run from the WebUI is never touched)
# dxn_scan : print package|signature for all enabled packages; signature is versionCode or versionCode@lastUpdateTime
# dxn_reconcile : seed or merge scan with snapshot/pending; returns 0 on success, 1 on unreadable scan
# dxn_check : 0 = start now (pending non-empty, no other optimizer active, guards pass),
#             1 = nothing to do / another optimizer active (skip this screen-off, no retry),
#             2 = F2FS GC active, battery temp >= 40C or battery under 40% without charger (retry)
# dxn_start <mode> : write pending to dexopt.list, launch dexopt.sh with HC_DEXOPT_NEW=1
# dxn_stop [reason] : stop only feature-owned run (marker matches dexopt pid)
# dxn_clear [reason] : stop feature-owned run, remove snap/pending/run/temp files
DXA=${HC_DATA:-/data/adb/hypercool}
HC_SYS=${HC_SYS:-/sys}
HC_PS=${HC_PS:-$HC_SYS/class/power_supply}
HC_PROC=${HC_PROC:-/proc}
DXD=$DXA/dexopt
DXMETA=$DXA/dexopt_auto.meta
DXMARK=$DXA/dexopt_auto.run
DXSH=${HC_DXSH:-${MODDIR:-/data/adb/modules/hypercool}/common/dexopt.sh}
DXGAP=${HC_DXGAP:-604800}
DXTRYGAP=${HC_DXTRYGAP:-72000}
DXHOT=${HC_DXHOT:-400}
DXMINBAT=${HC_DXMINBAT:-40}

# new optimizer state files
DXNSNAP=$DXA/dexopt_new.snap
DXNPEND=$DXA/dexopt_new.pending
DXNRUN=$DXA/dexopt_new.run

dm_get() { sed -n "s/^$1=//p" "$DXMETA" 2>/dev/null | tail -n 1 | tr -d '\r'; }
dm_set() { { grep -v "^$1=" "$DXMETA" 2>/dev/null; echo "$1=$2"; } > "$DXMETA.t" && mv "$DXMETA.t" "$DXMETA"; }
dm_num() { _dx=$(dm_get "$1"); case "$_dx" in ''|*[!0-9]*) _dx=0 ;; esac; echo "$_dx"; }

# an optimization (any) is running
dxa_alive() {
  _dxp=$(cat "$DXD/pid" 2>/dev/null)
  case "$_dxp" in ''|*[!0-9]*) return 1 ;; esac
  grep -q dexopt "$HC_PROC/$_dxp/cmdline" 2>/dev/null
}

# art.sh optimizer is running
dxa_art_alive() {
  _dxp=$(cat "$DXA/art/pid" 2>/dev/null)
  case "$_dxp" in ''|*[!0-9]*) return 1 ;; esac
  grep -q art.sh "$HC_PROC/$_dxp/cmdline" 2>/dev/null
}

dxa_chg() {
  case "$(cat "$HC_PS/battery/status" 2>/dev/null)" in Charging|Full) return 0 ;; esac
  for _dxo in usb ac wireless dc; do
    [ "$(cat "$HC_PS/$_dxo/online" 2>/dev/null)" = 1 ] && return 0
  done
  return 1
}
dxa_pw() {
  dxa_chg && return 0
  _dxl=$(cat "$HC_PS/battery/capacity" 2>/dev/null)
  case "$_dxl" in ''|*[!0-9]*) return 1 ;; esac
  [ "$_dxl" -ge "$DXMINBAT" ]
}
# battery temperature in tenths of a degree; unknown = too warm
dxa_temp() {
  _dxt=$(cat "$HC_PS/battery/temp" 2>/dev/null)
  case "$_dxt" in ''|-) echo 999; return ;; esac
  case "${_dxt#-}" in *[!0-9]*) echo 999; return ;; esac
  echo "$_dxt"
}
# a finished run of all apps (any mode but reset) counts as this week's run, also one started by hand
dxa_sync() {
  [ -f "$DXD/state" ] || return 0
  grep -q '^phase=done' "$DXD/state" || return 0
  grep -q '^mode=reset' "$DXD/state" && return 0
  grep -q '^scope=all' "$DXD/state" || return 0
  _dxe=$(sed -n 's/^end=//p' "$DXD/state" | tail -n 1)
  case "$_dxe" in ''|*[!0-9]*) return 0 ;; esac
  [ "$_dxe" -gt "$(dm_num last)" ] && dm_set last "$_dxe"
  return 0
}

dxa_check() {
  [ -f "$DXSH" ] || return 1
  dxa_sync
  dxa_alive && return 1
  _dxn=$(date +%s)
  _dxk=$(dm_num last); [ "$_dxk" -gt "$_dxn" ] && _dxk=0
  [ $((_dxn - _dxk)) -ge "$DXGAP" ] || return 1
  _dxk=$(dm_num try); [ "$_dxk" -gt "$_dxn" ] && _dxk=0
  [ $((_dxn - _dxk)) -ge "$DXTRYGAP" ] || return 1
  # the F2FS GC job is running: wait for it
  [ -s "$DXA/f2fs_gc.save" ] && return 2
  [ "$(dxa_temp)" -lt "$DXHOT" ] || return 2
  dxa_pw || return 2
  return 0
}

dxa_start() {
  dm_set try "$(date +%s)"
  dm_set runs "$(( $(dm_num runs) + 1 ))"
  case "$1" in speed|everything) _dxmo=$1 ;; *) _dxmo=speed-profile ;; esac
  HC_DXAUTO=1 sh "$DXSH" run "$_dxmo" 1 0 </dev/null >/dev/null 2>&1 &
  echo $! > "$DXMARK"
}

dxa_stop() {
  [ -f "$DXMARK" ] || return 0
  _dxm=$(cat "$DXMARK" 2>/dev/null)
  case "$_dxm" in ''|*[!0-9]*) rm -f "$DXMARK"; return 0 ;; esac
  if grep -q dexopt "$HC_PROC/$_dxm/cmdline" 2>/dev/null && [ "$(cat "$DXD/pid" 2>/dev/null)" = "$_dxm" ]; then
    [ -e "$DXD/reason" ] || echo "${1:-screen}" > "$DXD/reason"
    sh "$DXSH" stop </dev/null >/dev/null 2>&1
  else
    rm -f "$DXMARK"
  fi
  return 0
}

# ===================================================================
# New/updated apps optimizer
# ===================================================================

# Scan all enabled packages, output package|signature
# signature: versionCode (preferred), or versionCode@lastUpdateTime (fallback), or empty
dxn_scan() {
  # Both the Android list output ("package:<name> versionCode:<n>") and older shapes
  # ("package:<name>|versionCode=<n>") are normalized to <name>|<n>.
  _out=$(cmd package list packages -e --show-versioncode 2>/dev/null | tr -d '\r')
  _norm=$(printf '%s\n' "$_out" | sed -n 's/^package:\([A-Za-z0-9._]*\).*versionCode[:=]\([0-9][0-9]*\).*/\1|\2/p')
  if [ -z "$_norm" ]; then
    _out=$(pm list packages -e --show-versioncode 2>/dev/null | tr -d '\r')
    _norm=$(printf '%s\n' "$_out" | sed -n 's/^package:\([A-Za-z0-9._]*\).*versionCode[:=]\([0-9][0-9]*\).*/\1|\2/p')
  fi
  if [ -n "$_norm" ]; then
    printf '%s\n' "$_norm"
    return 0
  fi
  # Fallback: dumpsys package packages (lines look like "  Package [name] (hash):")
  _out=$(dumpsys package packages 2>/dev/null | tr -d '\r')
  if [ -n "$_out" ]; then
    printf '%s\n' "$_out" | awk '
      function emit() {
        if (pkg != "") {
          if (vc != "") { if (lu != "") print pkg "|" vc "@" lu; else print pkg "|" vc }
          else print pkg "|"
        }
      }
      /^[[:space:]]*Package \[/ {
        emit()
        pkg = $0
        sub(/^[[:space:]]*Package \[/, "", pkg)
        sub(/\].*/, "", pkg)
        vc = ""; lu = ""; next
      }
      /versionCode=/ { vc = $0; sub(/.*versionCode=/, "", vc); sub(/[^0-9].*/, "", vc); next }
      # dumpsys prints a date ("2026-12-18 10:20:30") or an epoch: keep every digit
      /lastUpdateTime=/ { lu = $0; sub(/.*lastUpdateTime=/, "", lu); gsub(/[^0-9]/, "", lu); next }
      END { emit() }
    '
    return 0
  fi
  # No package info readable
  return 1
}

# Seed on first call (snap absent), otherwise reconcile.
# Rules: a new package or a changed signature is queued; a baseline that was unreadable
# (empty) and is readable now is only updated; an unreadable signature now keeps the old
# baseline; unchanged but pending stays pending; packages gone from the scan are dropped
# from both files; an unreadable scan changes nothing.
dxn_reconcile() {
  _scan=$DXA/.dxn_scan
  _ns=$DXA/.dxn_snap
  _np=$DXA/.dxn_pend
  mkdir -p "$DXA" || return 1
  dxn_scan 2>/dev/null | sort -t'|' -k1,1 -u > "$_scan" || { rm -f "$_scan"; return 1; }
  [ -s "$_scan" ] || { rm -f "$_scan"; return 1; }

  # First enable: snapshot absent -> seed, nothing is queued
  if [ ! -f "$DXNSNAP" ]; then
    mv -f "$_scan" "$DXNSNAP"
    : > "$DXNPEND"
    return 0
  fi

  : > "$_ns"
  : > "$_np"
  # shellcheck disable=SC2016
  awk -F'|' -v so="$_ns" -v po="$_np" '
    # the scan path can change between checks (cmd list vs dumpsys): only the
    # versionCode identifies an app across sources, the timestamp exists on dumpsys
    function vc(x) { sub(/@.*/, "", x); return x }
    function ts(x) { return (x ~ /@/) ? substr(x, index(x, "@") + 1) : "" }
    function changed(o, s) {
      if (vc(o) != vc(s)) return 1
      if (ts(o) != "" && ts(s) != "" && ts(o) != ts(s)) return 1
      return 0
    }
    FILENAME == ARGV[1] { scan[$1] = $2; order[++n] = $1; next }
    FILENAME == ARGV[2] { snap[$1] = $2; next }
    FILENAME == ARGV[3] { pend[$1] = $2; next }
    END {
      for (i = 1; i <= n; i++) {
        p = order[i]; s = scan[p]
        if (p in snap) {
          o = snap[p]
          out = s
          if (s == "") {
            # version unreadable now: keep the old baseline, keep a pending entry
            out = o
            if (p in pend) print p "|" pend[p] > po
          } else if (o == "") {
            # was unreadable, readable now: baseline update only, unless it is
            # already waiting (a new app queued before its version could be read)
            if (p in pend) print p "|" s > po
          } else if (changed(o, s)) {
            # installed or updated: queue (replaces an older pending entry)
            print p "|" s > po
          } else {
            # not changed: keep a timestamped baseline when the new source has none,
            # so a later same-versionCode update is still caught
            if (ts(o) != "" && ts(s) == "") out = o
            if (p in pend) print p "|" pend[p] > po
          }
          print p "|" out > so
        } else {
          # new package: queue it even when the version cannot be read yet
          # (the list only needs the name; a later check fills the version in)
          print p "|" s > so
          print p "|" s > po
        }
      }
    }
  ' "$_scan" "$DXNSNAP" "$DXNPEND"

  mv -f "$_ns" "$DXNSNAP"
  mv -f "$_np" "$DXNPEND"
  rm -f "$_scan"
  return 0
}

# Check if new optimizer should run now
# Returns: 0 = start, 1 = nothing/skip (another optimizer active), 2 = retry (guards/F2FS GC)
dxn_check() {
  [ -f "$DXSH" ] || return 1

  # Another optimizer active? Skip this screen-off without consuming retry budget
  dxa_alive && return 1
  dxa_art_alive && return 1

  # Reconcile first (after active check)
  dxn_reconcile || return 1

  # Nothing pending?
  [ -s "$DXNPEND" ] || return 1

  # Guards (same as weekly but no weekly gap/try gap)
  # F2FS GC running
  [ -s "$DXA/f2fs_gc.save" ] && return 2
  # Battery temp >= 40C
  [ "$(dxa_temp)" -lt "$DXHOT" ] || return 2
  # Battery under 40% without charger
  dxa_pw || return 2

  return 0
}

# Start new optimizer run with given mode
dxn_start() {
  _mode=$1
  case "$_mode" in speed-profile|speed|everything) ;; *) _mode=speed ;; esac
  mkdir -p "$DXD"

  # pending may still name an app that was disabled or removed since (the dumpsys
  # fallback also lists disabled ones): keep only currently enabled packages, so a
  # stale entry cannot start an empty run at every screen-off
  cmd package list packages -e 2>/dev/null | sed 's/^package://' | tr -d '\r' | grep -E '^[A-Za-z0-9._]+$' | sort -u > "$DXA/.dxn_en"
  if [ -s "$DXA/.dxn_en" ]; then
    awk -F'|' 'NR == FNR { en[$1] = 1; next } ($1 in en)' "$DXA/.dxn_en" "$DXNPEND" > "$DXA/.dxn_pend2" && mv -f "$DXA/.dxn_pend2" "$DXNPEND"
  fi
  rm -f "$DXA/.dxn_en"
  [ -s "$DXNPEND" ] || return 1

  # Write pending package names to dexopt.list (one per line)
  awk -F'|' '{print $1}' "$DXNPEND" > "$DXD/list.tmp" && mv -f "$DXD/list.tmp" "$HC_DATA/dexopt.list"

  # Launch dexopt.sh with HC_DEXOPT_NEW=1; the child writes its own pid (it keeps it through exec)
  HC_DXAUTO=1 HC_DEXOPT_NEW=1 HC_DATA="$DXA" \
  sh -c 'echo $$ > "$1"; shift; exec sh "$@"' sh "$DXNRUN" "$DXSH" run "$_mode" 1 0 list </dev/null >/dev/null 2>&1 &
}

# Stop only feature-owned run
dxn_stop() {
  [ -f "$DXNRUN" ] || return 0
  _dxm=$(cat "$DXNRUN" 2>/dev/null)
  case "$_dxm" in ''|*[!0-9]*) rm -f "$DXNRUN"; return 0 ;; esac
  if grep -q dexopt "$HC_PROC/$_dxm/cmdline" 2>/dev/null && [ "$(cat "$DXD/pid" 2>/dev/null)" = "$_dxm" ]; then
    [ -e "$DXD/reason" ] || echo "${1:-screen}" > "$DXD/reason"
    sh "$DXSH" stop </dev/null >/dev/null 2>&1
  else
    rm -f "$DXNRUN"
  fi
  return 0
}

# Clear all feature state
dxn_clear() {
  dxn_stop "${1:-off}"
  rm -f "$DXNRUN" "$DXNSNAP" "$DXNPEND" "$DXA"/.dxn_* 2>/dev/null
  return 0
}