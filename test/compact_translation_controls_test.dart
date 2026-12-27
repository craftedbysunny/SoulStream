import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/app_preferences.dart';
import 'package:soulstream/services/lyrics_display_options.dart';
import 'package:soulstream/services/lyrics_meaning.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/lyrics_credit.dart';

const songA = LyricsResult(
  isSynced: true,
  syncedLines: [LyricLine(timestamp: Duration.zero, text: 'नमस्ते आज धूप है')],
);
const songB = LyricsResult(
  isSynced: true,
  syncedLines: [LyricLine(timestamp: Duration.zero, text: 'कल फिर मिलेंगे')],
);
void main() {
  testWidgets(
    'exactly two compact independent script toggles; diagnostics never reflow regular lyrics',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = AppPreferences.instance;
      final options = LyricsDisplayOptions.instance;
      await prefs.init();
      await prefs.setHinglishLyrics(false);
      await options.setEnglishMeaning(false);
      final service = LyricsMeaningService(
        supported: true,
        cancel: () {},
        translate: (_) async =>
            throw PlatformException(code: 'AMBIGUOUS_LANGUAGE'),
      );
      addTearDown(service.dispose);
      final stage = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                height: 400,
                child: Column(
                  children: [
                    Expanded(child: SizedBox(key: stage)),
                    LyricsCredit(
                      songA,
                      showStyle: true,
                      meaningService: service,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final rect = tester.getRect(find.byKey(stage));
      await tester.tap(find.byTooltip('Translate lyrics'));
      await tester.pumpAndSettle();
      final switches = find.byType(SwitchListTile);
      expect(switches, findsNWidgets(2));
      expect(
        tester
            .widgetList<SwitchListTile>(switches)
            .map((w) => (w.title as Text).data),
        ['English', 'Hinglish'],
      );
      for (final toggle in tester.widgetList<SwitchListTile>(switches)) {
        final title = (toggle.title as Text).data;
        if (title == 'English' && !privatePrimaryLyricReview) {
          expect((toggle.subtitle as Text).data, 'Translate with Google');
        } else {
          expect(toggle.subtitle, isNull);
        }
        expect(toggle.dense, isTrue);
      }
      final en = find.widgetWithText(SwitchListTile, 'English');
      final hi = find.widgetWithText(SwitchListTile, 'Hinglish');
      await tester.tap(en);
      await tester.pumpAndSettle();
      expect(options.englishMeaning, isTrue);
      expect(prefs.hinglishLyrics, isFalse);
      await tester.tap(hi);
      await tester.pumpAndSettle();
      expect(options.englishMeaning, isTrue);
      expect(prefs.hinglishLyrics, isTrue);
      await tester.tap(en);
      await tester.pumpAndSettle();
      expect(options.englishMeaning, isFalse);
      expect(prefs.hinglishLyrics, isTrue);
      await tester.tap(en);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Translate lyrics'))).pop();
      await tester.pumpAndSettle();
      service.use(songA, true);
      await tester.pumpAndSettle();
      expect(service.statusFor(songA), LyricsMeaningStatus.unavailable);
      expect(find.text(service.statusMessageFor(songA)), findsNothing);
      expect(find.text('Choose language'), findsNothing);
      expect(tester.getRect(find.byKey(stage)), rect);
      await tester.pumpWidget(const SizedBox());
      await options.setEnglishMeaning(false);
    },
  );
  testWidgets(
    'Settings recovery remains track-scoped and can choose source language',
    (tester) async {
      final options = LyricsDisplayOptions.instance;
      unawaited(options.setEnglishMeaning(true));
      await tester.pump();
      final active = ValueNotifier<LyricsResult>(songA);
      addTearDown(active.dispose);
      var calls = 0;
      final service = LyricsMeaningService(
        supported: true,
        cancel: () {},
        translate: (_) async {
          calls++;
          throw PlatformException(code: 'AMBIGUOUS_LANGUAGE');
        },
      );
      addTearDown(service.dispose);
      service.use(songA, true);
      await tester.pump();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LyricsTranslationRecovery(
              currentLyrics: () => active.value,
              lyricsChanges: active,
              service: service,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Choose language'), findsOneWidget);
      await tester.tap(find.text('Choose language'));
      await tester.pumpAndSettle();
      expect(find.text('Source lyrics language'), findsOneWidget);
      await tester.ensureVisible(find.text(lyricsSourceLanguageChoices['hi']!));
      await tester.tap(find.text(lyricsSourceLanguageChoices['hi']!));
      await tester.pumpAndSettle();
      expect(calls, 2);
      await tester.tap(find.text('Choose language'));
      await tester.pumpAndSettle();
      active.value = songB;
      await tester.ensureVisible(find.text(lyricsSourceLanguageChoices['hi']!));
      await tester.tap(find.text(lyricsSourceLanguageChoices['hi']!));
      await tester.pumpAndSettle();
      expect(
        calls,
        2,
        reason: 'a pending choice may not retry a stale recording after track switch',
      );
      await tester.pumpWidget(const SizedBox());
      unawaited(options.setEnglishMeaning(false));
      await tester.pump();
    },
  );
}
