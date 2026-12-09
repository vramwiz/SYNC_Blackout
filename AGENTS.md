# SYNC_Blackout の作業規則

- 作業開始時に note.md を読む。操作と現在の機能は README.md を参照する。
- 本番は SYNC_Blackout.dproj / SYNC_Blackout.auf2 の1つ。通常のビルドと検査はコマンドラインで行い、検査には本番 AUF2 を使う。
- Delphi 37.0 の rsvars.bat を呼び、MSBuild で Win64 Debug / Release をこの順でビルドする。警告とエラー、本体ファイルの更新を確認する。
- ユニットを追加するときは .dpr の in と .dproj の DCCReference を更新し、必要な検索パスを登録する。
- 日本語を含む .pas / .dpr / .ps1 は UTF-8 BOM 付き、CRLF。ユニット先頭に目的と責務を書き、公開処理の入出力・副作用・所有権を記載する。
- SDK 型の ABI と Delphi の DLL 境界を守る。ホスト所有ポインターの借用はコールバック中に限る。
- IDE と AviUtl2 の画面操作は依頼があるときに行う。参照元のソース、ユーザーの AUP2、他のプラグインは維持する。
- setup は SYNC_WeatherFX のフォルダーをそのまま複製したもの。配布用の変更は個別の依頼に従う。
