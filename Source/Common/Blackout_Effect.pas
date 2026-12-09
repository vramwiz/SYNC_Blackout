unit Blackout_Effect;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only

// タイムライン時刻から停電の強さを求め、輝度に応じて入力画像のRGBを補正する。

interface

uses
  AviUtl2FilterTypes, Blackout_Lighting;

type
  TBlackoutMode = (bmPowerLoss, bmBlackout, bmRecovery);
  TBlackoutStyle = (bsInstant, bsFlicker, bsFade);

  TBlackoutSettings = record
    Mode: TBlackoutMode;
    Style: TBlackoutStyle;
    Delay, Duration: Double; // 秒
    Ambient, Threshold, Retention, TintStrength, Relief: Double; // 0..1
    TintR, TintG, TintB: Byte;
  end;

// 配置内の経過秒と最後に表示されるフレームの時刻から停電の強さ (0..1) を返す。
// LastFrameTime が負の場合は配置の長さを使わない。描画順序には依存しない。
function BlackoutAmount(const Settings: TBlackoutSettings;
  Time, LastFrameTime: Double): Double;

// 借用中の Width × Height 画像をその場で補正し、照らされた範囲を入力色に戻す。
// アルファと完全透明画素は書き換えず、画像は保持しない。
procedure ApplyBlackout(Pixel: PPIXEL_RGBA; Width, Height: Integer;
  const Settings: TBlackoutSettings; Amount: Double; const Light: TBlackoutLightFrame);

implementation

uses
  System.Math, System.Types;

const
  MIN_PERIOD = 0.01;
  TIME_EPSILON = 1E-9;
  CHANNEL_SCALE = 1024;
  THRESHOLD_SOFTNESS = 0.10;

function SmoothStep(Value: Double): Double; inline;
begin
  Value := EnsureRange(Value, 0.0, 1.0);
  Result := Value * Value * (3 - 2 * Value);
end;

// 窓の両端で値と傾きが0になる明滅。ピークは1。
function Pulse(Phase, Start, Width: Double): Double;
var
  Position, Envelope: Double;
begin
  Position := (Phase - Start) / Width;
  if (Position <= 0) or (Position >= 1) then
    Exit(0);
  Envelope := 4 * Position * (1 - Position);
  Result := Sqr(Envelope);
end;

function TransitionFlicker(Progress: Double): Double;
var
  Fade, DarkPulse, LightPulse: Double;
begin
  Fade := SmoothStep(Progress);
  DarkPulse := 0.92 * Pulse(Progress, 0.08, 0.26) +
               0.86 * Pulse(Progress, 0.52, 0.18);
  LightPulse := 0.90 * Pulse(Progress, 0.33, 0.20) +
                0.80 * Pulse(Progress, 0.69, 0.22);
  Result := Fade + (1 - Fade) * DarkPulse - Fade * LightPulse;
end;

function CycleVariation(Cycle: Int64): Cardinal;
var
  Bits: Cardinal;
begin
  // 32ビットの積の下位を明示的に使用し、Debugのオーバーフロー検査にも対応する。
  Bits := Cardinal(Cycle and $FFFFFFFF);
  Bits := Bits xor (Bits shr 16);
  Bits := Cardinal((UInt64(Bits) * $7FEB352D) and $FFFFFFFF);
  Bits := Bits xor (Bits shr 15);
  Bits := Cardinal((UInt64(Bits) * $846CA68B) and $FFFFFFFF);
  Result := Bits xor (Bits shr 16);
end;

function HeldBlackoutAmount(const Settings: TBlackoutSettings;
  Time, LastFrameTime: Double): Double;
var
  Period, CyclePosition, Phase, Lift, PulseStart, PulseWidth: Double;
  Variation: Cardinal;
begin
  Result := 1;
  if (Settings.Style = bsInstant) or (Settings.Duration <= 0) or
    (Settings.Relief <= 0) or (Time <= Settings.Delay) then
    Exit;

  Period := Max(MIN_PERIOD, Settings.Duration);
  CyclePosition := (Time - Settings.Delay) / Period;
  // この範囲を越えると1周期内の端数を十分な精度で表現できない。
  if CyclePosition >= 1.0E12 then
    Exit;
  Phase := Frac(CyclePosition);
  if Settings.Style = bsFade then
    Lift := Pulse(Phase, 0, 1)
  else
  begin
    // 再生履歴を持たず、周期番号から位置・幅・強さを求める。
    Variation := CycleVariation(Trunc(CyclePosition) + 1);
    PulseStart := 0.12 + 0.46 * ((Variation and $FF) / 255);
    PulseWidth := 0.24 + 0.16 * (((Variation shr 8) and $FF) / 255);
    Lift := Pulse(Phase, PulseStart, PulseWidth) *
            (0.62 + 0.38 * (((Variation shr 16) and $FF) / 255));
  end;

  // 周期途中で配置を切っても、最後は復旧前と同じ停電状態に揃える。
  if LastFrameTime >= 0 then
    Lift := Lift * SmoothStep((LastFrameTime - Time) / Min(0.12, Period * 0.22));
  Result := 1 - Lift * Settings.Relief;
end;

function BlackoutAmount(const Settings: TBlackoutSettings;
  Time, LastFrameTime: Double): Double;
var
  EndTime, Progress: Double;
begin
  if IsNan(Time) or IsInfinite(Time) then
    Time := 0;

  if Settings.Mode = bmBlackout then
    Exit(HeldBlackoutAmount(Settings, Time, LastFrameTime));

  Progress := 0;
  if Time >= Settings.Delay then
  begin
    EndTime := Settings.Delay + Settings.Duration;
    if LastFrameTime >= Settings.Delay then
      EndTime := Min(EndTime, LastFrameTime);
    if (Settings.Style = bsInstant) or (Time >= EndTime - TIME_EPSILON) then
      Progress := 1
    else
    begin
      Progress := (Time - Settings.Delay) / (EndTime - Settings.Delay);
      if Settings.Style = bsFlicker then
        Progress := TransitionFlicker(Progress)
      else
        Progress := SmoothStep(Progress);
    end;
  end;

  if Settings.Mode = bmRecovery then
    Result := 1 - Progress
  else
    Result := Progress;
end;

type
  TLumaCorrection = record
    Gain, AddR, AddG, AddB: Integer;
  end;
  TLumaCorrections = array[Byte] of TLumaCorrection;

function CorrectChannel(Value: Byte; Gain, Add: Integer): Byte; inline;
var
  Corrected: Integer;
begin
  Corrected := (Integer(Value) * Gain + Add + CHANNEL_SCALE div 2) div CHANNEL_SCALE;
  if Corrected > High(Byte) then
    Corrected := High(Byte);
  Result := Byte(Corrected);
end;

procedure CorrectPixel(var Pixel: TPIXEL_RGBA; const Corrections: TLumaCorrections); inline;
var
  Luma: Integer;
  Correction: ^TLumaCorrection;
begin
  // Rec.709 の輝度係数を 256 分率で近似する。
  Luma := (54 * Integer(Pixel.R) + 183 * Integer(Pixel.G) +
    19 * Integer(Pixel.B) + 128) shr 8;
  Correction := @Corrections[Luma];
  Pixel.R := CorrectChannel(Pixel.R, Correction^.Gain, Correction^.AddR);
  Pixel.G := CorrectChannel(Pixel.G, Correction^.Gain, Correction^.AddG);
  Pixel.B := CorrectChannel(Pixel.B, Correction^.Gain, Correction^.AddB);
end;

procedure CorrectSpan(var Pixel: PPIXEL_RGBA; Count: NativeInt;
  const Corrections: TLumaCorrections);
begin
  while Count > 0 do
  begin
    if Pixel^.A <> 0 then
      CorrectPixel(Pixel^, Corrections);
    Inc(Pixel);
    Dec(Count);
  end;
end;

function RestoreChannel(Dark, Original: Byte; Weight: Integer): Byte; inline;
begin
  Result := (Dark * (LIGHT_WEIGHT_SCALE - Weight) + Original * Weight +
    LIGHT_WEIGHT_SCALE div 2) div LIGHT_WEIGHT_SCALE;
end;

procedure ApplyBlackout(Pixel: PPIXEL_RGBA; Width, Height: Integer;
  const Settings: TBlackoutSettings; Amount: Double; const Light: TBlackoutLightFrame);
var
  Corrections: TLumaCorrections;
  Area: TRect;
  Luma, X, Y, Weight: Integer;
  Mask, Gain, Tint: Double;
  Original: TPIXEL_RGBA;
begin
  // 補間と色の係数を輝度ごとに計算し、画素ループは整数演算だけで処理する。
  for Luma := 0 to High(Byte) do
  begin
    Mask := SmoothStep((Luma / 255 - Settings.Threshold + THRESHOLD_SOFTNESS) /
      (2 * THRESHOLD_SOFTNESS));
    Gain := 1 - Amount * (1 - Settings.Ambient) * (1 - Settings.Retention * Mask);
    Tint := Amount * Settings.TintStrength * (0.15 + 0.85 * Mask) * CHANNEL_SCALE;
    Corrections[Luma].Gain := Round(Gain * CHANNEL_SCALE);
    Corrections[Luma].AddR := Round(Settings.TintR * Tint);
    Corrections[Luma].AddG := Round(Settings.TintG * Tint);
    Corrections[Luma].AddB := Round(Settings.TintB * Tint);
  end;

  Area := Light.Bounds;
  if Area.IsEmpty then
  begin
    CorrectSpan(Pixel, NativeInt(Width) * Height, Corrections);
    Exit;
  end;

  CorrectSpan(Pixel, NativeInt(Width) * Area.Top, Corrections);
  for Y := Area.Top to Area.Bottom - 1 do
  begin
    CorrectSpan(Pixel, Area.Left, Corrections);
    for X := Area.Left to Area.Right - 1 do
    begin
      if Pixel^.A <> 0 then
      begin
        Weight := Light.RestoreWeight(X, Y);
        if Weight < LIGHT_WEIGHT_SCALE then
        begin
          Original := Pixel^;
          CorrectPixel(Pixel^, Corrections);
          if Weight > 0 then
          begin
            Pixel^.R := RestoreChannel(Pixel^.R, Original.R, Weight);
            Pixel^.G := RestoreChannel(Pixel^.G, Original.G, Weight);
            Pixel^.B := RestoreChannel(Pixel^.B, Original.B, Weight);
          end;
        end;
      end;
      Inc(Pixel);
    end;
    CorrectSpan(Pixel, Width - Area.Right, Corrections);
  end;
  CorrectSpan(Pixel, NativeInt(Width) * (Height - Area.Bottom), Corrections);
end;

end.
