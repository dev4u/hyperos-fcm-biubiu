# HyperOS-FCM i18n helpers. Sourced by lib/core.sh.
# Locale resolution: $HYPEROS_FCM_LANG > config/locale > system locale.
# Supported: zh-CN, en, ja. Missing keys fall back to the key name.

c_lang_setting() {
    _i18n_cfg=""
    [ -f "$CONFIG_DIR/locale" ] && _i18n_cfg="$(tr -dc 'A-Za-z0-9_-' < "$CONFIG_DIR/locale" 2>/dev/null)"
    case "$_i18n_cfg" in zh-CN|en|ja|auto) ;; *) _i18n_cfg=auto ;; esac
    echo "$_i18n_cfg"
}

c_lang() {
    _i18n_lang="$HYPEROS_FCM_LANG"
    [ -n "$_i18n_lang" ] || _i18n_lang="$(c_lang_setting)"
    if [ -z "$_i18n_lang" ] || [ "$_i18n_lang" = "auto" ]; then
        _i18n_sys="$(getprop persist.sys.locale 2>/dev/null)"
        [ -n "$_i18n_sys" ] || _i18n_sys="$(getprop ro.product.locale 2>/dev/null)"
        [ -n "$_i18n_sys" ] || _i18n_sys="${LANG:-}"
        case "$_i18n_sys" in
            zh*|*CN*|*Hans*) _i18n_lang=zh-CN ;;
            ja*) _i18n_lang=ja ;;
            *) _i18n_lang=en ;;
        esac
    fi
    case "$_i18n_lang" in zh-CN|en|ja) ;; *) _i18n_lang=en ;; esac
    echo "$_i18n_lang"
}

c_load_lang() {
    I18N_LANG="$(c_lang)"
    if [ -f "$MODDIR/lang/$I18N_LANG.sh" ]; then
        . "$MODDIR/lang/$I18N_LANG.sh"
    else
        I18N_LANG=en
        . "$MODDIR/lang/en.sh" 2>/dev/null
    fi
    I18N_LOADED=1
}

c_reload_lang() {
    I18N_LOADED=""
    c_load_lang
}

# t KEY [args...] prints the message without a trailing newline.
t() {
    _i18n_key="$1"
    shift
    eval "_i18n_fmt=\"\${L_$_i18n_key-}\""
    [ -n "$_i18n_fmt" ] || _i18n_fmt="$_i18n_key"
    if [ "$#" -gt 0 ]; then
        printf "$_i18n_fmt" "$@"
    else
        printf '%s' "$_i18n_fmt"
    fi
}

# say KEY [args...] prints the message followed by a newline.
say() {
    t "$@"
    printf '\n'
}
