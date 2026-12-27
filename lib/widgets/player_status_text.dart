import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_haptics.dart';
import '../services/hinglish_lyrics.dart';
import '../services/lyrics_service.dart';
import 'lyrics_credit.dart';

/// Use measured stream metadata, not the requested quality setting.
String describePlaybackFormat({
  String? codec,
  int? bitrate,
  int? bitDepth,
  int? sampleRate,
  bool isLocal = false,
}) =>
    describeMeasuredPlaybackFormat(
      codec: codec,
      bitrate: bitrate,
      bitDepth: bitDepth,
      sampleRate: sampleRate,
    ) ??
    (isLocal ? 'Local audio' : 'Audio format unavailable');

/// Null means no stream metadata was reported, not a playback error.
String? describeMeasuredPlaybackFormat({
  String? codec,
  int? bitrate,
  int? bitDepth,
  int? sampleRate,
}) {
  final raw = codec?.trim() ?? '';
  final lower = raw.toLowerCase();
  final format = switch (lower) {
    'opus' => 'Opus',
    'mp4a' || 'aac' => 'AAC',
    String s when s.startsWith('mp4a.40.') => 'AAC',
    '' => '',
    _ => raw.toUpperCase(),
  };
  final details = [
    if (format.isNotEmpty) format,
    if (bitDepth != null && bitDepth > 0) '$bitDepth-bit',
    if (sampleRate != null && sampleRate > 0)
      '${sampleRate % 1000 == 0 ? sampleRate ~/ 1000 : (sampleRate / 1000).toStringAsFixed(1)} kHz',
    if (bitrate != null && bitrate > 0) '${(bitrate / 1000).round()} kbps',
  ];
  return details.isEmpty ? null : details.join(' · ');
}

/// Fade between updates and use the same shimmer as the player heading.
class PlayerStatusText extends StatelessWidget {
  const PlayerStatusText(
    this.text, {
    super.key,
    required this.style,
    this.waveActive = false,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
  final bool waveActive;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final child = Text(text,
        key: ValueKey(text),
        style: style,
        maxLines: maxLines,
        overflow: overflow);
    if (MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion) {
      return child;
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          for (final item in previous)
            Positioned.fill(
                child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ExcludeSemantics(child: item),
            )),
          if (current != null) current,
        ],
      ),
      transitionBuilder: (item, animation) => FadeTransition(
        opacity: animation,
        child: AnimatedBuilder(
          animation: animation,
          child: item,
          builder: (_, child) {
            final progress = animation.value;
            final lift = 3 * math.sin(progress * 2 * math.pi) * (1 - progress);
            return Transform.translate(offset: Offset(0, lift), child: child);
          },
        ),
      ),
      child: PlayerTextWave(
        key: ValueKey(text),
        active: waveActive,
        child: child,
      ),
    );
  }
}

/// The original SoulStream single-row lyric preview, using the actual
/// playback clock. Mandatory same-screen attribution is kept exclusively
/// with the actual lyric in dedicated Lyrics, never omitted from displayed data.
class InlineLyricPreview extends StatelessWidget {
  const InlineLyricPreview({
    super.key,
    required this.lyrics,
    required this.position,
    required this.hinglish,
    required this.onTap,
    this.waveActive = false,
    this.englishMeaning,
    this.showEnglishMeaning = false,
    this.fontScale = 1,
    this.trackDuration,
    this.lyricBackdrop = const Color(0xff242126),
  });

  final LyricsResult lyrics;
  final Duration position;
  final bool hinglish;
  final VoidCallback onTap;
  final bool waveActive;
  final String? englishMeaning;
  final bool showEnglishMeaning;
  final double fontScale;
  final Duration? trackDuration;
  final Color lyricBackdrop;

  @override
  Widget build(BuildContext context) {
    // Public Now Playing only displays the credit-compatible source result.
    // The dedicated Lyrics view keeps the full primary result and its credits.
    final display = lyrics.nowPlayingPreview;
    if (display == null) return const SizedBox.shrink();
    final lines = display.syncedLines;
    final i = LyricsService.activeLineIndex(lines, position);
    final source = i < 0 ? null : lines[i];
    final lyric =
        source == null || !hinglish ? source : HinglishLyrics.line(source);
    final primary = _lyricContent(display, lyric, i, lines);
    // English Meaning belongs to the original, credit-compatible source.
    // Keep the single-line caption and adjacent Google attribution together;
    // no stale translation appears during a verified timing gap.
    final gap =
        display.displayIntroCueAt(position, trackDuration: trackDuration) ||
            display.displayGapCueAt(position, trackDuration: trackDuration) ||
            display.estimatedDisplayGapCueAt(position,
                trackDuration: trackDuration);
    final currentMeaning = !lyrics.needsCredit &&
            !gap &&
            source != null &&
            !source.isInstrumentalMarker &&
            englishMeaning?.trim() != source.text.trim()
        ? englishMeaning?.trim()
        : null;
    final captionSlot = !lyrics.needsCredit &&
        (showEnglishMeaning || (currentMeaning?.isNotEmpty ?? false));
    final size = lyricMeaningCaptionExtent(context);
    final caption = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        primary,
        AnimatedSize(
          alignment: AlignmentDirectional.topStart,
          duration: MediaQuery.disableAnimationsOf(context) ||
                  !AppHaptics().fluidMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: captionSlot
              ? SizedBox(
                  key: const ValueKey('inline_english_meaning_slot'),
                  width: double.infinity,
                  height: size,
                  child: currentMeaning == null || currentMeaning.isEmpty
                      ? null
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LyricsMeaningSubtitle(currentMeaning,
                                textKey:
                                    const ValueKey('inline_english_meaning'),
                                backdrop: lyricBackdrop),
                            const LyricsMeaningAttribution(lyricSurface: true),
                          ],
                        ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
    return Column(
      key: const ValueKey('inline_lyrics_and_attribution'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          key: const ValueKey('inline_lyric_row'),
          onTap: onTap,
          child: Row(children: [
            Expanded(
                child: Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: caption,
            )),
            const Tooltip(
              message: 'Open full lyrics',
              child: Icon(Icons.chevron_right, size: 18),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _lyricContent(
      LyricsResult display, LyricLine? lyric, int i, List<LyricLine> lines) {
    final estimated = display.estimatedDisplayGapCueAt(position,
        trackDuration: trackDuration);
    if (estimated ||
        display.displayIntroCueAt(position, trackDuration: trackDuration) ||
        display.displayGapCueAt(position, trackDuration: trackDuration)) {
      return InstrumentalLyricCue(
          active: waveActive, estimated: estimated, playbackPosition: position);
    }
    if (lyric == null ||
        lyric.text.trim().isEmpty ||
        lyric.isInstrumentalMarker) {
      // Ordinary/unknown gaps are not evidence of instrumental music.
      // Keep a subdued real neighbouring line rather than fabricating a cue.
      final previous = lines.lastIndexWhere((line) =>
          !line.isInstrumentalMarker &&
          line.text.trim().isNotEmpty &&
          line.timestamp <= position);
      final next = lines.indexWhere((line) =>
          !line.isInstrumentalMarker &&
          line.text.trim().isNotEmpty &&
          line.timestamp > position);
      final contextLine = previous >= 0
          ? lines[previous]
          : next >= 0
              ? lines[next]
              : null;
      if (contextLine == null) return const SizedBox.shrink();
      return Semantics(
        label: previous >= 0
            ? 'Previous lyric (no verified current line)'
            : 'Upcoming lyric',
        child: Text(
            hinglish ? HinglishLyrics.line(contextLine).text : contextLine.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white54, fontWeight: FontWeight.w600)),
      );
    }
    final content = InlineLyricStatus(
      lyric.text,
      key: ValueKey((display.provider, display.requiredCreditLink)),
      line: i,
      timedLine: lyric,
      position: position,
      waveActive: waveActive,
      trailing: false,
      fontScale: fontScale,
      lineEnd: i + 1 < lines.length ? lines[i + 1].timestamp : null,
    );
    return content;
  }
}

/// Keep the original muted single-line style. The actual playback clock
/// controls timed words; line-only shimmer follows two real line offsets.
/// A line change crossfades, clock ticks do not.
class InlineLyricStatus extends StatelessWidget {
  const InlineLyricStatus(
    this.text, {
    super.key,
    required this.line,
    this.timedLine,
    this.position = Duration.zero,
    this.waveActive = false,
    this.trailing = false,
    this.lineEnd,
    this.fontScale = 1,
  });

  final String text;
  final int line;
  final LyricLine? timedLine;
  final Duration position;
  final bool waveActive;
  final bool trailing;
  final Duration? lineEnd;
  final double fontScale;

  // Inherit the original player font/line metrics and accessibility scale.
  static const _style = TextStyle(
    fontWeight: FontWeight.w600,
    color: Colors.white70,
  );

  bool get _hasValidWordTiming =>
      timedLine != null &&
      timedLine!.hasWordTiming &&
      timedLine!.words.map((word) => word.text).join() == text;

  Widget _text(BuildContext context, bool reduced) {
    final style = fontScale == 1
        ? _style
        : _style.copyWith(
            fontSize: (DefaultTextStyle.of(context).style.fontSize ?? 14) *
                fontScale);
    final lyric = timedLine;
    // Line timestamps never imply timed words. Preserve the original
    // text treatment when timing spans are absent or inconsistent.
    if (lyric == null || !_hasValidWordTiming) {
      return Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: trailing ? TextAlign.end : null,
          style: style);
    }

    final words = lyric.words;
    final active = words.lastIndexWhere((word) => word.timestamp <= position);
    double progress = 1;
    if (!reduced && active >= 0 && active + 1 < words.length) {
      final start = words[active].timestamp;
      final span = (words[active + 1].timestamp - start).inMicroseconds;
      if (span > 0) {
        progress = ((position - start).inMicroseconds / span).clamp(0.0, 1.0);
      }
    }
    return Text.rich(
      TextSpan(children: [
        for (var index = 0; index < words.length; index++)
          TextSpan(
            text: words[index].text,
            style: TextStyle(
              color: index > active
                  ? Colors.white54
                  : index == active
                      ? Color.lerp(Colors.white70, Colors.white, progress)
                      : Colors.white,
            ),
          ),
      ]),
      style: style,
      semanticsLabel: text,
      textAlign: trailing ? TextAlign.end : null,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduced =
        MediaQuery.disableAnimationsOf(context) || !AppHaptics().fluidMotion;
    final child = _text(context, reduced);
    if (reduced) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        alignment: trailing
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        children: [
          // Fast seeks can cross multiple lines; retain only the most recent
          // outgoing line so older words cannot stack or affect row size.
          if (previous.isNotEmpty)
            Positioned.fill(
                child: Align(
              alignment: trailing
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: ExcludeSemantics(child: previous.last),
            )),
          if (current != null) current,
        ],
      ),
      child: _hasValidWordTiming
          ? KeyedSubtree(key: ValueKey(line), child: child)
          : _lineProgressWave(child),
    );
  }

  Widget _lineProgressWave(Widget child) {
    final start = timedLine?.timestamp;
    final end = lineEnd;
    if (start == null || end == null || end <= start || !waveActive) {
      return KeyedSubtree(key: ValueKey(line), child: child);
    }
    final progress =
        ((position - start).inMicroseconds / (end - start).inMicroseconds)
            .clamp(0.0, 1.0);
    return TimedLineShimmer(
        key: ValueKey(line), progress: progress, child: child);
  }
}

/// A line timestamp does not reveal the sung word. The existing shimmer
/// travels across the whole line between two known offsets instead.
class TimedLineShimmer extends StatelessWidget {
  const TimedLineShimmer(
      {super.key, required this.progress, required this.child});
  final double progress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final center = progress * 2 - 1;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment(center - 1, 0),
        end: Alignment(center + 1, 0),
        colors: const [Color(0xB3FFFFFF), Colors.white, Color(0xB3FFFFFF)],
        stops: const [0, .5, 1],
      ).createShader(bounds),
      child: child,
    );
  }
}

/// Fade the final 150ms of a known gap before the next real lyric onset.
/// This does not fabricate lyric durations; it is only a visual envelope.
double lyricGapTailOpacity(Duration position, Iterable<Duration> onsets) {
  Duration? next;
  for (final onset in onsets) {
    if (onset > position && (next == null || onset < next)) next = onset;
  }
  if (next == null) return 1;
  return ((next - position).inMicroseconds / 150000).clamp(0.0, 1.0);
}

/// Paint-only whole-line presence for line-timed sources. This is a gentle
/// breathing effect, NOT inferred word/vocal synchronization. It runs only
/// after real advancing playback samples and freezes on pause/stall.
class LyricLinePresence extends StatefulWidget {
  const LyricLinePresence(
      {super.key,
      required this.child,
      required this.position,
      required this.playing,
      required this.reducedMotion,
      this.confirmedAdvance = false});
  final Widget child;
  final Duration position;
  final bool playing, reducedMotion, confirmedAdvance;
  @override
  State<LyricLinePresence> createState() => _LyricLinePresenceState();
}

class _LyricLinePresenceState extends State<LyricLinePresence>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600));
  Timer? _watchdog;
  bool _advancing = false;
  bool get _enabled =>
      widget.playing &&
      _advancing &&
      !widget.reducedMotion &&
      !MediaQuery.disableAnimationsOf(context) &&
      TickerMode.valuesOf(context).enabled &&
      AppHaptics().fluidMotion;
  void _sync() {
    if (_enabled && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!_enabled && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  void _observe() {
    _advancing = true;
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(milliseconds: 700), () {
      if (mounted)
        setState(() {
          _advancing = false;
          _sync();
        });
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.playing && widget.confirmedAdvance) _observe();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant LyricLinePresence oldWidget) {
    super.didUpdateWidget(oldWidget);
    final delta = widget.position - oldWidget.position;
    if (!widget.playing ||
        delta < Duration.zero ||
        delta > const Duration(seconds: 2)) {
      _advancing = false;
      _watchdog?.cancel();
    } else if (delta > Duration.zero) {
      _observe();
    }
    _sync();
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: _pulse,
      child: widget.child,
      builder: (context, child) {
        final t =
            widget.reducedMotion || MediaQuery.disableAnimationsOf(context)
                ? 0.0
                : Curves.easeInOutSine.transform(_pulse.value);
        return Transform.translate(
            offset: Offset(0, -t * 1.3),
            child: Opacity(opacity: 1 - .08 * t, child: child));
      });
}

/// A tiny visual playback cue for a source-verified or reliably timed gap.
/// It never masquerades as a lyric, audio classification or loading indicator.
class InstrumentalLyricCue extends StatefulWidget {
  const InstrumentalLyricCue(
      {super.key,
      required this.active,
      this.accent = Colors.white70,
      this.reducedMotion = false,
      this.tailOpacity = 1,
      this.confirmedAdvance = false,
      this.estimated = false,
      this.playbackPosition});
  final bool active;
  final Color accent;
  final bool reducedMotion;
  final double tailOpacity;
  final bool confirmedAdvance, estimated;
  final Duration? playbackPosition;

  @override
  State<InstrumentalLyricCue> createState() => _InstrumentalLyricCueState();
}

class _InstrumentalLyricCueState extends State<InstrumentalLyricCue>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500));
  Timer? _watchdog;
  bool _advancing = false;
  bool get _enabled =>
      widget.active &&
      _advancing &&
      !widget.reducedMotion &&
      TickerMode.valuesOf(context).enabled &&
      !MediaQuery.disableAnimationsOf(context) &&
      AppHaptics().fluidMotion;
  void _sync() {
    if (_enabled && !_motion.isAnimating) {
      _motion.repeat();
    } else if (!_enabled && _motion.isAnimating) {
      _motion.stop();
    }
  }

  void _observeAdvance() {
    _advancing = true;
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      setState(() {
        _advancing = false;
        _sync();
      });
    });
  }

  @override
  void initState() {
    super.initState();
    // Parent has observed continuous playback before this cue mounted.
    // A 501ms gap must not lose the first position sample just to establish
    // activity again. Start on the already-confirmed real clock sample.
    if (widget.active && widget.confirmedAdvance) _observeAdvance();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant InstrumentalLyricCue oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = widget.playbackPosition;
    final previous = oldWidget.playbackPosition;
    if (!widget.active || current == null || previous == null) {
      _advancing = false;
      _watchdog?.cancel();
    } else if (current > previous &&
        current - previous <= const Duration(seconds: 2)) {
      _observeAdvance();
    } else if (current < previous ||
        current - previous > const Duration(seconds: 2)) {
      _advancing = false;
      _watchdog?.cancel();
    }
    _sync();
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.estimated
            ? 'Estimated timing transition between lyrics'
            : 'Playback interval before or between timed lyrics',
        child: SizedBox(
          key: const ValueKey('instrumental_lyric_cue'),
          width: 44,
          height: 23,
          child: Opacity(
              opacity:
                  widget.reducedMotion ? 1 : widget.tailOpacity.clamp(0.0, 1.0),
              child: AnimatedOpacity(
                  opacity: widget.active && _advancing ? 1 : 0,
                  duration: widget.reducedMotion ||
                          MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 65),
                  child: AnimatedBuilder(
                      animation: _motion,
                      builder: (context, _) => Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                for (int i = 0; i < 3; i++)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 3),
                                    child: Transform.scale(
                                      scale: _enabled
                                          ? .83 +
                                              .17 *
                                                  (1 +
                                                      math.sin(_motion.value *
                                                              math.pi *
                                                              2 -
                                                          i * 1.1)) /
                                                  2
                                          : .88,
                                      child: Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: widget.accent.withValues(
                                                alpha: _enabled
                                                    ? .40 +
                                                        .55 *
                                                            (1 +
                                                                math.sin(_motion
                                                                            .value *
                                                                        math.pi *
                                                                        2 -
                                                                    i * 1.1)) /
                                                            2
                                                    : .55),
                                            shape: BoxShape.circle,
                                          )),
                                    ),
                                  ),
                              ])))),
        ),
      );
}

/// The original Quick Picks text shimmer, shared without moving the text.
class PlayerTextWave extends StatefulWidget {
  const PlayerTextWave({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<PlayerTextWave> createState() => _PlayerTextWaveState();
}

class _PlayerTextWaveState extends State<PlayerTextWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  void _sync() {
    final animate = widget.active &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        AppHaptics().fluidMotion;
    if (animate && !_motion.isAnimating) {
      _motion.repeat();
    } else if (!animate && _motion.isAnimating) {
      _motion.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PlayerTextWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_motion.isAnimating) return widget.child;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _motion,
        child: widget.child,
        builder: (context, child) {
          final offset = _motion.value * 2 - 1;
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(offset, 0),
              end: Alignment(offset + 2, 0),
              colors: const [
                Color(0x83FFFFFF),
                Color(0x83FFFFFF),
                Colors.white,
                Color(0x83FFFFFF),
                Color(0x83FFFFFF),
              ],
              stops: const [0, 0.33, 0.5, 0.67, 1],
              tileMode: TileMode.repeated,
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}
