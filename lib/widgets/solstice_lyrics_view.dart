import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'bounded_lyric_clock.dart';

import '../festive_motion/lyric_motion_prototypes.dart';
import '../services/hinglish_lyrics.dart';
import '../services/lyrics_service.dart';
import '../services/artwork_palette.dart';

/// Provider data adapter. It never invents syllable timings or an end time.
/// Empty timed markers close the preceding line, preserving known gaps.
class SolsticeLyricsTimeline {
  SolsticeLyricsTimeline._(this.lines, this._sources, this._displayed);

  factory SolsticeLyricsTimeline.fromLines(
    List<LyricLine> source, {
    required bool hinglish,
  }) {
    final lines = <TimedLyricLine>[];
    final sources = <LyricLine>[];
    final displayedSources = <LyricLine>[];
    for (var i = 0; i < source.length; i++) {
      final original = source[i];
      final next = i + 1 < source.length ? source[i + 1].timestamp : null;
      final explicit = original.endTimestamp;
      final end = explicit != null &&
              explicit > original.timestamp &&
              (next == null || explicit < next)
          ? explicit
          : next;
      if (original.text.trim().isEmpty ||
          original.isInstrumentalMarker ||
          (end != null && end <= original.timestamp)) {
        continue;
      }
      final displayed = hinglish ? HinglishLyrics.line(original) : original;
      lines.add(
        TimedLyricLine(
          text: displayed.text,
          start: original.timestamp,
          end: end,
          words: _wholeWords(displayed, end),
        ),
      );
      sources.add(original);
      displayedSources.add(LyricLine(
          timestamp: displayed.timestamp,
          text: displayed.text,
          words: displayed.words,
          endTimestamp: end));
    }
    return SolsticeLyricsTimeline._(
      List.unmodifiable(lines),
      List.unmodifiable(sources),
      List.unmodifiable(displayedSources),
    );
  }

  final List<TimedLyricLine> lines;
  final List<LyricLine> _sources;
  final List<LyricLine> _displayed;

  LyricLine displayedAt(int index) => _displayed[index];
  LyricLine sourceAt(int index) => _sources[index];

  static final _whitespace = RegExp(r'\s+');
  // Per-word Wrap changes bidi ordering, and independent text runs can break
  // connected-script shaping. Keep RTL lines intact, even with timed fragments.
  static final _rtl = RegExp(r'[\u0590-\u08ff\ufb1d-\ufdff\ufe70-\ufeff]');

  static List<TimedLyricWord> _wholeWords(LyricLine line, Duration? end) {
    if (!line.hasWordTiming || _rtl.hasMatch(line.text)) return const [];
    final tokens = line.words.map((word) => word.text.trim()).toList();
    // The visual prototype deliberately separates complete words. Do not
    // insert spaces into provider syllable spans, graphemes, or CJK text.
    if (tokens.any((word) => word.isEmpty || _whitespace.hasMatch(word)) ||
        tokens.join(' ') != line.text.trim().replaceAll(_whitespace, ' ') ||
        (end != null && line.words.last.timestamp >= end)) {
      return const [];
    }
    return List.unmodifiable([
      for (var i = 0; i < line.words.length; i++)
        TimedLyricWord(
          text: tokens[i],
          start: line.words[i].timestamp,
          end: line.wordEndAt(i) ?? end,
        ),
    ]);
  }

  int activeIndex(Duration position) {
    var low = 0;
    var high = lines.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (lines[mid].start <= position) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final index = low - 1;
    if (index < 0) return -1;
    final end = lines[index].end;
    return end != null && position >= end ? -1 : index;
  }

  // Bound extrapolation to the next actual provider cue. Never reveal a
  // new word or line on an interpolated clock alone.
  Duration? nextBoundary(Duration position) {
    final active = activeIndex(position);
    if (active < 0) {
      for (final line in lines) {
        if (line.start > position) return line.start;
      }
      return null;
    }
    final line = lines[active];
    final displayed = _displayed[active];
    if (displayed.hasWordTiming) {
      for (final word in displayed.words) {
        if (word.timestamp > position) {
          return line.end != null && line.end! < word.timestamp
              ? line.end
              : word.timestamp;
        }
      }
    }
    return line.end;
  }

  LyricLine? activeSource(Duration position) {
    final index = activeIndex(position);
    return index < 0 ? null : _sources[index];
  }
}

/// Hosts the exact approved Solstice scenes on the full player's playhead.
/// Existing lyric styles remain independently selectable.
class SolsticeLyricsView extends StatefulWidget {
  const SolsticeLyricsView({
    super.key,
    required this.timeline,
    required this.position,
    required this.kinetic,
    required this.reducedMotion,
    required this.fontScale,
    required this.onSeek,
    this.meaning,
    this.showMeaning = false,
    this.playing = false,
    this.playbackSpeed = 1,
    this.progressAccent = const Color(0xffffe899),
    this.lyricBackdrop = const Color(0xff242126),
    this.trackEnded = false,
    this.verifiedInstrumentalCue = false,
    this.estimatedCue = false,
  });

  final SolsticeLyricsTimeline timeline;
  final Duration position;
  final bool kinetic;
  final bool reducedMotion;
  final double fontScale;
  final ValueChanged<Duration> onSeek;
  final String? meaning;
  final bool showMeaning;
  final bool playing;
  final double playbackSpeed;
  final Color progressAccent;
  final Color lyricBackdrop;
  final bool trackEnded;
  final bool verifiedInstrumentalCue, estimatedCue;

  @override
  State<SolsticeLyricsView> createState() => _SolsticeLyricsViewState();
}

class _SolsticeLyricsViewState extends State<SolsticeLyricsView>
    with SingleTickerProviderStateMixin {
  late final _clock = BoundedLyricClock(this);
  bool _platformReduced = false;
  bool _tickerEnabled = true;
  bool _initialized = false;
  bool _confirmedAdvance = false;
  bool _animateLineTransition = false;
  int _lineTransitionRevision = 0;

  int _activeIndex(SolsticeLyricsView view) =>
      view.trackEnded || view.verifiedInstrumentalCue
          ? -1
          : view.timeline.activeIndex(view.position);

  bool get _still =>
      widget.reducedMotion || _platformReduced || !_tickerEnabled;

  void _syncClock({bool snap = false}) {
    final active = _activeIndex(widget);
    _clock.update(
      sample: widget.position,
      animate: widget.playing && !_still && active >= 0,
      speed: widget.playbackSpeed,
      boundary: widget.timeline.nextBoundary(widget.position),
      cue: active,
      snap: snap,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final platformReduced = MediaQuery.disableAnimationsOf(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (!_initialized ||
        platformReduced != _platformReduced ||
        tickerEnabled != _tickerEnabled) {
      _initialized = true;
      _platformReduced = platformReduced;
      _tickerEnabled = tickerEnabled;
      _animateLineTransition = false;
      _lineTransitionRevision++;
      _syncClock(snap: true);
    }
  }

  @override
  void didUpdateWidget(covariant SolsticeLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final clockDelta = widget.position - oldWidget.position;
    if (!widget.playing ||
        !oldWidget.playing ||
        oldWidget.timeline != widget.timeline ||
        clockDelta < Duration.zero) {
      _confirmedAdvance = false;
    } else if (clockDelta > Duration.zero) {
      _confirmedAdvance = clockDelta.inMilliseconds <=
          (650 * widget.playbackSpeed.clamp(.1, 5)).round();
    }
    final changedContext = oldWidget.timeline != widget.timeline ||
        oldWidget.kinetic != widget.kinetic ||
        oldWidget.playbackSpeed != widget.playbackSpeed ||
        oldWidget.reducedMotion != widget.reducedMotion ||
        oldWidget.playing != widget.playing;
    final discontinuity = clockDelta < Duration.zero ||
        (clockDelta > Duration.zero &&
            !BoundedLyricClock.continuousDelta(
                clockDelta, widget.playbackSpeed));
    final active = _activeIndex(widget);
    final previous = _activeIndex(oldWidget);
    if (changedContext || discontinuity || !widget.playing || _still) {
      _animateLineTransition = false;
      // Explicit interruption must finish an in-flight visual line move even
      // if source active-line identity remains the same.
      if (changedContext || discontinuity) _lineTransitionRevision++;
    } else if (active != previous) {
      _animateLineTransition = active >= 0 &&
          BoundedLyricClock.continuousDelta(clockDelta, widget.playbackSpeed);
    }
    _syncClock(snap: changedContext || discontinuity);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final timeline = widget.timeline;
    final position = widget.position;
    final active = (widget.trackEnded || widget.verifiedInstrumentalCue)
        ? -1
        : timeline.activeIndex(position);
    final lines = timeline.lines;
    final previous = lines.lastIndexWhere((line) => line.start <= position);
    final contextual = active < 0;
    final cue =
        contextual && widget.verifiedInstrumentalCue && !widget.trackEnded;
    // A tap seeks to the currently displayed line. Swipe vertically or use
    // accessible actions to reach neighboring lines without altering playback.
    void seekNeighbor(int delta) {
      final anchor = active < 0
          ? lines.lastIndexWhere((line) => line.start <= position)
          : active;
      final target = anchor + (active < 0 && delta < 0 ? 0 : delta);
      if (target >= 0 && target < lines.length) {
        widget.onSeek(lines[target].start);
      }
    }

    return LayoutBuilder(
      builder: (context, bounds) => Column(
        children: [
          Expanded(
            child: Semantics(
              customSemanticsActions: {
                const CustomSemanticsAction(label: 'Previous lyric line'): () =>
                    seekNeighbor(-1),
                const CustomSemanticsAction(label: 'Next lyric line'): () =>
                    seekNeighbor(1),
              },
              child: GestureDetector(
                key: const ValueKey('solstice_lyrics_stage'),
                behavior: HitTestBehavior.opaque,
                onTap: active < 0
                    ? null
                    : () => widget.onSeek(lines[active].start),
                onVerticalDragEnd: (details) {
                  final velocity = details.primaryVelocity ?? 0;
                  if (velocity.abs() > 50) seekNeighbor(velocity < 0 ? 1 : -1);
                },
                child: RepaintBoundary(
                  child: TweenAnimationBuilder<Color?>(
                    // Only paint color is interpolated; the existing timing
                    // bridge, geometry and provider timeline are untouched.
                    tween: ColorTween(
                        begin: widget.progressAccent,
                        end: widget.progressAccent),
                    duration: widget.reducedMotion ||
                            MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, _) {
                      final accent = readableTrackLyricAccent(
                          value ?? widget.progressAccent, widget.lyricBackdrop);
                      // The renderer and its surrounding lines stay mounted;
                      // only an explicitly verified center/interline slot grows.
                      return TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: cue ? 1 : 0),
                        duration: widget.reducedMotion ||
                                MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        builder: (context, cueFactor, _) =>
                            TweenAnimationBuilder<double>(
                          // Kinetic carries the keyed row stage across ordinary
                          // sung/gap boundaries. Reset only on discontinuity.
                          key: ValueKey(widget.kinetic
                              ? (timeline, _lineTransitionRevision)
                              : (timeline, active, _lineTransitionRevision)),
                          tween: Tween(
                              begin: _animateLineTransition && !_still ? 0 : 1,
                              end: 1),
                          duration: _animateLineTransition && !_still
                              ? const Duration(milliseconds: 300)
                              : Duration.zero,
                          curve: Curves.easeOutCubic,
                          builder: (context, lineTransition, _) =>
                              AnimatedBuilder(
                            animation: _clock,
                            builder: (context, _) => widget.kinetic
                                ? KineticLyricsView(
                                    lines: lines,
                                    position: _clock.position,
                                    reducedMotion: widget.reducedMotion,
                                    fontScale: widget.fontScale,
                                    fitCompactStage: true,
                                    accentColor: accent,
                                    displayedLine: contextual
                                        ? null
                                        : timeline.displayedAt(active),
                                    meaning: contextual ? null : widget.meaning,
                                    showMeaning: widget.showMeaning,
                                    contextualOnly: contextual,
                                    previousIndex: previous,
                                    cueFactor: cueFactor,
                                    showInstrumentalCue: cue,
                                    confirmedAdvance: _confirmedAdvance,
                                    lineTransition: lineTransition,
                                    estimatedCue: widget.estimatedCue,
                                    playing: widget.playing,
                                    playbackPosition: position,
                                    lyricBackdrop: widget.lyricBackdrop,
                                  )
                                : CinematicFlowLyricsView(
                                    lines: lines,
                                    position: _clock.position,
                                    reducedMotion: widget.reducedMotion,
                                    fontScale: widget.fontScale,
                                    fitCompactStage: true,
                                    sweepColor: accent,
                                    displayedLine: contextual
                                        ? null
                                        : timeline.displayedAt(active),
                                    meaning: contextual ? null : widget.meaning,
                                    showMeaning: widget.showMeaning,
                                    contextualOnly: contextual,
                                    previousIndex: previous,
                                    cueFactor: cueFactor,
                                    showInstrumentalCue: cue,
                                    confirmedAdvance: _confirmedAdvance,
                                    lineTransition: lineTransition,
                                    estimatedCue: widget.estimatedCue,
                                    playing: widget.playing,
                                    playbackPosition: position,
                                    lyricBackdrop: widget.lyricBackdrop,
                                  ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
