#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yudharn
# HyperCool - Battery Saver asked for by several features (sourced by bat_watch.sh, heat_watch.sh,
# functions.sh, restore.sh and uninstall.sh). Owners: night (night saver), low (low-battery mode),
# heat (Heat guard: hot with the screen off).
#   saver_want <owner> 1|0   ask for / drop Battery Saver     saver_sync   apply what the owners want
# HyperCool turns Battery Saver on only when it was off and only on battery (Android turns it off on the
# charger anyway), and turns it off again only if it turned it on (saver.own) and it is still on.
# You switching it off while an owner wants it is respected (saver.useroff) until no owner wants it.
SVD=${HC_DATA:-/data/adb/hypercool}

saver_is_on() { [ "$(settings get global low_power </dev/null 2>/dev/null)" = 1 ]; }
saver_set() {
  cmd power set-mode "$1" </dev/null >/dev/null 2>&1 || settings put global low_power "$1" </dev/null >/dev/null 2>&1
  if [ "$1" = 1 ]; then saver_is_on; else ! saver_is_on; fi
}
saver_plugged() {
  case "$(cat "${HC_SYS:-/sys}/class/power_supply/battery/status" 2>/dev/null)" in Charging|Full) return 0 ;; esac
  for _so in "${HC_SYS:-/sys}"/class/power_supply/*/online; do
    case "$_so" in */battery/online) continue ;; esac
    [ "$(cat "$_so" 2>/dev/null)" = 1 ] && return 0
  done
  return 1
}
saver_want() { if [ "$2" = 1 ]; then [ -e "$SVD/saver.want.$1" ] || : > "$SVD/saver.want.$1"; else rm -f "$SVD/saver.want.$1"; fi; }
saver_wanted() { ls "$SVD"/saver.want.* >/dev/null 2>&1; }
# 0 = on now because of HyperCool, 1 = not on / not ours
saver_ours() { [ -f "$SVD/saver.own" ]; }
saver_sync() {
  if saver_wanted; then
    if saver_ours; then
      # still wanted, but you turned it off yourself (or the charger did): do not fight it
      saver_is_on || { rm -f "$SVD/saver.own"; saver_plugged || : > "$SVD/saver.useroff"; }
      return 0
    fi
    [ -f "$SVD/saver.useroff" ] && return 0
    saver_is_on && return 0
    saver_plugged && return 0
    saver_set 1 && : > "$SVD/saver.own"
  else
    rm -f "$SVD/saver.useroff"
    if saver_ours; then
      saver_is_on && saver_set 0
      rm -f "$SVD/saver.own"
    fi
  fi
  return 0
}
# all owners gone (boot, Revert, uninstall): off again if HyperCool turned it on
saver_reset() { rm -f "$SVD"/saver.want.* "$SVD/saver.useroff"; saver_sync; }

# ---------------------------------------------------------------- low-battery mode: what it changes
# low.save: ds|<Data Saver before: false>   dsa|<uid allowed by HyperCool>   b|<pkg>|<bucket before>
LOWSAVE=$SVD/low.save
# Data Saver allow list: "whitelist" on most Android versions, "allowlist" on newer ones
np_allow() {
  for _na in whitelist allowlist; do
    cmd netpolicy list "restrict-background-$_na" </dev/null 2>&1 | grep -qiE 'unknown|error|usage' && continue
    echo "$_na"; return 0
  done
  return 1
}
# Data Saver on; Play services, the protected and the default apps keep mobile data in the background
low_ds_on() {
  grep -q '^ds|' "$LOWSAVE" 2>/dev/null && return 0
  cmd netpolicy get restrict-background </dev/null 2>/dev/null | grep -qi enabled && return 0
  _na=$(np_allow) || _na=""
  echo "ds|false" >> "$LOWSAVE"
  if [ -n "$_na" ]; then
    _nal=" $(cmd netpolicy list "restrict-background-$_na" </dev/null 2>/dev/null | tr -c '0-9\n' ' ' | tr '\n' ' ') "
    _npk=$(cmd package list packages -U </dev/null 2>/dev/null | tr -d '\r')
    for _np in $( { echo com.google.android.gms; echo com.google.android.gsf; cat "$SVD/protected.list" 2>/dev/null; } | sort -u); do
      _nu=$(printf '%s\n' "$_npk" | sed -n "s/^package:$_np uid:\([0-9]*\).*/\1/p" | head -n 1)
      [ -n "$_nu" ] || continue
      case "$_nal" in *" $_nu "*) continue ;; esac
      cmd netpolicy add "restrict-background-$_na" "$_nu" </dev/null >/dev/null 2>&1 && { echo "dsa|$_nu" >> "$LOWSAVE"; _nal="$_nal$_nu "; }
    done
  fi
  cmd netpolicy set restrict-background true </dev/null >/dev/null 2>&1
}
low_ds_off() {
  grep -q '^ds|' "$LOWSAVE" 2>/dev/null || return 0
  cmd netpolicy set restrict-background false </dev/null >/dev/null 2>&1
  _na=$(np_allow) || _na=""
  if [ -n "$_na" ]; then
    for _nu in $(sed -n 's/^dsa|//p' "$LOWSAVE"); do
      cmd netpolicy remove "restrict-background-$_na" "$_nu" </dev/null >/dev/null 2>&1
    done
  fi
  cmd netpolicy get restrict-background </dev/null 2>/dev/null | grep -qi enabled && return 1
  sed -i '/^ds|/d; /^dsa|/d' "$LOWSAVE" 2>/dev/null
}
# user apps in use lately (active / working set / frequent) that are not on screen go to the rare bucket
low_bk_on() {
  grep -q '^b|' "$LOWSAVE" 2>/dev/null && return 0
  _sv3=" $(pm list packages -3 </dev/null 2>/dev/null | sed -n 's/^package://p' | tr '\n' ' ') "
  _svtop=" $(for _svp in $(cat /dev/cpuset/top-app/cgroup.procs 2>/dev/null); do tr '\0' '\n' < "/proc/$_svp/cmdline" 2>/dev/null | head -n 1; done | sed 's/:.*//' | tr '\n' ' ') "
  for _svl in $(am get-standby-bucket </dev/null 2>/dev/null | tr -d ' \r'); do
    _svp=${_svl%%:*}; _svb=${_svl##*:}
    case "$_svb" in 10|20|30) ;; *) continue ;; esac
    case "$_sv3" in *" $_svp "*) ;; *) continue ;; esac
    case "$_svtop" in *" $_svp "*) continue ;; esac
    grep -qxF "$_svp" "$SVD/protected.list" 2>/dev/null && continue
    echo "b|$_svp|$_svb" >> "$LOWSAVE"
    am set-standby-bucket "$_svp" rare </dev/null >/dev/null 2>&1 || sed -i "/^b|$_svp|/d" "$LOWSAVE"
  done
}
# back only for apps still in rare (an app you opened was raised by Android already)
low_bk_off() {
  grep -q '^b|' "$LOWSAVE" 2>/dev/null || return 0
  _svk=""
  while IFS='|' read -r _svt _svp _svb <&3; do
    [ "$_svt" = b ] || continue
    case "$(am get-standby-bucket "$_svp" </dev/null 2>/dev/null | tr -dc '0-9')" in
      40) am set-standby-bucket "$_svp" "$_svb" </dev/null >/dev/null 2>&1 || _svk="$_svk$_svt|$_svp|$_svb
" ;;
    esac
  done 3< "$LOWSAVE"
  sed -i '/^b|/d' "$LOWSAVE" 2>/dev/null
  [ -n "$_svk" ] && printf '%s' "$_svk" >> "$LOWSAVE"
  [ -z "$_svk" ]
}
# everything the low-battery mode changed (leaving it, boot, Revert, uninstall)
low_release() {
  [ -s "$LOWSAVE" ] || { rm -f "$LOWSAVE"; return 0; }
  _svr=0
  low_ds_off || _svr=1
  low_bk_off || _svr=1
  [ -s "$LOWSAVE" ] || rm -f "$LOWSAVE"
  return $_svr
}
