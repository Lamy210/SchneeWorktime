# v1.0 最終受入作業表（未公開候補）

対象: #112/#113/#114。正式公開・タグ作成を行わない。必ず合成勤務データと隔離macOSアカウントを使用する。P0_RELEASE_EVIDENCE.jsonの状態を証拠なしに変更しない。

| ゲート | 試験 | 必須証拠 | 未達時 |
|---|---|---|---|
| 保存形式 | 新規schema-2、旧/破損DB・sidecar残存の拒否 | 対象SHA、テストログ、原本hash | 初期化しない |
| 容量 | 64MiB境界、連続gap・明示退勤、Checkpoint不変 | stressログ、epoch/revision、実働上下限 | 観測を実績扱いしない |
| 復旧 | 破損原本保全、隔離候補、別epoch拒否、安全な採用 | 元ファイルhash、候補hash、CAS、故障注入ログ | 原本上書き禁止 |
| 削除 | 通知停止、intent/進捗/receipt、管理backup、診断所在 | 各中断点の原本/台帳/通知照合 | 自動復元禁止 |
| OS障害 | 実ENOSPC、強制終了、再起動・電源断 | 隔離環境条件、再起動ログ、DB整合性 | 未確認のまま |
| 通知/UI | 許可拒否・取消、起床、時計異常、多画面、VoiceOver、IME | macOS版、機種、操作・観測結果 | 再現・修正 |
| 性能 | 10/100/500日、起動、常駐CPU/RAM、電力 | Release build、環境、サンプル、合意済み閾値 | SLO未合意なら未認定 |
| RC | 対象main SHA、ZIP/manifest/SHA256、署名/arch、インストール・更新 | workflow run ID/attempt、artifact、実機結果 | 配布禁止 |
| 受入台帳 | 全148 P0と横断8ゲート、OpenSpec strict | 各IDの実測/テスト・対象SHA・証拠URL | NO-GO |

## 自動生成の扱い
mainの対象変更時にWorktime Release Candidateが未公開artifactを生成する。手動実行も維持する。候補の生成と検証は独立した受入証拠であり、タグ・GitHub Release・Homebrew公開を許可しない。最終公開はユーザーによる別途承認が必要。

## 容量と破損復旧の設計保留
schema-2専用の最終rowに未確認時間と退勤を格納する明示退勤を追加。読取専用snapshotの固定時刻、完全Journal/Checkpoint CAS、所有通知取消を必要とする。旧checkpointからの未観測区間を過小計上しない。観測失敗後にcheckpointを進めず、保存不能時はフェイルクローズ。自動退勤・無条件フォールバックは行わない。実SQLite上限stress、再生/backup照合、誤区間とcheckpoint更新拒否の回帰を追加。CI・実機未検証。
隔離候補の検証マーカーはライブ採用の許可ではない。元DB/sidecar/管理台帳/削除・登録中断状態を全て照合する別の採用契約と障害試験が必要。旧epochを自動復活させない。

### 確認済みの先行証跡（最新候補の認定ではない）
- main `5e2e950695a7f4377dac7cf4c657df66d247021e` の5 workflow成功: [Tests](https://github.com/Lamy210/SchneeWorktime/actions/runs/46414456603)、[Quality](https://github.com/Lamy210/SchneeWorktime/actions/runs/46414456798)、[Swift Quality](https://github.com/Lamy210/SchneeWorktime/actions/runs/46414456738)、[Secure File Identity](https://github.com/Lamy210/SchneeWorktime/actions/runs/46414456608)、[Release Isolation TDD](https://github.com/Lamy210/SchneeWorktime/actions/runs/46414456782)。
- #174の旧HEAD `f39ebc29` [Tests 640件/135 suites](https://github.com/Lamy210/SchneeWorktime/actions/runs/46416987497)、[容量stress/Release計測3件](https://github.com/Lamy210/SchneeWorktime/actions/runs/46416987576) 成功。500日median read 15.03ms / checkpoint 32.52ms、max 19.76ms / 38.30ms。旧HEADのSwift Qualityは失敗し、現在再検証中。
- #175の候補照合器blob `520ad64d741ef33028e6d6ee63c45f5a75cd0a18` と一致するソースをLinux上で隔離実行、18条件成功。bundle定数のみstub。macOS署名・実ZIPの生成試験ではない。
- RCのTest and buildで性能・実容量stressを有効化。対象mainの実候補生成と全実機受入は未達。上記は全P0の合格を意味しない。

### 候補の再検証
隔離候補の再検証UIを追加。候補と外部archiveの完全行一致・Checkpoint不在・マーカー・identityを確認するが、真正性やライブ採用の承認ではない。正常再検証・同revision Checkpoint競合・別archive/マーカー消失を回帰対象とする。ライブ採用、OS障害、実機は未達。

### CIによるDraft RC登録
候補生成と同一run/attemptの検証済みartifactを登録jobが再検証し、Draft Pre-releaseを作る。正式版公開・Latest・Homebrewは不実施。Draftの登録成功は全P0の合格やmacOS実機起動を意味しない。公開前に対象SHAの全ゲート・assetを改めて確認する。
