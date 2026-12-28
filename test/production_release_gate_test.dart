import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/local_diagnostics_screen.dart';
import 'package:soulstream/services/lyrics_meaning.dart';
import 'package:soulstream/services/lyrics_service.dart';
import 'package:soulstream/widgets/lyrics_credit.dart';

const official = bool.fromEnvironment('SOULSTREAM_OFFICIAL_RELEASE');

void main() {
  test(
    'official local translation enabled but private attribution disabled',
    () {
      expect(const bool.fromEnvironment('SOULSTREAM_OFFICIAL_RELEASE'), isTrue);
      expect(localLyricsTranslationReady, isTrue);
      expect(privatePrimaryLyricReview, isFalse);
    },
  );
  testWidgets('official local Diagnostics opens without device credentials', (
    tester,
  ) async {
    const channel = MethodChannel('com.soulstream.app/local_audio');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'getListeningDevice' ? <String, dynamic>{} : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LocalDiagnosticsTile())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Diagnostics'), findsOneWidget);
    expect(find.text('Admin'), findsNothing);
    await tester.tap(find.text('Diagnostics'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Diagnostics'), findsOneWidget);
    expect(find.text('This installation'), findsOneWidget);
    expect(calls, isNot(contains('isLocalAdminAvailable')));
    expect(calls, isNot(contains('unlockLocalAdmin')));
    await tester.pumpWidget(const SizedBox());
  }, skip: !official);
  testWidgets('official lyrics surface hides graphic while Legal retains it', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LyricsMeaningAttribution(lyricSurface: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Powered by Google Translate'),
      findsNothing,
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LyricsMeaningAttribution())),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Powered by Google Translate'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, skip: !official);
}
