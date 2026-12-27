import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/first_ferry/first_ferry_scene.dart';
import 'package:soulstream/festive_motion/festive_atmosphere_host.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/widgets/solstice_integration.dart';
import 'package:soulstream/widgets/visual_season_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await WeatherAtmosphere.instance.ready;
  });

  test('one local calendar cutoff, no annual recurrence', () {
    final midnight = DateTime(2027, 1, 5);
    expect(
      firstFerryAt(midnight.subtract(const Duration(microseconds: 1))),
      false,
    );
    expect(firstFerryAt(midnight), true);
    expect(firstFerryAt(midnight.toUtc()), true);
    expect(
      firstFerryAt(midnight.toUtc().subtract(const Duration(seconds: 1))),
      false,
    );
    expect(firstFerryAt(DateTime(2027, 12, 25)), true);
    expect(firstFerryAt(DateTime(2028, 1, 5)), true);
  });

  testWidgets(
    'midnight replaces exactly one decorative host and preserves route and local state',
    (tester) async {
      var now = DateTime(2027, 1, 4, 23, 59, 58);
      var winterLoads = 0, ferryLoads = 0, initialized = 0, taps = 0;
      FerryController? ferry;
      bool? festive;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: VisualSeasonHost(
              clock: () => now,
              winterArtLoader: (_) async {
                winterLoads++;
                throw StateError('offline test art intentionally unavailable');
              },
              ferryArtLoader: (_) async {
                ferryLoads++;
                throw StateError('offline test art intentionally unavailable');
              },
              child: child!,
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => StatefulBuilder(
                      builder: (context, setState) {
                        if (initialized == 0) initialized++;
                        ferry = FerryScope.of(context)?.controller;
                        festive =
                            FestiveAtmosphereScope.maybeOf(context) != null;
                        return Scaffold(
                          body: SolsticeScreenSurface(
                            child: TextButton(
                              onPressed: () => setState(() => taps++),
                              child: Text('Route taps: $taps'),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                child: const Text('Open route'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(SolsticeIntegrationHost), findsOneWidget);
      expect(find.byType(FirstFerryHost), findsNothing);
      expect(winterLoads, greaterThan(0));
      expect(ferryLoads, 0);
      final before = navigator.currentState!;
      await tester.tap(find.text('Open route'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Route taps: 0'));
      await tester.pump();
      expect(find.text('Route taps: 1'), findsOneWidget);
      expect(festive, true);
      expect(ferry, isNull);

      now = DateTime(2027, 1, 5);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byType(SolsticeIntegrationHost), findsNothing);
      expect(find.byType(FirstFerryHost), findsOneWidget);
      expect(festive, false);
      expect(ferry, isNotNull);
      expect(ferry!.environment.motion, 0);
      expect(ferryLoads, 1);
      expect(navigator.currentState, same(before));
      expect(find.text('Route taps: 1'), findsOneWidget);
      await tester.tap(find.text('Route taps: 1'));
      await tester.pump();
      expect(find.text('Route taps: 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final controller = ferry!;
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(controller.disposed, true);
    },
  );

  testWidgets(
    'resuming after midnight switches immediately; offline and day/night rechecks',
    (tester) async {
      var now = DateTime(2027, 1, 4, 12);
      FerryController? ferry;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: VisualSeasonHost(
              clock: () => now,
              winterArtLoader: (_) async => throw StateError('fixture only'),
              ferryArtLoader: (_) async => throw StateError('fixture only'),
              child: child!,
            ),
          ),
          home: Builder(
            builder: (context) {
              ferry = FerryScope.of(context)?.controller;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pump();
      expect(ferry, isNull);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = DateTime(2027, 1, 5, 1);
      await tester.pump();
      expect(find.byType(SolsticeIntegrationHost), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(ferry, isNotNull);
      final sameController = ferry!;
      expect(sameController.environment.motion, 0);
      final night = sameController.frame.toList();
      now = DateTime(2027, 1, 5, 12);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(ferry, same(sameController));
      expect(sameController.frame, isNot(night));
      expect(find.byType(SolsticeIntegrationHost), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
}
