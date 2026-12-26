#!/system/bin/sh
# HyperOS-FCM service: initial recovery + bounded periodic patrol.
# A light watch (30/60/120 s, default 60) keeps GMS in MILLET_NO_RESTRICT_APP and
# com.miui.game.allowlist (PowerKeeper rewrites the MILLET list on app
# installs/updates; these repairs only append GMS and keep every other entry).
# The full patrol runs every 15 minutes by default. Per-package repairs are
# limited to 3 intervention rounds per package per boot with a 30-minute
# cooldown. Notification/background app-op checks remain read-only.

export MODDIR="${MODDIR:-$(cd "$(dirname "$0")" && pwd)}"
. "$MODDIR/lib/core.sh" || exit 0
c_identity_guard || exit 0
mkdir -p "$STATE_DIR" 2>/dev/null || exit 0

PID_FILE="$STATE_DIR/service.pid"
LOOP_LOCK="$STATE_DIR/service.lock"
LOG_FILE="$STATE_DIR/service.log"
MAX_PER_BOOT=3
COOLDOWN_SEC=1800

_pid_is_loop() {
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    [ -r "/proc/$1/cmdline" ] || return 1
    _pcl="$(tr '\0' ' ' < "/proc/$1/cmdline" 2>/dev/null)"
    case "$_pcl" in
        *"$MODDIR/service.sh --loop"*) return 0 ;;
        *"service.sh --loop"*)
            [ "$(readlink "/proc/$1/cwd" 2>/dev/null)" = "$MODDIR" ] && return 0
            ;;
    esac
    return 1
}

_loop_pid() {
    _lp=""
    if [ -f "$LOOP_LOCK/pid" ]; then
        _lp="$(cut -d' ' -f1 < "$LOOP_LOCK/pid" 2>/dev/null)"
    fi
    case "$_lp" in ''|*[!0-9]*) _lp="" ;; esac
    if [ -n "$_lp" ] && _pid_is_loop "$_lp"; then echo "$_lp"; return 0; fi
    _lp=""
    if [ -f "$PID_FILE" ]; then
        _lp="$(cat "$PID_FILE" 2>/dev/null)"
    fi
    case "$_lp" in ''|*[!0-9]*) _lp="" ;; esac
    if [ -n "$_lp" ] && _pid_is_loop "$_lp"; then echo "$_lp"; return 0; fi
    return 1
}

_s_log() {
    _sl_line="[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)] $*"
    if c_lock "$LOG_FILE.lock" 5; then
        printf '%s\n' "$_sl_line" >> "$LOG_FILE" 2>/dev/null
        _log_lines="$(wc -l < "$LOG_FILE" 2>/dev/null | tr -d ' ')"
        case "$_log_lines" in
            ''|*[!0-9]*) ;;
            *) if [ "$_log_lines" -gt 300 ]; then
                   tail -n 150 "$LOG_FILE" > "$LOG_FILE.$$.tmp" 2>/dev/null && mv "$LOG_FILE.$$.tmp" "$LOG_FILE" 2>/dev/null || rm -f "$LOG_FILE.$$.tmp" 2>/dev/null
               fi ;;
        esac
        c_unlock "$LOG_FILE.lock"
    fi
}

_reset_ledger_if_new_boot() {
    _bc="$(c_boot_count)"
    if [ ! -f "$STATE_DIR/boot_count" ] || [ "$(cat "$STATE_DIR/boot_count" 2>/dev/null)" != "$_bc" ]; then
        printf '%s' "$_bc" > "$STATE_DIR/boot_count" 2>/dev/null || true
        rm -f "$STATE_DIR"/recovered_* 2>/dev/null
        _s_log "new boot_count=$_bc, patrol ledger reset"
    fi
}

# Ledger stores: intervention_count last_intervention_epoch.
_can_intervene() {
    _lf="$1"
    [ -f "$_lf" ] || return 0
    _cnt=0; _last=0
    read -r _cnt _last < "$_lf" 2>/dev/null || true
    case "$_cnt" in ''|*[!0-9]*) _cnt=0 ;; esac
    case "$_last" in ''|*[!0-9]*) _last=0 ;; esac
    [ "$_cnt" -ge "$MAX_PER_BOOT" ] && return 1
    _now="$(c_epoch)"
    if [ "$_now" -gt 0 ] && [ "$_last" -gt 0 ] && [ $((_now - _last)) -lt "$COOLDOWN_SEC" ]; then
        return 1
    fi
    return 0
}

_mark_intervene() {
    _lf="$1"
    _cnt=0
    if [ -f "$_lf" ]; then
        read -r _cnt _unused < "$_lf" 2>/dev/null || true
        case "$_cnt" in ''|*[!0-9]*) _cnt=0 ;; esac
    fi
    _cnt=$((_cnt + 1))
    printf '%s %s\n' "$_cnt" "$(c_epoch)" > "$_lf" 2>/dev/null || true
}

# Sets _GUARD_FIXED / _GUARD_ACT. Returns 0 when something was repaired.
_millet_guard() {
    _GUARD_FIXED=0; _GUARD_ACT=""
    if ! c_millet_has_gms; then
        if c_millet_add_gms >/dev/null 2>&1; then
            _GUARD_FIXED=$((_GUARD_FIXED + 1)); _GUARD_ACT="millet+gms"
            _s_log "GMS re-added to MILLET_NO_RESTRICT_APP (verified)"
        else
            _s_log "MILLET_NO_RESTRICT_APP repair failed, unverified or skipped (empty read)"
        fi
    fi
    if c_opt night; then
        if ! c_game_has_gms; then
            if c_game_add_gms >/dev/null 2>&1; then
                _GUARD_FIXED=$((_GUARD_FIXED + 1))
                _GUARD_ACT="${_GUARD_ACT:+$_GUARD_ACT+}game+gms"
                c_boot_count > "$STATE_DIR/game_reload_done" 2>/dev/null
                _s_log "GMS re-added to com.miui.game.allowlist (verified)"
            else
                _s_log "com.miui.game.allowlist repair failed or unverified"
            fi
        elif [ "$(cat "$STATE_DIR/game_reload_done" 2>/dev/null)" != "$(c_boot_count)" ]; then
            if c_game_signal_reload >/dev/null 2>&1; then
                _s_log "game allowlist reload signalled"
                c_boot_count > "$STATE_DIR/game_reload_done" 2>/dev/null
            else
                _s_log "game allowlist reload failed (will retry)"
            fi
        fi
    elif [ -f "$GAME_OWNED" ]; then
        if c_game_cleanup >/dev/null 2>&1; then
            _s_log "night protection off: module-added GMS removed from game allowlist"
        else
            _s_log "night protection off: game allowlist cleanup failed (will retry)"
        fi
    fi
    if c_opt aurogon; then
        if [ "$(c_aurogon_state)" = "no" ]; then
            if c_aurogon_apply >/dev/null 2>&1 && [ "$(c_aurogon_state)" = "yes" ]; then
                _GUARD_FIXED=$((_GUARD_FIXED + 1))
                _GUARD_ACT="${_GUARD_ACT:+$_GUARD_ACT+}aurogon"
                _s_log "Aurogon FCM broadcast rule restored (verified)"
            else
                _s_log "Aurogon rule write failed or unverified"
            fi
        fi
    else
        c_aurogon_remove >/dev/null 2>&1
    fi
    [ "$_GUARD_FIXED" -gt 0 ]
}

_patrol_once() {
    _src="${1:-service}"
    if ! c_lock "$STATE_DIR/patrol.lock" 90; then
        _s_log "patrol skipped (another patrol is running)"
        return 0
    fi
    _BUDGET_LEFT=$FIX_BUDGET
    _reset_ledger_if_new_boot
    _fixed=0
    _actions=""
    _append_action() {
        [ -n "$_actions" ] && _actions="$_actions,"
        _actions="$_actions\"$(c_json_esc "$1")\""
    }

    # HyperOS freeze exemptions for GMS (append-only, no per-boot cap).
    if _millet_guard; then
        _fixed=$((_fixed + _GUARD_FIXED)); [ -n "$_GUARD_ACT" ] && _append_action "$_GUARD_ACT"
    fi
    # Greezer GMS limiter resets on every reboot; re-disable when seen on.
    if c_greezer_available && [ "$(c_greezer_limiter)" = "true" ] && _can_intervene "$STATE_DIR/recovered_greezer"; then
        if c_greezer_relax; then
            _fixed=$((_fixed + 1)); _append_action "greezer_limiter_off"
            _s_log "Greezer GMS limiter disabled"
        else
            _s_log "Greezer GMS limiter disable failed or unverified"
        fi
        _mark_intervene "$STATE_DIR/recovered_greezer"
    fi

    for pkg in $(c_load_targets); do
        c_pkg_installed "$pkg" || continue
        _lf="$STATE_DIR/recovered_$pkg"
        _need_pkg=0
        c_pkg_stopped "$pkg" && _need_pkg=1
        c_whitelisted "$pkg" || _need_pkg=1
        if [ "$pkg" != "$GMS" ]; then
            case "$(c_autostart_view "$pkg")" in enabled|unknown) ;; *) _need_pkg=1 ;; esac
        fi
        if c_opt bgops && c_bgops_blocked "$pkg"; then _need_pkg=1; fi
        _bk="$(c_bucket "$pkg")"
        if ! c_bucket_ok "$_bk" && [ "$_bk" != "-1" ]; then _need_pkg=1; fi
        [ "$_need_pkg" = "1" ] || continue
        if ! _can_intervene "$_lf"; then
            _s_log "$pkg repair skipped (cooldown or per-boot limit)"
            continue
        fi

        _pkg_attempted=0
        if c_pkg_stopped "$pkg"; then
            _before="$_BUDGET_LEFT"
            if c_unstop "$pkg" && ! c_pkg_stopped "$pkg"; then
                _fixed=$((_fixed + 1)); _append_action "unstop:$pkg"
                _s_log "$pkg unstopped (verified)"
            else
                _s_log "$pkg unstop failed or unverified"
            fi
            [ "$_BUDGET_LEFT" -lt "$_before" ] && _pkg_attempted=1
        fi
        if [ "$pkg" != "$GMS" ]; then
            case "$(c_autostart_view "$pkg")" in
                enabled|unknown) ;;
                *)
                    _before="$_BUDGET_LEFT"
                    if c_autostart_allow "$pkg"; then
                        _fixed=$((_fixed + 1)); _append_action "autostart:$pkg"
                        _s_log "$pkg MIUI autostart allowed (verified)"
                    else
                        _s_log "$pkg MIUI autostart allow failed or unverified"
                    fi
                    [ "$_BUDGET_LEFT" -lt "$_before" ] && _pkg_attempted=1
                    ;;
            esac
        fi
        if ! c_whitelisted "$pkg"; then
            _before="$_BUDGET_LEFT"
            if c_whitelist_add "$pkg" && c_whitelisted "$pkg"; then
                _fixed=$((_fixed + 1)); _append_action "whitelist:$pkg"
                _s_log "$pkg added to Doze whitelist (verified)"
            else
                _s_log "$pkg Doze whitelist update failed or unverified"
            fi
            [ "$_BUDGET_LEFT" -lt "$_before" ] && _pkg_attempted=1
        fi
        if c_opt bgops && c_bgops_blocked "$pkg"; then
            _before="$_BUDGET_LEFT"
            if c_bgops_allow "$pkg"; then
                _fixed=$((_fixed + 1)); _append_action "bgops:$pkg"
                _s_log "$pkg background app-ops allowed (verified)"
            else
                _s_log "$pkg background app-ops allow failed or unverified"
            fi
            [ "$_BUDGET_LEFT" -lt "$_before" ] && _pkg_attempted=1
        fi
        _bk="$(c_bucket "$pkg")"
        if ! c_bucket_ok "$_bk" && [ "$_bk" != "-1" ]; then
            _before="$_BUDGET_LEFT"
            if c_bucket_pin_active "$pkg"; then
                _fixed=$((_fixed + 1)); _append_action "bucket_active:$pkg"
                _s_log "$pkg standby bucket set to active (verified)"
            else
                _s_log "$pkg standby bucket update failed or unverified"
            fi
            [ "$_BUDGET_LEFT" -lt "$_before" ] && _pkg_attempted=1
        fi
        [ "$_pkg_attempted" = "1" ] && _mark_intervene "$_lf"
    done

    c_probe_mcs
    _conn_kick=0
    if c_opt conn && [ "$_fixed" -eq 0 ] && [ "$_MCS_CONN" != "false" ]; then
        # Connection protection: periodic reconnect request on every patrol.
        c_thaw_reconnect
        _last_kick="$(c_epoch)"
        _s_log "connection protection: periodic GCM reconnect requested"
        _conn_kick=1
    fi
    if [ "$_fixed" -gt 0 ] || [ "$_MCS_CONN" = "false" ]; then
        c_thaw_reconnect
        _last_kick="$(c_epoch)"
        sleep 2
        c_heartbeat_3 >/dev/null 2>&1 || true
        _append_action "hb:mcs=$_HB_RC1,now=$_HB_RC2,proxy=$_HB_RC3"
        _s_log "3 heartbeat broadcasts after repair; result codes mcs=$_HB_RC1 now=$_HB_RC2 proxy=$_HB_RC3; MCS=$_HB_CONN"
        c_history_append "{\"ts\":\"$(c_json_esc "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)")\",\"src\":\"service_fix\",\"mcs_connected\":$_HB_CONN,\"issues\":[],\"fixed\":$_fixed,\"actions\":[$_actions]}"
    fi
    _s_log "patrol done: fixed=$_fixed"
    CHECK_SRC="$_src" sh "$MODDIR/lib/check.sh" >/dev/null 2>&1 || true
    c_unlock "$STATE_DIR/patrol.lock"
}

if [ "${1:-}" = "--stop" ]; then
    if _old="$(_loop_pid)"; then
        if [ "$_old" != "$$" ]; then
            kill "$_old" 2>/dev/null || true
        fi
        rm -f "$PID_FILE" 2>/dev/null || true
        echo "periodic patrol stopped (if it was running)"
    else
        rm -f "$PID_FILE" 2>/dev/null || true
        echo "periodic patrol is not running"
    fi
    exit 0
fi

if [ "${1:-}" = "--loop" ]; then
    # Reject an already running loop (including legacy PID-only instances)
    # before taking the single-instance lock.
    if _loop_pid >/dev/null 2>&1; then
        exit 0
    fi
    # Allow five rounds to reap an ownerless reap lock, then two more to
    # replace the stale loop lock and acquire it in this invocation.
    if ! c_lock "$LOOP_LOCK" 8; then
        exit 0
    fi
    printf '%s' "$$" > "$PID_FILE" 2>/dev/null || true
    trap 'if [ "$(cut -d" " -f1 "$LOOP_LOCK/pid" 2>/dev/null)" = "$$" ]; then rm -rf "$LOOP_LOCK" 2>/dev/null; fi; if [ "$(cat "$PID_FILE" 2>/dev/null)" = "$$" ]; then rm -f "$PID_FILE"; fi; exit 0' INT TERM HUP EXIT

    _last_kick=0

    _interval=900
    if [ -f "$CONFIG_DIR/interval" ]; then
        _iv="$(tr -dc '0-9' < "$CONFIG_DIR/interval" 2>/dev/null)"
        case "$_iv" in ''|*[!0-9]*) ;; *) if [ "$_iv" -ge 60 ] && [ "$_iv" -le 86400 ]; then _interval="$_iv"; fi ;; esac
    fi
    _tick="$(c_watch_interval)"
    _s_log "patrol loop started pid=$$ interval=${_interval}s watch=${_tick}s conn_protect=$(c_opt conn && echo on || echo off) (stop with: sh $MODDIR/service.sh --stop)"
    [ "$_interval" -lt "$_tick" ] && _tick="$_interval"
    _waited=0
    while :; do
        sleep "$_tick"
        _waited=$((_waited + _tick))
        if [ "$_waited" -ge "$_interval" ]; then
            _waited=0
            _patrol_once service_loop
        else
            _BUDGET_LEFT=$FIX_BUDGET
            if _millet_guard; then
                c_thaw_reconnect
                _last_kick="$(c_epoch)"
                c_history_append "{\"ts\":\"$(c_json_esc "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)")\",\"src\":\"service_watch\",\"issues\":[],\"fixed\":$_GUARD_FIXED,\"actions\":[\"$_GUARD_ACT\",\"thaw+reconnect\"]}"
            elif c_opt conn && [ "$(c_fcm_socket)" = "false" ]; then
                # Connection protection: no FCM socket -> thaw + reconnect,
                # at most once every 5 minutes.
                _now="$(c_epoch)"
                if [ $((_now - _last_kick)) -ge 300 ]; then
                    c_thaw_reconnect
                    _last_kick="$_now"
                    _s_log "connection protection: no FCM socket, thaw + GCM reconnect sent"
                fi
            fi
        fi
    done
fi

# Initial service pass, then start one detached periodic loop if absent.
_patrol_once service
_loop_alive=0
if _loop_pid >/dev/null 2>&1; then _loop_alive=1; fi
if [ "$_loop_alive" = "0" ]; then
    nohup sh "$MODDIR/service.sh" --loop >> "$LOG_FILE" 2>&1 </dev/null &
    _s_log "periodic patrol requested (default interval 900s)"
else
    _s_log "periodic patrol already running"
fi
exit 0
