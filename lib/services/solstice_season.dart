import '../festive_motion/festive_scene_config.dart';
import '../models/lake_sky.dart';

/// Local-calendar, purely decorative Solstice season. Real weather labels and
/// recommendations remain owned by the existing weather and catalog services.
FestiveSeasonState solsticeSeasonAt(
  DateTime clock, {
  required LakeSky sky,
  double? cloudCover,
  double? windKph,
  double intensity = 1,
  bool reducedMotion = false,
  FestiveQualityTier quality = FestiveQualityTier.medium,
}) {
  final local = clock.toLocal();
  // This release's transition runs once. Subsequent dates retain its authored
  // New Year endpoint; only a future app update replaces the seasonal look.
  final dayFraction = (local.hour * 60 + local.minute) / 1440;
  final newYear = DateTime(2027, 1, 1);
  final afterCelebration = DateTime(2027, 1, 2);
  final day = DateTime(local.year, local.month, local.day);
  // The design belongs to this installed app version, not the device date.
  // Earlier/mis-set clocks retain the authored Christmas state; the dated
  // transition starts Dec 26 and holds its New Year endpoint after Jan 1.
  final transitionStart = DateTime(2026, 12, 26);
  final party = !day.isBefore(newYear)
      ? 1.0
      : day.isBefore(transitionStart)
          ? 0.0
          : ((local.day - 26 + dayFraction) / 6).clamp(0.0, 1.0);
  final clouds = ((cloudCover ?? 0) / 100).clamp(0.0, 1.0);
  // Preserve the exact authored day, overcast, sunset, afterlight, night and
  // dawn keyframes; only blend their registered plates using the existing
  // continuously calculated local solar illumination.
  final daylight = sky.daylight.clamp(0.0, 1.0);
  final night = sky.nightVisibility.clamp(0.0, 1.0);
  final dusk = 1 - ramp(.05, .70, daylight);
  final light = sky.east
      ? clouds * ramp(.30, .70, daylight) - (1 - ramp(.10, .55, daylight))
      : (clouds + (2 - clouds) * dusk) * (1 - night) + 3 * night;
  return FestiveSeasonState(
    celebrationMorph: party,
    fadeOutToNormal: 0,
    intensity: intensity,
    persistentScene: true,
    // Effects Off is a static seasonal picture, never the previous theme.
    motionScale: intensity.clamp(0.0, 1.0),
    celebrationEvents: intensity > 0 && day.isBefore(afterCelebration),
    light: light,
    preDawnNightMix: sky.east ? night : 0,
    wind: ((windKph ?? 12) / 45).clamp(0.0, 1.0),
    reducedMotion: reducedMotion,
    quality: quality,
  );
}
