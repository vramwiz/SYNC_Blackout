# SYNC_Blackout 作業ノート

## プロジェクトの前提

- 作業フォルダーは V:\DelphiProg\SYNC_Blackout。プロジェクト名は SYNC_Blackout、グループは SYNC、日本語プラグイン名は「停電演出」。
- V:\DelphiProg\SYNC_WeatherFX から Delphi プロジェクト設定、DLL の公開関数、SDK 型定義、フィルターテーブル登録、リソース、ライセンスを継承する。プロジェクト GUID は新規。
- 本番は SYNC_Blackout.dproj / SYNC_Blackout.auf2 の1つ。操作と機能は [README.md](README.md) を参照する。

## ビルド

Delphi 37.0 / Win64。プロジェクトルートで rsvars.bat を呼び、MSBuild で Debug、Release の順にビルドする。警告・エラーと AUF2 の更新を確認する。IDE では SYNC_Blackout.dproj を開く。

~~~powershell
New-Item -ItemType Directory -Path Win64\BuildLogs -Force | Out-Null
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Blackout.dproj /t:Rebuild /p:Config=Debug /p:Platform=Win64 /fl /flp:"logfile=Win64\BuildLogs\Debug.log;verbosity=normal;encoding=UTF-8"'
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Blackout.dproj /t:Rebuild /p:Config=Release /p:Platform=Win64 /fl /flp:"logfile=Win64\BuildLogs\Release.log;verbosity=normal;encoding=UTF-8"'
~~~

- 出力先は Debug / Release 共通で C:\ProgramData\aviutl2\Plugin\SYNC_Blackout\。ビルド後イベントで DLL を AUF2 にコピーし、DLL を削除する。Release では RSM も削除する。最後の Release ビルドで配置先を更新する。
- DCU は Win64\Debug\DCU / Win64\Release\DCU。デバッガーホストは参照元の実際の .dproj に合わせ、Debug は D:\aviutl2_v2.1.16\aviutl2.exe、Release は D:\aviutl2_v2.1.17\aviutl2.exe。
- ユニットを追加するときは .dpr の in と .dproj の DCCReference を両方更新する。検索パスは Source\Common、Source\Lib、Source\Lib\FilterTable、Source\Plugin\Filter。
- IDE で開いている .dpr / .dproj を外部から更新した場合は、IDE で開き直して参照を読み込む。MSBuild の成功と IDE 内での表示確認は別に記録する。

## ソース配置

- SYNC_Blackout.dpr は最低対応バージョン、登録関数、DLL の公開関数を持つ。
- Source/Plugin/Filter/SYNC_Blackout_FilterPlugin.pas は登録とホスト画像の入出力を担当する。フィルターごとに画像バッファを1つ確保し、再利用する。
- Source/Plugin/Filter/Blackout_Parameters.pas は AviUtl2 の標準設定項目を登録し、描画時に設定を読み取る。
- Source/Common/Blackout_Effect.pas は時間制御と画素処理を担当する。Rec.709 の係数を近似して輝度を求め、しきい値の前後10ポイントで補間する。256階調の係数をフレームごとに用意し、画素処理では整数演算を使う。
- Source/Lib/AviUtl2FilterTypes.pas と Source/Lib/FilterTable/PluginFilterTable.pas は参照元からそのまま引き継いだ共通ユニット。

## コメント・分割・文字コード

- ユニット先頭に目的と責務を書く。公開処理の入出力、重要な副作用、所有権、有効範囲を必要に応じて記載する。
- 日本語を含む .pas / .dpr / Windows PowerShell 用 .ps1 は UTF-8 BOM 付き、CRLF。
- 1ユニット約1,500行を目安に責務で分ける。UI・描画・データ処理を分け、フォームの .pas と .dfm は同じフォルダーに置く。
- SDK 型の順序・サイズ・配置を変えるときは公式定義と照合する。ホスト所有ポインターの借用はコールバック中に限り、Delphi 例外は DLL 境界で捕捉する。

## 検査と配布

- 通常のビルド・検査はコマンドラインで行い、本番の AUF2 を検査用 EXE から読み込む。IDE と AviUtl2 の画面操作は依頼があるときに行う。
- setup は SYNC_WeatherFX からフォルダーごと複製した。WeatherFX 用の配布バッチ、PowerShell、説明書、カタログ、既存 ZIP の5ファイルを含む。Blackout 向け配布設定は別途作業する。

## 2026-11-28 初回実装と検査

- 初期値は「停電」「瞬時」、開始まで0.10秒、演出時間0.60秒、停電時輝度10%、しきい値72%、高輝度部分の残存強度72%、加算色 #365EC4、適用強度12%。追加演出は「一時復電強度」で、初期値は35%。
- Win64 Debug / Release の Rebuild は両方とも警告0・エラー0。ビルドログは Win64/BuildLogs。
- Win64/Verification/BlackoutVerify.exe から両構成の本番 AUF2 を読み込み、それぞれ180フレーム呼び出した。公開関数、登録と標準項目、通常状態の素通し、しきい値の連続性、ハイライト、加算色、透明度、各モードの終端、0秒と短い配置、周期とシークの再現性を確認した。検査ソースと Debug / Release のログは同フォルダーにある。検証はコマンドラインで実施した。
- 最終配置は Release。サイズは 1643520 バイト、SHA-256 は C3414572A068EA6F12D596087D1C9DC304A3EB2CDE4DF3478888BEDB1AF1CB87。配置先には SYNC_Blackout.auf2 がある。
- setup の5ファイルはコピー元と SHA-256 が一致した。
