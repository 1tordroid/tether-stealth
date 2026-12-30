#!/system/bin/sh
# shellcheck shell=sh
# usage: update.sh <sha256>: installs the zip the app downloaded through the root manager. Started by "tsctl update".

TS_MODDIR="${TS_MODDIR:-${MODDIR:-$(CDPATH='' cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)}}"
# shellcheck source=/dev/null
. "${TS_MODDIR}/lib/common.sh"
ts_load_config
ts_lock update  # also after "Restore normal hotspot", where ts_lock_start would give up

# The installer replaces the app, and Android then kills everything in the app's process group.
# Without leaving that group first, the module would stay half installed.
for _cg in /sys/fs/cgroup /acct; do
  [ -w "$_cg/cgroup.procs" ] && echo $$ > "$_cg/cgroup.procs" 2>/dev/null
done

UP_ADB="${TS_RM_ADB:-/data/adb}"
UP_ZIP="$TS_DATADIR/update.zip"
UP_SRC="${TS_APP_CACHE:-/data/user/0/$TS_APP/cache}/update.zip"
# Checked again on the copy that only root can write
cp "$UP_SRC" "$UP_ZIP" && [ -n "${1:-}" ] && [ "$(sha256sum "$UP_ZIP" | cut -d' ' -f1)" = "$1" ] \
  || { rm -f "$UP_ZIP"; echo "update file missing or changed"; exit 1; }
rm -f "$UP_SRC"
touch "$TS_RUNDIR/updating"
if [ -d "$UP_ADB/ksu" ] && [ -x "$UP_ADB/ksud" ]; then "$UP_ADB/ksud" module install "$UP_ZIP"
elif [ -d "$UP_ADB/ap" ] && [ -x "$UP_ADB/apd" ]; then "$UP_ADB/apd" module install "$UP_ZIP"
elif command -v magisk >/dev/null 2>&1; then magisk --install-module "$UP_ZIP"
else echo "no root manager found"; false; fi
_rc=$?
rm -f "$UP_ZIP" "$TS_RUNDIR/updating"
if [ "$_rc" = 0 ] && [ -n "$(ts_update_ready)" ]; then
  ts_log "update: $(ts_update_ready) installed, waits for a restart"
else
  ts_log "update: failed ($_rc)"; [ "$_rc" = 0 ] && _rc=1
  # The root manager would otherwise put a half unpacked module in place at the next start
  rm -rf "$TS_UPDATE_DIR"
fi
sh "$TS_MODDIR/scripts/status.sh" >/dev/null 2>&1
am start -n "$TS_APP/.MainActivity" >/dev/null 2>&1
exit "$_rc"
