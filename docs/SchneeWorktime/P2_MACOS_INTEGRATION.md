# P2 macOS連携（段階導入）

## 今回の範囲
- iCalendar（RFC 5545）の明示的なローカルICS出力。終了済み勤務の始業日で期間を選択し、拘束区間をUTCの開始・終了として出力する。
- 休憩・未確認区間を実働と推定しない。勤務メモ、詳細監査、未終了勤務は出力しない。CLASS:PRIVATE / TRANSP:TRANSPARENT は参考属性であり、インポート先のアクセス制御を保証しない。
- 固定UIDは同じ勤務UUIDの再出力で安定するが、Calendar側の重複排除・更新は未保証。ユーザーがファイルを手動インポートする。
- 保存はread-only全Journalの厳密な再照合、外部所有者専用ディレクトリ、排他的公開。既存DB・通知・カレンダーに書き込まない。
- 実機のApple Calendarインポート、タイムゾーン/DST/日跨ぎ、共有・同期の確認は未実施。

## 次のP2: App Intents・WidgetKit・EventKit
現行はSwiftPM実行ファイルをad-hoc署名した.appに組み立てる方式。Developer IDなしの方針を維持。
App Intentsのコンパイル時メタデータとシステム発見、WidgetKit extensionのバンドル/署名/ライフサイクルはXcode/macOSで別PoCを行う。App Shortcutsの定型句はmacOSで非対応、ShortcutsのApp Intent actionとは区別する。
App Intentの初期対象は明示起動と読み取り専用の要約のみ。打刻・訂正・消去は既存のメニューと確認フローに限定する。
Widgetの初期対象は期限付きの表示専用スナップショット。DB直接接続、独立タイマー、観測更新、通知送信を禁止する。アプリ停止・古いsnapshotでは「未確認」を表示。
EventKitを使用した予定連携は権限・用途説明・権限拒否・外部同期・重複・取り消しを検証後、独立した提案で採否を決める。macOS 14以降の書込み専用権限と読取り権限は別。
P0正式Releaseの合格条件を緩和しない。P2は独立評価し、実機で動作確認できない機能を正式搭載済みと扱わない。

## 参照
- RFC 5545: https://www.rfc-editor.org/rfc/rfc5545.html
- Apple App Shortcuts: https://developer.apple.com/design/human-interface-guidelines/app-shortcuts
- Apple App Intents runtime: https://developer.apple.com/documentation/appintents/configuring-the-runtime-behavior-of-your-app-intents
- Apple EventKit access: https://developer.apple.com/documentation/eventkit/accessing-the-event-store

## コンパイルPoC（2026-12-08）

専用SwiftPM target WorktimeSystemIntegrationPoCを追加。既存アプリの依存関係に含めず、現行RCには組み込まない。AppIntentは起動要求のみ、WidgetKitはサンプル表示と未確認のtimelineのみ。実データ・App Group・DB・通知・打刻にアクセスしない。期限付き表示projectionの境界試験を追加し、macOS Tests workflowでtargetを明示ビルドする。

実機ではXcodeによるメタデータ生成、アプリ/extension組み立て、ad-hoc署名、Shortcuts発見、Widget追加・更新を別途検証する必要がある。コンパイル成功はシステムからの発見や利用可能性を意味しない。実データ連携、Control Center、EventKit、公開バンドルへの導入は未実装。既存macOS 15への互換性のため openAppWhenRun を使用する。新しいsupportedModesとの互換性は配布PoCで検証する。
