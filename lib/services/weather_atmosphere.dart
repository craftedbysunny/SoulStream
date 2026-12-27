import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/weather_mood.dart';
import '../models/lake_sky.dart';
import 'weather_service.dart';

enum WeatherScenePreset {
  live('Live', 'Actual weather & time'),
  hotNoon('Hot Noon', '38°C • Blazing sun'),
  sunnyMorning('Morning Sun', '24°C • Golden rays'),
  rainy('Rainy', '19°C • Rain & droplets'),
  snowy('Snowfall', '-2°C • Snow on UI'),
  thunderstorm('Thunder', '21°C • Lightning storm'),
  coldFog('Cold & Mist', '8°C • Frosty mist'),
  starryNight('Starry Night', '18°C • Moon & stars');

  const WeatherScenePreset(this.label, this.subtitle);
  final String label;
  final String subtitle;
}

class WeatherAtmosphere extends ChangeNotifier {
  WeatherAtmosphere._([WeatherService? service]) : _service = service ?? WeatherService() {
    ready = _init();
  }

  static final instance = WeatherAtmosphere._();
  @visibleForTesting
  factory WeatherAtmosphere.forTesting(WeatherService service) => WeatherAtmosphere._(service);
  static const _cacheKey = 'weather_atmosphere_v1';
  static const _intensityKey = 'weather_effect_intensity_v1';
  static const _use24HourClockKey = 'weather_clock_24_hour_v1';
  static const _shimmerKey = 'design_shimmer_enabled_v1';
  static const _multiWaveKey = 'design_multi_wave_slider_v1';
  static const _funnyErrorsKey = 'design_funny_errors_v1';
  static const _cacheMaxAge = Duration(minutes: 20);

  late final Future<void> ready;
  final WeatherService _service;
  Future<void>? _pending;
  bool _pendingPrompt = false;
  bool _pendingFetchStarted = false;
  int _fetchSerial = 0;
  WeatherIssue? _issue;
  Timer? _clock;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _clock ??=
        Timer.periodic(const Duration(minutes: 1), (_) => notifyListeners());
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _clock?.cancel();
      _clock = null;
    }
  }

  WeatherData? _liveWeather;
  WeatherScenePreset _preset = WeatherScenePreset.live;
  bool _locationActive = false;
  bool _loading = false;
  final ValueNotifier<bool> surfaceFullNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> pauseOverlayNotifier = ValueNotifier<bool>(false);
  DateTime? _lastFetch;
  double _effectIntensity = 1.0;
  final ValueNotifier<bool> _use24HourClock = ValueNotifier<bool>(false);
  bool _clockFormatEdited = false;
  bool _shimmerEnabled = true;
  bool _multiWaveSlider = true;
  bool _funnyErrors = true;

  WeatherData? get liveWeather {
    final age = _lastFetch == null ? null : DateTime.now().difference(_lastFetch!);
    return _locationActive && age != null && !age.isNegative && age <= _cacheMaxAge
        ? _liveWeather : null;
  }
  WeatherIssue? get locationIssue => _issue;
  bool get weatherStale => liveWeather != null && _issue != null;
  bool get needsLocationRefresh => liveWeather == null || sceneCoordinates == null ||
      weatherStale || _lastFetch == null ||
      DateTime.now().difference(_lastFetch!) >= const Duration(minutes: 5);
  String? get weatherRefreshMessage {
    if (weatherStale) return 'Showing the last verified weather. Live weather could not refresh yet.';
    return switch (_issue) {
      WeatherIssue.locationDisabled => 'Device location is off. Turn it on, then retry.',
      WeatherIssue.permissionDenied => 'SoulStream needs location access. Allow it in Settings, then retry.',
      WeatherIssue.locationFixUnavailable => 'Could not get your location yet. Give your device a moment and retry.',
      WeatherIssue.connection => 'Could not reach the weather service. Check your connection and retry.',
      WeatherIssue.provider => 'The weather service is temporarily unavailable. Try refreshing in a moment.',
      WeatherIssue.staleReport => 'The weather service returned an old reading. Try refreshing in a moment.',
      null => null,
    };
  }
  WeatherScenePreset get preset => _preset;
  bool get locationActive => _locationActive;
  bool get loading => _loading;
  SkyCoordinates? get sceneCoordinates =>
      _locationActive && _preset == WeatherScenePreset.live
          ? _service.sceneCoordinates : null;
  bool get onHomeTab => surfaceFullNotifier.value;
  double get effectIntensity => _effectIntensity;
  ValueListenable<bool> get clockFormat => _use24HourClock;
  bool get use24HourClock => _use24HourClock.value;
  bool get shimmerEnabled => _shimmerEnabled;
  bool get multiWaveSlider => _multiWaveSlider;
  bool get funnyErrors => _funnyErrors;

  void setOnHomeTab(bool value) {
    if (surfaceFullNotifier.value == value) return;
    surfaceFullNotifier.value = value;
  }

  void setOverlayPaused(bool value) {
    if (pauseOverlayNotifier.value == value) return;
    pauseOverlayNotifier.value = value;
  }

  void setPreset(WeatherScenePreset value) {
    if (_preset == value) return;
    _preset = value;
    notifyListeners();
  }

  Future<void> setEffectIntensity(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    if (_effectIntensity == clamped) return;
    _effectIntensity = clamped;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_intensityKey, clamped);
    } catch (_) {}
  }

  Future<void> setUse24HourClock(bool value) async {
    if (use24HourClock == value) return;
    _clockFormatEdited = true;
    _use24HourClock.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_use24HourClockKey, value);
    } catch (_) {}
  }

  Future<void> setShimmerEnabled(bool value) async {
    if (_shimmerEnabled == value) return;
    _shimmerEnabled = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_shimmerKey, value);
    } catch (_) {}
  }

  Future<void> setMultiWaveSlider(bool value) async {
    if (_multiWaveSlider == value) return;
    _multiWaveSlider = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_multiWaveKey, value);
    } catch (_) {}
  }

  Future<void> setFunnyErrors(bool value) async {
    if (_funnyErrors == value) return;
    _funnyErrors = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_funnyErrorsKey, value);
    } catch (_) {}
  }

  Future<void> _init() async {
    await _restoreCache();
    await refresh(promptPermission: false);
  }

  Future<void> _restoreCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _effectIntensity =
          (prefs.getDouble(_intensityKey) ?? 1.0).clamp(0.0, 1.0);
      if (!_clockFormatEdited) {
        _use24HourClock.value = prefs.getBool(_use24HourClockKey) ?? false;
      }
      _shimmerEnabled = prefs.getBool(_shimmerKey) ?? true;
      _multiWaveSlider = prefs.getBool(_multiWaveKey) ?? true;
      _funnyErrors = prefs.getBool(_funnyErrorsKey) ?? true;
      final raw = prefs.getString(_cacheKey);
      if (raw == null) {
        notifyListeners();
        return;
      }
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt = DateTime.fromMillisecondsSinceEpoch(data['savedAt'] as int);
      final age = DateTime.now().difference(savedAt);
      if (age.isNegative || age > _cacheMaxAge || await _service.checkAccess() != null) {
        await prefs.remove(_cacheKey);
        notifyListeners();
        return;
      }
      final weather = WeatherData.fromJson(
          Map<String, dynamic>.from(data['weather'] as Map));
      _liveWeather = weather;
      _locationActive = true;
      _lastFetch = savedAt;
      notifyListeners();
    } catch (_) {}
  }

  String statusBarSummary([DateTime? realNow]) {
    final weather = effectiveWeather(realNow);
    if (weather == null) {
      return _locationActive
          ? (_loading ? 'Checking location • Using clock sky • Hour picks'
              : 'Weather unavailable • Using clock sky • Hour picks')
          : 'Location off • Using clock sky • Hour picks';
    }
    final isDay = isDaytime(realNow);
    final skyName = !isDay && weather.weatherCode <= 1
        ? 'Clear night sky'
        : weather.conditionName;
    final city = weather.cityName.isNotEmpty ? weather.cityName : 'Your Area';
    return '${weather.temperature.round()}°C in $city • $skyName${weatherStale && _preset == WeatherScenePreset.live ? ' · Last verified' : ''} • Hour picks';
  }

  Future<void> refresh({bool promptPermission = false, bool force = false,
      bool Function()? shouldContinue}) {
    final allowed = shouldContinue ?? () {
      // The app-wide weather path obeys the same foreground boundary; an
      // in-flight request may finish, but we never start a retry in background.
      try {
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        return lifecycle == null || lifecycle == AppLifecycleState.resumed;
      } catch (_) {
        return true; // no widget binding in isolated non-UI service tests
      }
    };
    if (!allowed()) return Future<void>.value();
    final pending = _pending;
    if (pending != null) {
      // A foreground refresh must wait for the in-flight startup fetch instead
      // of immediately displaying a false network error.
      if (promptPermission && !_pendingPrompt) {
        return pending.then((_) async {
          if (allowed() && !_locationActive) await refresh(promptPermission: true, force: true, shouldContinue: allowed);
        });
      }
      if (force && !_pendingFetchStarted) {
        final serial = _fetchSerial;
        return pending.then((_) async {
          // A background cooldown may skip the network entirely. Preserve one
          // real manual refresh if that happened, not a succession of requests.
          if (allowed() && _fetchSerial == serial && _locationActive && _issue == null) {
            await refresh(force: true, shouldContinue: allowed);
          }
        });
      }
      return pending;
    }
    _pendingPrompt = promptPermission;
    _pendingFetchStarted = false;
    late final Future<void> operation;
    operation = Future<void>.microtask(() => _refresh(
        promptPermission: promptPermission, force: force, allowed: allowed)).whenComplete(() {
      if (identical(_pending, operation)) {
        _pending = null;
        _pendingPrompt = false;
        _pendingFetchStarted = false;
      }
    });
    _pending = operation;
    return operation;
  }

  /// Permission-only check when a foreground surface reopens. It never asks
  /// for permission or obtains a position/weather, and revokes cached exposure
  /// if device permission has been removed.
  Future<void> revalidateLocationAccess() async {
    final issue = await _service.checkAccess();
    if (issue != null) {
      _issue = issue;
      await _clearWeather();
      notifyListeners();
    }
  }

  Future<void> _clearWeather() async {
    _locationActive = false;
    _service.clearSceneCoordinates();
    _liveWeather = null;
    _lastFetch = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cacheKey);
    } catch (_) {}
  }

  Future<void> _refresh({required bool promptPermission, required bool force,
      required bool Function() allowed}) async {
    if (!allowed()) return;
    _loading = true;
    notifyListeners();
    try {
      final access = await _service.checkAccess(promptPermission: promptPermission);
      if (!allowed()) return;
      if (access != null) {
        _issue = access;
        await _clearWeather();
        return;
      }
      _locationActive = true;
      final now = DateTime.now();
      if (!force && !promptPermission && liveWeather != null && _issue == null &&
          now.difference(_lastFetch!) < const Duration(minutes: 10)) return;

      _pendingFetchStarted = true;
      _fetchSerial++;
      final fresh = await _service.getDetailedWeather(shouldContinue: allowed);
      if (!allowed()) return;
      final finishAccess = await _service.checkAccess();
      if (!allowed()) return;
      if (finishAccess != null) {
        _issue = finishAccess;
        await _clearWeather();
        return;
      }
      _issue = _service.lastIssue;
      if (fresh != null) {
        _liveWeather = fresh;
        _lastFetch = DateTime.now();
        _issue = null;
        await _saveCache(fresh);
      } else {
        _issue ??= WeatherIssue.provider;
        if (liveWeather == null) { _liveWeather = null; _lastFetch = null; }
      }
    } catch (_) {
      _issue = WeatherIssue.connection;
      if (liveWeather == null) { _liveWeather = null; _lastFetch = null; }
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> _saveCache(WeatherData data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKey,
        jsonEncode({
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'weather': data.toJson(),
        }),
      );
    } catch (_) {}
  }

  DateTime effectiveClock([DateTime? realNow]) {
    final now = realNow ?? DateTime.now();
    return switch (_preset) {
      WeatherScenePreset.hotNoon => DateTime(now.year, now.month, now.day, 13, 0),
      WeatherScenePreset.sunnyMorning => DateTime(now.year, now.month, now.day, 8, 30),
      WeatherScenePreset.rainy => DateTime(now.year, now.month, now.day, 16, 45),
      WeatherScenePreset.snowy => DateTime(now.year, now.month, now.day, 10, 15),
      WeatherScenePreset.thunderstorm => DateTime(now.year, now.month, now.day, 18, 20),
      WeatherScenePreset.coldFog => DateTime(now.year, now.month, now.day, 7, 10),
      WeatherScenePreset.starryNight => DateTime(now.year, now.month, now.day, 22, 40),
      WeatherScenePreset.live => now,
    };
  }

  WeatherData? effectiveWeather([DateTime? realNow]) {
    final clock = effectiveClock(realNow);
    final city = _liveWeather?.cityName ?? 'Your Area';
    final place = _liveWeather?.placeType ?? WeatherPlaceType.city;
    return switch (_preset) {
      WeatherScenePreset.live => liveWeather,
      WeatherScenePreset.hotNoon => WeatherData.fromWmoCode(
          temperature: 38.0,
          code: 0,
          cityName: city,
          now: clock,
          isDay: true,
          placeType: place,
        ),
      WeatherScenePreset.sunnyMorning => WeatherData.fromWmoCode(
          temperature: 24.0,
          code: 0,
          cityName: city,
          now: clock,
          isDay: true,
          placeType: place,
        ),
      WeatherScenePreset.rainy => WeatherData.fromWmoCode(
          temperature: 19.0,
          code: 63,
          cityName: city,
          now: clock,
          cloudCover: 88,
          windSpeed: 18,
          isDay: true,
          placeType: place,
        ),
      WeatherScenePreset.snowy => WeatherData.fromWmoCode(
          temperature: -2.0,
          code: 73,
          cityName: city,
          now: clock,
          cloudCover: 72,
          windSpeed: 11,
          isDay: true,
          placeType: WeatherPlaceType.mountain,
        ),
      WeatherScenePreset.thunderstorm => WeatherData.fromWmoCode(
          temperature: 21.0,
          code: 95,
          cityName: city,
          now: clock,
          cloudCover: 95,
          windSpeed: 30,
          isDay: false,
          placeType: place,
        ),
      WeatherScenePreset.coldFog => WeatherData.fromWmoCode(
          temperature: 8.0,
          code: 45,
          cityName: city,
          now: clock,
          cloudCover: 80,
          isDay: true,
          placeType: place,
        ),
      WeatherScenePreset.starryNight => WeatherData.fromWmoCode(
          temperature: 18.0,
          code: 0,
          cityName: city,
          now: clock,
          isDay: false,
          placeType: place,
        ),
    };
  }

  WeatherEffectType activeEffect([DateTime? realNow]) {
    final clock = effectiveClock(realNow);
    final weather = effectiveWeather(realNow);
    if (weather != null) return weather.effectType(clock);
    // Fallback when location is off: follow real time-of-day sky cleanly.
    return clock.hour >= 6 && clock.hour < 18
        ? WeatherEffectType.clearDay
        : WeatherEffectType.clearNight;
  }

  String greetingHeadline([DateTime? realNow]) {
    final clock = effectiveClock(realNow);
    final weather = effectiveWeather(realNow);
    if (weather != null) return weather.smartGreeting(clock);
    return switch (clock.hour) {
      >= 5 && < 8 => 'Golden sunrise',
      >= 8 && < 12 => 'Good morning',
      >= 12 && < 16 => 'Bright afternoon',
      >= 16 && < 18 => 'Warm afternoon',
      >= 18 && < 21 => 'Good evening',
      _ => 'Quiet night',
    };
  }

  String greetingSubtitle([DateTime? realNow]) {
    final clock = effectiveClock(realNow);
    final weather = effectiveWeather(realNow);
    if (weather != null) return weather.weatherFeeling(clock);
    if (_locationActive) {
      return _loading ? 'Checking your location and current weather'
          : weatherRefreshMessage ?? 'Weather unavailable · using local clock for picks';
    }
    return switch (clock.hour) {
      >= 5 && < 12 => 'Tap to include local weather & live area temperature',
      >= 12 && < 17 => 'Enable location for live weather, heat & rain visuals',
      >= 17 && < 21 => 'Turn on location for sunset & local area weather',
      _ => 'Turn on location for real-time local night sky & weather',
    };
  }

  double celestialProgress([DateTime? realNow]) {
    final clock = effectiveClock(realNow);
    final weather = effectiveWeather(realNow);
    if (weather != null) return weather.celestialProgress(clock);
    final minutes = clock.hour * 60 + clock.minute;
    if (minutes >= 360 && minutes < 1110) {
      return ((minutes - 360) / 750).clamp(0.0, 1.0);
    }
    final elapsed = minutes >= 1110 ? minutes - 1110 : (1440 - 1110) + minutes;
    return (elapsed / 690).clamp(0.0, 1.0);
  }

  bool isDaytime([DateTime? realNow]) {
    final clock = effectiveClock(realNow);
    final weather = effectiveWeather(realNow);
    if (weather != null) return weather.isDaytimeAt(clock);
    return clock.hour >= 6 && clock.hour < 18;
  }

  @override
  void dispose() {
    _clock?.cancel();
    _clock = null;
    surfaceFullNotifier.dispose();
    pauseOverlayNotifier.dispose();
    super.dispose();
  }
}
