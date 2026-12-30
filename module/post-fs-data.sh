#!/system/bin/sh
# shellcheck shell=sh
# Anti-bootloop guard (threshold 1). MUST stay fast: no sleep, no network,
# no device/model re-check (OP12 DerpFest reports OP595DL1; OP15 must not
# be disabled here). Never abort boot — only touch $MODDIR/disable for the
# *next* manager mount cycle / skip our own late work via disable file.

MODDIR="${0%/*}"
COUNTER="$MODDIR/boot_counter"
HEALTHY="$MODDIR/healthy"
LOG="$MODDIR/bootloop-guard.log"
DATADIR="/data/adb/tether_stealth"

# If already disabled (manager may still mount us this boot), do nothing.
if [ -f "$MODDIR/disable" ] || [ -f "$DATADIR/disable" ]; then
  echo "post-fs-data: disable present — skip" >> "$LOG" 2>/dev/null
  exit 0
fi

n=0
if [ -f "$COUNTER" ]; then
  n=$(cat "$COUNTER" 2>/dev/null)
fi
case "$n" in
  ''|*[!0-9]*) n=0 ;;
esac

# Threshold 1: previous boot started (counter >= 1) but never wrote healthy.
# That means the first failed boot → disable ourselves for this/next cycle.
if [ "$n" -ge 1 ] && [ ! -f "$HEALTHY" ]; then
  touch "$MODDIR/disable" 2>/dev/null
  {
    echo "boot_counter=$n: previous boot never reached healthy mark."
    echo "Touched disable after FIRST failed boot (threshold 1)."
    echo "Re-enable: Action → reenable, or remove disable + reflash."
  } >> "$LOG" 2>/dev/null
  # Mark reason for status/action/module.prop (service may not run)
  mkdir -p "$DATADIR" 2>/dev/null
  echo "auto_disabled_failed_boot" > "$DATADIR/disabled.reason" 2>/dev/null
  # Best-effort debug bundle (may run before boot_completed; uses rolling buffer)
  # In the background once the phone is up: before that there is no notification service,
  # and collecting logs here would hold up the boot.
  (
    i=0
    while [ "$i" -lt 150 ] && [ "$(getprop sys.boot_completed 2>/dev/null)" != 1 ]; do sleep 2; i=$((i + 1)); done
    [ "$i" -lt 150 ] && sleep 20 && sh "$MODDIR/scripts/debug.sh" fail "auto_disabled_failed_boot"
    sh "$MODDIR/scripts/cleanup.sh" settings
  ) </dev/null >/dev/null 2>&1 &
  # Best-effort: update description even early (may be remounted)
  if [ -f "$MODDIR/module.prop" ]; then
    _d="DISABLED after failed boot — Action: reenable, or reflash. Tordroid"
    awk -v d="$_d" '/^description=/ { print "description=" d; next } { print }' \
      "$MODDIR/module.prop" > "$MODDIR/module.prop.tmp" 2>/dev/null \
      && mv "$MODDIR/module.prop.tmp" "$MODDIR/module.prop"
  fi
  exit 0
fi

# New boot attempt: clear healthy so this boot must prove itself; bump counter.
rm -f "$HEALTHY" 2>/dev/null
n=$((n + 1))
echo "$n" > "$COUNTER" 2>/dev/null
echo "post-fs-data: boot attempt counter=$n (healthy cleared)" >> "$LOG" 2>/dev/null

exit 0
