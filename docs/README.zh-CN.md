# HyperOS-FCM

![banner](../banner.jpg)

**简体中文** | [English](README.en.md) | [日本語](README.ja.md)

**面向中国版 Xiaomi HyperOS 的 FCM 推送守护模块**。采用 Shizuku / Shevery 的 ADB 模块形式，纯 shell 实现：以 ADB shell 身份（uid 2000）运行；若 Shizuku 本身运行在 root 模式则为 uid 0；其他 uid 一律拒绝。移植自 ColorOS-FCM v0.2.0 等方案。项目仓库：[dev4u/hyperos-fcm-biubiu](https://github.com/dev4u/hyperos-fcm-biubiu)。

## 为什么在中国版 HyperOS 上收不到推送

主要原因不是 Doze，而是小米的进程冻结机制 **Greezer**。息屏几秒后它就会冻结 `com.google.android.gms` 的 uid，导致 GMS 无法维持 FCM socket（mtalk.google.com:5228），也无法执行重连闹钟，于是消息只能等到亮屏时才收到。AOSP 的 Doze 白名单和 `RUN_ANY_IN_BACKGROUND` 都无法阻止这种冻结。

本模块通过「检测 → 修复 → 验证」循环守护以下环节：

1. **Greezer 豁免列表** — `Settings.System MILLET_NO_RESTRICT_APP`（逗号分隔）。Greezer 会跳过列表中的包。模块向其中追加 GMS，并保留所有已有条目。PowerKeeper 会在应用安装或更新时改写该列表，因此模块每 60 秒检查一次并补回 GMS。如果读到空值（可能是 PowerKeeper 正在重建），就跳过写入；列表确实为空时，创建 `config/allow_empty_millet` 后才会只写入 GMS。
2. **夜间保护**（选项 `night`，默认开启）— `Settings.System com.miui.game.allowlist`（下划线分隔）。HyperOS 4 即使 GMS 已在 MILLET 列表中，夜间仍会冻结它，这个列表可以阻止这种情况。模块会追加 GMS，并且每次开机只通过末尾加一个 `_` 的方式触发一次重新加载，因为写入相同值不会让框架重新读取。关闭该选项时，只删除本模块自己添加的 GMS。
3. **Aurogon 广播控制**（选项 `aurogon`，默认开启）— `Settings.Global aurogon_enable` 可能拦截发给应用的 `com.google.android.c2dm.intent.RECEIVE` 广播。模块只维护一条带标记的自有规则，用于允许守护目标应用接收 FCM 广播；不改动其他规则，也绝不覆盖 `broadcastctrl:false`。关闭该选项时只删除这一节。
4. **Greezer GMS 限制器** — 执行 `dumpsys greezer IM GMS disable` 和 `dumpsys greezer LM add com.google.android.gms`。该状态易失，每次重启后都要重新应用。
5. **MIUI 自启动** — 为守护目标应用开启 app-op `10008`（实际生效开关）和 `10053`（设置界面开关，部分版本没有则跳过）。没有它，应用被杀后 GMS 无法将其拉起投递消息。
6. **stopped 状态、Doze 白名单和待机分组** — 与 ColorOS-FCM 相同（`cmd package unstop`、`deviceidle whitelist`、`am set-standby-bucket active`）。
7. **后台 app-ops**（选项 `bgops`，默认开启）— 当守护目标应用的 `RUN_IN_BACKGROUND` / `RUN_ANY_IN_BACKGROUND` 被忽略或拒绝时，将其设为允许。
8. **FCM 连接保护**（选项 `conn`，默认关闭）— 针对重连较慢的中国版 Play 服务：当巡检发现没有 FCM socket 时，解冻 GMS 并发送 `GCM_RECONNECT`（最多每 5 分钟一次）；每轮完整巡逻也会请求重连。

修复完成后，模块会解冻 GMS（发送带 `option -1` 的 `com.xiaomi.mipush.REFRESH_WHITE_LIST_ACTION`，不会改变任何 MiPush 名单），请求重连（`GCM_RECONNECT`），发送 `GTALK_HEARTBEAT` 踢活（若安装了旧版 GSF，也向它发送 `MCS_HEARTBEAT`），并发出三种 heartbeat 广播。

**FCM 应用查找** — 列出声明了 FCM/GCM 接收器或 `MESSAGING_EVENT` 服务的用户应用及其自启动状态（已启用 / 部分启用 / 已禁用），可一键加入守护目标。

## 运行条件

- 运行 **中国版 HyperOS** 的小米 / Redmi / POCO 设备，且 Google 服务可用（已开启基础 Google 服务，Play 服务为最新版本）
- 通过**无线调试 / ADB** 激活 Shevery（或 Shizuku-Next），或使用 root 模式
- 模块设置中开启 **Access mode = Full access** 和 **Allow background actions**
- Android 16+ 上 shell 可能缺少 `WRITE_SETTINGS`；模块只会在写入 Settings.System 被拒绝后，才将该权限授予 `com.android.shell`

## 安装

1. 从 Releases 下载 `HyperOS-FCM-0.3.4.zip`
2. 打开 Shevery → Modules → Install from ZIP 安装
3. 按上面的要求设置 Access mode，然后在模块卡片上执行一次 Action
4. 添加需要守护推送的应用：`targets.sh add org.telegram.messenger`（或通过 WebUI 添加）

## 使用方法

```
sh <MODDIR>/lib/check.sh            # 只读检查（末尾输出一行 JSON）
sh <MODDIR>/lib/fix.sh              # 豁免列表 + 限制器 + 自启动 + unstop + 白名单 + heartbeat
sh <MODDIR>/lib/fix.sh --hb-only    # 只发送 heartbeat 广播
sh <MODDIR>/lib/fix.sh --net-bounce # 飞行模式开启 3 秒后关闭：重置 GMS 重连退避
sh <MODDIR>/lib/watch.sh 90 15 4    # 短时循环监视
sh <MODDIR>/service.sh --stop       # 停止后台巡逻
sh <MODDIR>/lib/targets.sh list|add <pkg>|remove <pkg>|reset
sh <MODDIR>/lib/scan.sh             # 列出设备上使用 FCM 的应用
sh <MODDIR>/lib/opts.sh list | set <night|aurogon|conn|bgops> <on|off> | watch <30|60|120> | lang [auto|zh-CN|en|ja]
sh <MODDIR>/lib/links.sh autostart|appdetails <pkg>|hidden <pkg>|battery|gcmdiag|bootid
```

- **多语言 (i18n)**：脚本消息位于 `lang/{zh-CN,en,ja}.sh`，WebUI 文案位于 `webui/locales/{zh-CN,en,ja}.js`。默认跟随系统语言，可通过 `opts.sh lang <auto|zh-CN|en|ja>` 或 WebUI 中的界面语言选择切换；所选值保存在 `config/locale`。
- **自动守护 (service.sh)**：启动时先执行一次恢复，随后监视（30 / 60 / 120 秒，默认 60 秒）豁免列表和 Aurogon 规则，并每 15 分钟执行一次完整巡逻（`config/interval`，范围 60–86400 秒）。单应用修复：每次开机最多 3 轮，每轮间隔至少 30 分钟。
- **检查项目**：ROM / 区域、MILLET 与 game allowlist 成员状态、Greezer 限制器、Greezer GMS 冻结记录（设备上保留的累计值）、5228–5230 上的 FCM socket、GcmService / MCS 状态、mtalk.google.com:5228 连通性（从 shell uid 检测）、GMS netpolicy 拦截、各应用的 stopped / 自启动 / Doze / 待机分组 / 通知 / 后台 app-ops 状态。
- 如果 MILLET 列表确实为空，请创建 `config/allow_empty_millet`，允许模块只写入 GMS。

## 局限

- 已验证机型：REDMI K100 Pro（中国版）。设置键名和 Greezer 命令来自 HyperOS 2–4 中国版的公开研究；小米可能在任何更新中修改它们。
- 不同版本的 `dumpsys greezer` 输出不同，限制器状态可能显示为不可用。
- 对重要应用，仍建议在 HyperOS 自身的设置中将**省电策略设为「无限制」**。
- 网络层面的拦截（DNS、5228–5230 端口）不在本模块处理范围内。

## 致谢

设计思路参考 ColorOS-FCM / Berry-FCM。HyperOS 相关机制基于 HyperOS FCM Fix（dingwen07：Greezer 限制器、夜间保护、Aurogon、连接保护、自动 unstop）、FCM Guard（ReedGAOOO：GTALK/MCS heartbeat 踢活、自启动状态读取、FCM 应用扫描、诊断快捷入口）、Kr328/HyperOSFCMFix 以及 kingwatam/hyperos-gms-fcm-fix 的公开调研和文档化行为。未复制这些项目的任何代码，本项目为原创 shell 代码。MIT License。项目地址：[dev4u/hyperos-fcm-biubiu](https://github.com/dev4u/hyperos-fcm-biubiu)。

## 数据存放位置

设置（守护目标、选项）和状态（历史、最近一次检查结果）保存在模块目录之外的 `/data/local/tmp/hyperos_fcm_biubiu`，因此更新后仍会保留，模块管理器也能正常替换模块。如需重置，删除该目录即可。

如果从旧版本更新时在 Shizuku-Next 中遇到 NOT_A_MODULE，请先删除旧模块文件夹：`rm -rf /sdcard/Android/data/moe.shizuku.privileged.api/files/adb_modules/hyperos_fcm_biubiu`
