import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/first_ferry/first_ferry_environment.dart';
import 'package:soulstream/first_ferry/first_ferry_scene.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/widgets/solstice_integration.dart';
import 'package:soulstream/widgets/visual_season_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await WeatherAtmosphere.instance.ready;
  });

  const expectedPreview = bool.fromEnvironment('EXPECT_FIRST_FERRY_PREVIEW');

  test(
      'compiled override requires the authorized private build and never overrides production',
      () {
    expect(firstFerryPreview, expectedPreview);
    expect(useFirstFerryAt(DateTime(2027, 1, 4, 23, 59)), expectedPreview);
    expect(useFirstFerryAt(DateTime(2027, 1, 5)), true);
    expect(firstFerryAt(DateTime(2027, 1, 4, 23, 59)), false);
  });

  testWidgets('actual app visual host obeys compiled gate before cutoff',
      (tester) async {
    var ferryLoads = 0, winterLoads = 0;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => VisualSeasonHost(
        clock: () => DateTime(2027, 1, 4, 12),
        winterArtLoader: (_) async {
          winterLoads++;
          throw StateError('synthetic fixture');
        },
        ferryArtLoader: (_) async {
          ferryLoads++;
          throw StateError('synthetic fixture');
        },
        child: child!,
      ),
      home: const SizedBox(),
    ));
    await tester.pump();
    expect(find.byType(FirstFerryHost),
        expectedPreview ? findsOneWidget : findsNothing);
    expect(find.byType(SolsticeIntegrationHost),
        expectedPreview ? findsNothing : findsOneWidget);
    expect(ferryLoads, expectedPreview ? 1 : 0);
    expect(winterLoads, expectedPreview ? 0 : greaterThan(0));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
