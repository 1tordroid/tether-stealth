#!/system/bin/sh
# shellcheck shell=sh
# Tether Stealth error codes (TS1xx install, TS2xx runtime).
# shellcheck disable=SC2034

TS_HINT_TS101="Flash this zip from KernelSU / Magisk / APatch Modules, not recovery."
TS_HINT_TS102="Open an official KernelSU / KSU-Next / SukiSU / APatch / Magisk and use Install."
TS_HINT_TS105="Use an official manager: KernelSU, KernelSU-Next, SukiSU Ultra/Nova, APatch, Magisk or Magisk Alpha."
TS_HINT_TS106="Install the root manager permanently (patched boot/init_boot), reboot, then flash again."
TS_HINT_TS107="Update the root manager (app + daemon/kernel) to the minimum version, reboot, then flash again."
TS_HINT_TS108="This module targets Android API 31–37. Force only if you accept UNSTABLE."
TS_HINT_TS110="Need arm64 (aarch64). This zip will not run on other ABIs."
TS_HINT_TS111="No iptables TTL/HL targets and no nftables. Kernel cannot rewrite TTL/HL."
TS_HINT_TS112="Device looks different from the reference OnePlus 12 (waffle). Force only if you accept UNSTABLE."
TS_HINT_TS120="Missing module files in the zip. Re-download the official package."

TS_DATADIR="${TS_DATADIR:-/data/adb/tether_stealth}"
TS_LOGDIR="${TS_LOGDIR:-$TS_DATADIR}"

ts_say() {
  if type ui_print >/dev/null 2>&1; then
    ui_print "$1"
  else
    echo "$1"
  fi
}

ts_error_abort() {
  _code="$1"
  _msg="$2"
  _hint="${3:-}"
  ts_say " "
  ts_say "! ERROR $_code: $_msg"
  [ -n "$_hint" ] && ts_say "! Hint: $_hint"
  ts_say "! Aborting. Nothing was changed beyond this point."
  exit 1
}
