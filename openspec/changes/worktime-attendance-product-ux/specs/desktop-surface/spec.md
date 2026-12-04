# Spec Delta

## MODIFIED Requirements

### Requirement: Quick actions and compact mode
The system SHALL expose state-appropriate clock-in, break, clock-out, forecast-preview and expand/collapse actions from the menu bar. Glass SHALL be a read-only projection without a second attendance or settings editor. It SHALL disable invalid state transitions and SHALL use explicit labels rather than color alone.

#### Scenario: Show appropriate quick actions while working
- **WHEN** 勤務中にメニューバーを開く
- **THEN** 休憩開始、退勤、予定試算、詳細表示にアクセスできる

#### Scenario: Hide invalid quick actions during break
- **WHEN** 休憩中にメニューを開く
- **THEN** 休憩終了を提供し休憩開始を実行可能にしない

#### Scenario: Compact glass panel
- **WHEN** コンパクトGlassを表示する
- **THEN** 退勤見込み、残り実働、状態を優先し、打刻・編集・設定はメニューから操作する

#### Scenario: Two surfaces
- **WHEN** Glassとメニューバーを同時に開く
- **THEN** Glassは表示専用で同じ保存済み状態を表示し、独立した確定案を持たない

## ADDED Requirements

### Requirement: Guard unapplied work settings
The system SHALL prevent ordinary and retrospective clock-in while a visible next-workday settings draft contains unapplied input. It SHALL allow explicit apply or discard without changing existing attendance.

#### Scenario: Unapplied break duration
- **WHEN** 標準休憩の入力欄に未反映の45分がある
- **THEN** 通常始業と時刻指定始業は無効であり、反映または取消を案内する

#### Scenario: Discard draft
- **WHEN** 未反映の設定を取り消す
- **THEN** 確定済み設定だけを次回始業に使用し、履歴を変更しない
