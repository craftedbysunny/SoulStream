import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soulstream/screens/auto_tab_screen.dart';
import 'package:soulstream/services/listening_context.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/weather_atmosphere.dart';
import 'package:soulstream/services/weather_service.dart';

class FixtureLocation extends WeatherLocationAccess {
  bool on = true, failLast = false, failFix = false;
  LocationPermission granted = LocationPermission.whileInUse;
  int requests = 0, fixCalls = 0;
  Position? cached;
  Position position(DateTime time) => Position(
      longitude: 92.8,
      latitude: 24.8,
      timestamp: time,
      accuracy: 20,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0);
  @override
  Future<bool> enabled() async => on;
  @override
  Future<LocationPermission> permission() async => granted;
  @override
  Future<LocationPermission> request() async {
    requests++;
    return granted;
  }

  @override
  Future<Position?> lastKnown() async {
    if (failLast) throw StateError('last known unavailable');
    return cached;
  }

  @override
  Future<Position> current() async {
    fixCalls++;
    if (failFix) throw TimeoutException('no fix');
    return position(DateTime.now());
  }
}

http.Response weather({String? timestamp}) => http.Response(
    jsonEncode({
      'utc_offset_seconds': 0,
      'current': {
        'temperature_2m': 22.0,
        'weather_code': 3,
        'apparent_temperature': 21.0,
        'is_day': 1,
        'cloud_cover': 80,
        if (timestamp != null) 'time': timestamp
      },
    }),
    200);
WeatherService service(FixtureLocation location,
        Future<http.Response> Function(http.Request) forecast) =>
    WeatherService(
      location: location,
      retryDelay: (_) async {},
      client: MockClient((request) async {
        if (request.url.host == 'api.open-meteo.com') return forecast(request);
        return http.Response(
            '{}', 503); // Optional geocode/AQI must not break forecast.
      }),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('location cache lookup failure plus transient weather 503 recover once',
      () async {
    final location = FixtureLocation()..failLast = true;
    var calls = 0;
    final svc = service(location,
        (_) async => ++calls == 1 ? http.Response('', 503) : weather());
    final fresh = await svc.getDetailedWeather();
    expect(fresh?.temperature, 22);
    expect(calls, 2);
    expect(location.fixCalls, 1);
    expect(location.requests, 0);
    expect(svc.lastIssue, isNull);
  });
  test(
      'no retry on rate limit, no permission prompt or request on denied access',
      () async {
    final location = FixtureLocation();
    var calls = 0;
    final svc = service(location, (_) async {
      calls++;
      return http.Response('', 429);
    });
    expect(await svc.getDetailedWeather(), isNull);
    expect(svc.lastIssue, WeatherIssue.provider);
    expect(calls, 1);
    location.granted = LocationPermission.denied;
    expect(await svc.getDetailedWeather(), isNull);
    expect(svc.lastIssue, WeatherIssue.permissionDenied);
    expect(calls, 1);
    expect(location.requests, 0);
  });
  test('location fix can fall back only to a recent permitted last known fix',
      () async {
    final location = FixtureLocation()..failFix = true;
    location.cached =
        location.position(DateTime.now().subtract(const Duration(minutes: 5)));
    var calls = 0;
    final svc = service(location, (_) async {
      calls++;
      return weather();
    });
    expect(await svc.getDetailedWeather(), isNotNull);
    expect(calls, 1);
    location.cached =
        location.position(DateTime.now().subtract(const Duration(hours: 2)));
    expect(await svc.getDetailedWeather(), isNull);
    expect(svc.lastIssue, WeatherIssue.locationFixUnavailable);
    expect(location.fixCalls, 3); // one initial, then at most two attempts
    expect(calls, 1);
  });
  test('an old provider observation is not passed off as current weather',
      () async {
    final svc = service(
        FixtureLocation(), (_) async => weather(timestamp: '2000-01-01T00:00'));
    expect(await svc.getDetailedWeather(), isNull);
    expect(svc.lastIssue, WeatherIssue.staleReport);
  });
  test(
      'manual refresh joins in-flight startup fetch, then offline retains recent weather only while consented',
      () async {
    final location = FixtureLocation();
    final started = Completer<void>();
    final pending = Completer<http.Response>();
    var calls = 0;
    var offline = false;
    final atmosphere =
        WeatherAtmosphere.forTesting(service(location, (_) async {
      calls++;
      if (offline) throw http.ClientException('offline');
      if (!started.isCompleted) started.complete();
      return pending.future;
    }));
    addTearDown(atmosphere.dispose);
    await started.future;
    var complete = false;
    final manual = atmosphere.refresh(force: true).then((_) => complete = true);
    await Future<void>.delayed(Duration.zero);
    expect(complete, false,
        reason: 'manual refresh must wait for existing forecast');
    pending.complete(weather());
    await atmosphere.ready;
    await manual;
    expect(atmosphere.liveWeather?.temperature, 22);
    expect(calls, 1);
    expect(atmosphere.weatherRefreshMessage, isNull);
    offline = true;
    await atmosphere.refresh(force: true);
    expect(calls, 3);
    expect(atmosphere.weatherStale, true);
    expect(atmosphere.liveWeather?.temperature, 22);
    expect(atmosphere.weatherRefreshMessage, contains('last verified weather'));
    location.granted = LocationPermission.denied;
    await atmosphere.refresh(force: true);
    expect(atmosphere.liveWeather, isNull);
    expect(atmosphere.locationActive, false);
    expect(atmosphere.locationIssue, WeatherIssue.permissionDenied);
    expect(calls, 3);
    expect(location.requests, 0);
    expect(
        (await SharedPreferences.getInstance())
            .getString('weather_atmosphere_v1'),
        isNull);
  });
  test('revoked location during fetch cannot publish or retain weather',
      () async {
    final location = FixtureLocation();
    final svc = service(location, (_) async {
      location.granted = LocationPermission.denied;
      return weather();
    });
    final atmosphere = WeatherAtmosphere.forTesting(svc);
    addTearDown(atmosphere.dispose);
    await atmosphere.ready;
    expect(atmosphere.liveWeather, isNull);
    expect(atmosphere.locationIssue, WeatherIssue.permissionDenied);
    expect(
        (await SharedPreferences.getInstance())
            .getString('weather_atmosphere_v1'),
        isNull);
  });
  test(
      'startup does not disclose previously cached weather after consent is revoked',
      () async {
    final location = FixtureLocation();
    final first =
        WeatherAtmosphere.forTesting(service(location, (_) async => weather()));
    await first.ready;
    expect(first.liveWeather?.temperature, 22);
    first.dispose();
    location.granted = LocationPermission.denied;
    var requests = 0;
    final second = WeatherAtmosphere.forTesting(service(location, (_) async {
      requests++;
      return weather();
    }));
    addTearDown(second.dispose);
    await second.ready;
    expect(second.liveWeather, isNull);
    expect(second.locationIssue, WeatherIssue.permissionDenied);
    expect(requests, 0);
    expect(location.requests, 0);
    expect(
        (await SharedPreferences.getInstance())
            .getString('weather_atmosphere_v1'),
        isNull);
  });
  test('leaving the foreground cancels any new retry after a provider failure',
      () async {
    var foreground = true;
    var calls = 0;
    final svc = service(FixtureLocation(), (_) async {
      calls++;
      foreground = false;
      return http.Response('', 503);
    });
    expect(
        await svc.getDetailedWeather(shouldContinue: () => foreground), isNull);
    expect(calls, 1);
  });

  testWidgets(
      'Soul opens after startup position failure and obtains current weather automatically',
      (tester) async {
    final location = FixtureLocation()..failFix = true;
    var calls = 0;
    final atmosphere =
        WeatherAtmosphere.forTesting(service(location, (_) async {
      calls++;
      // The first actual HTTP attempt is transiently unavailable.
      return calls == 1 ? http.Response('', 503) : weather();
    }));
    final listening = ListeningContext(
        locationPermissionCheck: () async =>
            location.on && location.granted == LocationPermission.whileInUse);
    final visible = ValueNotifier(false);
    addTearDown(atmosphere.dispose);
    addTearDown(listening.dispose);
    addTearDown(visible.dispose);
    await tester.runAsync(() async {
      await atmosphere.ready;
      await listening.ready;
    });
    expect(atmosphere.locationIssue, WeatherIssue.locationFixUnavailable);
    expect(calls, 0);
    location.failFix = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: SoulTabScreen(
          active: visible,
          weather: atmosphere,
          listening: listening,
          fetch: (_) async => const []),
    )));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(calls, 0, reason: 'offstage Soul must not retrieve location');
    visible.value = true;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(atmosphere.liveWeather?.temperature, 22,
        reason: 'opening Soul must obtain weather without tapping Refresh');
    expect(calls, 2, reason: 'one bounded forecast retry, no manual refresh');
    expect(location.requests, 0);
    expect(find.byTooltip('Refresh location'), findsOneWidget);
    visible.value = false;
    await tester.pump();
    location.granted = LocationPermission.denied;
    visible.value = true;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(calls, 2,
        reason: 'opening after revoked permission must not fetch again');
    expect(location.requests, 0);
    expect(atmosphere.liveWeather, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
