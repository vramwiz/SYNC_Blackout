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

## 2026-12-09 灯りの追加

- 「停電演出」に「灯りの種類」を追加した。初期値は「なし」。照らされた画素は停電処理後の RGB と入力 RGB を混ぜ、照明が最大の部分では入力 RGB をそのまま使う。
- Source/Common/Blackout_Lighting.pas が照射範囲と炎の描画を担当する。懐中電灯は光源 XYZ と回転 XYZ から決まる円錐を映像面に投影する。ロウソクは SYNC_FireFX のろうそくプリセットの炎形と色を参照し、付け根と時刻から周囲の灯りと炎を計算する。
- Delphi 37.0 / MSBuild で Win64 Debug、Release の順に Rebuild し、両方とも警告0・エラー0。BlackoutVerify.exe で各本番 AUF2 を201フレーム検査した。既存の停電演出に加え、XYZ の位置と回転、照射角、元の色への復元、炎のアルファ合成、シークを確認した。
- AviUtl2 が配置済み AUF2 をロード中だったため、DCC_ExeOutput をビルド時に上書きし、Win64/Verification/Debug と Win64/Verification/Release に出力した。Release は 1656320 バイト、SHA-256 は F882B4B1E73616BB0C6F33E33A27B62C3545794D48F4B3486094E39718885740。ProgramData への上書きは保留。

## 2026-12-09 光源の表示と3Dモデル

- 「光源を表示」（初期値オン）と「光源の拡大率」（初期値100%、範囲10〜400%）を「灯り」に追加した。表示をオフにすると本体と炎が隠れる。消灯中や復旧後も本体の表示が可能。
- Source/Common/Blackout_LightSource.pas で懐中電灯とロウソクの本体をメッシュ化し、深度付きの正射影で合成する。懐中電灯は照射と姿勢を共有する。ロウソクの炎は2Dで描画する。拡大率は本体と炎に適用し、照射位置と照射範囲は照明の設定に従う。
- Win64 Debug、Release の順に Rebuild し、両方とも警告0・エラー0。BlackoutVerify.exe で各本番 AUF2 を213フレーム検査した。光源の表示切替、回転、拡大縮小、消灯、透過部分への合成と描画領域の端を含む。
- Release は Win64/Verification/Release/SYNC_Blackout.auf2、1674240 バイト。SHA-256 は 67535A283DF33EA9268EE7124566C53526EE4A7B532D993B8F465A1ECB226822。AviUtl2 が既存版をロード中で ProgramData への上書きは保留。描画見本は Win64/Verification/Previews/LightSources.png。

## 2026-12-09 懐中電灯の回転中心

- 「懐中電灯」に「中心 X・Y・Z」を追加した。回転前のレンズからのオフセットで、初期値は各0。3D本体と照射円錐は、同じ回転中心で求めたレンズ位置と姿勢を使う。
- Win64 Debug、Release の順に Rebuild し、両方とも警告0・エラー0。各本番 AUF2 を222フレーム検査した。XYZの回転中心、回転なしでの位置、3D本体と照射範囲の一致、光源の拡大率と照射位置の独立を確認した。
- 配置先の Release AUF2 を更新し、配置済みファイルも222フレーム検査した。1674752 バイト、SHA-256 は 7A4A3DBEB98836F7ECD411E0FAE85CC3F3040D616DBADA3A8D073A17BD198E61。
