import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/local_admin_screen.dart';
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
  testWidgets('official build cannot enter private device diagnostic tile', (
    tester,
  ) async {
    const channel = MethodChannel('com.soulstream.app/local_audio');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      calls++;
      return true; // even an unexpected affirmative platform reply is ignored
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LocalAdminTile())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Admin'), findsNothing);
    expect(calls, 0);
    await tester.pumpWidget(const SizedBox());
  }, skip: !official);
  testWidgets('official translated result has full official graphic', (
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
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  }, skip: !official);
}
