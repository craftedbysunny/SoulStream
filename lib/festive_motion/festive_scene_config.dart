import 'package:flutter/material.dart';

/// Visual weather & time-of-day states supplied by the caller.
/// Festive snow is purely decorative and does not assert real local snowfall.
enum FestiveWeatherVisualState {
  warmSunnyDay,
  cloudyColdDay,
  goldenSunset,
  deepBlueNight,
}

/// Device-adaptive quality budget for lower-end vs. flagship Android devices.
enum FestiveQualityTier { low, medium, high }

/// Caller-supplied seasonal, weather, and motion parameters.
/// Contains zero calendar or date logic—the integration layer maps local dates
/// into [celebrationMorph] (Dec 26 -> Jan 1) and [fadeOutToNormal] (Jan 2 -> Jan 4).
@immutable
class FestiveSeasonState {
  const FestiveSeasonState({
    this.celebrationMorph = 0.0,
    this.fadeOutToNormal = 0.0,
    this.intensity = 1.0,
    this.persistentScene = false,
    this.motionScale = 1.0,
    this.reducedMotion = false,
    this.celebrationEvents = true,
    this.preDawnNightMix = 0,
    this.weather = FestiveWeatherVisualState.deepBlueNight,
    this.light,
    this.wind = .45,
    this.quality = FestiveQualityTier.high,
  });

  /// 0.0 = full Christmas (through Dec 25); 0.0 -> 1.0 = Dec 26..Jan 1 morph;
  /// 1.0 = full New Year celebration (Jan 1).
  final double celebrationMorph;

  /// 0.0 = full festive presence; 0.0 -> 1.0 = fade back to ordinary SoulStream.
  final double fadeOutToNormal;

  /// Global visual intensity multiplier (0.0..1.0).
  final double intensity;

  /// The installed product keeps its landscape when optional effects are off.
  final bool persistentScene;

  /// Motion speed/amplitude multiplier (0.0..1.0). Ignored when [reducedMotion] is true.
  final double motionScale;

  /// Forces a static, high-craft reduced-motion tableau.
  final bool reducedMotion;

  /// Time-bounded fireworks; the landscape and festive endpoint can persist.
  final bool celebrationEvents;

  /// Crossfade the registered night and dawn/day plates across sunrise.
  final double preDawnNightMix;

  /// Parameterized lighting/weather state.
  final FestiveWeatherVisualState weather;

  /// Optional continuous lighting key. A null key follows the weather enum.
  final double? light;
  final double wind;

  /// Negative inputs expose the first-light plate while preserving the four
  /// weather presets and their palette weights.
  double get exposureKey =>
      (light ?? weather.index.toDouble()).clamp(-1.0, 3.0);
  double get dawnPlate => (-exposureKey).clamp(0.0, 1.0);
  double get dawnMix => preDawnNightMix.clamp(0.0, 1.0);
  double get dawn => dawnPlate * (1 - dawnMix);
  double get keyLight => exposureKey.clamp(0.0, 3.0);
  double weight(int i) =>
      (1 - (keyLight - i).abs()).clamp(0.0, 1.0) * (1 - dawnMix) +
      (i == 3 ? dawnMix : 0.0);
  double get sun => weight(0);
  double get cloud => weight(1);
  double get dusk => weight(2);
  double get night => weight(3);
  double get party => celebrationMorph.clamp(0.0, 1.0);
  bool get still => reducedMotion || motionScale <= 0;
  Color tone(int day, int overcast, int twilight, int midnight) {
    final k = keyLight;
    final keys = [day, overcast, twilight, midnight];
    final base = Color.lerp(
      Color(keys[k.floor()]),
      Color(keys[k.ceil()]),
      k - k.floor(),
    )!;
    return Color.lerp(base, Color(midnight), dawnMix)!;
  }

  /// Device-adaptive particle/blur budget.
  final FestiveQualityTier quality;

  /// Overall festive visibility after intensity and fade-out.
  double get effectiveVisibility =>
      (intensity.clamp(0.0, 1.0) * (1.0 - fadeOutToNormal.clamp(0.0, 1.0)))
          .clamp(0.0, 1.0);

  double get christmasWeight =>
      (effectiveVisibility * (1.0 - celebrationMorph.clamp(0.0, 1.0))).clamp(
        0.0,
        1.0,
      );

  double get newYearWeight =>
      (effectiveVisibility * celebrationMorph.clamp(0.0, 1.0)).clamp(0.0, 1.0);

  double get sceneVisibility => persistentScene
      ? 1.0 - fadeOutToNormal.clamp(0.0, 1.0)
      : effectiveVisibility;

  bool get isOrdinarySoulStream => sceneVisibility <= 0;

  static const christmasFull = FestiveSeasonState(
    celebrationMorph: 0.0,
    fadeOutToNormal: 0.0,
  );

  static const transitionMid = FestiveSeasonState(
    celebrationMorph: 0.5,
    fadeOutToNormal: 0.0,
  );

  static const newYearPeak = FestiveSeasonState(
    celebrationMorph: 1.0,
    fadeOutToNormal: 0.0,
  );

  static const fadingToNormal = FestiveSeasonState(
    celebrationMorph: 1.0,
    fadeOutToNormal: 0.65,
  );

  static const ordinarySoulStream = FestiveSeasonState(
    celebrationMorph: 1.0,
    fadeOutToNormal: 1.0,
  );

  FestiveSeasonState copyWith({
    double? light,
    double? wind,
    double? celebrationMorph,
    double? fadeOutToNormal,
    double? intensity,
    bool? persistentScene,
    double? motionScale,
    bool? reducedMotion,
    bool? celebrationEvents,
    double? preDawnNightMix,
    FestiveWeatherVisualState? weather,
    FestiveQualityTier? quality,
  }) {
    return FestiveSeasonState(
      light: light ?? (weather == null ? this.light : null),
      wind: wind ?? this.wind,
      celebrationMorph: celebrationMorph ?? this.celebrationMorph,
      fadeOutToNormal: fadeOutToNormal ?? this.fadeOutToNormal,
      intensity: intensity ?? this.intensity,
      persistentScene: persistentScene ?? this.persistentScene,
      motionScale: motionScale ?? this.motionScale,
      reducedMotion: reducedMotion ?? this.reducedMotion,
      celebrationEvents: celebrationEvents ?? this.celebrationEvents,
      preDawnNightMix: preDawnNightMix ?? this.preDawnNightMix,
      weather: weather ?? this.weather,
      quality: quality ?? this.quality,
    );
  }

  static FestiveSeasonState lerp(
    FestiveSeasonState a,
    FestiveSeasonState b,
    double t,
  ) {
    final k = t.clamp(0.0, 1.0);
    return FestiveSeasonState(
      light: a.exposureKey + (b.exposureKey - a.exposureKey) * k,
      wind: a.wind + (b.wind - a.wind) * k,
      celebrationMorph:
          a.celebrationMorph + (b.celebrationMorph - a.celebrationMorph) * k,
      fadeOutToNormal:
          a.fadeOutToNormal + (b.fadeOutToNormal - a.fadeOutToNormal) * k,
      intensity: a.intensity + (b.intensity - a.intensity) * k,
      persistentScene: k < 0.5 ? a.persistentScene : b.persistentScene,
      motionScale: a.motionScale + (b.motionScale - a.motionScale) * k,
      reducedMotion: k < 0.5 ? a.reducedMotion : b.reducedMotion,
      celebrationEvents: k < 0.5 ? a.celebrationEvents : b.celebrationEvents,
      preDawnNightMix:
          a.preDawnNightMix + (b.preDawnNightMix - a.preDawnNightMix) * k,
      weather: k < 0.5 ? a.weather : b.weather,
      quality: k < 0.5 ? a.quality : b.quality,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FestiveSeasonState &&
      other.celebrationMorph == celebrationMorph &&
      other.fadeOutToNormal == fadeOutToNormal &&
      other.intensity == intensity &&
      other.persistentScene == persistentScene &&
      other.motionScale == motionScale &&
      other.reducedMotion == reducedMotion &&
      other.celebrationEvents == celebrationEvents &&
      other.preDawnNightMix == preDawnNightMix &&
      other.weather == weather &&
      other.quality == quality &&
      other.wind == wind &&
      other.light == light;

  @override
  int get hashCode => Object.hash(
        light,
        wind,
        celebrationMorph,
        fadeOutToNormal,
        intensity,
        persistentScene,
        motionScale,
        reducedMotion,
        celebrationEvents,
        preDawnNightMix,
        weather,
        quality,
      );
}

/// Lighting, atmosphere, wind, and snow-shading palette derived from
/// [FestiveWeatherVisualState] and [FestiveSeasonState].
@immutable
class FestivePalette {
  const FestivePalette({
    required this.skyTop,
    required this.skyMid,
    required this.skyBottom,
    required this.snowHighlight,
    required this.snowShadow,
    required this.flakeDensityMultiplier,
    required this.windSpeedPxPerSec,
    required this.starOpacity,
    required this.auroraOpacity,
    required this.fairyLightGlow,
    required this.sunGlow,
    required this.sparkleIntensity,
  });

  final Color skyTop;
  final Color skyMid;
  final Color skyBottom;
  final Color snowHighlight;
  final Color snowShadow;
  final double flakeDensityMultiplier;
  final double windSpeedPxPerSec;
  final double starOpacity;
  final double auroraOpacity;
  final double fairyLightGlow;
  final double sunGlow;
  final double sparkleIntensity;

  static FestivePalette resolve(FestiveSeasonState state) {
    final s = state;
    final m = s.party;
    return FestivePalette(
      skyTop: Color.lerp(
        s.tone(0xff287ccc, 0xff667d99, 0xff3e3267, 0xff040b27),
        const Color(0xff1c0c32),
        m * .56,
      )!,
      skyMid: Color.lerp(
        s.tone(0xffa8e2ff, 0xffc7d7e2, 0xfffa8267, 0xff184980),
        const Color(0xff643369),
        m * .46,
      )!,
      skyBottom: s.tone(0xfffff1c8, 0xfff9fcff, 0xffffdc90, 0xff71a5d9),
      snowHighlight: s.tone(0xfffffcf2, 0xffedf5fc, 0xffffe3c2, 0xffe8f2ff),
      snowShadow: s.tone(0xff9ebfe0, 0xff859cb8, 0xff896782, 0xff52709f),
      flakeDensityMultiplier:
          s.dawn * .16 + s.sun * .07 + s.cloud + s.dusk * .54 + s.night * .93,
      windSpeedPxPerSec:
          s.wind.abs() * (21 + 35 * s.cloud + 15 * s.dusk + 10 * s.night),
      starOpacity: s.night * .95 + s.dusk * .09,
      auroraOpacity: s.night * .75,
      fairyLightGlow:
          1 + .37 * s.dawn - .67 * s.sun - .38 * s.cloud - .08 * s.dusk,
      sunGlow: s.sun * .95 + s.dusk * .82,
      sparkleIntensity: 1 - .72 * s.cloud - .2 * s.dusk - .44 * s.night,
    );
  }
}

FestiveQualityTier suggestedTier(
  Size logicalSize,
  double dpr, {
  bool conserve = false,
}) {
  if (conserve || logicalSize.shortestSide <= 360)
    return FestiveQualityTier.low;
  if (dpr >= 2.75 || logicalSize.longestSide > 1000)
    return FestiveQualityTier.medium;
  return FestiveQualityTier.high;
}

double ramp(double a, double b, double t) {
  final x = ((t - a) / (b - a)).clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}
