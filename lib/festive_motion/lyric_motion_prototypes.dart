import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../services/lyrics_service.dart';
import '../widgets/lyrics_credit.dart';
import '../widgets/timed_lyric_text.dart';
import '../widgets/motion_lyric_text.dart';
import '../widgets/player_status_text.dart';

/// Standalone caller-supplied word timing unit.
/// Zero coupling to SoulStream's lyric providers or parsers.
@immutable
class TimedLyricWord {
  const TimedLyricWord({required this.text, required this.start, this.end});

  final String text;
  final Duration start;
  final Duration? end;
}

/// Standalone caller-supplied lyric line supporting both word-level timing
/// and graceful line-only timing when [words] is empty.
@immutable
class TimedLyricLine {
  const TimedLyricLine({
    required this.text,
    required this.start,
    this.end,
    this.words = const [],
  });

  final String text;
  final Duration start;
  final Duration? end;
  final List<TimedLyricWord> words;

  bool get hasWordTiming => words.isNotEmpty;
}

double _easeOutBack(double t) {
  final x = t.clamp(0.0, 1.0);
  const c1 = 1.70158;
  const c3 = c1 + 1.0;
  return 1.0 + c3 * math.pow(x - 1.0, 3) + c1 * math.pow(x - 1.0, 2);
}

int _resolveActiveLineIndex(List<TimedLyricLine> lines, Duration position) {
  if (lines.isEmpty) return -1;
  var active = 0;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].start <= position) {
      active = i;
    } else {
      break;
    }
  }
  return active;
}

/// Standalone visual prototype #1: **Kinetic Lyrics**.
/// Rapid After Effects-style kinetic typography with expressive directional
/// word arrivals, spring bounce, scale hierarchy, subtle wave, and controlled
/// motion-blur arrival ghosts synced strictly to caller-supplied timing.
/// Pure function of [position] so seek forward/backward and replay are instant
/// and deterministic. Gracefully handles line-only timing and reduced motion.
class KineticLyricsView extends StatelessWidget {
  const KineticLyricsView({
    super.key,
    required this.lines,
    required this.position,
    this.accentColor = const Color(0xFFFFE899),
    this.reducedMotion = false,
    this.fontScale = 1.0,
    this.fitCompactStage = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
    this.displayedLine,
    this.meaning,
    this.showMeaning = false,
    this.contextualOnly = false,
    this.previousIndex = -1,
    this.cueFactor = 0,
    this.lineTransition = 1,
    this.showInstrumentalCue = false,
    this.confirmedAdvance = false,
    this.estimatedCue = false,
    this.playing = false,
    this.playbackPosition,
    this.lyricBackdrop = const Color(0xff242126),
  });

  final List<TimedLyricLine> lines;
  final Duration position;
  final Color accentColor;
  final bool reducedMotion;
  final double fontScale;
  final bool fitCompactStage;
  final EdgeInsetsGeometry padding;
  final LyricLine? displayedLine;
  final String? meaning;
  final bool showMeaning;
  final bool contextualOnly,
      showInstrumentalCue,
      playing,
      confirmedAdvance,
      estimatedCue;
  final int previousIndex;
  final double cueFactor, lineTransition;
  final Duration? playbackPosition;
  final Color lyricBackdrop;

  static const _arrivalVectors = [
    Offset(-56, 0),
    Offset(0, 44),
    Offset(56, 0),
    Offset(0, -36),
    Offset(-38, 26),
    Offset(40, -24),
  ];

  @override
  Widget build(BuildContext context) {
    final still = reducedMotion || MediaQuery.disableAnimationsOf(context);
    if (fitCompactStage && (contextualOnly || displayedLine != null)) {
      final active =
          contextualOnly ? -1 : _resolveActiveLineIndex(lines, position);
      return _KineticContext(
        lines: lines,
        activeIndex: active,
        activeBuilder: (context, bounds) =>
            _compactActive(context, bounds, still),
        previousIndex: previousIndex,
        cueFactor: cueFactor,
        showCue: showInstrumentalCue,
        confirmedAdvance: confirmedAdvance,
        estimatedCue: estimatedCue,
        accent: accentColor,
        playing: playing,
        reducedMotion: still,
        playbackPosition: playbackPosition ?? position,
      );
    }
    if (lines.isEmpty) return const SizedBox.shrink();
    final i = _resolveActiveLineIndex(lines, position);
    final line = lines[i];
    final now = position.inMicroseconds / 1e6;
    final start = line.start.inMicroseconds / 1e6;
    final stop =
        (line.end ?? (i + 1 < lines.length ? lines[i + 1].start : null))
            ?.inMicroseconds;
    if (now < start || (stop != null && now >= stop / 1e6))
      return const SizedBox.shrink();
    final exit = still || stop == null
        ? 0.0
        : _smooth(stop / 1e6 - .16, stop / 1e6, now);
    final words = _cues(line);
    final size = math.min(1.0, 16 / math.max(1, line.text.length));
    return Semantics(
      label: line.text,
      excludeSemantics: true,
      child: ClipRect(
        child: Padding(
          padding: fitCompactStage
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
              : padding,
          child: LayoutBuilder(
            builder: (context, box) {
              final available = box.hasBoundedWidth ? box.maxWidth : 320.0;
              // Allocate a real paint envelope inside the FittedBox.
              // Its scaling now includes word arrival, exit slide and
              // vertical bounce, rather than clipping those transforms.
              final insetX = fitCompactStage ? 8.0 : 0.0;
              final insetY = fitCompactStage ? 9.0 : 0.0;
              final width = math.max(1.0, available - insetX * 2);

              return Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: insetX,
                      vertical: insetY,
                    ),
                    child: SizedBox(
                      width: width,
                      child: Opacity(
                        opacity: 1 - exit,
                        child: Transform.translate(
                          offset: Offset(
                            -width * (fitCompactStage ? .13 : .16) * exit,
                            0,
                          ),
                          child: Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: width * (fitCompactStage ? .018 : .037),
                            runSpacing: 1,
                            children: [
                              for (int j = 0; j < words.length; j++)
                                _word(words, j, i, now, still, width, size),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _compactActive(BuildContext context, BoxConstraints box, bool still) {
    final width = math.max(1.0, box.maxWidth - 16);
    final source = displayedLine!;
    final caption = showMeaning || (meaning?.isNotEmpty ?? false);
    final captionHeight = caption
        ? math.min(lyricMeaningCaptionExtent(context), box.maxHeight * .40)
        : 0.0;
    final font = TextStyle(
        fontFamily: 'Pulse',
        fontWeight: FontWeight.w700,
        fontSize: (width * .126 * fontScale).clamp(24.0, 42.0),
        height: 1.05,
        color: accentColor,
        shadows: const []);
    final independentFragments = source.hasWordTiming &&
        [
          for (int i = 1; i < source.words.length; i++)
            source.words[i].timestamp == source.words[i - 1].timestamp &&
                source.wordEndAt(i) != source.wordEndAt(i - 1)
        ].contains(true);
    final rendered = source.hasWordTiming
        ? independentFragments
            ? TimedLyricText(
                line: source,
                position: position,
                align: TextAlign.center,
                progressive: true,
                wordSweep: true,
                reduceMotion: still,
                highlight: accentColor)
            : MotionLyricText(
                line: source,
                position: position,
                mode: LyricMotionMode.kinetic,
                accent: accentColor,
                align: TextAlign.center,
                reduceMotion: still)
        : LyricLinePresence(
            position: playbackPosition ?? position,
            playing: playing,
            reducedMotion: still,
            confirmedAdvance: confirmedAdvance,
            child: Text(source.text, textAlign: TextAlign.center));
    return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
      ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: math.max(1, box.maxHeight - captionHeight)),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                  width: width,
                  child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: DefaultTextStyle(
                          style: font,
                          textAlign: TextAlign.center,
                          child: Transform.translate(
                            offset: Offset(
                                0,
                                still
                                    ? 0
                                    : 7 * (1 - lineTransition.clamp(0.0, 1.0))),
                            child: Transform.scale(
                              scale: still
                                  ? 1
                                  : .975 +
                                      .025 * lineTransition.clamp(0.0, 1.0),
                              child: Opacity(
                                opacity: still
                                    ? 1
                                    : .85 +
                                        .15 * lineTransition.clamp(0.0, 1.0),
                                child: rendered,
                              ),
                            ),
                          )))))),
      if (caption)
        _CompactMeaningCaption(
            meaning: meaning,
            height: captionHeight,
            backdrop: lyricBackdrop,
            reducedMotion: still)
    ]));
  }

  Widget _word(
    List<TimedLyricWord> words,
    int j,
    int i,
    double now,
    bool still,
    double width,
    double fraction,
  ) {
    final w = words[j];
    final start = w.start.inMicroseconds / 1e6;
    final end = (w.end ?? (j + 1 < words.length ? words[j + 1].start : null))
        ?.inMicroseconds;
    final span = math.max(.05, (end == null ? start + .37 : end / 1e6) - start);
    final u = ((now - start) / (span * .88).clamp(.145, .346)).clamp(0.0, 1.0);
    final k = still
        ? 1.0
        : fitCompactStage
            ? Curves.easeOutCubic.transform(u)
            : _easeOutBack(u);
    final beat =
        still ? 0.0 : math.sin(math.pi * u) * (fitCompactStage ? .42 : 1.0);
    final accent = j == words.length - 1 || w.text.length >= 6;
    final current = now >= start && (end == null || now < end / 1e6);
    final originalDirection =
        _arrivalVectors[(j + i * 2) % _arrivalVectors.length];
    final direction = fitCompactStage
        ? originalDirection * math.min(1.0, width / 320.0)
        : originalDirection;
    final alpha = still ? 1.0 : _smooth(0, .44, u);
    final color = now < start
        ? Colors.white54
        : fitCompactStage || current || accent
            ? accentColor
            : Colors.white;
    final text = Text(
      w.text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: 'Pulse',
        fontSize: width *
            (fitCompactStage
                ? (accent ? .137 : .125)
                : (accent ? .244 : .176)) *
            (fitCompactStage ? 1 : (.52 + .48 * fraction)) *
            fontScale,
        height: .99,
        letterSpacing: -.51,
        fontWeight: FontWeight.w700,
        color: color,
        shadows: fitCompactStage && now >= start
            ? const [
                Shadow(
                    color: Colors.black54, blurRadius: 2, offset: Offset(0, 1))
              ]
            : null,
      ),
    );
    // The compact real player has many other continuously painted layers.
    // Avoid allocating/releasing an expensive blur layer for every word.
    final blur = still || fitCompactStage ? 0.0 : 2.67 * (1 - u) * (1 - u);
    return Opacity(
      opacity: alpha,
      child: Transform.translate(
        offset: direction * (1 - k) + Offset(0, -3.9 * beat),
        child: Transform.rotate(
          angle: (j.isEven ? -1 : 1) * .16 * (1 - k),
          child: Transform.scale(
            scale: .61 + .39 * k + .071 * beat,
            child: blur < .22
                ? text
                : ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: direction.dx == 0 ? .22 : blur,
                      sigmaY: direction.dy == 0 ? .22 : blur,
                    ),
                    child: text,
                  ),
          ),
        ),
      ),
    );
  }
}

List<TimedLyricWord> _cues(TimedLyricLine l) => l.hasWordTiming
    ? l.words
    : [TimedLyricWord(text: l.text, start: l.start, end: l.end)];
double _smooth(double a, double b, double t) {
  final q = ((t - a) / (b - a)).clamp(0.0, 1.0);
  return q * q * (3 - 2 * q);
}

/// Standalone visual prototype #2: **Cinematic Flow**.
/// Fluid luminous sweeps, gentle sine-wave baseline drift, and genuine soft
/// depth-of-field blur ([ImageFilter.blur]) on non-active past/future lines.
/// Distinct from Kinetic Lyrics. Preserves Apple Music mode untouched.
class CinematicFlowLyricsView extends StatelessWidget {
  const CinematicFlowLyricsView({
    super.key,
    required this.lines,
    required this.position,
    this.sweepColor = const Color(0xFFFFF2CC),
    this.reducedMotion = false,
    this.fontScale = 1.0,
    this.fitCompactStage = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
    this.displayedLine,
    this.meaning,
    this.showMeaning = false,
    this.contextualOnly = false,
    this.previousIndex = -1,
    this.cueFactor = 0,
    this.lineTransition,
    this.showInstrumentalCue = false,
    this.confirmedAdvance = false,
    this.estimatedCue = false,
    this.playing = false,
    this.playbackPosition,
    this.lyricBackdrop = const Color(0xff242126),
  });

  final List<TimedLyricLine> lines;
  final Duration position;
  final Color sweepColor;
  final bool reducedMotion;
  final double fontScale;
  final bool fitCompactStage;
  final EdgeInsetsGeometry padding;
  final LyricLine? displayedLine;
  final String? meaning;
  final bool showMeaning;
  final bool contextualOnly,
      showInstrumentalCue,
      playing,
      confirmedAdvance,
      estimatedCue;
  final int previousIndex;
  final double cueFactor;
  final double? lineTransition;
  final Duration? playbackPosition;
  final Color lyricBackdrop;

  @override
  Widget build(BuildContext context) {
    final still = reducedMotion || MediaQuery.disableAnimationsOf(context);
    if (fitCompactStage && contextualOnly) {
      return ClipRect(
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: LayoutBuilder(
                  builder: (context, bounds) => _compactFlow(
                      context,
                      bounds.maxWidth,
                      bounds.maxHeight,
                      math.max(0, previousIndex),
                      position.inMicroseconds / 1e6,
                      still,
                      1,
                      1))));
    }
    if (lines.isEmpty) return const SizedBox.shrink();
    final index = _resolveActiveLineIndex(lines, position);
    final now = position.inMicroseconds / 1e6;
    final line = lines[index];
    if (position < line.start || (line.end != null && position >= line.end!))
      return const SizedBox.shrink();
    final start = line.start.inMicroseconds / 1e6;
    final before = index == 0 ? null : lines[index - 1].end;
    final after = index == lines.length - 1 ? null : lines[index + 1].start;
    final entry = before == null || line.start > before;
    final leave = line.end != null && (after == null || after > line.end!);
    final end = line.end?.inMicroseconds;
    final ease = end == null ? .18 : math.min(.18, (end / 1e6 - start) * .33);
    final enter = still || !entry ? 1.0 : _smooth(start, start + ease, now);
    final exit = still || !leave || end == null
        ? 0.0
        : _smooth(end / 1e6 - ease, end / 1e6, now);
    final f = still || (entry && (!fitCompactStage || index == 0))
        ? 1.0
        : _smooth(start, start + .41, now);
    final lift = still ? 0.0 : 1 - _smooth(start, start + .38, now);
    return Semantics(
      label: line.text,
      excludeSemantics: true,
      child: ClipRect(
        child: Padding(
          padding: fitCompactStage
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
              : padding,
          child: LayoutBuilder(
            builder: (ctx, box) {
              final width = box.hasBoundedWidth ? box.maxWidth : 320.0;
              final height = box.hasBoundedHeight ? box.maxHeight : 290.0;
              if (fitCompactStage) {
                return _compactFlow(ctx, width, height, index, now, still,
                    still ? 1 : (lineTransition ?? f).clamp(0.0, 1.0), 1);
              }
              final band = height * .378;
              final rowHeight = band * .96;
              final rawActiveTop = height * .5 + band * (1 - f) - band * .48;
              // At entry the old depth layout could place the active
              // baseline below the viewport on short phones. Move the
              // complete stack together, staying inside the active band.
              final activeTop = fitCompactStage
                  ? rawActiveTop.clamp(0.0, math.max(0.0, height - rowHeight))
                  : rawActiveTop;
              return Opacity(
                opacity: enter * (1 - exit),
                child: SizedBox(
                  width: width,
                  height: height,
                  child: Stack(
                    clipBehavior: Clip.hardEdge,
                    children: [
                      for (int i = math.max(0, index - 2);
                          i <= math.min(lines.length - 1, index + 1);
                          i++)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: activeTop + band * (i - index),
                          height: rowHeight,
                          child: _line(
                            lines[i],
                            i == index,
                            i - index + 1 - f,
                            width,
                            now,
                            still,
                            lift,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  // A song's immutable timing lines own their measurements weakly. Repeated
  // playhead frames never rebuild paragraph layout just to change paint scale.
  static final _compactSizes = Expando<Map<Object, double>>();

  /// Stable centered line geometry with a continuous change of emphasis.
  /// Text is measured once per paint at full available width; moving rows
  /// keep their line wrapping, while paint-only scale changes their depth.
  Widget _compactFlow(BuildContext context, double width, double height,
      int index, double now, bool still, double f, double opacity) {
    final caption = showMeaning || (meaning?.isNotEmpty ?? false);
    final rowHeight = height * (caption ? .39 : .36);
    final spacing = height * (caption ? .34 : .33);
    final captionHeight = caption
        ? math.min(lyricMeaningCaptionExtent(context), rowHeight * .42)
        : 0.0;
    final textHeight = math.max(1.0, rowHeight - captionHeight);
    final usableWidth = math.max(1.0, width - 12);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    const base = TextStyle(
      fontFamily: 'LyricSerif',
      fontStyle: FontStyle.italic,
      fontWeight: FontWeight.w700,
      height: 1.10,
    );
    Widget row(int i) {
      final line = lines[i];
      final distance = contextualOnly
          ? previousIndex < 0
              ? i + cueFactor
              : i - previousIndex - (i <= previousIndex ? cueFactor : 0)
          : i - index + 1 - f - (i < index ? cueFactor : 0);
      final depth = distance.abs().clamp(0.0, 1.0);
      final focus = contextualOnly ? .28 * (1 - depth) : 1 - depth;
      // Fit wrapping by font measurement rather than squeezing the entire
      // multiline block into a narrow scaled copy of the stage.
      final preferred = (width * .112 * fontScale).clamp(22.0, 38.0);
      final geometry = (usableWidth, textHeight, scaler, direction, fontScale);
      final cached = _compactSizes[line] ??= <Object, double>{};
      double measure() {
        double lo = 10, hi = preferred;
        final painter = TextPainter(
            textDirection: direction,
            textScaler: scaler,
            textAlign: TextAlign.center);
        for (int n = 0; n < 8; n++) {
          final size = (lo + hi) * .5;
          painter.text =
              TextSpan(text: line.text, style: base.copyWith(fontSize: size));
          painter.layout(maxWidth: usableWidth);
          if (painter.height <= textHeight - 4) {
            lo = size;
          } else {
            hi = size;
          }
        }
        painter.dispose();
        return lo;
      }

      if (cached.length >= 4 && !cached.containsKey(geometry)) cached.clear();
      final size = cached.putIfAbsent(geometry, measure);
      final style = base.copyWith(
          fontSize: size,
          color: Colors.white,
          shadows: i == index
              ? const [
                  Shadow(
                      color: Colors.black54,
                      blurRadius: 2,
                      offset: Offset(0, 1))
                ]
              : null);
      final words = line.words;
      final sourceMatches = words.isNotEmpty &&
          words.map((word) => word.text).join(' ') == line.text;
      final highlighted = !contextualOnly && i == index;
      // No splitting on estimated timing. Preserve natural wrapping and
      // shape in every row, including RTL and mixed-script lines.
      Widget label;
      if (highlighted &&
          displayedLine != null &&
          displayedLine!.hasWordTiming) {
        label = DefaultTextStyle(
            style: style.copyWith(color: sweepColor),
            textAlign: TextAlign.center,
            child: TimedLyricText(
                line: displayedLine!,
                position: position,
                align: TextAlign.center,
                reduceMotion: still,
                progressive: true,
                wordSweep: true,
                highlight: sweepColor));
      } else if (highlighted && sourceMatches) {
        // Standalone synthetic prototypes without a provider source preserve
        // their previous line/word display (not an invented timing path).
        label = Text.rich(
            TextSpan(style: style, children: [
              for (final (j, word) in words.indexed)
                TextSpan(
                    text: j == 0 ? word.text : ' ${word.text}',
                    style: TextStyle(
                        color: now >= word.start.inMicroseconds / 1e6
                            ? sweepColor
                            : Colors.white70)),
            ]),
            textAlign: TextAlign.center);
      } else {
        label = Text(line.text,
            style:
                style.copyWith(color: highlighted ? sweepColor : Colors.white),
            textAlign: TextAlign.center);
      }
      if (highlighted &&
          displayedLine != null &&
          !displayedLine!.hasWordTiming) {
        label = LyricLinePresence(
            position: playbackPosition ?? position,
            playing: playing,
            reducedMotion: still,
            confirmedAdvance: confirmedAdvance,
            child: label);
      }
      return Positioned(
        key: ValueKey(('centered_lyric', i)),
        left: 6,
        right: 6,
        top: height * .5 - rowHeight * .5 + spacing * distance,
        height: rowHeight,
        child: Opacity(
          opacity: (.48 + .52 * focus) *
              (1 - _smooth(1.02, 1.50, distance.abs().toDouble())),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: textHeight),
                  child: Transform.scale(
                    scale: .68 + .32 * focus,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(width: usableWidth, child: label)),
                  )),
              if (caption)
                _CompactMeaningCaption(
                    meaning: highlighted ? meaning : null,
                    height: captionHeight,
                    backdrop: lyricBackdrop,
                    reducedMotion: still),
            ]),
          ),
        ),
      );
    }

    return Opacity(
      opacity: opacity,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(clipBehavior: Clip.hardEdge, children: [
          for (int i = math.max(0, index - 2);
              i <= math.min(lines.length - 1, index + 2);
              i++)
            row(i),
          if (contextualOnly && showInstrumentalCue)
            Positioned.fill(
                child: IgnorePointer(
                    child: Center(
                        child: Opacity(
                            opacity: cueFactor.clamp(0.0, 1.0),
                            child: InstrumentalLyricCue(
                                active: playing,
                                confirmedAdvance: confirmedAdvance,
                                estimated: estimatedCue,
                                reducedMotion: still,
                                tailOpacity: lyricGapTailOpacity(
                                    playbackPosition ?? position,
                                    lines.map((line) => line.start)),
                                accent: sweepColor,
                                playbackPosition:
                                    playbackPosition ?? position))))),
        ]),
      ),
    );
  }

  Widget _line(
    TimedLyricLine l,
    bool active,
    double distance,
    double width,
    double now,
    bool still,
    double lift,
  ) {
    final depth = distance.abs().clamp(0.0, 1.0);
    const base = TextStyle(
      fontFamily: 'LyricSerif',
      fontStyle: FontStyle.italic,
      fontWeight: FontWeight.w700,
      height: 1.05,
    );
    final words = _cues(l);
    final fontSize =
        width * (fitCompactStage ? .171 : (.171 - .077 * depth)) * fontScale;
    Widget label = active
        ? Wrap(
            spacing: width * .032,
            runSpacing: 0,
            alignment: WrapAlignment.center,
            children: [
              for (int j = 0; j < words.length; j++)
                _word(words, j, now, still, base.copyWith(fontSize: fontSize)),
            ],
          )
        : Text(
            l.text,
            textAlign: TextAlign.center,
            style: base.copyWith(fontSize: fontSize, color: Colors.white),
          );
    label = FittedBox(
      fit: BoxFit.scaleDown,
      child: Padding(
        padding: fitCompactStage
            ? EdgeInsets.symmetric(horizontal: width * .075, vertical: 6)
            : EdgeInsets.zero,
        child: SizedBox(width: width, child: label),
      ),
    );
    if (fitCompactStage) {
      label = Transform.scale(scale: 1 - .38 * depth, child: label);
    }
    final sigma = still || fitCompactStage ? 0.0 : depth * 1.12;
    if (sigma > .06)
      label = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: label,
      );
    return Opacity(
      opacity: (1 - depth * .689) * (1 - _smooth(1.05, 1.54, distance.abs())),
      child: Transform.translate(
        offset: Offset(active ? -width * .047 * lift : 0, 0),
        child: label,
      ),
    );
  }

  Widget _word(
    List<TimedLyricWord> words,
    int i,
    double now,
    bool still,
    TextStyle style,
  ) {
    final word = words[i];
    final start = word.start.inMicroseconds / 1e6;
    final end = (word.end ?? (i + 1 < words.length ? words[i + 1].start : null))
        ?.inMicroseconds;
    final duration = end == null ? .62 : math.max(.06, end / 1e6 - start);
    final f = still
        ? (now >= start ? 1.0 : 0.0)
        : _smooth(start, start + duration, now);
    final wave =
        still ? 0.0 : math.sin(math.pi * f) * (fitCompactStage ? .35 : 1);
    final label = Text(
      word.text,
      textAlign: fitCompactStage ? TextAlign.center : null,
      style: style.copyWith(color: Colors.white),
    );
    final edge = .02 + .96 * f;
    return Transform.translate(
      offset: Offset(0, -4 * wave),
      child: Transform.scale(
        scale: 1 + .045 * wave,
        child: ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (rect) => LinearGradient(
            colors: [
              sweepColor,
              sweepColor,
              Colors.white.withValues(alpha: .54),
              Colors.white.withValues(alpha: .54),
            ],
            stops: [0, math.max(0, edge - .054), math.min(1, edge + .054), 1],
          ).createShader(rect),
          child: label,
        ),
      ),
    );
  }
}

class _CompactMeaningCaption extends StatelessWidget {
  const _CompactMeaningCaption(
      {required this.meaning,
      required this.height,
      required this.backdrop,
      this.reducedMotion = false});
  final bool reducedMotion;
  final String? meaning;
  final double height;
  final Color backdrop;
  @override
  Widget build(BuildContext context) => SizedBox(
      height: height,
      child: meaning == null
          ? null
          : SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const SizedBox(height: 3),
                LyricsMeaningSubtitle(meaning!,
                    align: TextAlign.center,
                    backdrop: backdrop,
                    reducedMotion: reducedMotion),
                const LyricsMeaningAttribution(lyricSurface: true),
              ]),
            ));
}

/// One compact stage retains actual context through both sung and gap states.
/// The row keys track source identities, not whether a line is highlighted.
class _KineticContext extends StatelessWidget {
  const _KineticContext({
    required this.lines,
    required this.activeIndex,
    required this.activeBuilder,
    required this.previousIndex,
    required this.cueFactor,
    required this.showCue,
    required this.confirmedAdvance,
    required this.estimatedCue,
    required this.accent,
    required this.playing,
    required this.reducedMotion,
    required this.playbackPosition,
  });
  final List<TimedLyricLine> lines;
  final int activeIndex, previousIndex;
  final Widget Function(BuildContext, BoxConstraints) activeBuilder;
  final double cueFactor;
  final bool showCue, playing, reducedMotion, confirmedAdvance, estimatedCue;
  final Color accent;
  final Duration playbackPosition;
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, bounds) {
        final previous = activeIndex >= 0 ? activeIndex - 1 : previousIndex;
        final next = activeIndex >= 0 ? activeIndex + 1 : previousIndex + 1;
        final motion = reducedMotion || !playing
            ? Duration.zero
            : const Duration(milliseconds: 240);
        final height = bounds.maxHeight;
        Widget row(int index, double y, double fraction,
                {bool active = false}) =>
            AnimatedPositioned(
              key: ValueKey(('kinetic_context_row', index)),
              duration: motion,
              curve: Curves.easeOutCubic,
              top: height * y,
              left: 14,
              right: 14,
              height: height * fraction,
              child: active
                  ? LayoutBuilder(builder: activeBuilder)
                  : Center(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                            width: math.max(1, bounds.maxWidth - 28),
                            child: Text(lines[index].text,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontFamily: 'Pulse',
                                    fontSize: 22,
                                    color: Colors.white.withValues(alpha: .54),
                                    fontWeight: FontWeight.w700)),
                          )),
                    ),
            );
        return Stack(
            key: const ValueKey('kinetic_shared_stage'),
            fit: StackFit.expand,
            children: [
              if (previous >= 0 && previous < lines.length)
                row(previous, .025, .22),
              if (activeIndex >= 0 && activeIndex < lines.length)
                row(activeIndex, .245, .51, active: true),
              if (next >= 0 && next < lines.length) row(next, .755, .22),
              if (showCue)
                Center(
                    child: Opacity(
                  opacity: cueFactor.clamp(0.0, 1.0),
                  child: InstrumentalLyricCue(
                    active: playing,
                    confirmedAdvance: confirmedAdvance,
                    estimated: estimatedCue,
                    reducedMotion: reducedMotion,
                    tailOpacity: lyricGapTailOpacity(
                        playbackPosition, lines.map((line) => line.start)),
                    accent: accent,
                    playbackPosition: playbackPosition,
                  ),
                )),
            ]);
      });
}
