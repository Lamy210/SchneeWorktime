# 隔離復旧のプロセス強制終了試験（#112/#114）

`python3 scripts/release/run_worktime_recovery_crash_probe.py` はRelease buildの試験専用WorktimeFaultProbeを起動する。専用の一時ディレクトリに合成勤務記録・外部archiveを新規生成し、実製品のJournalV2IsolatedRecoveryを呼び出す。ホスト上の実勤務DBや通知には触れない。子プロセスは自身のみSIGKILLする。異常終了がシグナルによるものかを親が確認する。

- before: seedトランザクションのCOMMIT直前で強制終了。再起動した別プロセスが隔離候補のみSQLiteで開き、空世代・Checkpointなし・完了マーカーなしを確認。
- after: seed COMMIT、再読込、完了マーカー公開の後に強制終了。別プロセスが候補のrevision/catalog/Checkpointとマーカー存在を確認。
- 親が元のliveファイル集合・archiveのSHA256を強制終了前後と再検証後に比較する。候補は採用しない。

試験専用実行ファイルはSchneeWorktime.appの依存ではなく、RCの製品bundleには含めない。Schema-2 Stress and Performanceに追加。実行結果は未確認。これはOSプロセス停止の試験であり、COMMIT中の任意命令境界、物理電源断、実ENOSPC、ライブ採用、管理消去の強制終了を保証しない。NO-GOは維持。
