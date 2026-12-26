#!/system/bin/sh
# HyperOS-FCM check: read-only health report for GMS + configured targets.
# Prints a human report and a final one-line JSON, and persists state/.

export MODDIR="${MODDIR:-$(cd "$(dirname "$0")/.." && pwd)}"
. "$MODDIR/lib/core.sh" || exit 1

c_identity_guard || exit 1
mkdir -p "$STATE_DIR" 2>/dev/null || exit 1

_src="${CHECK_SRC:-manual}"
_ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)"
_bc="$(c_boot_count)"
c_rom_info
_j_millet=false; c_millet_has_gms && _j_millet=true
_j_millet_n="$(c_millet_count)"
_j_game=false; c_game_has_gms && _j_game=true
_j_aur="$(c_aurogon_state)"
_o_night=false; c_opt night && _o_night=true
_o_aur=false; c_opt aurogon && _o_aur=true
_o_conn=false; c_opt conn && _o_conn=true
_o_bg=false; c_opt bgops && _o_bg=true
_o_wi="$(c_watch_interval)"
_j_greezer=false; c_greezer_available && _j_greezer=true
_j_limiter="null"; [ "$_j_greezer" = "true" ] && _j_limiter="$(c_greezer_limiter)"
_j_freeze="$(c_gms_freeze_count)"
_j_sock="$(c_fcm_socket)"
c_probe_mcs
_dyn_recv="$(c_gms_dyn_receivers)"
c_net_probe
_j_np="$(c_gms_netpolicy)"

_j_targets=""
_j_first=1
_j_gms_stopped=false
_issues=""
_add_issue() {
    [ -n "$_issues" ] && _issues="$_issues,"
    _issues="$_issues\"$(c_json_esc "$1")\""
}

c_head "$(t check_head)"
echo "ts=$_ts · boot_count=$_bc · ROM=$_ROM_OS ($_ROM_INC) · region=$_ROM_REGION"
if [ "$_ROM_REGION" != "CN" ]; then
    say check_region_warn "$_ROM_REGION"
fi
if [ "$_j_millet" = "true" ]; then
    say check_millet_ok "$MILLET_KEY" "$_j_millet_n"
else
    say check_millet_missing "$MILLET_KEY"
    _add_issue "millet_no_gms"
fi
if [ "$_o_night" = "true" ]; then
    if [ "$_j_game" = "true" ]; then
        say check_night_ok "$GAME_KEY"
    else
        say check_night_missing "$GAME_KEY"
        _add_issue "game_no_gms"
    fi
else
    say check_night_off "$GAME_KEY"
fi
case "$_j_aur" in
    yes) say check_aur_yes ;;
    na)  say check_aur_na ;;
    *)
        if [ "$_o_aur" = "true" ]; then
            say check_aur_blocked; _add_issue "aurogon_blocked"
        else
            say check_aur_blocked_off
        fi ;;
esac
say check_opts "$_o_night" "$_o_aur" "$_o_conn" "$_o_bg" "$_o_wi"
if [ "$_j_greezer" = "true" ]; then
    case "$_j_limiter" in
        false) say check_lim_off ;;
        true)  say check_lim_on; _add_issue "gms_limiter_on" ;;
        *)     say check_lim_na ;;
    esac
    [ "$_j_freeze" -ge 0 ] 2>/dev/null && say check_freeze_count "$_j_freeze"
else
    say check_no_greezer
fi
case "$_j_sock" in
    true)  say check_sock_ok ;;
    false) say check_sock_bad; _add_issue "no_fcm_socket" ;;
    *)     say check_sock_na ;;
esac

if [ "$_GCM_ALIVE" = "true" ]; then
    say check_gcm_ok "$_GCM_PID"
else
    say check_gcm_bad
    _add_issue "gcm_down"
fi
case "$_MCS_CONN" in
    true) say check_mcs_ok ;;
    false)
        _suf=""
        [ -n "$_MCS_ALARM" ] && _suf="$(t check_reconnect_suffix "$_MCS_ALARM")"
        say check_mcs_bad "$_suf"
        [ -n "$_MCS_ERR" ] && say check_mcs_err "$_MCS_ERR"
        [ -n "$_MCS_LATE" ] && say check_mcs_late "$_MCS_LATE"
        _add_issue "mcs_disconnected"
        ;;
    *) say check_mcs_unknown ;;
esac
case "$_NET_TCP" in
    true)  _dns=""; [ -n "$_NET_DNS" ] && _dns="$(t check_dns_suffix "$_NET_DNS")"; say check_net_ok "$_dns" ;;
    false)
        if [ -z "$_NET_DNS" ]; then
            say check_net_dns_fail
        else
            say check_net_conn_fail "$_NET_DNS"
        fi
        _add_issue "mtalk_unreachable" ;;
    *) _dns=""; [ -n "$_NET_DNS" ] && _dns="$(t check_dns_suffix "$_NET_DNS")"; say check_net_na "$_dns" ;;
esac
case "$_j_np" in
    ok)      say check_np_ok ;;
    blocked) say check_np_blocked; _add_issue "gms_net_blocked" ;;
    *)       say check_np_na ;;
esac
if [ "$_dyn_recv" = "-1" ]; then
    say check_dyn_na
elif [ "$_dyn_recv" = "0" ]; then
    say check_dyn_zero
    _add_issue "dyn_recv=0"
else
    say check_dyn_ok "$_dyn_recv"
fi

for pkg in $(c_load_targets); do
    if ! c_pkg_installed "$pkg"; then
        say check_not_installed "$pkg"
        _st_json='"missing"'; _wl_json=false; _bk=-1
        _np="na"; _on="default"; _ob="default"; _oa="default"; _as="na"
        _add_issue "missing:$pkg"
    else
        c_probe_pkg_dump "$pkg"
        c_probe_appops "$pkg"
        _st_json="$_PROBE_STOPPED"
        _np="$_PROBE_NOTIF_PERM"
        _on="$_OP_NOTIF"; _ob="$_OP_BG"; _oa="$_OP_ANYBG"
        if [ "$_PROBE_STOPPED" = "true" ]; then
            say check_stopped_true "$pkg"
            [ "$pkg" = "$GMS" ] && _j_gms_stopped=true
            _add_issue "stopped:$pkg"
        else
            say check_stopped_false "$pkg"
        fi
        if c_whitelisted "$pkg"; then
            _wl_json=true
        else
            _wl_json=false
            say check_no_wl
            _add_issue "no_wl:$pkg"
        fi
        _as="na"
        if [ "$pkg" != "$GMS" ]; then
            _as="$(c_autostart_view "$pkg")"
            case "$_as" in
                enabled|unknown) ;;
                partial) say check_as_partial; _add_issue "autostart:$pkg=partial" ;;
                *) say check_as_disabled; _add_issue "autostart:$pkg=disabled" ;;
            esac
        fi
        _bk="$(c_bucket "$pkg")"
        if ! c_bucket_ok "$_bk" && [ "$_bk" != "-1" ]; then
            say check_bucket "$(c_bucket_label "$_bk")"
            _add_issue "bucket:$pkg=$_bk"
        fi
        if [ "$_np" = "denied" ] || [ "$_on" = "ignore" ] || [ "$_on" = "deny" ]; then
            say check_notif_blocked "$_np" "$_on"
            _add_issue "notif_blocked:$pkg"
        fi
        if [ "$_ob" = "ignore" ] || [ "$_ob" = "deny" ] || [ "$_oa" = "ignore" ] || [ "$_oa" = "deny" ]; then
            say check_bg_blocked "$_ob" "$_oa"
            _add_issue "bg_blocked:$pkg"
        fi
    fi
    [ "$_j_first" = "1" ] || _j_targets="$_j_targets,"
    _j_first=0
    _j_targets="$_j_targets{\"pkg\":\"$(c_json_esc "$pkg")\",\"stopped\":$_st_json,\"whitelisted\":$_wl_json,\"bucket\":$_bk,\"notif_perm\":\"$(c_json_esc "$_np")\",\"op_notif\":\"$(c_json_esc "$_on")\",\"op_bg\":\"$(c_json_esc "$_ob")\",\"op_any_bg\":\"$(c_json_esc "$_oa")\",\"autostart\":\"$(c_json_esc "$_as")\"}"
done

_last_hb="null"
if [ -f "$LAST_HB_FILE" ]; then
    _hb_line="$(head -n 1 "$LAST_HB_FILE" 2>/dev/null)"
    case "$_hb_line" in \{*\}) _last_hb="$_hb_line" ;; esac
fi

_json="{\"schema\":4,\"ts\":\"$(c_json_esc "$_ts")\",\"src\":\"$(c_json_esc "$_src")\",\"boot_count\":$_bc,\"rom\":\"$(c_json_esc "$_ROM_OS")\",\"region\":\"$(c_json_esc "$_ROM_REGION")\",\"millet_gms\":$_j_millet,\"millet_count\":$_j_millet_n,\"game_gms\":$_j_game,\"aurogon\":\"$_j_aur\",\"opts\":{\"night\":$_o_night,\"aurogon\":$_o_aur,\"conn\":$_o_conn,\"bgops\":$_o_bg,\"watch\":$_o_wi},\"greezer\":$_j_greezer,\"gms_limiter\":$_j_limiter,\"gms_freeze_records\":$_j_freeze,\"fcm_socket\":$_j_sock,\"gms_stopped\":$_j_gms_stopped,\"gcm_alive\":$_GCM_ALIVE,\"gcm_pid\":$_GCM_PID,\"dyn_receivers\":$_dyn_recv,\"mtalk_tcp\":$_NET_TCP,\"mtalk_dns\":\"$(c_json_esc "$_NET_DNS")\",\"gms_netpolicy\":\"$_j_np\",\"mcs_connected\":$_MCS_CONN,\"mcs_alarm\":\"$(c_json_esc "$_MCS_ALARM")\",\"mcs_err\":\"$(c_json_esc "$_MCS_ERR")\",\"mcs_late\":\"$(c_json_esc "$_MCS_LATE")\",\"last_hb\":$_last_hb,\"issues\":[$_issues],\"targets\":[$_j_targets]}"
echo "JSON: $_json"
printf '%s\n' "$_json" > "$STATE_DIR/last-check.json"

# Keep every manual/action/fix check. The patrol loop records only changed
# states; this prevents a persistent problem from filling history every 15m.
_sig="$_j_millet|$_j_game|$_j_aur|$_j_limiter|$_j_sock|$_GCM_ALIVE|$_MCS_CONN|$_dyn_recv|$_issues|$_j_targets"
_prev_sig=""
[ -f "$STATE_DIR/last_sig" ] && _prev_sig="$(cat "$STATE_DIR/last_sig" 2>/dev/null)"
printf '%s' "$_sig" > "$STATE_DIR/last_sig"
_log_hist=1
if [ "$_src" = "service_loop" ] && [ "$_sig" = "$_prev_sig" ]; then _log_hist=0; fi
if [ "$_log_hist" = "1" ]; then
    _h_line="{\"ts\":\"$(c_json_esc "$_ts")\",\"src\":\"$(c_json_esc "$_src")\",\"mcs_connected\":$_MCS_CONN,\"gcm_alive\":$_GCM_ALIVE,\"dyn_receivers\":$_dyn_recv,\"millet_gms\":$_j_millet,\"game_gms\":$_j_game,\"issues\":[$_issues],\"fixed\":0}"
    c_history_append "$_h_line"
fi
