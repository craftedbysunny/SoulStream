import 'dart:async';
import 'dart:convert';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import '../models/weather_mood.dart';
import '../models/lake_sky.dart';

enum WeatherIssue {
  locationDisabled,
  permissionDenied,
  locationFixUnavailable,
  connection,
  provider,
  staleReport
}

/// Device-only location access; tests inject a deterministic implementation.
class WeatherLocationAccess {
  const WeatherLocationAccess();
  Future<bool> enabled() => Geolocator.isLocationServiceEnabled();
  Future<LocationPermission> permission() => Geolocator.checkPermission();
  Future<LocationPermission> request() => Geolocator.requestPermission();
  Future<Position?> lastKnown() => Geolocator.getLastKnownPosition();
  Future<Position> current() => Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 5)));
}

class WeatherService {
  WeatherService(
      {http.Client? client,
      WeatherLocationAccess location = const WeatherLocationAccess(),
      Future<void> Function(Duration)? retryDelay,
      DateTime Function()? clock})
      : _request = client?.get ?? http.get,
        _location = location,
        _retryDelay = retryDelay ?? ((d) => Future<void>.delayed(d)),
        _clock = clock ?? DateTime.now;
  final Future<http.Response> Function(Uri, {Map<String, String>? headers})
      _request;
  final WeatherLocationAccess _location;
  final Future<void> Function(Duration) _retryDelay;
  final DateTime Function() _clock;
  WeatherIssue? lastIssue;

  Future<WeatherIssue?> checkAccess({bool promptPermission = false}) async {
    try {
      if (!await _location.enabled()) return WeatherIssue.locationDisabled;
      var permission = await _location.permission();
      if (permission == LocationPermission.denied && promptPermission) {
        permission = await _location.request();
      }
      return permission == LocationPermission.whileInUse ||
              permission == LocationPermission.always
          ? null
          : WeatherIssue.permissionDenied;
    } catch (_) {
      return WeatherIssue.locationFixUnavailable;
    }
  }

  bool _validFix(Position? position) {
    if (position == null ||
        !position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude.abs() > 90 ||
        position.longitude.abs() > 180) return false;
    final age = _clock().difference(position.timestamp);
    return !age.isNegative && age <= const Duration(minutes: 15);
  }

  Future<Position?> _findPosition(bool Function() allowed) async {
    if (!allowed()) return null;
    Position? cached;
    // A missing/failed last-known lookup must not abort the live location fix.
    try {
      cached = await _location.lastKnown().timeout(const Duration(seconds: 2));
    } catch (_) {}
    for (var attempt = 0; attempt < 2; attempt++) {
      if (!allowed()) return null;
      try {
        final fresh =
            await _location.current().timeout(const Duration(seconds: 5));
        if (_validFix(fresh)) return fresh;
      } catch (_) {}
      if (_validFix(cached)) return cached;
      if (attempt == 0) {
        if (!allowed() || await checkAccess() != null) return null;
        await _retryDelay(const Duration(milliseconds: 350));
      }
    }
    return null;
  }

  Future<http.Response?> _forecast(Uri uri, bool Function() allowed) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      if (!allowed()) return null;
      final access = await checkAccess();
      if (!allowed()) return null;
      if (access != null) {
        lastIssue = access;
        return null;
      }
      try {
        final response =
            await _request(uri).timeout(const Duration(seconds: 6));
        if (response.statusCode == 200) return response;
        lastIssue = WeatherIssue.provider;
        // Respect rate limits and permanent request errors; only transient
        // 408/5xx may receive the single bounded retry.
        if (response.statusCode != 408 && response.statusCode < 500)
          return null;
      } on TimeoutException {
        lastIssue = WeatherIssue.connection;
      } on http.ClientException {
        lastIssue = WeatherIssue.connection;
      } catch (_) {
        lastIssue = WeatherIssue.connection;
      }
      if (attempt == 0) await _retryDelay(const Duration(milliseconds: 350));
    }
    return null;
  }

  static const double defaultLat = 24.8333;
  static const double defaultLon = 92.7789;

  // Reuse a coarse copy of the opted-in weather fix for this foreground scene.
  // It is only kept in memory, not included in the weather cache or telemetry.
  ({SkyCoordinates value, DateTime measured})? _sceneFix;
  SkyCoordinates? get sceneCoordinates {
    final fix = _sceneFix;
    if (fix == null) return null;
    final age = _clock().difference(fix.measured);
    return age.isNegative || age > const Duration(hours: 6) ? null : fix.value;
  }

  void clearSceneCoordinates() => _sceneFix = null;

  static const _surfaceMetrics =
      'relative_humidity_2m,wind_speed_10m,dew_point_2m,pressure_msl,visibility';

  Future<Map<WeatherMetric, num>> _airQuality(Position position) async {
    try {
      final response = await _request(Uri.https(
        'air-quality-api.open-meteo.com',
        '/v1/air-quality',
        {
          'latitude': position.latitude.toStringAsFixed(1),
          'longitude': position.longitude.toStringAsFixed(1),
          'current': 'us_aqi,uv_index',
        },
      )).timeout(const Duration(seconds: 3));
      if (response.statusCode == 200) {
        final current = jsonDecode(response.body)['current'];
        if (current is Map) return WeatherMetric.read(current);
      }
    } catch (_) {}
    return const {};
  }

  Future<({String condition, bool highland, String? hint})?>
      getListeningWeather() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 4)));
      final air = _airQuality(position);
      final response = await http
          .get(Uri.https(
            'api.open-meteo.com',
            '/v1/forecast',
            {
              'latitude': position.latitude.toStringAsFixed(1),
              'longitude': position.longitude.toStringAsFixed(1),
              'current': 'weather_code,temperature_2m,$_surfaceMetrics',
            },
          ))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      final current = data['current'];
      final weather = WeatherData.fromWmoCode(
        temperature: (current['temperature_2m'] as num).toDouble(),
        code: current['weather_code'] as int,
        cityName: '',
      );
      return (
        condition: weather.conditionName,
        highland: (data['elevation'] as num? ?? 0) >= 1400,
        hint: WeatherMetric.listeningHint({
          ...WeatherMetric.read(current as Map),
          ...await air,
        })
      );
    } catch (_) {
      return null;
    }
  }

  Future<WeatherData?> getDetailedWeather(
      {bool promptPermission = false, bool Function()? shouldContinue}) async {
    final allowed = shouldContinue ?? () => true;
    if (!allowed()) return null;
    lastIssue = await checkAccess(promptPermission: promptPermission);
    if (lastIssue != null) {
      clearSceneCoordinates();
      return null;
    }
    try {
      final pos = await _findPosition(allowed);
      if (!allowed()) return null;
      if (pos == null) {
        lastIssue = await checkAccess() ?? WeatherIssue.locationFixUnavailable;
        return null;
      }
      final access = await checkAccess();
      if (!allowed()) return null;
      if (access != null) {
        lastIssue = access;
        clearSceneCoordinates();
        return null;
      }
      _sceneFix = (
        value: (
          latitude: (pos.latitude * 100).round() / 100,
          longitude: (pos.longitude * 100).round() / 100,
        ),
        measured: pos.timestamp,
      );
      final geoFuture = _reverseGeocode(pos.latitude, pos.longitude);
      final air = _airQuality(pos);
      final weatherUri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': pos.latitude.toStringAsFixed(3),
        'longitude': pos.longitude.toStringAsFixed(3),
        'current':
            'temperature_2m,apparent_temperature,weather_code,is_day,cloud_cover,$_surfaceMetrics',
        'daily': 'sunrise,sunset',
        'timezone': 'auto',
      });
      final weatherResp = await _forecast(weatherUri, allowed);
      if (!allowed()) return null;
      if (weatherResp == null) return null;
      final geo = await geoFuture;

      final data = jsonDecode(weatherResp.body) as Map<String, dynamic>;
      final current = data['current'] as Map<String, dynamic>?;
      if (current == null ||
          current['temperature_2m'] is! num ||
          current['weather_code'] is! num ||
          !(current['temperature_2m'] as num).isFinite) {
        lastIssue = WeatherIssue.provider;
        return null;
      }

      final code = (current['weather_code'] as num).toInt();
      if (!const {
        0,
        1,
        2,
        3,
        45,
        48,
        51,
        53,
        55,
        56,
        57,
        61,
        63,
        65,
        66,
        67,
        71,
        73,
        75,
        77,
        80,
        81,
        82,
        85,
        86,
        95,
        96,
        99
      }.contains(code)) {
        lastIssue = WeatherIssue.provider;
        return null;
      }
      final rawTime = current['time']?.toString();
      final utcOffset = data['utc_offset_seconds'];
      if (rawTime != null && utcOffset is num) {
        final stamped = RegExp(r'(Z|[+-]\d{2}:\d{2})$').hasMatch(rawTime);
        final parsed = DateTime.tryParse(stamped ? rawTime : '${rawTime}Z');
        if (parsed == null) {
          lastIssue = WeatherIssue.provider;
          return null;
        }
        final observation = stamped
            ? parsed.toUtc()
            : parsed.subtract(Duration(seconds: utcOffset.toInt()));
        final age = _clock().toUtc().difference(observation);
        if (age > const Duration(hours: 2) ||
            age < -const Duration(minutes: 20)) {
          lastIssue = WeatherIssue.staleReport;
          return null;
        }
      }
      final elevation = (data['elevation'] as num?)?.toDouble();
      final daily = data['daily'] as Map<String, dynamic>?;
      final sunrise = DateTime.tryParse(
          (daily?['sunrise'] as List?)?.firstOrNull?.toString() ?? '');
      final sunset = DateTime.tryParse(
          (daily?['sunset'] as List?)?.firstOrNull?.toString() ?? '');

      final placeType = geo.placeType ??
          ((elevation ?? 0) >= 1100
              ? WeatherPlaceType.mountain
              : WeatherPlaceType.city);

      final quality = await air;
      if (!allowed()) return null;
      final finishAccess = await checkAccess();
      if (!allowed()) return null;
      if (finishAccess != null) {
        lastIssue = finishAccess;
        clearSceneCoordinates();
        return null;
      }
      lastIssue = null;
      return WeatherData.fromWmoCode(
        temperature: (current['temperature_2m'] as num).toDouble(),
        apparentTemperature:
            (current['apparent_temperature'] as num?)?.toDouble(),
        code: code,
        cloudCover: (current['cloud_cover'] as num?)?.toInt() ?? 0,
        windSpeed: (current['wind_speed_10m'] as num?)?.toDouble() ?? 0,
        isDay: (current['is_day'] as num?)?.toInt() == 1,
        elevation: elevation,
        placeType: placeType,
        cityName: geo.city,
        sunrise: sunrise,
        sunset: sunset,
        metrics: {...WeatherMetric.read(current), ...quality},
      );
    } catch (_) {
      lastIssue ??= WeatherIssue.provider;
      return null;
    }
  }

  Future<({String city, WeatherPlaceType? placeType})> _reverseGeocode(
      double lat, double lon) async {
    try {
      final geoUri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'jsonv2',
        'lat': lat.toStringAsFixed(4),
        'lon': lon.toStringAsFixed(4),
        'zoom': '14',
        'addressdetails': '1',
      });
      final resp = await _request(geoUri, headers: {
        'User-Agent': 'SoulStreamApp/1.0',
      }).timeout(const Duration(seconds: 5));
      if (resp.statusCode != 200) {
        return (city: 'Local Area', placeType: null);
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final address = data['address'] as Map<String, dynamic>? ?? const {};
      final city = (address['city'] ??
              address['town'] ??
              address['suburb'] ??
              address['village'] ??
              address['county'] ??
              address['state'] ??
              'Local Area')
          .toString();

      final blob = [
        data['category'],
        data['type'],
        data['addresstype'],
        address['amenity'],
        address['shop'],
        address['natural'],
        address['leisure'],
        address['water'],
        address['tourism'],
        address['road'],
        data['display_name'],
      ].whereType<Object>().map((e) => e.toString().toLowerCase()).join(' ');

      WeatherPlaceType? place;
      if (RegExp(r'beach|coast|bay|sea|ocean|harbour|shore').hasMatch(blob)) {
        place = WeatherPlaceType.beach;
      } else if (RegExp(r'lake|river|pond|reservoir|lagoon|canal')
          .hasMatch(blob)) {
        place = WeatherPlaceType.lake;
      } else if (RegExp(r'peak|mountain|ridge|hill|valley|alpine|cliff')
          .hasMatch(blob)) {
        place = WeatherPlaceType.mountain;
      } else if (RegExp(r'cafe|coffee|bistro|bakery|lounge|tea')
          .hasMatch(blob)) {
        place = WeatherPlaceType.cafe;
      } else if (RegExp(r'park|garden|botanical|lawn|playground')
          .hasMatch(blob)) {
        place = WeatherPlaceType.park;
      } else if (RegExp(r'forest|wood|nature|reserve|trail').hasMatch(blob)) {
        place = WeatherPlaceType.forest;
      } else if (address['village'] != null || address['hamlet'] != null) {
        place = WeatherPlaceType.countryside;
      } else if (address['city'] != null ||
          address['town'] != null ||
          address['suburb'] != null) {
        place = WeatherPlaceType.city;
      }
      return (city: city, placeType: place);
    } catch (_) {
      return (city: 'Local Area', placeType: null);
    }
  }

  Future<WeatherData> getCurrentWeather() async {
    double lat = defaultLat;
    double lon = defaultLon;

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (serviceEnabled) {
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          Position pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 5),
            ),
          );
          lat = pos.latitude;
          lon = pos.longitude;
        }
      }
    } catch (_) {
      // Fallback to default Silchar coordinates on any error
    }

    String cityName = "Local Area";
    try {
      final geoUri = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon');
      final geoResp = await http.get(geoUri, headers: {
        'User-Agent': 'SoulStreamApp/1.0',
      }).timeout(const Duration(seconds: 5));

      if (geoResp.statusCode == 200) {
        final data = jsonDecode(geoResp.body);
        final address = data['address'];
        if (address != null) {
          cityName = address['city'] ??
              address['town'] ??
              address['village'] ??
              address['county'] ??
              address['state'] ??
              "Local Area";
        }
      }
    } catch (_) {
      // Fallback to "Local Area"
    }

    try {
      final weatherUri = Uri.parse(
          'https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current_weather=true');
      final weatherResp =
          await http.get(weatherUri).timeout(const Duration(seconds: 5));

      if (weatherResp.statusCode == 200) {
        final data = jsonDecode(weatherResp.body);
        final currentWeather = data['current_weather'];
        if (currentWeather != null) {
          final double temp = (currentWeather['temperature'] as num).toDouble();
          final int code = (currentWeather['weathercode'] as num).toInt();

          return WeatherData.fromWmoCode(
            temperature: temp,
            code: code,
            cityName: cityName,
          );
        }
      }
    } catch (_) {
      // Fallback to default weather if Open-Meteo fails
    }

    return WeatherData.fromWmoCode(
      temperature: 25.0,
      code: 1,
      cityName: cityName,
      isFallback: true,
    );
  }
}
