#!/system/bin/sh
# HyperOS-FCM options.
# Usage: opts.sh list | set <night|aurogon|conn|bgops> <on|off> | watch <30|60|120> | lang [auto|zh-CN|en|ja]
# Turning night or aurogon off also removes what this module wrote
# (only the GMS entry it added / only its own Aurogon section).

export MODDIR="${MODDIR:-$(cd "$(dirname "$0")/.." && pwd)}"
. "$MODDIR/lib/core.sh" || exit 1
mkdir -p "$CONFIG_DIR" "$STATE_DIR" 2>/dev/null

_show() { c_opt "$1" && echo "$1=on" || echo "$1=off"; }

case "${1:-list}" in
    list)
        for o in night aurogon conn bgops; do _show "$o"; done
        echo "watch=$(c_watch_interval)"
        echo "lang=$(c_lang_setting)"
        ;;
    set)
        case "${2:-}" in night|aurogon|conn|bgops) ;; *) echo "unknown option: ${2:-}"; exit 1 ;; esac
        case "${3:-}" in on|off) ;; *) echo "value must be on or off"; exit 1 ;; esac
        echo "$3" > "$CONFIG_DIR/opt_$2"
        if [ "$3" = "off" ]; then
            c_identity_guard >/dev/null 2>&1 && case "$2" in
                night)   c_game_cleanup && echo "game allowlist: module-added GMS removed (others kept)" ;;
                aurogon) c_aurogon_remove && echo "Aurogon: module rule removed (others kept)" ;;
            esac
        fi
        _show "$2"
        say opts_applied_next
        ;;
    watch)
        case "${2:-}" in 30|60|120) echo "$2" > "$CONFIG_DIR/watch_interval"; say opts_watch_set "$2" ;;
            *) echo "watch must be 30, 60 or 120"; exit 1 ;; esac
        ;;
    lang)
        case "${2:-}" in
            "") echo "$(c_lang_setting)" ;;
            auto|zh-CN|en|ja)
                echo "$2" > "$CONFIG_DIR/locale"
                c_reload_lang
                say opts_lang_set "$2"
                ;;
            *) echo "lang must be auto, zh-CN, en or ja"; exit 1 ;;
        esac
        ;;
    *) echo "usage: opts.sh list | set <night|aurogon|conn|bgops> <on|off> | watch <30|60|120> | lang [auto|zh-CN|en|ja]"; exit 1 ;;
esac
