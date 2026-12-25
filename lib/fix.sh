#!/system/bin/sh
# HyperOS-FCM fix: exempt GMS from Greezer freezing (MILLET list, game
# allowlist, GMS limiter), clear stopped flags, allow MIUI autostart for
# targets, add targets to the Doze whitelist, pin standby buckets, then
# thaw/reconnect GMS and send heartbeats.
# Usage: fix.sh [--hb-only | --net-bounce]

export MODDIR="${MODDIR:-$(cd "$(dirname "$0")/.." && pwd)}"
. "$MODDIR/lib/core.sh" || exit 1

c_identity_guard || exit 1
mkdir -p "$STATE_DIR" 2>/dev/null || exit 1

_hb_only=0
[ "${1:-}" = "--hb-only" ] && _hb_only=1
_ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
_fixed=0
_actions=""
_add_act() {
    [ -n "$_actions" ] && _actions="$_actions,"
    _actions="$_actions\"$(c_json_esc "$1")\""
}

if [ "${1:-}" = "--net-bounce" ]; then
    c_head "$(t fix_net_bounce_head)"
    c_probe_mcs; _before="$_MCS_CONN"
    if c_net_bounce; then
        say fix_net_bounce_done
        _w=0
        while [ $_w -lt 30 ]; do
            sleep 3; _w=$((_w + 3))
            c_probe_mcs
            [ "$_MCS_CONN" = "true" ] && break
        done
        [ "$_MCS_CONN" = "true" ] || { c_thaw_reconnect; sleep 3; c_probe_mcs; }
        _suf=""
        [ -n "$_MCS_ALARM" ] && _suf="$(t fix_reconnect_suffix "$_MCS_ALARM")"
        say fix_mcs_after "$_before" "$_MCS_CONN" "$_suf"
        c_history_append "{\"ts\":\"$(c_json_esc "$_ts")\",\"src\":\"netbounce\",\"issues\":[],\"fixed\":0,\"actions\":[\"airplane-toggle\"],\"mcs_connected\":$_MCS_CONN}"
    else
        say fix_net_bounce_fail
    fi
    exit 0
fi

if [ "$_hb_only" = "1" ]; then
    c_head "GCM heartbeat broadcasts (3 kinds)"
    c_heartbeat_3 || true
    echo "MCS_HEARTBEAT result=$_HB_RC1 · ACTION_HEARTBEAT_NOW result=$_HB_RC2 · GcmSenderProxy SEND result=$_HB_RC3"
    say fix_hb_mcs_state "$_HB_CONN"
    c_history_append "{\"ts\":\"$(c_json_esc "$_ts")\",\"src\":\"heartbeat\",\"issues\":[],\"fixed\":0,\"actions\":[\"hb:mcs=$_HB_RC1,now=$_HB_RC2,proxy=$_HB_RC3\"],\"mcs_connected\":$_HB_CONN}"
    exit 0
fi

c_head "$(t fix_head)"
c_rom_info
[ "$_ROM_REGION" = "CN" ] || say fix_region_warn "$_ROM_REGION"
c_millet_cache

# 1) Greezer exemption: MILLET_NO_RESTRICT_APP
if c_millet_has_gms; then
    say fix_millet_has "$MILLET_KEY"
else
    if c_millet_add_gms; then
        say fix_millet_added "$MILLET_KEY" "$(($(c_millet_count) - 1))"
        _fixed=$((_fixed + 1)); _add_act "millet+gms"
        c_millet_cache
    else
        say fix_millet_fail "$MILLET_KEY"
    fi
fi

# 2) Night protection: com.miui.game.allowlist (HyperOS 4 freezes GMS at
#    night even when it is in the MILLET list). Option "night".
if c_opt night; then
    if c_game_has_gms; then
        say fix_game_has "$GAME_KEY"
        if [ "$(cat "$STATE_DIR/game_reload_done" 2>/dev/null)" != "$(c_boot_count)" ]; then
            c_game_signal_reload && say fix_game_reload "$GAME_KEY"
            c_boot_count > "$STATE_DIR/game_reload_done" 2>/dev/null
        fi
    else
        if c_game_add_gms; then
            say fix_game_added "$GAME_KEY"
            _fixed=$((_fixed + 1)); _add_act "game+gms"
            c_boot_count > "$STATE_DIR/game_reload_done" 2>/dev/null
        else
            say fix_game_add_fail "$GAME_KEY"
        fi
    fi
else
    if [ -f "$GAME_OWNED" ]; then
        if c_game_cleanup; then
            say fix_night_off_removed "$GAME_KEY"
        else
            say fix_night_off_fail "$GAME_KEY"
        fi
    else
        say fix_night_off
    fi
fi

# 2b) Aurogon: let target apps receive the FCM broadcast. Option "aurogon".
if c_opt aurogon; then
    case "$(c_aurogon_state)" in
        yes) say fix_aur_ok ;;
        na)  say fix_aur_na ;;
        *)
            if c_aurogon_apply && [ "$(c_aurogon_state)" = "yes" ]; then
                say fix_aur_added
                _fixed=$((_fixed + 1)); _add_act "aurogon"
            else
                say fix_aur_fail
            fi ;;
    esac
else
    c_aurogon_remove >/dev/null 2>&1 && say fix_aur_off
fi

# 3) Greezer explicit GMS limiter (volatile; resets on reboot)
if c_greezer_available; then
    _lim="$(c_greezer_limiter)"
    if [ "$_lim" = "false" ]; then
        say fix_lim_disabled
    elif c_greezer_relax; then
        if [ "$(c_greezer_limiter)" = "false" ]; then _limmsg="$(t fix_verified)"; else _limmsg="$(t fix_no_state)"; fi
        say fix_lim_disabled_now "$_limmsg"
        _fixed=$((_fixed + 1)); _add_act "greezer_limiter_off"
    else
        say fix_lim_fail
    fi
else
    say fix_no_greezer
fi

# 4) Per-target repairs: unstop + MIUI autostart + Doze whitelist +
#    background app-ops + standby bucket.
for pkg in $(c_load_targets); do
    c_pkg_installed "$pkg" || continue
    if c_pkg_stopped "$pkg"; then
        if c_unstop "$pkg" && ! c_pkg_stopped "$pkg"; then
            say fix_unstop_ok "$pkg"
            _fixed=$((_fixed + 1)); _add_act "unstop:$pkg"
        else
            say fix_unstop_fail "$pkg"
        fi
    fi
    if [ "$pkg" != "$GMS" ]; then
        _as="$(c_autostart_view "$pkg")"
        if [ "$_as" != "enabled" ] && [ "$_as" != "unknown" ]; then
            if c_autostart_allow "$pkg"; then
                say fix_autostart_ok "$pkg"
                _fixed=$((_fixed + 1)); _add_act "autostart:$pkg"
            else
                say fix_autostart_fail "$pkg" "$(c_autostart_view "$pkg")"
            fi
        fi
    fi
    if ! c_whitelisted "$pkg"; then
        if c_whitelist_add "$pkg" && c_whitelisted "$pkg"; then
            say fix_wl_ok "$pkg"
            _fixed=$((_fixed + 1)); _add_act "whitelist:$pkg"
        else
            say fix_wl_fail "$pkg"
        fi
    fi
    if c_opt bgops && c_bgops_blocked "$pkg"; then
        if c_bgops_allow "$pkg"; then
            say fix_bg_ok "$pkg"
            _fixed=$((_fixed + 1)); _add_act "bgops:$pkg"
        else
            say fix_bg_fail "$pkg"
        fi
    fi
    _bk="$(c_bucket "$pkg")"
    if ! c_bucket_ok "$_bk" && [ "$_bk" != "-1" ]; then
        if c_bucket_pin_active "$pkg"; then
            say fix_bucket_ok "$pkg"
            _fixed=$((_fixed + 1)); _add_act "bucket_active:$pkg"
        else
            say fix_bucket_fail "$pkg" "$(c_bucket_label "$(c_bucket "$pkg")")"
        fi
    fi
done

# 5) Wake the push chain if a repair was made or GMS/MCS is unhealthy:
#    thaw GMS + GCM_RECONNECT first, then the heartbeat broadcasts.
c_probe_mcs
_need_hb=0
[ "$_fixed" -gt 0 ] && _need_hb=1
[ "$_GCM_ALIVE" != "true" ] && _need_hb=1
[ "$_MCS_CONN" = "false" ] && _need_hb=1
[ "$(c_fcm_socket)" = "false" ] && _need_hb=1
if [ "$_need_hb" = "1" ]; then
    c_thaw_reconnect
    _add_act "thaw+reconnect"
    sleep 2
    c_heartbeat_3 || true
    echo "[i] heartbeat broadcast results: MCS=$_HB_RC1 · NOW=$_HB_RC2 · PROXY=$_HB_RC3"
    say fix_post_mcs "$_HB_CONN"
    _add_act "hb:mcs=$_HB_RC1,now=$_HB_RC2,proxy=$_HB_RC3"
fi

_actions_json="$_actions"
[ -n "$_actions_json" ] || _actions_json=""
c_history_append "{\"ts\":\"$(c_json_esc "$_ts")\",\"src\":\"fix\",\"mcs_connected\":$_MCS_CONN,\"gcm_alive\":$_GCM_ALIVE,\"millet_gms\":$(c_millet_has_gms && echo true || echo false),\"game_gms\":$(c_game_has_gms && echo true || echo false),\"issues\":[],\"fixed\":$_fixed,\"actions\":[$_actions_json]}"
echo "fix done: changes=$_fixed"
exit 0
