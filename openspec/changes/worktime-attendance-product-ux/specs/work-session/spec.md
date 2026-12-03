# Spec Delta

## ADDED Requirements

### Requirement: Explicit historical attendance creation
The system SHALL offer an explicit operation distinct from ordinary clock-in to create a completed past workday. It SHALL validate all intervals against trusted now and existing catalog intervals and atomically persist the record and audit evidence.

#### Scenario: Missed full-day clock-in
- **WHEN** 昨日の10:00–18:00と12:00–13:00の休憩を登録する
- **THEN** 終了済み勤務の実働7時間と休憩60分が保存され、今日の勤務状態を変更しない

#### Scenario: Overlap with another workday
- **WHEN** 既存勤務と重複する履歴を登録する
- **THEN** 保存を拒否し既存データを変更しない

### Requirement: Atomic attendance editor
The system SHALL preview and commit a complete workday edit in one version-fenced transaction with audit evidence. It SHALL reject stale or invalid edits without partial mutation.

#### Scenario: Change start, end and breaks
- **WHEN** 開始、終了、複数の休憩を編集して保存する
- **THEN** 実働・休憩・監査が同時に更新される

#### Scenario: Failed edit
- **WHEN** 保存前にrevisionが更新されるか、区間が不正になる
- **THEN** 原本を維持し再確認を促す

### Requirement: Duration-only rest without fabricated times
The system SHALL distinguish explicitly declared rest totals with unknown placement from timed rest intervals and SHALL NOT double count known rest or silently classify uncertain time. The feature SHALL remain unavailable until the persisted and derived semantics are validated.

#### Scenario: Known and unknown rest
- **WHEN** 記録済み休憩45分を含む休憩合計60分を申告する
- **THEN** 追加の休憩は15分として扱い、架空の開始・終了を生成しない
