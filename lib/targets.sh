#!/system/bin/sh
# HyperOS-FCM targets: manage the guardian target list.
# Usage: targets.sh list|add <pkg>|remove <pkg>|reset
# GMS is always guarded and is not stored in the file.

export MODDIR="${MODDIR:-$(cd "$(dirname "$0")/.." && pwd)}"
. "$MODDIR/lib/core.sh" || exit 1

mkdir -p "$CONFIG_DIR" || exit 1
[ -f "$TARGETS_FILE" ] || : > "$TARGETS_FILE" || exit 1

case "${1:-list}" in
    list)
        c_load_targets
        ;;
    add)
        [ -n "${2:-}" ] || { echo "usage: targets.sh add <pkg>"; exit 1; }
        if [ "$2" = "$GMS" ]; then
            say targets_gms_always "$GMS"
            exit 0
        fi
        if grep -Fqx -e "$2" "$TARGETS_FILE"; then
            say targets_registered "$2"
        else
            echo "$2" >> "$TARGETS_FILE" || exit 1
            say targets_added "$2"
        fi
        ;;
    remove)
        [ -n "${2:-}" ] || { echo "usage: targets.sh remove <pkg>"; exit 1; }
        if [ "$2" = "$GMS" ]; then
            say targets_gms_locked "$GMS"
            exit 1
        fi
        _tmp="$TARGETS_FILE.$$.tmp"
        grep -Fvx -e "$2" "$TARGETS_FILE" > "$_tmp" 2>/dev/null
        _rc=$?
        if [ "$_rc" -gt 1 ]; then
            rm -f "$_tmp"
            { t targets_read_fail; printf '\n'; } >&2
            exit 1
        fi
        mv "$_tmp" "$TARGETS_FILE" || { rm -f "$_tmp"; exit 1; }
        say targets_removed "$2"
        ;;
    reset)
        : > "$TARGETS_FILE" || exit 1
        say targets_reset
        ;;
    *)
        echo "usage: targets.sh list|add <pkg>|remove <pkg>|reset"
        exit 1
        ;;
esac
