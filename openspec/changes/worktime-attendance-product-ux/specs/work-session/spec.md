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

#### Scenario: Rest total below recorded rest or above remaining work
- **WHEN** 合計休憩が既知休憩より短い、または追加休憩が実働より長い
- **THEN** 保存候補を拒否し、元の区間を維持する

#### Scenario: Unknown placement and uncertain work
- **WHEN** 未確認区間が残る勤務に休憩合計を入力する
- **THEN** 初期実装は拒否し、未確認区間の明示的な訂正を先に要求する

#### Scenario: Crossing time cannot be inferred
- **WHEN** 位置不明の追加休憩がある
- **THEN** 実働の合計値は計算してよいが、目標達成の正確な時刻を表示しない

#### Scenario: Persisted rest total is safely replayed
- **WHEN** A declared total is saved, replayed, exported or restored
- **THEN** The system SHALL preserve the unknown placement and audit record without inventing intervals or allowing incompatible edits or resume until the declaration is cleared

### Requirement: Completed attendance notes
The system SHALL allow an explicit bounded note on an ended workday only when no active workday exists. Notes SHALL be independent of attendance totals and SHALL use version-fenced preview and commit. Note events SHALL be retained in JSON backups and replay, including prior values after clearing; CSV SHALL exclude note text.

#### Scenario: Edit and clear note
- **WHEN** 利用者が終了済み勤務のメモを保存または解除する
- **THEN** 勤務区間と実働は変わらず、Journalとバックアップに変更イベントが残る

#### Scenario: Stale note preview
- **WHEN** メモの編集中または確定前に保存済み世代が変わる
- **THEN** 古い確認を拒否し再読込を要求する

### Requirement: Date-filtered history and planned comparison
The system SHALL filter the validated completed-workday catalog by start date before pagination. Monthly comparisons SHALL label the current plan as a reference, not a historical schedule snapshot, and SHALL distinguish missing records, holidays and leave from recorded work.

#### Scenario: Search older records
- **WHEN** 直近30件より古い始業日を検索する
- **THEN** その日の終了済み勤務を全履歴から検索し、古い世代のページ継続を拒否する

#### Scenario: Planned day without a record
- **WHEN** 月間予定と実績を比較する
- **THEN** 未記録・未来予定・休日休暇を実働ゼロと同一視せず、現在の設定に基づく参考比較と表示する
