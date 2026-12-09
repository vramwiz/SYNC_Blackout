unit Blackout_LightSource;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only

// 懐中電灯とロウソクの3D形状を生成し、深度付きで入力画像に合成する。

interface

uses
  AviUtl2FilterTypes, Blackout_Lighting;

// 表示中の光源を借用中の RGBA 画像に描く。画像サイズと照射範囲は変更しない。
procedure DrawLightSource(Pixels: PPIXEL_RGBA; Width, Height: Integer;
  const Settings: TBlackoutLightSettings; Blackout: Double);

implementation

uses
  System.Math, System.Types;

const
  RING_SIDES = 32;
  EMITTER_MATERIAL = $01000000;

type
  TModelRing = record
    Distance, Radius: Double;
    Color: Cardinal;
  end;

  TModelPose = record
    Origin, Axis, RingU, RingV: TLightVector;
    Scale: Double;
  end;

  TRingVertices = array[0..RING_SIDES - 1] of TLightVector;

  TModelSample = record
    Depth: Single;
    Color: TPIXEL_RGBA;
  end;

  TModelRaster = record
    Bounds: TRect;
    Stride: Integer;
    Samples: TArray<TModelSample>;
    procedure Init(Width, Height: Integer; const Pose: TModelPose;
      Start, Finish, MaxRadius: Double);
    procedure DrawTriangle(const A, B, C: TLightVector; Material: Cardinal; Power: Double);
    procedure Composite(Pixels: PPIXEL_RGBA; Width: Integer);
  end;

const
  // 先頭はレンズ面。段差と帯で、ベゼル、グリップ、後端キャップを形成する。
  FLASHLIGHT_PROFILE: array[0..23] of TModelRing = (
    (Distance: 0; Radius: 0; Color: $000000),
    (Distance: 0; Radius: 8; Color: EMITTER_MATERIAL),
    (Distance: -0.5; Radius: 16; Color: $94ADB8),
    (Distance: -2; Radius: 19; Color: $5D7582),
    (Distance: -2; Radius: 24; Color: $A8BAC3),
    (Distance: 1; Radius: 27; Color: $677D8E),
    (Distance: 12; Radius: 27; Color: $344B5D),
    (Distance: 15; Radius: 26.8; Color: $7C9DAF),
    (Distance: 21; Radius: 26; Color: $3E586B),
    (Distance: 39; Radius: 17; Color: $354D5F),
    (Distance: 46; Radius: 17; Color: $7996A4),
    (Distance: 49; Radius: 15.5; Color: $242C34),
    (Distance: 61; Radius: 15.5; Color: $486171),
    (Distance: 63; Radius: 16.2; Color: $7F97A5),
    (Distance: 69; Radius: 16.2; Color: $354856),
    (Distance: 71; Radius: 15.5; Color: $647B8A),
    (Distance: 100; Radius: 15.5; Color: $465F70),
    (Distance: 102; Radius: 16.2; Color: $7F97A5),
    (Distance: 109; Radius: 16.2; Color: $354856),
    (Distance: 111; Radius: 15.5; Color: $647B8A),
    (Distance: 136; Radius: 15.5; Color: $465F70),
    (Distance: 138; Radius: 17; Color: $7A929E),
    (Distance: 150; Radius: 17; Color: $374652),
    (Distance: 153; Radius: 0; Color: $485A66)
  );
  // 芯の先端を原点とし、上面をくぼませた円柱に蝋の色を付ける。
  CANDLE_PROFILE: array[0..8] of TModelRing = (
    (Distance: 10; Radius: 0; Color: $000000),
    (Distance: 10; Radius: 12; Color: $E2BE7F),
    (Distance: 7; Radius: 20; Color: $FFDA97),
    (Distance: 8; Radius: 23; Color: $FCE1AB),
    (Distance: 13; Radius: 25; Color: $F0D9AF),
    (Distance: 52; Radius: 24.5; Color: $EAD5B1),
    (Distance: 92; Radius: 24; Color: $DBC6A1),
    (Distance: 97; Radius: 21.5; Color: $CBAD87),
    (Distance: 97; Radius: 0; Color: $B49B77)
  );
  WICK_PROFILE: array[0..3] of TModelRing = (
    (Distance: 0; Radius: 0; Color: $000000),
    (Distance: 0.5; Radius: 2; Color: $533727),
    (Distance: 11; Radius: 2.5; Color: $4A3023),
    (Distance: 11; Radius: 0; Color: $433025)
  );

procedure TModelRaster.Init(Width, Height: Integer; const Pose: TModelPose;
  Start, Finish, MaxRadius: Double);
var
  X1, X2, Y1, Y2, Margin: Double;
begin
  X1 := Pose.Origin.X + Pose.Axis.X * Start * Pose.Scale;
  X2 := Pose.Origin.X + Pose.Axis.X * Finish * Pose.Scale;
  Y1 := Pose.Origin.Y + Pose.Axis.Y * Start * Pose.Scale;
  Y2 := Pose.Origin.Y + Pose.Axis.Y * Finish * Pose.Scale;
  Margin := MaxRadius * Pose.Scale + 1;
  Bounds := Rect(
    Floor(EnsureRange(Min(X1, X2) - Margin, 0.0, Double(Width))),
    Floor(EnsureRange(Min(Y1, Y2) - Margin, 0.0, Double(Height))),
    Ceil(EnsureRange(Max(X1, X2) + Margin, 0.0, Double(Width))),
    Ceil(EnsureRange(Max(Y1, Y2) + Margin, 0.0, Double(Height))));
  if Bounds.IsEmpty then
    Exit;
  Stride := Bounds.Width * 2;
  SetLength(Samples, Stride * Bounds.Height * 2);
end;

function Shade(Material: Cardinal; NX, NY, NZ, Power: Double): TPIXEL_RGBA;
var
  Intensity: Double;
begin
  // 上左手前からの固定光で、円柱の面と金属の段差が分かるようにする。
  Intensity := 0.48 + 0.52 * EnsureRange(
    (-0.37 * NX - 0.49 * NY + 0.79 * NZ) / Sqrt(Sqr(NX) + Sqr(NY) + Sqr(NZ)), 0.0, 1.0);
  if Material = EMITTER_MATERIAL then
  begin
    Result.R := Round(106 * Intensity + (255 - 106 * Intensity) * Power);
    Result.G := Round(146 * Intensity + (245 - 146 * Intensity) * Power);
    Result.B := Round(166 * Intensity + (215 - 166 * Intensity) * Power);
  end
  else
  begin
    Result.R := Round(((Material shr 16) and $FF) * Intensity);
    Result.G := Round(((Material shr 8) and $FF) * Intensity);
    Result.B := Round((Material and $FF) * Intensity);
  end;
  Result.A := 255;
end;

procedure TModelRaster.DrawTriangle(const A, B, C: TLightVector;
  Material: Cardinal; Power: Double);
var
  ABX, ABY, ABZ, ACX, ACY, ACZ, Area: Double;
  W0, W1, StepW0, StepW1, SampleX, SampleY, Depth: Double;
  FirstX, LastX, FirstY, LastY, X, Y, Index: Integer;
  Color: TPIXEL_RGBA;
begin
  ABX := B.X - A.X;
  ABY := B.Y - A.Y;
  ABZ := B.Z - A.Z;
  ACX := C.X - A.X;
  ACY := C.Y - A.Y;
  ACZ := C.Z - A.Z;
  Area := ABX * ACY - ABY * ACX;
  if Area <= 1E-8 then
    Exit;

  // 画素ごとの 2×2 サンプルは中心から各軸に ±0.25 画素。
  FirstX := Max(Bounds.Left * 2, Ceil(2 * Min(A.X, Min(B.X, C.X)) + 0.5));
  LastX := Min(Bounds.Right * 2 - 1, Floor(2 * Max(A.X, Max(B.X, C.X)) + 0.5));
  FirstY := Max(Bounds.Top * 2, Ceil(2 * Min(A.Y, Min(B.Y, C.Y)) + 0.5));
  LastY := Min(Bounds.Bottom * 2 - 1, Floor(2 * Max(A.Y, Max(B.Y, C.Y)) + 0.5));
  if (FirstX > LastX) or (FirstY > LastY) then
    Exit;

  Color := Shade(Material, ABY * ACZ - ABZ * ACY, ABZ * ACX - ABX * ACZ, Area, Power);
  SampleX := FirstX * 0.5 - 0.25;
  StepW0 := (B.Y - C.Y) * 0.5;
  StepW1 := ACY * 0.5;
  for Y := FirstY to LastY do
  begin
    SampleY := Y * 0.5 - 0.25;
    W0 := (C.X - B.X) * (SampleY - B.Y) - (C.Y - B.Y) * (SampleX - B.X);
    W1 := (A.X - C.X) * (SampleY - C.Y) - (A.Y - C.Y) * (SampleX - C.X);
    Index := (Y - Bounds.Top * 2) * Stride + FirstX - Bounds.Left * 2;
    for X := FirstX to LastX do
    begin
      if (W0 >= -1E-8) and (W1 >= -1E-8) and (W0 + W1 <= Area + 1E-8) then
      begin
        Depth := A.Z + (W1 * ABZ + (Area - W0 - W1) * ACZ) / Area;
        if (Samples[Index].Color.A = 0) or (Depth > Samples[Index].Depth) then
        begin
          Samples[Index].Depth := Depth;
          Samples[Index].Color := Color;
        end;
      end;
      W0 := W0 + StepW0;
      W1 := W1 + StepW1;
      Inc(Index);
    end;
  end;
end;

procedure TModelRaster.Composite(Pixels: PPIXEL_RGBA; Width: Integer);
var
  X, Y, Index, Offset, Sample, Count, R, G, B: Integer;
  Pixel: PPIXEL_RGBA;
  Color: TPIXEL_RGBA;
begin
  for Y := Bounds.Top to Bounds.Bottom - 1 do
  begin
    Pixel := Pixels;
    Inc(Pixel, NativeInt(Y) * Width + Bounds.Left);
    Index := (Y - Bounds.Top) * Stride * 2;
    for X := Bounds.Left to Bounds.Right - 1 do
    begin
      Count := 0;
      R := 0;
      G := 0;
      B := 0;
      for Sample := 0 to 3 do
      begin
        Offset := (Sample and 1) + (Sample shr 1) * Stride;
        Color := Samples[Index + Offset].Color;
        if Color.A <> 0 then
        begin
          Inc(Count);
          Inc(R, Color.R);
          Inc(G, Color.G);
          Inc(B, Color.B);
        end;
      end;
      if Count > 0 then
        CompositeLightPixel(Pixel^, (R + Count div 2) div Count,
          (G + Count div 2) div Count, (B + Count div 2) div Count, Count * 0.25);
      Inc(Pixel);
      Inc(Index, 2);
    end;
  end;
end;

procedure DrawProfile(var Raster: TModelRaster; const Pose: TModelPose;
  const Profile: array of TModelRing; Power: Double);
var
  RingIndex, Side, NextSide: Integer;
  Sines, Cosines: array[0..RING_SIDES - 1] of Double;
  Previous, Current: TRingVertices;

  procedure ProjectRing(const Ring: TModelRing; out Vertices: TRingVertices);
  var
    I: Integer;
    Axial, U, V: Double;
  begin
    Axial := Ring.Distance * Pose.Scale;
    for I := 0 to RING_SIDES - 1 do
    begin
      U := Cosines[I] * Ring.Radius * Pose.Scale;
      V := Sines[I] * Ring.Radius * Pose.Scale;
      Vertices[I].X := Pose.Origin.X + Pose.Axis.X * Axial + Pose.RingU.X * U + Pose.RingV.X * V;
      Vertices[I].Y := Pose.Origin.Y + Pose.Axis.Y * Axial + Pose.RingU.Y * U + Pose.RingV.Y * V;
      Vertices[I].Z := Pose.Origin.Z + Pose.Axis.Z * Axial + Pose.RingU.Z * U + Pose.RingV.Z * V;
    end;
  end;

begin
  for Side := 0 to RING_SIDES - 1 do
    SinCos(2 * Pi * Side / RING_SIDES, Sines[Side], Cosines[Side]);
  ProjectRing(Profile[0], Previous);
  for RingIndex := 1 to High(Profile) do
  begin
    ProjectRing(Profile[RingIndex], Current);
    for Side := 0 to RING_SIDES - 1 do
    begin
      NextSide := (Side + 1) mod RING_SIDES;
      Raster.DrawTriangle(Previous[Side], Previous[NextSide], Current[NextSide],
        Profile[RingIndex].Color, Power);
      Raster.DrawTriangle(Previous[Side], Current[NextSide], Current[Side],
        Profile[RingIndex].Color, Power);
    end;
    Previous := Current;
  end;
end;

procedure DrawLightSource(Pixels: PPIXEL_RGBA; Width, Height: Integer;
  const Settings: TBlackoutLightSettings; Blackout: Double);
var
  Pose: TModelPose;
  Orientation: TFlashlightOrientation;
  FlashPose: TFlashlightPose;
  CandlePose: TFlashlightSettings;
  Raster: TModelRaster;
begin
  Pose := Default(TModelPose);
  Pose.Scale := Settings.SourceScale;
  Pose.Origin.X := (Width - 1) * 0.5;
  Pose.Origin.Y := (Height - 1) * 0.5;
  case Settings.Kind of
    blFlashlight:
      begin
        FlashPose := FlashlightPose(Settings.Flashlight);
        Orientation := FlashPose.Orientation;
        Pose.Origin.X := Pose.Origin.X + FlashPose.Lens.X;
        Pose.Origin.Y := Pose.Origin.Y + FlashPose.Lens.Y;
        Pose.Origin.Z := FlashPose.Lens.Z;
        Pose.Axis := Orientation.Back;
        Pose.RingU := Orientation.Right;
        Pose.RingV := Orientation.Down;
        Raster.Init(Width, Height, Pose, -2, 153, 27);
        if Raster.Bounds.IsEmpty then
          Exit;
        DrawProfile(Raster, Pose, FLASHLIGHT_PROFILE, Settings.Strength * Blackout);
      end;
    blCandle:
      begin
        CandlePose := Default(TFlashlightSettings);
        // 芯を基準に傾け、蝋の上面も見える角度で投影する。
        CandlePose.RX := -14;
        Orientation := FlashlightOrientation(CandlePose);
        Pose.Origin.X := Pose.Origin.X + Settings.Candle.X;
        Pose.Origin.Y := Pose.Origin.Y + Settings.Candle.Y;
        Pose.Axis := Orientation.Down;
        Pose.RingU := Orientation.Right;
        Pose.RingV.Y := -Orientation.Back.Y;
        Pose.RingV.Z := -Orientation.Back.Z;
        Raster.Init(Width, Height, Pose, 0, 97, 25);
        if Raster.Bounds.IsEmpty then
          Exit;
        DrawProfile(Raster, Pose, CANDLE_PROFILE, 0);
        DrawProfile(Raster, Pose, WICK_PROFILE, 0);
      end;
  else
    Exit;
  end;
  Raster.Composite(Pixels, Width);
end;

end.
