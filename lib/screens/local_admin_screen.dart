import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../widgets/glass_overlays.dart';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/diagnostics.dart';
import '../services/playback_start_diagnostics.dart';
import '../services/lyrics_meaning.dart';
import '../widgets/lyrics_credit.dart';
import '../services/listening_context.dart';
import '../services/weather_atmosphere.dart';
import 'gemini_activity_screen.dart';

class LocalAdminTile extends StatelessWidget {
  const LocalAdminTile({super.key});

  static const _channel = MethodChannel('com.soulstream.app/local_audio');
  static final _available = _loadAvailability();

  static Future<bool> _loadAvailability() async {
    if (const bool.fromEnvironment('SOULSTREAM_OFFICIAL_RELEASE')) return false;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('isLocalAdminAvailable') == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> _unlock(BuildContext context) async {
    if (const bool.fromEnvironment('SOULSTREAM_OFFICIAL_RELEASE')) return;
    try {
      final trusted = await _channel.invokeMethod<bool>('unlockLocalAdmin');
      if (trusted != true || !context.mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const _LocalAdminScreen()),
      );
    } on PlatformException catch (error) {
      if (!context.mounted) return;
      final message = error.code == 'no_device_lock'
          ? 'Set an Android screen lock to use Admin.'
          : 'Android couldn’t open the Admin unlock screen.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } on MissingPluginException {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (const bool.fromEnvironment('SOULSTREAM_OFFICIAL_RELEASE')) {
      return const SizedBox.shrink();
    }
    return FutureBuilder(
      future: _available,
      builder: (context, snapshot) => snapshot.data == true
          ? ListTile(
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: const Text('Admin'),
              subtitle: const Text('Device and app diagnostics'),
              onTap: () => _unlock(context),
            )
          : const SizedBox.shrink(),
    );
  }
}

class _LocalAdminScreen extends StatelessWidget {
  const _LocalAdminScreen();

  @override
  Widget build(BuildContext context) {
    final listening = ListeningContext.instance;
    final weather = WeatherAtmosphere.instance.effectiveWeather();
    return Scaffold(
      appBar: AppBar(title: const Text('Admin')),
      body: ListView(
        children: [
          FutureBuilder(
            future: listening.device(),
            builder: (context, snapshot) {
              final device = snapshot.data;
              return ListTile(
                title: const Text('This installation'),
                subtitle: Text(
                  [
                    Diagnostics.report(device?['androidApi'] as int?),
                    if (device?['output'] case final String output) output,
                    if (device?['powerSaver'] == true) 'Battery Saver on',
                    listening.hasAiBackend
                        ? 'Soul server configured'
                        : 'Soul server unavailable',
                  ].join('\n'),
                ),
              );
            },
          ),
          const _PlaybackStartupTile(),
          const _TranslationSelfTestTile(),
          if (weather != null && weather.metrics.isNotEmpty)
            ListTile(
              title: const Text('Environmental readings'),
              subtitle: Text(
                [
                  for (final entry in weather.metrics.entries)
                    '${entry.key.label} · ${entry.key.format(entry.value)}',
                ].join('\n'),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Gemini activity'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => GeminiActivityScreen(listening: listening),
              ),
            ),
          ),
          ListTile(
            title: const Text('Review an issue report'),
            subtitle: const Text(
              'Preview recent failure counts before opening GitHub.',
            ),
            onTap: () => _reviewReport(context, listening),
          ),
        ],
      ),
    );
  }

  Future<void> _reviewReport(
    BuildContext context,
    ListeningContext listening,
  ) async {
    final info = await listening.device();
    final report = Diagnostics.report(info['androidApi'] as int?);
    var summary = '';
    if (!context.mounted) return;
    final open = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (sheet, update) {
          return SoulGlassAlertDialog(
            title: const Text('Issue report preview'),
            content: SingleChildScrollView(
              child: SelectableText(
                '${summary.isEmpty ? '' : '$summary\n\n'}$report',
              ),
            ),
            actions: [
              if (listening.enabled &&
                  listening.hasAiBackend &&
                  summary.isEmpty)
                TextButton(
                  onPressed: () async {
                    final draft = await listening.summarizeDiagnostics();
                    if (sheet.mounted && draft != null) {
                      update(
                        () => summary = String.fromCharCodes(
                          draft.runes.take(280),
                        ),
                      );
                    }
                  },
                  child: const Text('Summarize with Gemini'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Open GitHub draft'),
              ),
            ],
          );
        },
      ),
    );
    if (open != true) return;
    final url = Uri.https('github.com', '/craftedbysunny/SoulStream/issues/new', {
      'title': 'SoulStream issue report',
      'body':
          '${summary.isEmpty ? '' : '$summary\n\n'}$report\n\nWhat happened?\n',
    });
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }
}

/// Explicit one-shot private measurement, never included in an issue report.
class _PlaybackStartupTile extends StatelessWidget {
  const _PlaybackStartupTile();

  @override
  Widget build(BuildContext context) {
    final probe = PlaybackStartDiagnostics.instance;
    return ListenableBuilder(
      listenable: probe,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Playback startup (local only)'),
            const Text(
              'Arm once, return to Search, select a song and wait for playback. Reopen Admin before selecting another song. Cache means cached audio; select an unplayed song for a catalog-path capture. Off means unarmed or app restarted. Nothing is uploaded.',
            ),
            SelectableText(probe.summary),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: probe.arm,
                  child: const Text('Arm next selection'),
                ),
                TextButton(onPressed: probe.clear, child: const Text('Clear')),
                TextButton(
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: probe.summary)),
                  child: const Text('Copy timings'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TranslationSelfTestTile extends StatefulWidget {
  const _TranslationSelfTestTile();

  @override
  State<_TranslationSelfTestTile> createState() =>
      _TranslationSelfTestTileState();
}

class _TranslationSelfTestTileState extends State<_TranslationSelfTestTile> {
  LyricsDiagnosticSample _selection = LyricsDiagnosticSample.hindi;

  @override
  Widget build(BuildContext context) {
    final service = LyricsMeaningService.instance;
    if (!service.supported) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('On-device English translation self-test'),
            const Text(
              'Compare one fixed Indian-language sample at a time. No song lyrics are used. Each test may download one language model using mobile data. Machine translation may be inaccurate.',
            ),
            const LyricsMeaningAttribution(),
            const Text(
              'Romanized Hindi may be identified incorrectly or may not translate accurately. Language tags are normalized to the base language; no transliteration is performed.',
            ),
            SelectableText(service.selfTestSummary),
            if (!service.canRunSelfTest && !service.selfTestRunning)
              const Text(
                'If a song translation is preparing, turn English Meaning off briefly, then run this test.',
              ),
            DropdownButton<LyricsDiagnosticSample>(
              isExpanded: true,
              value: _selection,
              items: [
                for (final sample in LyricsDiagnosticSample.values)
                  DropdownMenuItem(value: sample, child: Text(sample.label)),
              ],
              onChanged: !service.canRunSelfTest
                  ? null
                  : (sample) {
                      if (sample != null) setState(() => _selection = sample);
                    },
            ),
            Wrap(
              children: [
                TextButton(
                  onPressed: service.canRunSelfTest
                      ? () => service.runDiagnosticSample(_selection)
                      : null,
                  child: const Text('Auto-detect test'),
                ),
                TextButton(
                  onPressed: service.canRunSelfTest
                      ? () => service.runDiagnosticSample(
                          _selection,
                          forceSource: true,
                        )
                      : null,
                  child: const Text('Use selected language'),
                ),
                TextButton(
                  onPressed: service.selfTestRunning
                      ? null
                      : service.clearSelfTest,
                  child: const Text('Clear'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
