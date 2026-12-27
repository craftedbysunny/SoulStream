import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'bounded_lyric_clock.dart';
import '../services/lyrics_service.dart';

class TimedLyricText extends StatefulWidget {
  const TimedLyricText({
    super.key,
    required this.line,
    required this.position,
    this.align,
    this.underline,
    this.reduceMotion = false,
    this.progressive = false,
    this.playing = false,
    this.playbackSpeed = 1,
    this.wordSweep = false,
    this.highlight,
  });

  final LyricLine line;
  final Duration position;
  final TextAlign? align;
  final Color? underline;
  final bool reduceMotion;
  final bool progressive;

  final bool playing, wordSweep;
  final double playbackSpeed;
  final Color? highlight;

  @override
  State<TimedLyricText> createState() => _TimedLyricTextState();
}

class _TimedLyricTextState extends State<TimedLyricText>
    with SingleTickerProviderStateMixin {
  late final _clock = BoundedLyricClock(this);
  bool _reduced = false;
  bool _visible = true;
  bool _initialized = false;

  int _wordAt(Duration position) =>
      widget.line.words.lastIndexWhere((w) => w.timestamp <= position);

  Duration? _boundary(Duration position) {
    final i = _wordAt(position);
    Duration? boundary;
    void include(Duration? value) {
      if (value != null &&
          value > position &&
          (boundary == null || value < boundary!)) {
        boundary = value;
      }
    }

    include(widget.line.endTimestamp);
    if (i < 0) {
      include(
          widget.line.words.isEmpty ? null : widget.line.words.first.timestamp);
      return boundary;
    }
    var first = i;
    while (first > 0 &&
        widget.line.words[first - 1].timestamp ==
            widget.line.words[i].timestamp) {
      first--;
    }
    Duration? groupEnd;
    for (var j = first; j <= i; j++) {
      final actual = widget.line.wordEndAt(j);
      if (actual != null &&
          actual > position &&
          (groupEnd == null || actual > groupEnd)) {
        groupEnd = actual;
      }
    }
    include(groupEnd);
    // Some provider fragments overlap. Never paint the future distinct word
    // merely because a current group has a later explicit end.
    include(widget.line.nextDistinctWordStart(i));
    return boundary;
  }

  void _syncClock({bool snap = false}) {
    final boundary = _boundary(widget.position);
    _clock.update(
      sample: widget.position,
      animate: widget.playing &&
          !_reduced &&
          _visible &&
          !widget.reduceMotion &&
          widget.line.hasWordTiming &&
          boundary != null,
      speed: widget.playbackSpeed,
      boundary: boundary,
      cue: _wordAt(widget.position),
      snap: snap,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    final visible = TickerMode.valuesOf(context).enabled;
    if (!_initialized || reduced != _reduced || visible != _visible) {
      _initialized = true;
      _reduced = reduced;
      _visible = visible;
      _syncClock(snap: true);
    }
  }

  @override
  void didUpdateWidget(covariant TimedLyricText oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncClock(snap: oldWidget.line != widget.line);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: _clock,
      builder: (context, _) => _text(context, _clock.position));

  Widget _text(BuildContext context, Duration position) {
    final line = widget.line;
    final color = widget.underline;
    final align = widget.align;
    if (!line.hasWordTiming) {
      // A line-only provider cannot tell us when each word was sung.
      return Text(line.text,
          textAlign: align,
          style: color == null
              ? null
              : TextStyle(
                  decoration: TextDecoration.underline,
                  decorationThickness: 1.8,
                  decorationColor: color));
    }
    final words = line.words;
    final current = words.lastIndexWhere((w) => w.timestamp <= position);
    var first = current;
    while (
        first > 0 && words[first - 1].timestamp == words[current].timestamp) {
      first--;
    }
    final defaults = DefaultTextStyle.of(context);
    final alignment = align ?? defaults.textAlign ?? TextAlign.start;
    final muted = widget.progressive ? Colors.white38 : Colors.white54;
    final bright = widget.highlight ?? defaults.style.color ?? Colors.white;
    final reduced = widget.reduceMotion || _reduced;
    final end = current >= 0 ? line.wordEndAt(current) : null;
    double measured = 1;
    if (current >= 0 && end != null && !reduced) {
      final start = words[current].timestamp;
      measured =
          ((position - start).inMicroseconds / (end - start).inMicroseconds)
              .clamp(0.0, 1.0);
    }
    Widget text(double progress) {
      final sweep = widget.wordSweep &&
          current >= 0 &&
          !reduced &&
          [for (var j = first; j <= current; j++) line.wordEndAt(j)]
              .any((end) => end != null);
      final span = TextSpan(children: [
        for (var i = 0; i < words.length; i++)
          TextSpan(
              text: words[i].text,
              style: i > current
                  ? TextStyle(color: muted)
                  : i >= first && i <= current && (widget.progressive || sweep)
                      ? TextStyle(
                          color: sweep
                              ? Color.lerp(bright, Colors.white, .12)
                              : widget.highlight != null && reduced
                                  ? bright
                                  : Color.lerp(
                                      Colors.white60, bright, progress))
                      : widget.highlight == null
                          ? null
                          : TextStyle(color: bright)),
      ]);
      Widget label =
          Text.rich(span, semanticsLabel: line.text, textAlign: alignment);
      if (current < 0) return label;
      final start =
          words.take(first).fold<int>(0, (n, word) => n + word.text.length);
      final finish = words
          .take(current + 1)
          .fold<int>(0, (n, word) => n + word.text.length);
      final visibleStart = start +
          words[first].text.length -
          words[first].text.trimLeft().length;
      final visibleEnd = finish -
          words[current].text.length +
          words[current].text.trimRight().length;
      final ranges = widget.wordSweep
          ? [
              for (int i = first; i <= current; i++)
                () {
                  final offset = words
                      .take(i)
                      .fold<int>(0, (n, word) => n + word.text.length);
                  final word = words[i];
                  final suppliedEnd = line.wordEndAt(i);
                  final p = suppliedEnd == null
                      ? 1.0
                      : ((position - word.timestamp).inMicroseconds /
                              (suppliedEnd - word.timestamp).inMicroseconds)
                          .clamp(0.0, 1.0);
                  return (
                    start:
                        offset + word.text.length - word.text.trimLeft().length,
                    end: offset + word.text.trimRight().length,
                    progress: p
                  );
                }(),
            ]
          : <({int start, int end, double progress})>[];
      if (sweep) {
        label = CustomPaint(
            key: const ValueKey('timed_word_glyph_sweep'),
            foregroundPainter: LyricWordSweep(
              text: TextSpan(
                  style: defaults.style.copyWith(shadows: const []),
                  children: [
                    for (var i = 0; i < words.length; i++)
                      TextSpan(
                          text: words[i].text,
                          style: TextStyle(
                              color: i >= first && i <= current
                                  ? bright
                                  : Colors.transparent)),
                  ]),
              direction: Directionality.of(context),
              scaler: MediaQuery.textScalerOf(context),
              align: alignment,
              progress: progress,
              start: visibleStart,
              end: visibleEnd,
              segments: ranges,
            ),
            child: label);
      }
      if (color == null) return label;
      return CustomPaint(
          key: const ValueKey('word_underline'),
          foregroundPainter: LyricUnderline(
            text: TextSpan(style: defaults.style, children: [span]),
            direction: Directionality.of(context),
            scaler: MediaQuery.textScalerOf(context),
            align: alignment,
            color: color,
            progress: progress,
            start: visibleStart,
            end: visibleEnd,
            segments: ranges,
          ),
          child: label);
    }

    // During actual playback the bounded bridge paints at screen cadence.
    // In legacy direct callers, smoothly reconcile seek samples only.
    if (widget.playing ||
        widget.wordSweep ||
        reduced ||
        end == null ||
        current < 0 ||
        (!widget.progressive && color == null)) return text(measured);
    return TweenAnimationBuilder<double>(
      key: ValueKey((line, current)),
      tween: Tween(begin: measured, end: measured),
      duration: const Duration(milliseconds: 70),
      builder: (_, value, __) => text(value),
    );
  }
}

/// Paint the actual timed group over its existing shaped glyph bounds, not
/// letter-by-letter reconstructed text. This is a continuous visual sweep
/// across a known word/syllable duration, not invented grapheme timestamps.
class LyricWordSweep extends CustomPainter {
  const LyricWordSweep(
      {required this.text,
      required this.direction,
      required this.scaler,
      required this.align,
      required this.progress,
      required this.start,
      required this.end,
      this.segments = const []});
  final TextSpan text;
  final TextDirection direction;
  final TextScaler scaler;
  final TextAlign align;
  final double progress;
  final int start, end;
  final List<({int start, int end, double progress})> segments;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final layout = TextPainter(
        text: text,
        textDirection: direction,
        textAlign: align,
        textScaler: scaler)
      ..layout(minWidth: size.width, maxWidth: size.width);
    final ranges = segments.isEmpty
        ? [(start: start, end: end, progress: progress)]
        : segments;
    for (final range in ranges) {
      if (range.start >= range.end || range.progress <= 0) continue;
      final boxes = layout.getBoxesForSelection(
          TextSelection(baseOffset: range.start, extentOffset: range.end));
      var left = boxes.fold<double>(0, (n, box) => n + box.right - box.left) *
          range.progress;
      for (final box in boxes) {
        if (left <= 0) break;
        final width = box.right - box.left;
        final portion = left.clamp(0.0, width);
        final rtl = box.direction == TextDirection.rtl;
        final rect = Rect.fromLTRB(rtl ? box.right - portion : box.left,
            box.top - 2, rtl ? box.right : box.left + portion, box.bottom + 2);
        canvas.save();
        canvas.clipRect(rect);
        layout.paint(canvas, Offset.zero);
        canvas.restore();
        left -= portion;
      }
    }
    layout.dispose();
  }

  @override
  bool shouldRepaint(covariant LyricWordSweep old) =>
      !listEquals(old.segments, segments) ||
      old.progress != progress ||
      old.text != text ||
      old.start != start ||
      old.end != end ||
      old.align != align ||
      old.scaler != scaler ||
      old.direction != direction;
}

/// Follow actual glyph bounds, including wrapping and right-to-left text.
class LyricUnderline extends CustomPainter {
  const LyricUnderline(
      {required this.text,
      required this.direction,
      required this.scaler,
      required this.align,
      required this.color,
      required this.progress,
      required this.start,
      required this.end,
      this.segments = const []});
  final TextSpan text;
  final TextDirection direction;
  final TextScaler scaler;
  final TextAlign align;
  final Color color;
  final double progress;
  final int start;
  final int end;
  final List<({int start, int end, double progress})> segments;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final layout = TextPainter(
        text: text,
        textAlign: align,
        textDirection: direction,
        textScaler: scaler)
      ..layout(minWidth: size.width, maxWidth: size.width);
    final ranges = segments.isEmpty
        ? [(start: start, end: end, progress: progress)]
        : segments;
    final paint = Paint()
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    for (final range in ranges) {
      if (range.start >= range.end || range.progress <= 0) continue;
      final boxes = layout.getBoxesForSelection(
          TextSelection(baseOffset: range.start, extentOffset: range.end));
      var left = boxes.fold<double>(0, (n, box) => n + box.right - box.left) *
          range.progress;
      for (final box in boxes) {
        if (left <= 0) break;
        final width = box.right - box.left;
        final portion = left.clamp(0.0, width);
        final y = box.bottom - 1.5;
        final rtl = box.direction == TextDirection.rtl;
        canvas.drawLine(Offset(rtl ? box.right : box.left, y),
            Offset(rtl ? box.right - portion : box.left + portion, y), paint);
        left -= portion;
      }
    }
    layout.dispose();
  }

  @override
  bool shouldRepaint(LyricUnderline old) =>
      !listEquals(old.segments, segments) ||
      old.progress != progress ||
      old.text != text ||
      old.start != start ||
      old.end != end ||
      old.direction != direction ||
      old.scaler != scaler ||
      old.align != align ||
      old.color != color;
}
