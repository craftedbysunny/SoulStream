import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/festive_motion/festive_scene_config.dart';
import 'package:soulstream/models/lake_sky.dart';
import 'package:soulstream/services/solstice_season.dart';

void main() {
  FestiveSeasonState at(DateTime date) => solsticeSeasonAt(
        date,
        sky: LakeSky.at(date),
        cloudCover: 42,
        windKph: 18,
      );

  test(
      'Christmas is preserved, transition evolves through December 26 to January 1',
      () {
    expect(at(DateTime(2026, 12, 25, 23)).party, 0);
    expect(at(DateTime(2026, 12, 26)).party, 0);
    expect(at(DateTime(2026, 12, 29)).party, closeTo(.5, .001));
    expect(at(DateTime(2027, 1, 1)).party, 1);
    expect(at(DateTime(2027, 1, 1)).celebrationEvents, true);
  });
  test('Installed design is visible before the calendar transition', () {
    for (final date in [
      DateTime(2025, 1, 31),
      DateTime(2026, 10, 31),
      DateTime(2026, 11, 30),
      DateTime(2026, 12, 24, 23, 59),
    ]) {
      final state = at(date);
      expect(state.party, 0);
      expect(state.fadeOutToNormal, 0);
      expect(state.isOrdinarySoulStream, false);
      expect(state.christmasWeight, 1);
    }
  });
  test(
    'No calendar expiry: preserve authored endpoint until future app update',
    () {
      for (final date in [
        DateTime(2027, 1, 2),
        DateTime(2027, 1, 4),
        DateTime(2027, 1, 7),
        DateTime(2027, 1, 10),
        DateTime(2027, 8, 1),
        DateTime(2028, 12, 25),
      ]) {
        final state = at(date);
        expect(state.party, 1);
        expect(state.fadeOutToNormal, 0);
        expect(state.isOrdinarySoulStream, false);
        expect(state.celebrationEvents, false);
        expect(state.still, false);
      }
    },
  );
  test('Off keeps exactly the seasonal scenery without motion', () {
    final date = DateTime(2026, 12, 26);
    final state = solsticeSeasonAt(date, sky: LakeSky.at(date), intensity: 0);
    expect(state.effectiveVisibility, 0);
    expect(state.sceneVisibility, 1);
    expect(state.isOrdinarySoulStream, false);
    expect(state.still, true);
  });
  test(
    'Reduced motion and existing visual intensity and quality remain respected',
    () {
      final date = DateTime(2027, 2, 1);
      final state = solsticeSeasonAt(
        date,
        sky: LakeSky.at(date),
        intensity: .4,
        reducedMotion: true,
        quality: FestiveQualityTier.low,
      );
      expect(state.effectiveVisibility, .4);
      expect(state.sceneVisibility, 1);
      expect(state.motionScale, .4);
      expect(state.still, true);
      expect(state.quality, FestiveQualityTier.low);
      expect(state.copyWith(reducedMotion: false).celebrationEvents, false);
    },
  );
}
