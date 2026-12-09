unit SYNC_Blackout_FilterPlugin;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only

// 停電演出の登録とホスト画像の入出力。作業用画像はエフェクトごとに再利用する。

interface

uses
  AviUtl2FilterTypes;

const
  BLACKOUT_REQUIRED_VERSION = 2011600;

// 初回に設定とコールバックを登録し、DLL所有のフィルターテーブルを返す。
function GetBlackoutFilterTable: PFILTER_PLUGIN_TABLE;

implementation

uses
  Winapi.Windows, System.SysUtils, System.SyncObjs,
  Blackout_Effect, Blackout_Lighting, Blackout_LightSource, Blackout_Parameters,
  PluginFilterTable;

type
  TBlackoutSession = class
  private
    FLock: TCriticalSection;
    FPixels: TArray<TPIXEL_RGBA>;
  public
    constructor Create;
    destructor Destroy; override;
    // ホストの入出力と設定をコールバック中だけ借用し、成功時は1を返す。
    function Render(Video: PFILTER_PROC_VIDEO): Byte;
  end;

var
  PluginTableInitialized: Boolean;

constructor TBlackoutSession.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TBlackoutSession.Destroy;
begin
  FLock.Free;
  inherited;
end;

function LastFrameTime(Scene: PSCENE_INFO; FrameTotal: Integer): Double;
begin
  if FrameTotal = 1 then
    Exit(0);
  Result := -1;
  if (FrameTotal > 1) and (Scene <> nil) and (Scene^.Rate > 0) and (Scene^.Scale > 0) then
    Result := (FrameTotal - 1) * (Scene^.Scale / Scene^.Rate);
end;

function TBlackoutSession.Render(Video: PFILTER_PROC_VIDEO): Byte;
var
  Obj: POBJECT_INFO;
  PixelCount: Int64;
  Settings: TBlackoutSettings;
  LightSettings: TBlackoutLightSettings;
  Light: TBlackoutLightFrame;
  Amount: Double;
  NeedsBlackout, ShowSource, ShowFlame: Boolean;
begin
  Obj := Video^.Object_;
  if (Obj^.Width <= 0) or (Obj^.Height <= 0) then
    Exit(1);
  Settings := ReadBlackoutSettings;
  Amount := BlackoutAmount(Settings, Obj^.Time, LastFrameTime(Video^.Scene, Obj^.FrameTotal));
  LightSettings := ReadLightSettings;
  NeedsBlackout := (Amount > 0) and ((Settings.Ambient < 1) or (Settings.TintStrength > 0));
  ShowSource := LightSettings.ShowSource and (LightSettings.Kind <> blNone);
  ShowFlame := ShowSource and (LightSettings.Kind = blCandle) and
    (Amount > 0) and (LightSettings.Strength > 0) and (LightSettings.Candle.FlameHeight > 0);
  if not (NeedsBlackout or ShowSource) then
    Exit(1);

  Result := 0;
  if not Assigned(Video^.GetImageData) or not Assigned(Video^.SetImageData) then
    Exit;
  PixelCount := Int64(Obj^.Width) * Obj^.Height;
  if PixelCount > MaxInt div SizeOf(TPIXEL_RGBA) then
    Exit;

  if NeedsBlackout or ShowFlame then
    Light := PrepareBlackoutLight(LightSettings, Obj^.Width, Obj^.Height, Obj^.Time);
  FLock.Acquire;
  try
    SetLength(FPixels, NativeInt(PixelCount));
    Video^.GetImageData(@FPixels[0]);
    if NeedsBlackout then
      ApplyBlackout(@FPixels[0], Obj^.Width, Obj^.Height, Settings, Amount, Light);
    if ShowSource then
      DrawLightSource(@FPixels[0], Obj^.Width, Obj^.Height, LightSettings, Amount);
    if ShowFlame then
      Light.DrawFlame(@FPixels[0], Obj^.Width, Obj^.Height, Amount);
    Video^.SetImageData(@FPixels[0], Obj^.Width, Obj^.Height);
    Result := 1;
  finally
    FLock.Release;
  end;
end;

function BlackoutProcVideo(Video: PFILTER_PROC_VIDEO): Byte; cdecl;
begin
  Result := 0;
  if (Video = nil) or (Video^.Object_ = nil) or (Video^.UserData = nil) then
    Exit;
  try
    Result := TBlackoutSession(Video^.UserData).Render(Video);
  except
    on E: Exception do
      OutputDebugString(PWideChar('SYNC_Blackout render: ' + E.Message));
  end;
end;

function BlackoutCreate(EffectID: Int64): Pointer; cdecl;
begin
  Result := nil;
  try
    Result := TBlackoutSession.Create;
  except
    // 確保に失敗した場合はホストへnilを返す。
  end;
end;

procedure BlackoutDestroy(EffectID: Int64; UserData: Pointer); cdecl;
begin
  try
    TBlackoutSession(UserData).Free;
  except
    // 解放時の例外をホストへ伝播させない。
  end;
end;

function GetBlackoutFilterTable: PFILTER_PLUGIN_TABLE;
begin
  if not PluginTableInitialized then
  begin
    SetupPluginTable(FILTER_FLAG_VIDEO or FILTER_FLAG_FILTER or FILTER_FLAG_USERDATA,
      '停電演出', 'SYNC', '停電演出 / SYNC_Blackout v1.0.0', BlackoutProcVideo, nil);
    RegisterBlackoutParameters;
    GetPluginTable^.Func_Create := BlackoutCreate;
    GetPluginTable^.Func_Destroy := BlackoutDestroy;
    PluginTableInitialized := True;
  end;
  Result := GetPluginTable;
end;

end.
