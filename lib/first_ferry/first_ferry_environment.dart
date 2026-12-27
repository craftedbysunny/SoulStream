// Port of the user-approved First Ferry Natural web/time.js and web/frame.js
// pure environment model. No permission, network, location or audio calls.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/lake_sky.dart';
import '../models/weather_mood.dart';

/// Only authorized private review builds can deliberately skip Solstice.
const firstFerryPreview =
    bool.fromEnvironment('SOULSTREAM_FIRST_FERRY_PREVIEW') &&
    bool.fromEnvironment('SOULSTREAM_PRIVATE_TEST_BUILD') &&
    bool.fromEnvironment('SOULSTREAM_PREVIEW') &&
    !bool.fromEnvironment('SOULSTREAM_OFFICIAL_RELEASE');

/// Decorative surface colors only; the app's normal color scheme, controls,
/// album art and all playback/caption styles remain unchanged.
class FerrySurfaceTheme extends ThemeExtension<FerrySurfaceTheme> {
  const FerrySurfaceTheme(this.top, this.base);
  final Color top, base;
  @override
  FerrySurfaceTheme copyWith({Color? top, Color? base}) =>
      FerrySurfaceTheme(top ?? this.top, base ?? this.base);
  @override
  FerrySurfaceTheme lerp(covariant FerrySurfaceTheme? other, double t) =>
      other == null
          ? this
          : FerrySurfaceTheme(
              Color.lerp(top, other.top, t)!, Color.lerp(base, other.base, t)!);
  static FerrySurfaceTheme? of(BuildContext context) =>
      Theme.of(context).extension<FerrySurfaceTheme>();
  static Color playerTint(BuildContext context, Color original,
      {bool lower = false}) {
    final theme = of(context);
    return theme == null
        ? original
        : Color.lerp(
            original, lower ? theme.base : theme.top, lower ? .20 : .18)!;
  }
}

double ferrySat(num x) => x.clamp(0.0, 1.0).toDouble();
double ferryMix(double a, double b, double f) => a + (b - a) * f;
double ferryEase(num x) {
  final v = ferrySat(x);
  return v * v * (3 - 2 * v);
}

double ferryWrap(double x, [double k = 360]) => (x % k + k) % k;
double ferryRand(num n) {
  final x = math.sin(n * 76.311 + 63.72) * 39733.271;
  return x - x.floor();
}

double ferryNoise(double t, int n) {
  final i = t.floor();
  return 2 *
          ferryMix(ferryRand(i + n), ferryRand(i + n + 1), ferryEase(t - i)) -
      1;
}

const _rad = math.pi / 180;
double _sin(num x) => math.sin(x * _rad);
double _cos(num x) => math.cos(x * _rad);

/// Exact authored approximation, evaluated with existing consented coordinates
/// and device civil time; without coordinates use the authored clock-only path.
List<double> ferrySolar(DateTime clock, SkyCoordinates? coordinates) {
  final offset = clock.timeZoneOffset.inMinutes;
  final lat = coordinates?.latitude ?? 0.0,
      lon = coordinates?.longitude ?? (ferryWrap(offset * .25 + 180) - 180);
  final minute = clock.hour * 60 + clock.minute + clock.second / 60;
  final jd =
      DateTime.utc(clock.year, clock.month, clock.day).millisecondsSinceEpoch /
              86400000 +
          2440587.5 +
          (minute - offset) / 1440;
  final d = jd - 2451545, T = d / 36525;
  final L = ferryWrap(280.46646 + T * (36000.76983 + .0003032 * T));
  final M = ferryWrap(357.52911 + T * (35999.05029 - .0001537 * T));
  final e = .016708634 - T * (.000042037 + .0000001267 * T),
      omega = 125.04 - 1934.136 * T;
  final ob = 23.439291 - .0130042 * T + .00256 * _cos(omega);
  final y = math.pow(math.tan(ob * _rad / 2), 2).toDouble();
  final eq = 4 /
      _rad *
      (y * _sin(2 * L) -
          2 * e * _sin(M) +
          4 * e * y * _sin(M) * _cos(2 * L) -
          .5 * y * y * _sin(4 * L) -
          1.25 * e * e * _sin(2 * M));
  final solarLon = L +
      (1.914602 - T * (.004817 + .000014 * T)) * _sin(M) +
      (.019993 - .000101 * T) * _sin(2 * M) +
      .000289 * _sin(3 * M) -
      .00569 -
      .00478 * _sin(omega);
  final dec = math.asin(_sin(ob) * _sin(solarLon)) / _rad,
      ha = (minute + eq + 4 * lon - offset - 720) * .25;
  double alt(double de, double h) =>
      math.asin((_sin(lat) * _sin(de) + _cos(lat) * _cos(de) * _cos(h))
          .clamp(-1.0, 1.0)) /
      _rad;
  final ml = 218.31645 + 13.17639648 * d,
      mm = 134.9634 + 13.06499295 * d,
      elong = 297.85019 + 12.19074912 * d,
      node = 93.272095 + 13.22935024 * d;
  final lambda = ml +
      6.289 * _sin(mm) +
      1.274 * _sin(2 * elong - mm) +
      .658 * _sin(2 * elong) +
      .214 * _sin(2 * mm) -
      .186 * _sin(M) -
      .114 * _sin(2 * node) +
      .059 * _sin(2 * elong - 2 * mm) +
      .057 * _sin(2 * elong - M - mm);
  final beta = 5.128 * _sin(node) +
      .28 * _sin(mm + node) +
      .277 * _sin(mm - node) +
      .173 * _sin(2 * elong - node);
  final ra = math.atan2(
          _sin(lambda) * _cos(ob) - math.tan(beta * _rad) * _sin(ob),
          _cos(lambda)) /
      _rad;
  final md =
      math.asin(_sin(beta) * _cos(ob) + _cos(beta) * _sin(ob) * _sin(lambda)) /
          _rad;
  final mh = 280.46061837 + 360.98564736629 * d + lon - ra, ma = alt(md, mh);
  return [
    alt(dec, ha),
    ferryEase(.5 + _sin(ha) * .63),
    ferryWrap(lambda - solarLon) / 360,
    ma - .95 * _cos(ma),
    .5 + .232 * _sin(mh),
    _cos(dec) * _sin(ha),
    _sin(lat) * _cos(dec) * _cos(ha) - _cos(lat) * _sin(dec)
  ];
}

/// Existing provider has WMO, temperature, cloud and wind velocity but not
/// precipitation mm, bearing or gusts. Preserve the authored code-based rain/
/// snow inference and documented 104° art-direction fallback for absent fields.
/// Never infer real snow from temperature, hail or freezing rain alone.
List<double> ferryWeather(WeatherData? report) {
  if (report == null || report.isFallback)
    return [
      .107,
      0,
      .013,
      .18,
      0,
      0,
      26,
      0,
      0,
      _sin(104),
      _cos(104),
      .27 + .18 * .41
    ];
  final code = report.weatherCode,
      temp = report.temperature,
      cloud = report.cloudCover.clamp(0, 100) / 100,
      speed = math.max(0.0, report.windSpeed);
  bool has(List<int> codes) => codes.contains(code);
  final snow = has([71, 77, 85])
      ? .34
      : code == 73
          ? .65
          : has([75, 86])
              ? .93
              : 0.0;
  final thunder = has([95, 96, 99]) ? 1.0 : 0.0,
      drizzle = has([51, 53, 55, 56, 57]);
  final wet = drizzle
      ? .19
      : has([65, 67, 82])
          ? .88
          : has([63, 81])
              ? .58
              : has([61, 66, 80])
                  ? .37
                  : thunder > 0
                      ? 1.0
                      : 0.0;
  final vis = (report.metrics[WeatherMetric.visibility] ?? 30000).toDouble();
  final mist = math.max(
      has([45, 48]) ? .85 : 0.0,
      math.max(ferryEase((4800 - vis) / 4700) * (wet + snow > 0 ? .38 : .82),
          wet * .11));
  final cold = ferrySat((7 - temp) / 9),
      hot = ferryEase((temp - 29) / 10) * (1 - wet);
  return [
    math.max(
        .055,
        math.max(
            cloud, math.max(wet * .86, math.max(snow * .72, thunder * .942)))),
    wet,
    mist,
    ferrySat(speed / 38),
    thunder,
    cold,
    temp,
    snow,
    hot,
    _sin(104),
    _cos(104),
    ferrySat((speed * 1.38 - speed) / math.max(11, speed * 1.31))
  ];
}

List<double> ferryAirMass(double t, List<double> c) {
  final meander = .31 * ferryNoise(t * .088, 331) +
      .145 * ferryNoise(t * .331, 528) +
      .054 * ferryNoise(t * .82, 84);
  final x = c[9], z = c[10], cs = math.cos(meander), sn = math.sin(meander);
  final pulse = .51 * ferryNoise(t * .206, 210) +
      .32 * ferryNoise(t * .514, 419) +
      .17 * ferryNoise(t * 1.31, 117);
  final speed = math.min(1.26, c[3] * (.94 + (.26 + .88 * c[11]) * pulse));
  return [(cs * x - sn * z) * speed, (sn * x + cs * z) * speed, speed];
}

class FerryDischarges {
  FerryDischarges(this.seed) : _next = 2.16 + 1.92 * ferryRand(seed + 994);
  final int seed;
  double _next, _last = -1;
  final List<List<double>> _events = [];
  List<double> at(double t) {
    while (_next <= t) {
      final i = seed + _events.length * 31;
      final sheet = ferryRand(i + 273) < .44;
      var x = (sheet ? .213 : .232) + ferryRand(i + 98) * (sheet ? .574 : .52);
      if ((x - _last).abs() < .18)
        x = _last < .5
            ? .609 + .14 * ferryRand(i + 92)
            : .245 + .15 * ferryRand(i + 75);
      final rise = .156 + ferryRand(i + 3) * .098,
          life = (sheet ? 1.36 : 1.04) + .39 * ferryRand(i + 77),
          y = sheet
              ? .104 + ferryRand(i + 71) * .082
              : .13 + ferryRand(i + 71) * .07;
      _events.add([
        _next,
        x,
        rise,
        life,
        y,
        sheet ? 1 : 0,
        ferryRand(i + 524) > .5 ? 1 : -1,
        (ferryRand(i + 174) * 4).floorToDouble(),
        (sheet ? .59 : .803) + ferryRand(i + 242) * .186
      ]);
      _last = x;
      _next += 8.3 + ferryRand(i + 317) * 9.37 + ferryRand(i + 302) * 1.72;
    }
    var lo = 0, hi = _events.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      if (_events[m][0] <= t) {
        lo = m + 1;
      } else {
        hi = m;
      }
    }
    if (lo == 0) return [0, .5, 0, 0, .16, 1, .5];
    final a = _events[lo - 1], age = t - a[0];
    final power = ferryEase(age / a[2]) *
        math.pow(ferryEase((a[3] - age) / (a[3] - a[2])), 1.58) *
        a[8];
    return [power.toDouble(), a[1], a[7], a[5], a[4], a[6], a[3]];
  }
}

class FerryEnvironment {
  FerryEnvironment({int stormSeed = 0}) : storms = FerryDischarges(stormSeed);
  final FerryDischarges storms;
  double t = 0, drift = 0, depth = 0, wet = 0, charge = 0, motion = 1;
  List<double> sky = [0, 0, 0, 0, 0, 0, 0], cues = ferryWeather(null);
  bool _initialized = false;
  List<double> _targetSky = [0, 0, 0, 0, 0, 0, 0],
      _targetCues = ferryWeather(null);
  void sync(DateTime clock, WeatherData? report, SkyCoordinates? location,
      double scale) {
    _targetSky = ferrySolar(clock, location);
    _targetCues = ferryWeather(report);
    motion = ferrySat(scale);
    if (!_initialized || motion == 0) {
      sky = List.of(_targetSky);
      cues = List.of(_targetCues);
      if (motion == 0) wet = ferrySat(cues[1] * 2.9);
    }
    _initialized = true;
    // The original author suppresses stale snow as soon as evidence is withdrawn.
    if (_targetCues[7] == 0) cues[7] = 0;
  }

  void step(double dt) {
    if (motion <= 0) return;
    final delta = dt.clamp(0.0, .16).toDouble();
    final d = delta * (.31 + .69 * motion);
    final air = ferryAirMass(t + d * .5, cues);
    t += d;
    drift += 2.31 * air[0] * d;
    depth += 2.31 * air[1] * d;
    if (_targetCues[4] > .1 || cues[4] > .015) charge += d;
    final weatherBlend = 1 - math.exp(-1.29 * delta),
        solarBlend = 1 - math.exp(-3.16 * delta);
    cues = [
      for (var i = 0; i < cues.length; i++)
        ferryMix(cues[i], _targetCues[i], weatherBlend)
    ];
    if (_targetCues[7] == 0) cues[7] = 0;
    final phase =
        sky[2] + (ferryWrap(_targetSky[2] - sky[2] + .5, 1) - .5) * solarBlend;
    sky = [
      for (var i = 0; i < sky.length; i++)
        ferryMix(sky[i], _targetSky[i], solarBlend)
    ];
    sky[2] = ferryWrap(phase, 1);
    final goal = ferrySat(cues[1] * 2.9);
    wet = ferryMix(wet, goal,
        1 - math.exp(-delta / (goal > wet ? 1.48 : 47 - 22 * cues[8])));
  }

  List<double> frame() {
    final off = motion == 0,
        sec = off ? 0.0 : t,
        x = off ? 0.0 : drift,
        z = off ? 0.0 : depth;
    final bolt = storms.at(off ? 0 : charge), visit = (sec / 123).floor();
    final fish = sec % 69 - 9 - 39 * ferryRand((sec / 69).floor() + 94),
        flight = sec % 123 - 85 * ferryRand(visit + 77);
    final air = ferryAirMass(sec, cues), delay = ferryAirMass(sec - 1.4, cues);
    final pan =
        .64 * math.sin(sec * .107 - .9) + .36 * ferryNoise(sec * .047, 119);
    return [
      sec,
      sky[0],
      sky[1],
      motion * pan,
      ...cues.take(6),
      0,
      x,
      9,
      motion * (.5 - .5 * math.cos(.167 * sec)),
      0,
      off ? 1 : 0,
      cues[7],
      cues[8],
      wet,
      motion,
      bolt[0] * motion,
      bolt[1],
      bolt[2],
      sky[2],
      sky[3],
      sky[4],
      off ? -10 : fish,
      off ? -10 : flight,
      air[0],
      air[1],
      air[2],
      z,
      bolt[3],
      bolt[4],
      bolt[5],
      bolt[6],
      sky[5],
      sky[6],
      delay[2] * .7 + air[2] * .3,
      ferryRand(visit + 391)
    ];
  }
}

/// The original First Ferry header/feed gradient color model.
({Color top, Color base, Color rim, double day, double glow, double flash})
    ferryPalette(List<double> sky, List<double> c, List<double> frame) {
  final e = sky[0],
      cloud = c[0],
      storm = c[4],
      cold = c[5],
      snow = c[7],
      fog = c[2],
      hot = c[8];
  final day = ferryEase((e + 8) / 16),
      amber = ferryEase((e + 7) / 10) *
          ferryEase((26 - e) / 20) *
          (1 - ferryEase((cloud - .17) / .7)),
      twilight = math.exp(-math.pow((e + 5) / 5.6, 2));
  Color m(Color a, Color b, double f) => Color.lerp(a, b, ferrySat(f))!;
  Color rgb(int r, int g, int b) => Color.fromARGB(255, r, g, b);
  var top = m(rgb(14, 27, 52), rgb(25, 61, 69), day);
  top = m(top, rgb(52, 47, 79), twilight);
  top = m(top, rgb(85, 54, 50), amber);
  top = m(top, rgb(72, 68, 53), hot * day);
  top = m(top, m(rgb(22, 32, 46), rgb(50, 69, 81), day),
      ferryEase((cloud - .37) / .56));
  top = m(top, rgb(26, 40, 66), storm);
  top = m(top, m(rgb(22, 37, 51), rgb(60, 79, 88), day),
      math.max(cold * .72, math.max(snow * .42, fog * .96)));
  final flash = frame[20] * storm;
  top = m(top, rgb(72, 99, 137), flash * .215);
  top = m(top, rgb(42, 60, 76), cold * (1 - snow) * .31);
  return (
    top: top,
    base: m(top, rgb(6, 9, 19), .77),
    rim: m(rgb(115, 174, 225), rgb(255, 160, 87), math.max(amber, hot * .74)),
    day: day,
    glow: amber,
    flash: flash
  );
}
