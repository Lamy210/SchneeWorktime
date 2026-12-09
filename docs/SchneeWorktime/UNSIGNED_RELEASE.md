# SchneeWorktime: Developer IDなしの配布

初期配布は **Developer ID証明書なし・Apple公証なし**。Apple Siliconで必要となる実行時コード署名との区別のため、バンドルには証明書不要のad-hoc署名を付与する。発行者の真正性やAppleによる安全性確認を保証するものではない。

## 候補の生成

- mainの製品ソース・候補生成スクリプト・候補workflow変更時に、1.0.0の未公開候補を自動生成する。Actionsの「Worktime Release Candidate」をmainから手動実行し、X.Y.Zを指定することも可能。候補生成jobはread-only。成功後に独立した登録jobがGitHub ReleasesへDraft Pre-releaseを自動登録する。
- テストとreleaseビルドを実施し、macOS 15以降・Runnerが生成した単一architecture（arm64またはx86_64）の.appをZIP化。Mac実機での起動は別ゲート。
- 生成物: SchneeWorktime-<version>-macos-<arch>-adhoc.zip、SHA256SUMS、candidate.json。ZIPの展開後コード署名・plist・実行ファイルのdigestを再検証。Actions artifactはrun ID/attemptに紐付き14日保持。
- 公開前にmainの対象SHAのCI完了、候補のsource SHA、バージョン、architecture、checksum、実機での起動/通知/保存/更新/復旧を確認。Draft登録は公開ではない。GitHub Releasesへの公開は別の明示操作で、タグを検証済みSHAに固定する。既存の署名付き汎用publisher契約は変更しない。署名付き配布やHomebrewを完了とみなさない。

## インストール時の注意

Appleによる公証がないためGatekeeperで警告・起動拒否が発生し得る。配布元とSHA256を独立に確認する。管理端末では管理ポリシーに従う。Gatekeeper全体を無効化したり、quarantineを一括除去したりしない。

信頼できる配布元かつ改ざんされていないと確認できる場合に限り、Apple公式の個別アプリに対する例外手順を参照する。
- https://support.apple.com/ja-jp/102445
- https://developer.apple.com/jp/developer-id/

公開候補は正式な会社勤怠記録ではない。初回試験は隔離アカウントを使用し、既存の記録がある場合はバックアップする。チェックサムは破損や一致の確認であり、発行者署名の代替ではない。

## 更新と旧版への戻し方に関する制約

新版が追加した訂正Journalイベントを保存したデータは、対応していない旧版で読み込めません。更新前に保存フォルダ全体と正常なJSONを保全し、更新後のデータを旧版で直接開いたり、初期化・イベント削除・上書きしたりしないでください。詳細は[障害時保全・復旧手順](RECOVERY_RUNBOOK.md#訂正イベント追加後のバージョン互換性)を参照してください。

## ダウンロード後の候補照合

候補のrunが指すmain SHAを別途取得し、展開したartifactディレクトリを `python3 scripts/release/verify_worktime_candidate.py --directory <artifact> --version 1.0.0 --source-sha <reviewed-main-sha>` で照合する。manifestの全フィールド、ファイル集合、SHA256SUMSの正確な内容、ZIP実バイトのdigestを検証する。これはZIP内容の署名検査や配布元の真正性の代替ではない。macOSで展開後のcodesignとInfo.plist、architecture、実機起動を別途確認する。自動候補は公開承認ではない。

## CIによるRCのDraft登録

mainの候補生成成功後、独立jobが同じrun/attemptのartifact ID、GitHub APIのdigest・repository・source SHA、外側ZIPの実バイト、許可された3ファイル、内側ZIPのchecksumを再検証する。`vX.Y.Z-rc.<run_number>.<run_attempt>` を対象SHAに固定したDraft Pre-releaseとして登録し、ZIP、SHA256SUMS、candidate.jsonを添付する。再試行は別RCとし、既存tag・releaseを上書きしない。失敗時に部分Draftが残る可能性があり、公開せず内容を確認する。登録jobのみcontents: write、候補作成はread-only。公開、正式タグ、Latest、Homebrew、公証は自動化しない。全main CIと実機・P0受入証跡を確認してから手動公開する。Draftのassetは変更可能なため公開前に再検証する。

## 実機での独立照合（起動前）

GitHub Releases APIの対象ZIPのdigestを、ダウンロードしたmanifestとは別に確認し、
64桁の小文字SHA256（sha256:接頭辞なし）を指定して照合する。
対象SHA・versionと独立digestが一致しない場合は展開・起動しない。

```bash
python3 scripts/release/verify_worktime_candidate.py \
  --directory <candidate-directory> --version 1.0.0 --source-sha <reviewed-main-sha> \
  --expected-archive-sha256 <independently-verified-zip-sha256>
```

照合後に隔離した新規フォルダへ展開し、同じコマンドに
`--bundle <extracted-directory>/SchneeWorktime.app` を追加する。
plistの識別情報、ZIP内の全バンドル通常ファイルと展開後の実バイト、architecture、ad-hoc署名を検証する。
現行配布はInfo.plist・単一実行ファイル・任意のCodeResourcesのみを許可する。未知のファイル/ディレクトリ/リンク、PlugIns（Widget等）、Frameworksを拒否する。RC生成時にも同じ検証を実行する。AppleDouble等のバンドル外メタデータを含む一般ZIPの安全な展開を保証するものではない。
このモードはmacOS専用で、自動展開・起動・インストール・DB操作・公開はしない。
署名の検証は発行者認証やApple公証を意味しない。通知、保存、復旧、実機受入は別途記録する。

証跡台帳のsource_shaは検証対象の固定SHAを指す。台帳を同じsource SHAのコミット内に
書き戻すとコミットSHAが変わるため、受入証跡は対象SHAを固定した別ファイルとして保持し、
`audit_worktime_release.py --evidence <evidence-file> --require-complete --source-sha <reviewed-main-sha>`
で照合する。証跡の実在・内容は独立承認者が確認する。
