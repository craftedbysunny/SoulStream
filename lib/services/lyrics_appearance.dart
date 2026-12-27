import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum LyricsStyle {
  classic('Classic'),
  flow('Flow'),
  focus('Focus'),
  karaoke('Karaoke'),
  minimal('Minimal'),
  bitChord('Apple Music Style'),
  spotlight('Spotlight'),
  underline('Underline'),
  stacked('Stacked'),
  kinetic('Kinetic'),
  cinematicFlow('Cinematic Flow'),
  solsticeKinetic('Solstice Kinetic'),
  solsticeFlow('Solstice Flow'),
  centerScroll('Center Scroll'),
  velvetSweep('Velvet Sweep'),
  rollingFocus('Rolling Focus');

  const LyricsStyle(this.label);
  final String label;

  /// Legacy identifiers remain readable, but only distinct style families
  /// appear in the chooser. Persist the replacement for existing installs.
  static const available = [
    classic,
    bitChord,
    karaoke,
    underline,
    solsticeKinetic,
    solsticeFlow,
    rollingFocus
  ];

  LyricsStyle get canonical => switch (this) {
        flow => bitChord,
        focus || stacked || spotlight || centerScroll => solsticeFlow,
        minimal => classic,
        kinetic => solsticeKinetic,
        cinematicFlow => solsticeFlow,
        velvetSweep => rollingFocus,
        _ => this,
      };
}

class LyricsAppearance extends ValueNotifier<LyricsStyle> {
  LyricsAppearance._() : super(LyricsStyle.classic) {
    _ready = _load();
  }

  static final instance = LyricsAppearance._();
  static const _key = 'lyrics_appearance_v1';
  late final Future<void> _ready;
  bool _userChanged = false;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (_userChanged) return;
    final saved = LyricsStyle.values
            .where((style) => style.name == prefs.getString(_key))
            .firstOrNull ??
        LyricsStyle.classic;
    value = saved.canonical;
    if (saved != value) await prefs.setString(_key, value.name);
  }

  Future<void> setStyle(LyricsStyle style) async {
    _userChanged = true;
    style = style.canonical;
    value = style;
    await _ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, style.name);
  }
}
