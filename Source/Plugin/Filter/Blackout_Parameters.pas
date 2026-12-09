unit Blackout_Parameters;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only

// 停電演出の標準設定項目を登録し、ホストから現在の設定値を読み取る。

interface

uses
  Blackout_Effect;

// DLL所有の設定項目を初期値で登録する。
procedure RegisterBlackoutParameters;

// AviUtl2が現在のフレーム用に設定した値を取得する。ホストの値は変更しない。
function ReadBlackoutSettings: TBlackoutSettings;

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

var
  EffectGroup, TimeGroup, ImageGroup, ExtraGroup: TFILTER_ITEM_GROUP;
  ModeItem, StyleItem: TFILTER_ITEM_SELECT;
  DelayItem, DurationItem, AmbientItem, ThresholdItem, RetentionItem,
    TintStrengthItem, ReliefItem: TFILTER_ITEM_TRACK;
  TintItem: TFILTER_ITEM_COLOR;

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

end.
