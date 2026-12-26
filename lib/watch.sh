#!/system/bin/sh
# HyperOS-FCM watch: short-lived interactive monitoring loop.
# Usage: watch.sh [seconds] [interval] [heartbeat_every_rounds]
# Defaults: 90 15 4. This command is separate from service.sh's patrol loop.

export MODDIR="${MODDIR:-$(cd "$(dirname "$0")/.." && pwd)}"
. "$MODDIR/lib/core.sh" || exit 1

c_identity_guard || exit 1
_total="${1:-90}"; _interval="${2:-15}"; _hb_every="${3:-4}"
_round=0; _elapsed=0

say watch_start "$_total" "$_interval" "$_hb_every"
while [ "$_elapsed" -le "$_total" ]; do
    _round=$((_round + 1))
    for pkg in $(c_load_targets); do
        if c_pkg_installed "$pkg" && c_pkg_stopped "$pkg"; then
            say watch_stopped "$(date '+%T')" "$pkg"
            c_unstop "$pkg" >/dev/null 2>&1
        fi
    done
    if [ $((_round % _hb_every)) -eq 0 ]; then
        c_heartbeat_3 >/dev/null 2>&1 || true
        say watch_hb "$(date '+%T')" "$_HB_RC1" "$_HB_RC2" "$_HB_RC3" "$_HB_CONN"
    fi
    [ "$_elapsed" -ge "$_total" ] && break
    sleep "$_interval"
    _elapsed=$((_elapsed + _interval))
done
say watch_done "$_round"
