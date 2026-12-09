unit Blackout_Lighting;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only

// 懐中電灯の円錐と映像面の交差、ロウソクの照明と炎をフレームごとに計算する。

interface

uses
  System.Types, AviUtl2FilterTypes;

const
  LIGHT_WEIGHT_SCALE = 1024;

type
  TBlackoutLightKind = (blNone, blFlashlight, blCandle);

  TLightVector = record
    X, Y, Z: Double;
  end;

  TFlashlightOrientation = record
    Right, Down, Back: TLightVector;
  end;

  TFlashlightSettings = record
    X, Y, Z: Double;
    Center: TLightVector; // 回転前のレンズ位置から回転中心までの変位。
    RX, RY, RZ, BeamAngle: Double; // 度。BeamAngle は円錐の全角。
  end;

  TFlashlightPose = record
    Lens: TLightVector;
    Orientation: TFlashlightOrientation;
  end;

  TCandleSettings = record
    X, Y, Radius, FlameHeight: Double;
  end;

  TBlackoutLightSettings = record
    Kind: TBlackoutLightKind;
    Strength: Double; // 0..1
    ShowSource: Boolean;
    SourceScale: Double; // 1 = 100%
    Flashlight: TFlashlightSettings;
    Candle: TCandleSettings;
  end;

  TBlackoutLightFrame = record
  private
    FKind: TBlackoutLightKind;
    FStrength: Double;
    FOriginX, FOriginY, FDepth: Double;
    FAxisX, FAxisY, FAxisZ: Double;
    FOuterCos, FInnerCos, FOuterCosSquared, FInnerCosSquared: Double;
    FRadiusSquared: Double;
    FWickY, FFlameHeight, FFlameBend, FFlameSway: Double;
    FBounds: TRect;
  public
    // 照明が届き得る画素の範囲。右端と下端を含まない。
    property Bounds: TRect read FBounds;
    // 範囲内の画素を入力色に戻す割合を 0..LIGHT_WEIGHT_SCALE で返す。
    function RestoreWeight(X, Y: Integer): Integer;
    // ロウソクの炎を借用中の RGBA 画像に合成する。バッファは保持しない。
    procedure DrawFlame(Pixels: PPIXEL_RGBA; Width, Height: Integer; Blackout: Double);
  end;

// X、Y、Z の順に回転したローカル軸を返す。光軸は Back の逆向き。
function FlashlightOrientation(const Settings: TFlashlightSettings): TFlashlightOrientation;

// 中心座標を支点に回転したレンズ位置とローカル軸を画像中心基準で返す。
function FlashlightPose(const Settings: TFlashlightSettings): TFlashlightPose;

// 借用中のストレート RGBA 画素に、0 より大きく 1 以下の不透明度で色を重ねる。
procedure CompositeLightPixel(var Pixel: TPIXEL_RGBA; R, G, B: Byte; Opacity: Double);

// 画像中心を原点、下を +Y、手前を +Z として照明を準備する。
// Width と Height は正の画素数、Time は配置内の経過秒。再生順序には依存しない。
function PrepareBlackoutLight(const Settings: TBlackoutLightSettings;
  Width, Height: Integer; Time: Double): TBlackoutLightFrame;

implementation

uses
  System.Math;

function SmoothStep(Value: Double): Double; inline;
begin
  Value := EnsureRange(Value, 0.0, 1.0);
  Result := Value * Value * (3 - 2 * Value);
end;

function RasterBounds(Width, Height: Integer;
  Left, Top, Right, Bottom: Double): TRect;
begin
  Result := Rect(Floor(EnsureRange(Left, 0.0, Double(Width))),
    Floor(EnsureRange(Top, 0.0, Double(Height))),
    Ceil(EnsureRange(Right + 1, 0.0, Double(Width))),
    Ceil(EnsureRange(Bottom + 1, 0.0, Double(Height))));
end;

function FlashlightOrientation(const Settings: TFlashlightSettings): TFlashlightOrientation;
var
  SinX, CosX, SinY, CosY, SinZ, CosZ: Double;
begin
  SinCos(DegToRad(Settings.RX), SinX, CosX);
  SinCos(DegToRad(Settings.RY), SinY, CosY);
  SinCos(DegToRad(Settings.RZ), SinZ, CosZ);
  Result.Right.X := CosY * CosZ;
  Result.Right.Y := CosY * SinZ;
  Result.Right.Z := -SinY;
  Result.Down.X := SinX * SinY * CosZ - CosX * SinZ;
  Result.Down.Y := SinX * SinY * SinZ + CosX * CosZ;
  Result.Down.Z := SinX * CosY;
  Result.Back.X := CosX * SinY * CosZ + SinX * SinZ;
  Result.Back.Y := CosX * SinY * SinZ - SinX * CosZ;
  Result.Back.Z := CosX * CosY;
end;

function FlashlightPose(const Settings: TFlashlightSettings): TFlashlightPose;
var
  Basis: TFlashlightOrientation;
  Center: TLightVector;
begin
  Basis := FlashlightOrientation(Settings);
  Center := Settings.Center;
  Result.Orientation := Basis;
  // 回転中心は固定し、そこからレンズまでのベクトルだけを回す。
  Result.Lens.X := Settings.X + (Center.X -
    (Basis.Right.X * Center.X + Basis.Down.X * Center.Y + Basis.Back.X * Center.Z));
  Result.Lens.Y := Settings.Y + (Center.Y -
    (Basis.Right.Y * Center.X + Basis.Down.Y * Center.Y + Basis.Back.Y * Center.Z));
  Result.Lens.Z := Settings.Z + (Center.Z -
    (Basis.Right.Z * Center.X + Basis.Down.Z * Center.Y + Basis.Back.Z * Center.Z));
end;

procedure PrepareFlashlight(var Light: TBlackoutLightFrame;
  const Settings: TFlashlightSettings; Width, Height: Integer);
var
  Pose: TFlashlightPose;
  SinOuter, HalfAngle, Facing, MinFacing, CenterX, CenterY, Spread: Double;
begin
  Pose := FlashlightPose(Settings);
  if Pose.Lens.Z <= 0 then
    Exit;
  Light.FOriginX := (Width - 1) * 0.5 + Pose.Lens.X;
  Light.FOriginY := (Height - 1) * 0.5 + Pose.Lens.Y;
  Light.FDepth := Pose.Lens.Z;
  Light.FAxisX := -Pose.Orientation.Back.X;
  Light.FAxisY := -Pose.Orientation.Back.Y;
  Light.FAxisZ := -Pose.Orientation.Back.Z;
  Facing := -Light.FAxisZ;

  HalfAngle := DegToRad(Settings.BeamAngle * 0.5);
  SinCos(HalfAngle, SinOuter, Light.FOuterCos);
  if Facing <= -SinOuter then
    Exit;
  Light.FInnerCos := Cos(HalfAngle * 0.68);
  Light.FOuterCosSquared := Sqr(Light.FOuterCos);
  Light.FInnerCosSquared := Sqr(Light.FInnerCos);

  // 円錐全体が映像面に向く場合は、光軸との交点を中心に交差範囲を絞る。
  // 円錐が映像面と平行な方向を含む場合、画面端まで届く可能性がある。
  MinFacing := Facing * Light.FOuterCos - Sqrt(Max(0.0, 1 - Sqr(Facing))) * SinOuter;
  if MinFacing <= 1E-6 then
    Light.FBounds := Rect(0, 0, Width, Height)
  else
  begin
    CenterX := Light.FOriginX + Light.FDepth * Light.FAxisX / Facing;
    CenterY := Light.FOriginY + Light.FDepth * Light.FAxisY / Facing;
    Spread := Light.FDepth * SinOuter / (Facing * MinFacing);
    Light.FBounds := RasterBounds(Width, Height, CenterX - Spread,
      CenterY - Spread, CenterX + Spread, CenterY + Spread);
  end;
end;

procedure PrepareCandle(var Light: TBlackoutLightFrame;
  const Settings: TCandleSettings; Width, Height: Integer; Time, SourceScale: Double);
var
  Slow, Fast, Radius, HeightAtTime: Double;
begin
  if IsNan(Time) or IsInfinite(Time) then
    Time := 0;
  Time := EnsureRange(Time, 0.0, 1E7);
  Slow := Sin(2 * Pi * 1.7 * Time);
  Fast := Sin(2 * Pi * 4.3 * Time);
  Light.FOriginX := (Width - 1) * 0.5 + Settings.X;
  Light.FWickY := (Height - 1) * 0.5 + Settings.Y;
  HeightAtTime := Settings.FlameHeight * (1 + 0.075 * Slow + 0.035 * Fast);
  Light.FOriginY := Light.FWickY - 0.30 * HeightAtTime;
  Light.FFlameHeight := HeightAtTime * SourceScale;
  Light.FFlameBend := Light.FFlameHeight * (0.075 * Slow + 0.042 * Fast);
  Light.FFlameSway := Light.FFlameHeight * 0.026 * Fast;
  Radius := Settings.Radius * (1 + 0.042 * Slow + 0.020 * Fast);
  Light.FRadiusSquared := Sqr(Radius);
  if Radius > 0 then
    Light.FBounds := RasterBounds(Width, Height, Light.FOriginX - Radius,
      Light.FOriginY - Radius, Light.FOriginX + Radius, Light.FOriginY + Radius);
end;

function PrepareBlackoutLight(const Settings: TBlackoutLightSettings;
  Width, Height: Integer; Time: Double): TBlackoutLightFrame;
begin
  Result := Default(TBlackoutLightFrame);
  if Settings.Strength <= 0 then
    Exit;
  Result.FKind := Settings.Kind;
  Result.FStrength := Settings.Strength;
  case Settings.Kind of
    blFlashlight: PrepareFlashlight(Result, Settings.Flashlight, Width, Height);
    blCandle: PrepareCandle(Result, Settings.Candle, Width, Height, Time, Settings.SourceScale);
  end;
end;

function TBlackoutLightFrame.RestoreWeight(X, Y: Integer): Integer;
var
  DX, DY, DistanceSquared, Forward, ForwardSquared, Mask: Double;
begin
  DX := X - FOriginX;
  DY := Y - FOriginY;
  DistanceSquared := Sqr(DX) + Sqr(DY);
  if FKind = blFlashlight then
  begin
    Forward := DX * FAxisX + DY * FAxisY - FDepth * FAxisZ;
    if Forward <= 0 then
      Exit(0);
    DistanceSquared := DistanceSquared + Sqr(FDepth);
    ForwardSquared := Sqr(Forward);
    if ForwardSquared <= FOuterCosSquared * DistanceSquared then
      Exit(0);
    Mask := 1;
    if ForwardSquared < FInnerCosSquared * DistanceSquared then
      Mask := SmoothStep((Forward / Sqrt(DistanceSquared) - FOuterCos) /
        (FInnerCos - FOuterCos));
  end
  else
  begin
    if DistanceSquared >= FRadiusSquared then
      Exit(0);
    Mask := SmoothStep((1 - DistanceSquared / FRadiusSquared) / 0.88);
  end;
  Result := Round(FStrength * Mask * LIGHT_WEIGHT_SCALE);
end;

function MixChannel(FromValue, ToValue: Byte; Weight: Double): Byte; inline;
begin
  Result := Round(FromValue + (ToValue - Integer(FromValue)) * Weight);
end;

procedure CompositeLightPixel(var Pixel: TPIXEL_RGBA; R, G, B: Byte; Opacity: Double);
var
  Alpha, Weight: Double;
begin
  // AviUtl2のストレートアルファに合わせて source-over で合成する。
  Alpha := Opacity + (Pixel.A / 255) * (1 - Opacity);
  Weight := Opacity / Alpha;
  Pixel.R := MixChannel(Pixel.R, R, Weight);
  Pixel.G := MixChannel(Pixel.G, G, Weight);
  Pixel.B := MixChannel(Pixel.B, B, Weight);
  Pixel.A := Round(Alpha * 255);
end;

procedure TBlackoutLightFrame.DrawFlame(Pixels: PPIXEL_RGBA;
  Width, Height: Integer; Blackout: Double);
var
  Area: TRect;
  Pixel: PPIXEL_RGBA;
  X, Y: Integer;
  HalfWidth, Extent, V, Radius, CenterX, Fade, Distance, Edge, Opacity, Heat: Double;
  Green, Blue: Byte;
begin
  if (FKind <> blCandle) or (FFlameHeight <= 0) then
    Exit;
  // SYNC_FireFX のろうそくを参考に、細い根元と先端にすぼまる炎を描く。
  HalfWidth := FFlameHeight * (31 / 184);
  Extent := HalfWidth * 1.16 + Abs(FFlameBend) + Abs(FFlameSway) + 1;
  Area := RasterBounds(Width, Height, FOriginX - Extent,
    FWickY - FFlameHeight, FOriginX + Extent, FWickY + 1);
  for Y := Area.Top to Area.Bottom - 1 do
  begin
    V := (FWickY - Y) / FFlameHeight;
    if (V < 0) or (V >= 1) then
      Continue;
    Radius := HalfWidth * (0.18 + 0.82 * SmoothStep(V / 0.24)) *
      (1 - SmoothStep((V - 0.28) / 0.72));
    CenterX := FOriginX + FFlameBend * Sqr(V) + FFlameSway * 4 * V * (1 - V);
    Fade := SmoothStep((V + 0.012) / 0.08) * (1 - SmoothStep((V - 0.82) / 0.18));
    Edge := 0.75 + Radius * 0.16;
    Pixel := Pixels;
    Inc(Pixel, NativeInt(Y) * Width + Area.Left);
    for X := Area.Left to Area.Right - 1 do
    begin
      Distance := Abs(X - CenterX);
      Opacity := Fade * FStrength * Blackout * SmoothStep((Radius + Edge - Distance) / (2 * Edge));
      if Opacity >= 0.5 / 255 then
      begin
        Heat := SmoothStep((Radius - Distance) / Max(0.75, Radius * 0.81)) * (1 - 0.28 * V);
        Green := MixChannel(75, 195, SmoothStep(Opacity * 1.6 + 0.28));
        Blue := MixChannel(14, 64, SmoothStep(Opacity * 1.6 + 0.28));
        CompositeLightPixel(Pixel^, MixChannel(237, 255, SmoothStep(Heat * 2)),
          MixChannel(Green, 251, Heat), MixChannel(Blue, 212, Heat), Opacity);
      end;
      Inc(Pixel);
    end;
  end;
end;

end.
