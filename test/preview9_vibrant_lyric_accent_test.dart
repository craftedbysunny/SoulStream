import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/services/artwork_palette.dart';

void main() {
  double hueDistance(double a, double b) {
    final distance = (a - b).abs();
    return distance <= 180 ? distance : 360 - distance;
  }

  HSLColor pastelFor(Color progress) {
    final source = HSLColor.fromColor(progress);
    return HSLColor.fromAHSL(
        1, source.hue, (source.saturation * .60).clamp(0.0, .48), .90);
  }

  test('even readable vivid accents become subtle song-derived pastels', () {
    for (final song in [
      Colors.yellow,
      Colors.cyan,
      Colors.pink,
      Colors.green
    ]) {
      final progress = trackProgressAccent(song);
      final result = readableTrackLyricAccent(progress, Colors.black);
      expect(
          lyricColorContrast(result, Colors.black), greaterThanOrEqualTo(4.5));
      expect(result, pastelFor(progress).toColor());
      expect(result, isNot(progress));
      final hsl = HSLColor.fromColor(result);
      expect(hsl.lightness, closeTo(.90, .005));
      expect(hsl.saturation, lessThanOrEqualTo(.60));
      expect(
          hueDistance(hsl.hue, HSLColor.fromColor(progress).hue), lessThan(4));
      expect(result.a, 1);
    }
  });

  test('dark artwork panels keep a light pastel of the song hue', () {
    for (final hue in [
      0.0,
      30.0,
      60.0,
      105.0,
      160.0,
      200.0,
      240.0,
      275.0,
      315.0
    ]) {
      final primary = HSLColor.fromAHSL(1, hue, .88, .58).toColor();
      final progress = trackProgressAccent(primary);
      final pastel = pastelFor(progress);
      for (final bg in [
        const Color(0xff383440),
        const Color(0xff302a38),
        solsticeLyricBackdrop(
            ArtworkColors(primary: primary, secondary: primary),
            embedded: true),
        solsticeLyricBackdrop(
            ArtworkColors(primary: primary, secondary: primary),
            embedded: false),
      ]) {
        final lyric = readableTrackLyricAccent(progress, bg);
        final after = HSLColor.fromColor(lyric);
        expect(lyricColorContrast(lyric, bg), greaterThanOrEqualTo(4.5));
        if (lyricColorContrast(pastel.toColor(), bg) >= 4.5) {
          expect(lyric, pastel.toColor());
        }
        expect(after.lightness, greaterThanOrEqualTo(.83));
        expect(hueDistance(pastel.hue, after.hue), lessThan(4.0));
        expect(after.saturation, closeTo(pastel.saturation, .04));
      }
    }
  });

  test('light tinted panels darken just enough without unrelated hue', () {
    final bg = const Color(0xffece3dd);
    for (final song in [
      Colors.orange,
      Colors.pink,
      Colors.green,
      Colors.purple
    ]) {
      final progress = trackProgressAccent(song);
      final pastel = pastelFor(progress);
      final lyric = readableTrackLyricAccent(progress, bg);
      final after = HSLColor.fromColor(lyric);
      expect(lyricColorContrast(lyric, bg), greaterThanOrEqualTo(4.5));
      expect(hueDistance(pastel.hue, after.hue), lessThan(4.0));
      expect(after.saturation, closeTo(pastel.saturation, .04));
      expect(after.lightness, lessThan(pastel.lightness));
      final back = pastel
          .withLightness((after.lightness + .012).clamp(0.0, 1.0))
          .toColor();
      expect(lyricColorContrast(back, bg), lessThan(4.5));
    }
  });

  test('mid-tone backdrop picks the smaller contrast-safe change from pastel',
      () {
    final bg = const Color(0xff757575);
    final progress = HSLColor.fromAHSL(1, 215.0, .88, .25).toColor();
    final lyric = readableTrackLyricAccent(progress, bg);
    expect(lyricColorContrast(lyric, bg), greaterThanOrEqualTo(4.5));
    expect(HSLColor.fromColor(lyric).lightness, greaterThan(.84));
  });
}
