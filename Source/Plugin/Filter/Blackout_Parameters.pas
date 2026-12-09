unit Blackout_Parameters;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only

// 停電演出の標準設定項目を登録し、ホストから現在の設定値を読み取る。

interface

uses
  Blackout_Effect, Blackout_Lighting;

// DLL所有の設定項目を初期値で登録する。
procedure RegisterBlackoutParameters;

// AviUtl2が現在のフレーム用に設定した値を取得する。ホストの値は変更しない。
function ReadBlackoutSettings: TBlackoutSettings;

// 現在の灯りと光源の表示設定を取得する。ホストの値は変更しない。
function ReadLightSettings: TBlackoutLightSettings;

implementation

uses
  System.Math, AviUtl2FilterTypes, PluginFilterTable;

const
  ModeItems: array[0..3] of TFILTER_ITEM_SELECT_ITEM = (
    (Name: '停電'; Value: Ord(bmPowerLoss)),
    (Name: '停電中'; Value: Ord(bmBlackout)),
    (Name: '復旧'; Value: Ord(bmRecovery)),
    (Name: nil; Value: 0)
  );
  StyleItems: array[0..3] of TFILTER_ITEM_SELECT_ITEM = (
    (Name: '瞬時'; Value: Ord(bsInstant)),
    (Name: '点滅'; Value: Ord(bsFlicker)),
    (Name: 'フェード'; Value: Ord(bsFade)),
    (Name: nil; Value: 0)
  );

  LightItems: array[0..3] of TFILTER_ITEM_SELECT_ITEM = (
    (Name: 'なし'; Value: Ord(blNone)),
    (Name: '懐中電灯'; Value: Ord(blFlashlight)),
    (Name: 'ロウソク'; Value: Ord(blCandle)),
    (Name: nil; Value: 0)
  );

var
  EffectGroup, TimeGroup, ImageGroup, ExtraGroup, LightGroup,
    FlashlightGroup, CandleGroup: TFILTER_ITEM_GROUP;
  ModeItem, StyleItem: TFILTER_ITEM_SELECT;
  DelayItem, DurationItem, AmbientItem, ThresholdItem, RetentionItem,
    TintStrengthItem, ReliefItem: TFILTER_ITEM_TRACK;
  TintItem: TFILTER_ITEM_COLOR;
  LightItem: TFILTER_ITEM_SELECT;
  ShowSourceItem: TFILTER_ITEM_CHECK;
  LightStrengthItem, SourceScaleItem, FlashXItem, FlashYItem, FlashZItem, FlashRXItem,
    FlashRYItem, FlashRZItem, FlashCenterXItem, FlashCenterYItem, FlashCenterZItem,
    BeamAngleItem, CandleXItem, CandleYItem,
    CandleRadiusItem, FlameHeightItem: TFILTER_ITEM_TRACK;

procedure RegisterBlackoutParameters;
begin
  AddGroup(EffectGroup, '演出設定', 1);
  AddSelect(ModeItem, '動作モード', Ord(bmPowerLoss), @ModeItems[0]);
  AddSelect(StyleItem, '演出方法', Ord(bsInstant), @StyleItems[0]);

  AddGroup(TimeGroup, '時間設定（秒）', 1);
  AddTrack(DelayItem, '演出開始までの時間', 0.10, 0, 600, 0.01);
  AddTrack(DurationItem, '演出時間', 0.60, 0, 600, 0.01);

  AddGroup(ImageGroup, '画像処理設定', 1);
  AddTrack(AmbientItem, '停電時輝度', 10, 0, 100, 1);
  AddTrack(ThresholdItem, '輝度しきい値', 72, 0, 100, 1);
  AddTrack(RetentionItem, '高輝度部分の残存強度', 72, 0, 100, 1);
  AddColor(TintItem, '加算色', $C4, $5E, $36);
  AddTrack(TintStrengthItem, '加算色の適用強度', 12, 0, 100, 1);

  AddGroup(ExtraGroup, '追加演出設定', 0);
  AddTrack(ReliefItem, '一時復電強度', 35, 0, 100, 1);

  AddGroup(LightGroup, '灯り', 1);
  AddSelect(LightItem, '灯りの種類', Ord(blNone), @LightItems[0]);
  AddTrack(LightStrengthItem, '灯りの強さ', 100, 0, 100, 1);
  AddCheck(ShowSourceItem, '光源を表示', 1);
  AddTrack(SourceScaleItem, '光源の拡大率', 100, 10, 400, 0.1);

  AddGroup(FlashlightGroup, '懐中電灯', 0);
  AddTrack(FlashXItem, '光源 X', 0, -8192, 8192, 0.1);
  AddTrack(FlashYItem, '光源 Y', 200, -8192, 8192, 0.1);
  AddTrack(FlashZItem, '光源 Z', 400, 1, 8192, 0.1);
  AddTrack(FlashRXItem, '回転 X', -26.6, -360, 360, 0.1);
  AddTrack(FlashRYItem, '回転 Y', 0, -360, 360, 0.1);
  AddTrack(FlashRZItem, '回転 Z', 0, -360, 360, 0.1);
  AddTrack(BeamAngleItem, '照射角', 36, 1, 140, 0.1);
  AddTrack(FlashCenterXItem, '中心 X', 0, -8192, 8192, 0.1);
  AddTrack(FlashCenterYItem, '中心 Y', 0, -8192, 8192, 0.1);
  AddTrack(FlashCenterZItem, '中心 Z', 0, -8192, 8192, 0.1);

  AddGroup(CandleGroup, 'ロウソク', 0);
  AddTrack(CandleXItem, '炎の付け根 X', 0, -8192, 8192, 0.1);
  AddTrack(CandleYItem, '炎の付け根 Y', 80, -8192, 8192, 0.1);
  AddTrack(CandleRadiusItem, '照明範囲', 180, 0, 4096, 1);
  AddTrack(FlameHeightItem, '炎の高さ', 92, 0, 1024, 1);
end;

function TrackValue(const Item: TFILTER_ITEM_TRACK): Double; inline;
begin
  if IsNan(Item.Value) then
    Exit(Item.S);
  Result := EnsureRange(Item.Value, Item.S, Item.E);
end;

function ReadBlackoutSettings: TBlackoutSettings;
begin
  Result.Mode := TBlackoutMode(EnsureRange(ModeItem.Value,
    Ord(Low(TBlackoutMode)), Ord(High(TBlackoutMode))));
  Result.Style := TBlackoutStyle(EnsureRange(StyleItem.Value,
    Ord(Low(TBlackoutStyle)), Ord(High(TBlackoutStyle))));
  Result.Delay := TrackValue(DelayItem);
  Result.Duration := TrackValue(DurationItem);
  Result.Ambient := TrackValue(AmbientItem) / 100;
  Result.Threshold := TrackValue(ThresholdItem) / 100;
  Result.Retention := TrackValue(RetentionItem) / 100;
  Result.TintStrength := TrackValue(TintStrengthItem) / 100;
  Result.Relief := TrackValue(ReliefItem) / 100;
  Result.TintR := TintItem.R;
  Result.TintG := TintItem.G;
  Result.TintB := TintItem.B;
end;

function ReadLightSettings: TBlackoutLightSettings;
begin
  Result := Default(TBlackoutLightSettings);
  Result.Kind := TBlackoutLightKind(EnsureRange(LightItem.Value,
    Ord(Low(TBlackoutLightKind)), Ord(High(TBlackoutLightKind))));
  Result.Strength := TrackValue(LightStrengthItem) / 100;
  Result.ShowSource := ShowSourceItem.Value <> 0;
  Result.SourceScale := TrackValue(SourceScaleItem) / 100;
  if (Result.Strength <= 0) and not Result.ShowSource then
    Exit;

  case Result.Kind of
    blFlashlight:
      begin
        Result.Flashlight.X := TrackValue(FlashXItem);
        Result.Flashlight.Y := TrackValue(FlashYItem);
        Result.Flashlight.Z := TrackValue(FlashZItem);
        Result.Flashlight.RX := TrackValue(FlashRXItem);
        Result.Flashlight.RY := TrackValue(FlashRYItem);
        Result.Flashlight.RZ := TrackValue(FlashRZItem);
        Result.Flashlight.BeamAngle := TrackValue(BeamAngleItem);
        Result.Flashlight.Center.X := TrackValue(FlashCenterXItem);
        Result.Flashlight.Center.Y := TrackValue(FlashCenterYItem);
        Result.Flashlight.Center.Z := TrackValue(FlashCenterZItem);
      end;
    blCandle:
      begin
        Result.Candle.X := TrackValue(CandleXItem);
        Result.Candle.Y := TrackValue(CandleYItem);
        Result.Candle.Radius := TrackValue(CandleRadiusItem);
        Result.Candle.FlameHeight := TrackValue(FlameHeightItem);
      end;
  end;
end;

end.
