# HyperOS-FCM

![banner](../banner.jpg)

[简体中文](README.zh-CN.md) | **English** | [日本語](README.ja.md)

**FCM push guardian for Chinese Xiaomi HyperOS** — a Shizuku / Shevery ADB module. Shell-only: it runs as the ADB shell identity (uid 2000), or as uid 0 when Shizuku itself runs in root mode, and refuses any other uid. Ported from ColorOS-FCM v0.2.0 and related approaches. Repository: [dev4u/hyperos-fcm-biubiu](https://github.com/dev4u/hyperos-fcm-biubiu).

## Why push dies on China HyperOS

The main cause is not Doze. Xiaomi's process freezer **Greezer** freezes the `com.google.android.gms` uid a few seconds after the screen goes off. A frozen GMS cannot keep its FCM socket (mtalk.google.com:5228) or run its reconnect alarm, so messages arrive only when the screen wakes. AOSP Doze whitelisting and `RUN_ANY_IN_BACKGROUND` do not stop this freezer.

This module guards these routes with a detect → fix → verify cycle:

1. **Greezer exemption list** — `Settings.System MILLET_NO_RESTRICT_APP` (comma separated). Greezer skips packages in it. GMS is appended; every existing entry is kept. PowerKeeper rewrites this list on app installs/updates, so a 60-second watch re-adds GMS. If a read comes back empty (PowerKeeper rebuilding), the write is skipped; if the list is genuinely empty, create `config/allow_empty_millet` to let the module write GMS alone.
2. **Night protection** (option `night`, on by default) — `Settings.System com.miui.game.allowlist` (underscore separated). HyperOS 4 freezes GMS overnight even when it is in the MILLET list; this list stops that. GMS is appended, and once per boot the value is nudged (a trailing `_`) because an identical write does not make the framework reload it. Turning the option off removes GMS only if this module added it.
2b. **Aurogon broadcast control** (option `aurogon`, on by default) — `Settings.Global aurogon_enable` can block `com.google.android.c2dm.intent.RECEIVE` to an app. The module keeps one marked section of its own that allows the FCM broadcast for guarded apps, leaves every other rule alone, and never overrides `broadcastctrl:false`. Turning the option off deletes only that section.
3. **Greezer GMS limiter** — `dumpsys greezer IM GMS disable` and `dumpsys greezer LM add com.google.android.gms`. Volatile; re-applied after each reboot.
4. **MIUI autostart** for guarded apps — app-ops `10008` (enforcement) and `10053` (UI switch, skipped where the build lacks it). Without it, GMS cannot start a killed app to deliver its message.
5. **Stopped state**, **Doze whitelist** and **standby bucket** — same as ColorOS-FCM (`cmd package unstop`, `deviceidle whitelist`, `am set-standby-bucket active`).
6. **Background app-ops** (option `bgops`, on by default) — `RUN_IN_BACKGROUND` / `RUN_ANY_IN_BACKGROUND` set to allow for guarded apps when they are ignored or denied.
7. **FCM connection protection** (option `conn`, off by default) — for CN Play services builds that are slow to reconnect: when the watch finds no FCM socket it thaws GMS and sends `GCM_RECONNECT` (at most every 5 minutes), and every patrol requests a reconnect.

After a repair, GMS is thawed (`com.xiaomi.mipush.REFRESH_WHITE_LIST_ACTION` with option -1, which changes no MiPush membership), asked to reconnect (`GCM_RECONNECT`), kicked with `GTALK_HEARTBEAT` (and `MCS_HEARTBEAT` to the legacy GSF when installed), and sent the three heartbeat broadcasts.

**FCM app finder** — lists user apps that declare an FCM/GCM receiver or `MESSAGING_EVENT` service, with their autostart state (enabled / partial / disabled), so you can add them as targets in one tap.

## Requirements

- Xiaomi / Redmi / POCO on **China HyperOS** with Google services working (Basic Google services on, Play services up to date)
- Shevery (or Shizuku-Next) activated via **wireless debugging / ADB**, or root mode
- Module settings: **Access mode = Full access** and **Allow background actions** on
- On Android 16+, shell may lack `WRITE_SETTINGS`; the module grants it to `com.android.shell` only after a Settings.System write was refused

## Installation

1. Download `HyperOS-FCM-0.3.4.zip` from Releases
2. Shevery → Modules → Install from ZIP
3. Apply the Access mode settings above, then run the module card's Action once
4. Add the apps you want push for: `targets.sh add org.telegram.messenger` (or from the WebUI)

## Usage

```
sh <MODDIR>/lib/check.sh            # read-only check (one-line JSON at the end)
sh <MODDIR>/lib/fix.sh              # exemptions + limiter + autostart + unstop + whitelist + heartbeat
sh <MODDIR>/lib/fix.sh --hb-only    # heartbeat broadcasts only
sh <MODDIR>/lib/fix.sh --net-bounce # airplane mode on for 3 s, then off: resets GMS reconnect backoff
sh <MODDIR>/lib/watch.sh 90 15 4    # short watch loop
sh <MODDIR>/service.sh --stop       # stop the background patrol
sh <MODDIR>/lib/targets.sh list|add <pkg>|remove <pkg>|reset
sh <MODDIR>/lib/scan.sh             # FCM apps on the device
sh <MODDIR>/lib/opts.sh list | set <night|aurogon|conn|bgops> <on|off> | watch <30|60|120> | lang [auto|zh-CN|en|ja]
sh <MODDIR>/lib/links.sh autostart|appdetails <pkg>|hidden <pkg>|battery|gcmdiag|bootid
```

- **Languages (i18n)**: shell messages live in `lang/{zh-CN,en,ja}.sh` and the WebUI in `webui/locales/{zh-CN,en,ja}.js`. By default the language follows the system locale; set it with `opts.sh lang <auto|zh-CN|en|ja>` or the WebUI language selector. `config/locale` stores the choice.
- **Auto-guard (service.sh)**: initial recovery, a watch (30 / 60 / 120 s, default 60) of the exemption lists and the Aurogon rule, and a full patrol every 15 minutes (`config/interval`, 60–86400 s). Per-app repairs: at most 3 rounds per package per boot, 30 minutes apart.
- **Check items**: ROM / region, MILLET and game-allowlist membership, Greezer limiter, Greezer GMS freeze records (cumulative on-device history), FCM socket on 5228–5230, GcmService / MCS state, mtalk.google.com:5228 reachability (from the shell uid), GMS netpolicy block, per-app stopped / autostart / Doze / bucket / notification / background ops.
- If your MILLET list is genuinely empty, create `config/allow_empty_millet` to let the module write GMS alone.

## Limitations

- Tested on: REDMI K100 Pro (China version). Settings keys and Greezer commands follow public research on HyperOS 2–4 China builds; Xiaomi can change them in any update.
- `dumpsys greezer` output differs between builds; the limiter state may show as unavailable.
- Per-app **battery saver = No restrictions** in HyperOS's own UI is still worth setting for important apps.
- Network-level blocks (DNS, ports 5228–5230) are out of scope.

## Credits

Design follows ColorOS-FCM / Berry-FCM. HyperOS mechanisms are based on the public investigations and documented behavior of HyperOS FCM Fix (dingwen07: Greezer limiter, night protection, Aurogon, connection protection, auto unstop), FCM Guard (ReedGAOOO: GTALK/MCS heartbeat kick, autostart read-out, FCM app scan, diagnostics shortcut), Kr328/HyperOSFCMFix and kingwatam/hyperos-gms-fcm-fix. No code is copied from those projects; this is original shell code. MIT License. Repository: [dev4u/hyperos-fcm-biubiu](https://github.com/dev4u/hyperos-fcm-biubiu).

## Data location

Settings (targets, options) and state (history, last check) are kept in `/data/local/tmp/hyperos_fcm_biubiu`, outside the module folder, so updates keep them and the module manager can replace the module. Delete that folder to reset.

Updating from an older version in Shizuku-Next fails with NOT_A_MODULE once; remove the old module folder first: `rm -rf /sdcard/Android/data/moe.shizuku.privileged.api/files/adb_modules/hyperos_fcm_biubiu`
