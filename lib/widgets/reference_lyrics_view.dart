import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../services/lyrics_appearance.dart';
import '../services/artwork_palette.dart';
import 'lyrics_credit.dart';
import 'player_status_text.dart';
import 'solstice_lyrics_view.dart';
import 'timed_lyric_text.dart';

/// Three distinct lyric treatments based on the user's visual references.
/// The scroll geometry is independent of playback and active-line state:
/// no animated font resizing, moving keys, estimated seek or per-frame
/// paragraph reflow. Word emphasis uses only actual provider timestamps.
class ReferenceLyricsView extends StatefulWidget {
  const ReferenceLyricsView({
    super.key,
    required this.timeline,
    required this.position,
    required this.style,
    required this.reducedMotion,
    required this.playing,
    required this.onSeek,
    this.meaning,
    this.showMeaning = false,
    this.accent = Colors.white,
    this.playbackSpeed = 1,
    this.trackEnded = false,
    this.verifiedInstrumentalCue = false,
    this.estimatedCue = false,
    this.lyricBackdrop = const Color(0xff242126),
  });

  static bool supports(LyricsStyle style) =>
      style == LyricsStyle.centerScroll ||
      style == LyricsStyle.velvetSweep ||
      style == LyricsStyle.rollingFocus ||
      style == LyricsStyle.classic ||
      style == LyricsStyle.bitChord ||
      style == LyricsStyle.karaoke ||
      style == LyricsStyle.underline;

  final SolsticeLyricsTimeline timeline;
  final Duration position;
  final LyricsStyle style;
  final bool reducedMotion;
  final bool playing;
  final ValueChanged<Duration> onSeek;
  final String? meaning;
  final bool showMeaning;
  final Color accent;
  final double playbackSpeed;
  final bool trackEnded;
  final bool verifiedInstrumentalCue, estimatedCue;
  final Color lyricBackdrop;

  @override
  State<ReferenceLyricsView> createState() => _ReferenceLyricsViewState();
}

class _ReferenceLyricsViewState extends State<ReferenceLyricsView> {
  final _scroll = ScrollController();
  Object? _layoutKey;
  List<double> _heights = const [];
  List<double> _starts = const [];
  int? _lastActive;
  Object? _requestedAnchor;
  int _generation = 0;
  int _lastCueBoundary = 0;
  bool _confirmedAdvance = false;
  @override
  void didUpdateWidget(covariant ReferenceLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final delta = widget.position - oldWidget.position;
    if (!widget.playing ||
        !oldWidget.playing ||
        oldWidget.timeline != widget.timeline ||
        delta < Duration.zero) {
      _confirmedAdvance = false;
    } else if (delta > Duration.zero) {
      _confirmedAdvance = delta.inMilliseconds <=
          (650 * widget.playbackSpeed.clamp(.1, 5)).round();
    }
  }

  bool get _classic => widget.style == LyricsStyle.classic;
  bool get _karaoke => widget.style == LyricsStyle.karaoke;
  bool get _apple => widget.style == LyricsStyle.bitChord;
  bool get _underline => widget.style == LyricsStyle.underline;
  bool get _center =>
      widget.style == LyricsStyle.centerScroll ||
      _classic ||
      _karaoke ||
      _apple ||
      _underline;
  bool get _velvet => widget.style == LyricsStyle.velvetSweep;
  bool get _centerText => _karaoke;
  double get _anchor => _apple
      ? .32
      : _center
          ? .42
          : _velvet
              ? .16
              : .13;
  double get _verticalPad => _velvet
      ? 7
      : _classic || _underline
          ? 8
          : 12;
  Duration get _duration =>
      widget.reducedMotion ? Duration.zero : const Duration(milliseconds: 320);

  @override
  void dispose() {
    _generation++;
    _scroll.dispose();
    super.dispose();
  }

  void _follow(Object index, double offset, bool immediate) {
    if (_requestedAnchor == index) return;
    _requestedAnchor = index;
    final ticket = ++_generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ticket != _generation || !_scroll.hasClients) return;
      final target = offset.clamp(0.0, _scroll.position.maxScrollExtent);
      if ((_scroll.offset - target).abs() < .5) return;
      if (immediate || _duration == Duration.zero) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(target,
            duration: _duration, curve: Curves.easeOutCubic);
      }
    });
  }

  double _inactiveOpacity(int index, int focus) {
    final distance = index - focus;
    if (_velvet)
      return distance < 0
          ? .34
          : distance == 1
              ? .29
              : .17;
    if (_center) return distance.abs() == 1 ? .50 : .28;
    return distance < 0
        ? .40
        : distance == 1
            ? .58
            : .40;
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.timeline.lines;
    if (lines.isEmpty)
      return widget.verifiedInstrumentalCue && !widget.trackEnded
          ? Center(
              child: InstrumentalLyricCue(
                  active: widget.playing,
                  confirmedAdvance: _confirmedAdvance,
                  estimated: widget.estimatedCue,
                  reducedMotion: widget.reducedMotion,
                  accent: widget.accent,
                  playbackPosition: widget.position))
          : const SizedBox.shrink();
    final active = (widget.trackEnded || widget.verifiedInstrumentalCue)
        ? -1
        : widget.timeline.activeIndex(widget.position);
    // During genuine gaps leave the surrounding lyrics subdued, never
    // invent a sung line. Anchor at the last actual line, or the first.
    final previous =
        lines.lastIndexWhere((line) => line.start <= widget.position);
    final focus = active >= 0 ? active : math.max(0, previous);
    final showDots =
        active < 0 && widget.verifiedInstrumentalCue && !widget.trackEnded;
    final reduced =
        widget.reducedMotion || MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(builder: (context, outer) {
      final meaning = widget.meaning;
      return Column(children: [
        Expanded(
          child: LayoutBuilder(builder: (context, bounds) {
            final width = math.max(1.0, bounds.maxWidth - 32);
            final height = bounds.maxHeight;
            final scaler = MediaQuery.textScalerOf(context);
            final direction = Directionality.of(context);
            final nominal = _apple
                ? 34.0
                : _classic || _underline
                    ? 28.0
                    : _velvet
                        ? 27.0
                        : _center
                            ? 31.0
                            : 32.0;
            final meaningSlot = widget.showMeaning || meaning != null
                ? lyricMeaningCaptionExtent(context)
                : 0.0;
            final alignment = _centerText ? TextAlign.center : TextAlign.start;
            final textStyle = TextStyle(
              // Honour the actual active theme font in both measurement
              // and paint; platform fallback remains unchanged otherwise.
              fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
              color: Colors.white,
              fontSize: nominal * (width / 300).clamp(.75, 1.15),
              fontWeight: FontWeight.w700,
              height: 1.15,
              letterSpacing: -.4,
            );
            final key = (
              widget.timeline,
              widget.style,
              width,
              height,
              scaler,
              direction,
              meaningSlot,
            );
            final changed = _layoutKey != key;
            if (changed) {
              _layoutKey = key;
              _heights = [];
              _starts = [0];
              for (final line in lines) {
                final painter = TextPainter(
                  text: TextSpan(text: line.text, style: textStyle),
                  textDirection: direction,
                  textScaler: scaler,
                  textAlign: alignment,
                )..layout(maxWidth: width);
                // Small safety inset avoids fractional glyph clipping.
                final extent = painter.height.ceilToDouble() +
                    _verticalPad * 2 +
                    2 +
                    meaningSlot;
                painter.dispose();
                _heights.add(extent);
                _starts.add(_starts.last + extent);
              }
              _requestedAnchor = null;
            }
            final top = math.max(
                0.0,
                height * _anchor +
                    (showDots && previous < 0
                        ? 23
                        : _center
                            ? -_heights.first / 2
                            : 0));
            final bottom = math.max(0.0, height * (1 - _anchor));
            // A verified instrumental cue occupies an interline slot; keep
            // the real previous/upcoming rows mounted and scroll just to
            // the boundary between them. Ordinary gaps don't move the anchor.
            if (showDots)
              _lastCueBoundary = (previous + 1).clamp(0, lines.length);
            final target = showDots
                ? top + _starts[_lastCueBoundary] - height * _anchor
                : top +
                    _starts[focus] +
                    (_center ? _heights[focus] / 2 : 0) -
                    height * _anchor;
            final immediate = changed ||
                reduced ||
                _lastActive == null ||
                (focus - _lastActive!).abs() > 1;
            _follow((focus, showDots), target, immediate);
            _lastActive = focus;
            return Stack(
              key: ValueKey(('reference_lyrics_stage', widget.style.name)),
              fit: StackFit.expand,
              children: [
                ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: const [
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                      Colors.transparent
                    ],
                    stops: _velvet
                        ? const [0, .035, .76, 1]
                        : const [0, .04, .91, 1],
                  ).createShader(rect),
                  child: ListView.builder(
                    key: const ValueKey('reference_lyrics_list'),
                    controller: _scroll,
                    padding: EdgeInsets.fromLTRB(16, top, 16, bottom),
                    itemCount: lines.length,
                    itemExtentBuilder: (index, _) =>
                        index < _heights.length ? _heights[index] : null,
                    itemBuilder: (context, index) {
                      final line = widget.timeline.displayedAt(index);
                      final current = index == active;
                      final opacity = current
                          ? 1.0
                          : active < 0 && index == focus
                              ? .58
                              : _inactiveOpacity(index, focus);
                      final panel = _classic
                          ? Color.alphaBlend(
                              widget.accent.withValues(alpha: .20),
                              widget.lyricBackdrop)
                          : widget.lyricBackdrop;
                      final activeColor =
                          readableTrackLyricAccent(widget.accent, panel);

                      final foreground = current ? activeColor : Colors.white;
                      final duration = reduced || immediate
                          ? Duration.zero
                          : const Duration(milliseconds: 200);
                      final align = _centerText
                          ? Alignment.topCenter
                          : AlignmentDirectional.topStart;
                      return GestureDetector(
                        key: ValueKey(('reference_lyrics_row', index)),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => widget.onSeek(lines[index].start),
                        child: AnimatedContainer(
                          duration: duration,
                          decoration: BoxDecoration(
                            color: _classic && current
                                ? widget.accent.withValues(alpha: .20)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: EdgeInsets.symmetric(vertical: _verticalPad),
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: _centerText
                                  ? CrossAxisAlignment.center
                                  : CrossAxisAlignment.start,
                              children: [
                                AnimatedOpacity(
                                  opacity: opacity,
                                  duration: duration,
                                  child: AnimatedScale(
                                    scale: current
                                        ? 1
                                        : _apple
                                            ? .86
                                            : .80,
                                    duration: duration,
                                    alignment: align
                                        .resolve(Directionality.of(context)),
                                    child: SizedBox(
                                        width: double.infinity,
                                        child: TweenAnimationBuilder<Color?>(
                                            tween: ColorTween(
                                                begin: foreground,
                                                end: foreground),
                                            duration: duration,
                                            curve: Curves.easeOutCubic,
                                            builder: (context, rowColor, _) =>
                                                DefaultTextStyle(
                                                  style:
                                                      textStyle
                                                          .copyWith(
                                                              color: rowColor ??
                                                                  foreground,
                                                              shadows:
                                                                  current
                                                                      ? const [
                                                                          Shadow(
                                                                              color: Colors.black54,
                                                                              blurRadius: 2,
                                                                              offset: Offset(0, 1))
                                                                        ]
                                                                      : null),
                                                  textAlign: alignment,
                                                  child: current
                                                      ? LyricLinePresence(
                                                          playing: widget
                                                                  .playing &&
                                                              !line
                                                                  .hasWordTiming,
                                                          position:
                                                              widget.position,
                                                          reducedMotion: reduced ||
                                                              line
                                                                  .hasWordTiming,
                                                          confirmedAdvance:
                                                              _confirmedAdvance,
                                                          child: TimedLyricText(
                                                            line: line,
                                                            position:
                                                                widget.position,
                                                            align: alignment,
                                                            underline: _underline
                                                                ? activeColor
                                                                : null,
                                                            progressive: true,
                                                            wordSweep: true,
                                                            playing:
                                                                widget.playing,
                                                            playbackSpeed: widget
                                                                .playbackSpeed,
                                                            reduceMotion:
                                                                reduced,
                                                            highlight:
                                                                rowColor ??
                                                                    activeColor,
                                                          ))
                                                      : Text(line.text,
                                                          textAlign: alignment),
                                                ))),
                                  ),
                                ),
                                if (meaningSlot > 0)
                                  SizedBox(
                                      height: meaningSlot,
                                      child: current && meaning != null
                                          ? SingleChildScrollView(
                                              child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  crossAxisAlignment:
                                                      _centerText
                                                          ? CrossAxisAlignment
                                                              .center
                                                          : CrossAxisAlignment
                                                              .start,
                                                  children: [
                                                  const SizedBox(height: 3),
                                                  LyricsMeaningSubtitle(meaning,
                                                      align: alignment,
                                                      backdrop:
                                                          widget.lyricBackdrop,
                                                      reducedMotion: reduced),
                                                  const LyricsMeaningAttribution(
                                                      lyricSurface: true),
                                                ]))
                                          : null),
                              ]),
                        ),
                      );
                    },
                  ),
                ),
                // Dots follow the actual interline boundary while the list
                // scrolls. A fixed viewport overlay used to cross/cover lyric
                // glyphs during a transition; keep outgoing fade on its own
                // previous boundary until it finishes.
                AnimatedBuilder(
                  animation: _scroll,
                  builder: (context, child) {
                    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
                    final boundary = top +
                        _starts[_lastCueBoundary.clamp(0, lines.length)] -
                        offset;
                    return Positioned(
                        top: boundary - 11, left: 0, right: 0, child: child!);
                  },
                  child: IgnorePointer(
                      child: AnimatedSwitcher(
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    child: showDots
                        ? Align(
                            key: const ValueKey('reference_gap'),
                            alignment: _centerText
                                ? Alignment.center
                                : AlignmentDirectional.centerStart,
                            child: Padding(
                                padding: EdgeInsetsDirectional.only(
                                    start: _centerText ? 0 : 16),
                                child: InstrumentalLyricCue(
                                    active: widget.playing,
                                    confirmedAdvance: _confirmedAdvance,
                                    estimated: widget.estimatedCue,
                                    reducedMotion: reduced,
                                    tailOpacity: lyricGapTailOpacity(
                                        widget.position,
                                        lines.map((line) => line.start)),
                                    accent: readableTrackLyricAccent(
                                        widget.accent, widget.lyricBackdrop),
                                    playbackPosition: widget.position)))
                        : const SizedBox(key: ValueKey('reference_sung')),
                  )),
                ),
              ],
            );
          }),
        ),
      ]);
    });
  }
}
