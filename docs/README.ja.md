# HyperOS-FCM

![banner](../banner.jpg)

[简体中文](README.zh-CN.md) | [English](README.en.md) | **日本語**

**中国版 Xiaomi HyperOS 向け FCM プッシュ守護モジュール**。Shizuku / Shevery の ADB モジュール形式、純 shell（uid 2000、root モードの Shizuku なら uid 0）。ColorOS-FCM v0.2.0 などの方式を移植。リポジトリ：[dev4u/hyperos-fcm-biubiu](https://github.com/dev4u/hyperos-fcm-biubiu)。

## なぜ届かないか

主因は Doze ではなく、小米のプロセス凍結機構 **Greezer**。画面オフの数秒後に GMS の uid を凍結し、FCM ソケットと再接続アラームが止まる。Doze ホワイトリストや `RUN_ANY_IN_BACKGROUND` では防げない。

守る経路：

1. **Greezer 免除リスト** `MILLET_NO_RESTRICT_APP`（カンマ区切り）に GMS を追記。既存の登録は全部残す。PowerKeeper がアプリの更新時に書き換えるので、60秒ごとに見張って戻す。読み取りが空だった時は（再構築中の可能性）書き込みを見送る。本当に空の端末では `config/allow_empty_millet` を作ると GMS 単独で書き込む
2. **夜間保護**（`night`、既定オン）`com.miui.game.allowlist` に GMS を追記。HyperOS 4 は MILLET に入っていても夜間に GMS を凍結するため。同じ値の書き込みでは再読み込みされないので、起動ごとに一度だけ末尾の `_` で通知する。オフにすると、このモジュールが足した GMS だけを消す
3. **Aurogon 放送制御**（`aurogon`、既定オン）`aurogon_enable` が対象アプリへの FCM 放送を止めないよう、印付きの自前ルールを1つだけ維持。他のルールは触らず、`broadcastctrl:false` は上書きしない
4. **Greezer の GMS リミッター** を無効化（再起動で戻るので毎回かけ直す）
5. **MIUI 自動起動**（app-op 10008 / 10053）を守護対象アプリに許可。これが無いと、殺されたアプリを GMS が起こせない
6. stopped 解除・Doze ホワイトリスト・スタンバイバケット固定は ColorOS-FCM と同じ
7. **バックグラウンド実行の許可**（`bgops`、既定オン）対象アプリの RUN_IN_BACKGROUND が拒否されていれば許可
8. **接続保護**（`conn`、既定オフ）FCM ソケットが無ければ解凍＋再接続（5分に1回まで）、巡回ごとにも再接続要求

ほかに、FCM を使うアプリの一覧（自動起動の状態つき、ワンタップで対象に追加）、GMS の FCM 診断画面・自動起動管理画面へのショートカット。オプションは WebUI か `opts.sh` で切り替え

修復後は GMS を解凍 → `GCM_RECONNECT` → GTALK/MCS heartbeat → 3種 heartbeat。

## 使い方

1. Releases の `HyperOS-FCM-0.3.4.zip` を Shevery → Modules → Install from ZIP
2. Access mode = Full access、Allow background actions をオン
3. モジュールカードの Action を一度実行
4. 通知を守りたいアプリを `targets.sh add <パッケージ名>` か WebUI で追加

- **多言語 (i18n)**：スクリプトのメッセージは `lang/{zh-CN,en,ja}.sh`、WebUI は `webui/locales/{zh-CN,en,ja}.js` にあります。既定ではシステム言語に従い、`opts.sh lang <auto|zh-CN|en|ja>` または WebUI の言語選択で切り替えられます。設定は `config/locale` に保存されます。

## 注意

- 動作確認済み：REDMI K100 Pro（中国版）
- GMS が一度つながらないと再接続が 1 時間以上先になることがある（バックオフ）。そのときは WebUI の「ネットワーク再接続」（機内モード 3 秒）で待ちを解除できる
- 大事なアプリは HyperOS の設定で「省電力 = 制限なし」もしておくと確実
- MILLET リストが本当に空の端末では `config/allow_empty_millet` を作ると GMS 単独で書き込む

MIT License.

## データの場所

設定（対象アプリ・オプション）と状態（履歴・最後のチェック結果）はモジュールの外の `/data/local/tmp/hyperos_fcm_biubiu` に保存します。更新しても残り、管理アプリがモジュールを入れ替えられます。初期化したいときはこのフォルダを消してください。

旧版からの更新が NOT_A_MODULE になる場合は、上のコマンドで旧モジュールのフォルダを消してから入れてください：`rm -rf /sdcard/Android/data/moe.shizuku.privileged.api/files/adb_modules/hyperos_fcm_biubiu`

リポジトリ：[dev4u/hyperos-fcm-biubiu](https://github.com/dev4u/hyperos-fcm-biubiu)。
