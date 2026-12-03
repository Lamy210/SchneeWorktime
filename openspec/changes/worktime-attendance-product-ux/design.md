# Design

## Desktop
単一DesktopModelと保存済みglanceを使用する。ウィンドウ管理は既存NSPanelと区別する。通常の操作面の重複、フォーカス、マルチ画面をmacOS実機で検証する。初回起動で既存履歴の存在が不明なら新規作成しない。読み取り専用から書込みへの明示承認・通知停止・原本再検証は安全な代替契約が実装されるまで維持。

## Settings
入力中の文字列と確定設定を区別し、未反映時は通常・遡及始業を拒否する。取り消し可能。固定勤務は所定始業・終業・翌日フラグ・休憩から目標を算出し、フレックスは目標を指定。勤務日のsnapshotを変更しない。DSTは暗黙解決禁止。時刻とdurationは別型。

## Attendance editor
Draft -> read-only validation/preview -> exact version/epoch fencing -> atomic Journal append -> published state -> reminder reconciliation。通常clockInの末尾追加制約は維持し、終了済み履歴挿入は別command。すべての区間と他勤務との重複・未来・ゼロ長・未確認範囲を検証。編集中の最新観測を黙って失わない。個別訂正を複数回commitする方式は禁止。保存結果不明時の再試行禁止。

## Duration-only breaks
終了済み勤務で明示申告した合計と位置が確定した休憩を区別。合計は既知休憩以上、非勤務gapを除いた拘束内。未確認時間と重複し得る場合は上下限の定義と解消UIを設計してから有効化。架空の休憩区間を作らない。Journal event/replay、backup、CSV、audit、容量・rollbackを同時検証する。保存形式の変更は独立した設計裁定を必要とする。

## Release
既存データの自動消去・CIの弱体化・正式公開は禁止。実機受入と必須CIを別に記録する。
