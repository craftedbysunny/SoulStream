import 'package:flutter/material.dart';

import 'glass_overlays.dart';

import 'package:url_launcher/url_launcher.dart';

import '../services/app_preferences.dart';
import '../services/artwork_palette.dart';
import '../services/app_haptics.dart';
import '../services/lyrics_appearance.dart';
import '../services/lyrics_display_options.dart';
import '../services/lyrics_meaning.dart';
import '../services/lyrics_service.dart';

class LyricsCredit extends StatelessWidget {
  const LyricsCredit(
    this.result, {
    super.key,
    this.showStyle = false,
    this.compact = false,
    this.openLink = _openExternal,
    this.meaningService,
  });
  final LyricsResult result;
  final bool showStyle;
  final bool compact;
  final LyricsMeaningService? meaningService;
  final Future<bool> Function(Uri) openLink;
  static const double compactFontSize = 11;

  static Future<bool> _openExternal(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  Widget _link(String title, Uri? target) {
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Colors.white70,
        disabledForegroundColor: Colors.white70,
        minimumSize: Size(0, compact ? 24 : 36),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: target == null
          ? null
          : () async {
              try {
                await openLink(target);
              } catch (_) {
                // The device may have no browser.
              }
            },
      child: compact
          ? Tooltip(
              message: title,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compactFontSize,
                  decoration: target == null ? null : TextDecoration.underline,
                ),
              ),
            )
          : Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                decoration: target == null ? null : TextDecoration.underline,
              ),
            ),
    );
  }

  Future<void> _chooseStyle(BuildContext context) async {
    final appearance = LyricsAppearance.instance;
    final style = await showDialog<LyricsStyle>(
      context: context,
      builder: (dialog) => SoulGlassSimpleDialog(
        title: const Text('Lyrics Style'),
        children: [
          for (final option in LyricsStyle.available)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialog).pop(option),
              child: Row(
                children: [
                  Icon(
                    option == appearance.value
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(option.label)),
                ],
              ),
            ),
        ],
      ),
    );
    if (style != null) await appearance.setStyle(style);
  }

  Future<void> _chooseScript(BuildContext context) async {
    final preferences = AppPreferences.instance;
    final options = LyricsDisplayOptions.instance;
    final supported =
        (meaningService ?? LyricsMeaningService.instance).supported;
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => SoulGlassSimpleDialog(
          title: const Text('Translate lyrics'),
          children: [
            SwitchListTile(
              dense: true,
              title: const Text('English'),
              subtitle: supported && !privatePrimaryLyricReview
                  ? const Text('Translate with Google')
                  : null,
              value: supported && options.englishMeaning,
              onChanged: supported
                  ? (value) async {
                      await options.setEnglishMeaning(value);
                      if (context.mounted) update(() {});
                    }
                  : null,
            ),
            SwitchListTile(
              dense: true,
              title: const Text('Hinglish'),
              value: preferences.hinglishLyrics,
              onChanged: (value) async {
                await preferences.setHinglishLyrics(value);
                if (context.mounted) update(() {});
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!showStyle && !result.needsCredit) return const SizedBox.shrink();
    final attribution = <Widget>[
      if (result.needsCredit) ...[
        _link(result.creditLabel, result.requiredCreditLink),
        if (result.credit.isNotEmpty) _link(result.credit, result.authorLink),
      ],
    ];
    if (showStyle) {
      final controls = <Widget>[
        IconButton(
          onPressed: () => _chooseScript(context),
          tooltip: 'Translate lyrics',
          color: Colors.white70,
          icon: const Icon(Icons.translate_rounded, size: 19),
        ),
        IconButton(
          onPressed: () => _chooseStyle(context),
          tooltip: 'Lyrics Style',
          color: Colors.white,
          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        ),
      ];
      if (attribution.isEmpty) {
        return SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: controls,
          ),
        );
      }
      // Keep required attribution in the leading corner, independently of
      // the style/script controls opposite it. Both groups retain their
      // original links and hit targets. At extreme accessibility sizes the
      // controls may wrap rather than overlap the attribution.
      return LayoutBuilder(
        builder: (context, constraints) {
          final creditWidth = constraints.maxWidth * .42;
          return Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: creditWidth),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final link in attribution) Flexible(child: link),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: controls,
                ),
              ),
            ],
          );
        },
      );
    }
    return Row(
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: [for (final link in attribution) Flexible(child: link)],
    );
  }
}

/// Explicit Settings-only recovery for the current recording. Never consumes
/// space in the live lyric stage, and never overrides a different track.
class LyricsTranslationRecovery extends StatelessWidget {
  const LyricsTranslationRecovery({
    super.key,
    required this.currentLyrics,
    required this.lyricsChanges,
    required this.service,
  });
  final LyricsResult Function() currentLyrics;
  final Listenable lyricsChanges;
  final LyricsMeaningService service;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      lyricsChanges,
      service,
      LyricsDisplayOptions.instance,
    ]),
    builder: (context, _) {
      final lyrics = currentLyrics();
      final status = service.statusFor(lyrics);
      final enabled = LyricsDisplayOptions.instance.englishMeaning;
      final chooseLanguage = enabled && service.canChooseSourceLanguage(lyrics);
      final failure = service.failureFor(lyrics);
      final retry =
          enabled &&
          status == LyricsMeaningStatus.unavailable &&
          (failure?.canRetry ?? service.supported);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'English translation runs on-device. Its first language model may download using mobile data. Machine translations may be inaccurate.',
          ),
          const SizedBox(height: 8),
          const LyricsMeaningAttribution(),
          const SizedBox(height: 8),
          Text(
            !service.supported
                ? 'English translation is unavailable in this build.'
                : !enabled
                ? 'Turn English on in the lyric translation controls to translate the current song.'
                : service.statusMessageFor(lyrics),
          ),
          if (retry || chooseLanguage)
            Wrap(
              children: [
                if (retry)
                  TextButton(
                    onPressed: () {
                      if (identical(currentLyrics(), lyrics))
                        service.retry(lyrics);
                    },
                    child: const Text('Retry'),
                  ),
                if (chooseLanguage)
                  TextButton(
                    onPressed: () async {
                      final code = await showDialog<String>(
                        context: context,
                        builder: (context) => SimpleDialog(
                          title: const Text('Source lyrics language'),
                          children: [
                            for (final entry
                                in lyricsSourceLanguageChoices.entries)
                              SimpleDialogOption(
                                onPressed: () =>
                                    Navigator.pop(context, entry.key),
                                child: Text(entry.value),
                              ),
                          ],
                        ),
                      );
                      if (code != null &&
                          context.mounted &&
                          identical(currentLyrics(), lyrics) &&
                          service.canChooseSourceLanguage(lyrics)) {
                        service.retry(lyrics, sourceLanguage: code);
                      }
                    },
                    child: const Text('Choose language'),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// A translation is a reading aid, never a timed lyric or karaoke layer.
TextStyle lyricMeaningSubtitleStyle(Color backdrop) => TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w400,
  fontStyle: FontStyle.normal,
  height: 1.2,
  color: lyricMeaningSubtitleColor(backdrop),
);

double lyricMeaningCaptionExtent(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(12) * 1.2 +
    4 +
    (localLyricsTranslationReady && !privatePrimaryLyricReview ? 22 : 0);

/// One subtle reading-only subtitle. Complete text remains in semantics and
/// in a long-press tooltip, without ever expanding the lyric stage.
class LyricsMeaningSubtitle extends StatelessWidget {
  const LyricsMeaningSubtitle(
    this.text, {
    super.key,
    required this.backdrop,
    this.align = TextAlign.start,
    this.textKey,
    this.reducedMotion = false,
  });
  final String text;
  final Color backdrop;
  final TextAlign align;
  final Key? textKey;
  final bool reducedMotion;
  @override
  Widget build(BuildContext context) {
    final style = lyricMeaningSubtitleStyle(backdrop);
    final tone = style.color!;
    final reduce =
        reducedMotion ||
        MediaQuery.disableAnimationsOf(context) ||
        !AppHaptics().fluidMotion;
    final label = Text(
      text,
      key: textKey,
      textAlign: align,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
      semanticsLabel: text,
    );
    return Tooltip(
      message: text,
      child: reduce
          ? label
          : TweenAnimationBuilder<double>(
              key: ValueKey(text),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1500),
              builder: (context, t, child) {
                if (t >= 1) return child!;
                final ink =
                    lyricColorContrast(Colors.white, backdrop) >=
                        lyricColorContrast(Colors.black, backdrop)
                    ? Colors.white
                    : Colors.black;
                final sheen = Color.lerp(tone, ink, .045)!;
                final center = -0.25 + t * 1.50;
                return ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (rect) => LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [tone, tone, sheen, tone, tone],
                    stops: [
                      0,
                      (center - .15).clamp(0.0, 1.0),
                      center.clamp(0.0, 1.0),
                      (center + .15).clamp(0.0, 1.0),
                      1,
                    ],
                  ).createShader(rect),
                  child: child,
                );
              },
              child: label,
            ),
    );
  }
}

class LyricsMeaningAttribution extends StatelessWidget {
  const LyricsMeaningAttribution({super.key, this.lyricSurface = false});

  /// Isolate visual review placement behind both explicit private-build gates.
  /// Diagnostic and Legal surfaces always retain the official attribution.
  final bool lyricSurface;
  @override
  Widget build(BuildContext context) =>
      localLyricsTranslationReady &&
          !(lyricSurface && privatePrimaryLyricReview)
      ? Image.asset(
          'assets/translation/google-translate-attribution.png',
          height: 22,
          fit: BoxFit.contain,
          semanticLabel: 'Powered by Google Translate',
        )
      : const SizedBox.shrink();
}
