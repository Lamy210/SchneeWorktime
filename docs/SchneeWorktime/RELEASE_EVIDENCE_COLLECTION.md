# NO-GO解除: 証跡収集の初期実装

#114。全148 P0のIDを固定した候補マッピングを作成した。146 ACの候補は既存Swift Testingのsuite/関数名をソースで確認したもの。残りは空配列（未対応）。候補は網羅性や合格を意味しない。

対象main SHAを独立に確認し、そのSHAをclean checkoutしたうえで、認証済みgh CLI（actions read権限）から実行する。

```sh
python3 scripts/release/collect_worktime_evidence.py --source-sha <reviewed-main-sha> > evidence-observations.json
python3 -m unittest discover -s scripts/release -p test_collect_worktime_evidence.py -v
```

収集器は同一リポジトリ・main・SHA・workflow path・eventを照合し、最新run/attemptの必須jobとstepを確認する。欠落・skip・失敗は成功として記録しない。100件を超えるAPIページは未確認として停止する。結果は観測資料であり、個別テストの実行結果・assertionの妥当性・署名/ZIP独立照合・実機操作を証明しない。P0_RELEASE_EVIDENCE.jsonを書き換えず、公開権限を持たない。出力を正式台帳へ変換するのは独立レビュー後のみ。

次段階: 全ACのassertion単位の対応付け、結果の構造化出力と実行ログ照合、workflowからのartifact化、実機QAと性能SLO、障害試験。対象SHAを変更した場合は証跡を再収集する。安全なライブ復旧採用・消去・実ENOSPCの未達を緩和しない。

候補名はテストソース上のsuite/バッククォート付き関数宣言の文字列照合を行う。欠落・曖昧なファイル名・対象SHA不一致・入力範囲の未コミット変更は拒否する。ASTやassertion、個別実行結果の検証ではない。候補が部分的な証跡の場合もある。古い対象SHAに新しいマッピングを誤って帰属させない。

残りの候補未割当: AC-101、AC-133。候補名の存在と関連性は合否の証拠ではなく、UI・通知文言・強制終了・競合等の複合条件は別途実行・assertionレビューが必要。旧schema-1用テスト候補はschema-2の製品受入に流用しない。
