import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Primary and secondary colors extracted from album artwork.
class ArtworkColors {
  final Color primary;
  final Color secondary;

  const ArtworkColors({
    required this.primary,
    required this.secondary,
  });

  static const ArtworkColors defaultTheme = ArtworkColors(
    primary: Color(0xFF667EEA),
    secondary: Color(0xFF764BA2),
  );
}

/// Single source of truth for the already-shipped animated progress color.
Color trackProgressAccent(Color artworkPrimary) {
  final hsl = HSLColor.fromColor(artworkPrimary);
  if (hsl.saturation < .2) return const Color(0xFFFF5E7E);
  return hsl
      .withSaturation(hsl.saturation.clamp(.55, .92))
      .withLightness(hsl.lightness.clamp(.56, .68))
      .toColor();
}

double lyricColorContrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}

/// Use a soft pastel of the song's progress hue for lyric text, deliberately
/// lighter and calmer than the vivid progress ribbon itself. Adjust only HSL
/// lightness if the pastel needs additional contrast against the lyric panel.
Color readableTrackLyricAccent(Color progress, Color background) {
  const minimumContrast = 4.5;
  final source = HSLColor.fromColor(progress);
  final hsl = HSLColor.fromAHSL(
    1,
    source.hue,
    (source.saturation * .60).clamp(0.0, .48),
    .90,
  );
  final pastel = hsl.toColor();
  if (lyricColorContrast(pastel, background) >= minimumContrast) {
    return pastel;
  }

  Color? nearestAt(double endpoint) {
    Color candidateAt(double fraction) => hsl
        .withLightness(hsl.lightness + (endpoint - hsl.lightness) * fraction)
        .toColor();
    var readable = candidateAt(1);
    if (lyricColorContrast(readable, background) < minimumContrast) {
      return null;
    }
    // Fixed hue/saturation RGB channels are monotonic in HSL lightness.
    // Retain the actual last passing Color so rounding can never discard
    // the WCAG contrast threshold at the end of the binary search.
    var lo = 0.0;
    var hi = 1.0;
    for (var i = 0; i < 20; i++) {
      final mid = (lo + hi) * .5;
      final candidate = candidateAt(mid);
      if (lyricColorContrast(candidate, background) >= minimumContrast) {
        hi = mid;
        readable = candidate;
      } else {
        lo = mid;
      }
    }
    return readable;
  }

  final lighter = nearestAt(1);
  final darker = nearestAt(0);
  if (lighter != null && darker != null) {
    final lightChange =
        (HSLColor.fromColor(lighter).lightness - hsl.lightness).abs();
    final darkChange =
        (HSLColor.fromColor(darker).lightness - hsl.lightness).abs();
    // Prefer the brighter accent for deterministic ties.
    return lightChange <= darkChange ? lighter : darker;
  }
  if (lighter != null) return lighter;
  if (darker != null) return darker;

  // At least one opaque endpoint is readable on a valid sRGB background.
  // Preserve a deterministic safe fallback instead of returning low contrast.
  return lyricColorContrast(Colors.white, background) >=
          lyricColorContrast(Colors.black, background)
      ? Colors.white
      : Colors.black;
}

/// Secondary neutral explanatory text, deliberately less prominent than the
/// sung lyric while retaining WCAG readable contrast against its backdrop.
Color lyricMeaningSubtitleColor(Color backdrop) {
  final ink = lyricColorContrast(Colors.white, backdrop) >=
          lyricColorContrast(Colors.black, backdrop)
      ? Colors.white
      : Colors.black;
  for (var step = 56; step <= 100; step++) {
    final toned = Color.alphaBlend(ink.withValues(alpha: step / 100), backdrop);
    if (lyricColorContrast(toned, backdrop) >= 4.5) return toned;
  }
  return ink;
}

/// Estimate the existing tinted lyric panel over the artwork-backed player.
/// The primary/secondary tones and black 25% panel are the same inputs used
/// by the player surface. The glyph shadow also protects varying image detail.
Color solsticeLyricBackdrop(ArtworkColors colors, {required bool embedded}) {
  final base = Color.lerp(
      colors.primary, const Color(0xff0d0d10), embedded ? .54 : .72)!;
  final tint =
      Color.lerp(base, Color.lerp(colors.secondary, Colors.black, .72), .20)!;
  return Color.alphaBlend(Colors.black.withValues(alpha: .25), tint);
}

/// Extracts dominant vibrant colors from network artwork with zero external packages.
class ArtworkPaletteService {
  static final Map<String, ArtworkColors> _cache = {};

  static Future<ArtworkColors> extractFromUrl(String imageUrl,
      {ImageProvider? provider}) async {
    if (imageUrl.isEmpty) {
      return ArtworkColors.defaultTheme;
    }
    final cached = _cache[imageUrl];
    if (cached != null) return cached;

    try {
      final image = await _loadUiImage(provider ?? NetworkImage(imageUrl));
      final pixels = image.width * image.height;
      final byteData = await image
          .toByteData(format: ui.ImageByteFormat.rawRgba)
          .whenComplete(image.dispose);
      if (byteData == null) {
        return ArtworkColors.defaultTheme;
      }

      final colors = extractFromRgbaBytes(
        byteData.buffer.asUint8List(),
        pixelCount: pixels,
      );
      _cache[imageUrl] = colors;
      return colors;
    } catch (_) {
      return ArtworkColors.defaultTheme;
    }
  }

  /// Computes a primary vibrant accent and secondary muted tone from raw RGBA bytes.
  static ArtworkColors extractFromRgbaBytes(
    List<int> rgba, {
    required int pixelCount,
  }) {
    if (rgba.length < 4 || pixelCount <= 0) {
      return ArtworkColors.defaultTheme;
    }

    final int step = (pixelCount ~/ 200).clamp(1, 50);
    Color? bestPrimary;
    double bestPrimaryScore = -1;
    double sumR = 0;
    double sumG = 0;
    double sumB = 0;
    int counted = 0;

    for (int i = 0; i + 3 < rgba.length; i += step * 4) {
      final int r = rgba[i];
      final int g = rgba[i + 1];
      final int b = rgba[i + 2];
      final int a = rgba[i + 3];
      if (a < 128) continue;

      final color = Color.fromARGB(255, r, g, b);
      final hsl = HSLColor.fromColor(color);

      // Skip near-black and washed-out near-white pixels for vibrant extraction.
      if (hsl.lightness > 0.14 && hsl.lightness < 0.85) {
        final score = hsl.saturation * (1.0 - (hsl.lightness - 0.5).abs());
        if (score > bestPrimaryScore) {
          bestPrimaryScore = score;
          bestPrimary = hsl
              .withLightness(hsl.lightness.clamp(0.42, 0.65))
              .withSaturation(hsl.saturation.clamp(0.45, 0.92))
              .toColor();
        }
      }

      sumR += r;
      sumG += g;
      sumB += b;
      counted++;
    }

    if (bestPrimary == null || counted == 0) {
      return ArtworkColors.defaultTheme;
    }

    final avgColor = Color.fromARGB(
      255,
      (sumR / counted).round().clamp(0, 255),
      (sumG / counted).round().clamp(0, 255),
      (sumB / counted).round().clamp(0, 255),
    );
    final secondaryHsl = HSLColor.fromColor(avgColor);
    final secondary = secondaryHsl
        .withLightness(secondaryHsl.lightness.clamp(0.18, 0.36))
        .withSaturation(secondaryHsl.saturation.clamp(0.25, 0.7))
        .toColor();

    return ArtworkColors(primary: bestPrimary, secondary: secondary);
  }

  static Future<ui.Image> _loadUiImage(ImageProvider provider) {
    final completer = Completer<ui.Image>();
    final stream =
        provider.resolve(const ImageConfiguration(size: Size(64, 64)));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.complete(info.image);
        }
      },
      onError: (err, stack) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.completeError(err, stack);
        }
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(const Duration(seconds: 5), onTimeout: () {
      stream.removeListener(listener);
      throw TimeoutException("Artwork palette timeout");
    });
  }
}
