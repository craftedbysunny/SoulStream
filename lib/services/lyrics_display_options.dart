import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Independent English meaning preference. Existing Hinglish and style
/// preferences are not rewritten.
class LyricsDisplayOptions extends ChangeNotifier {
  LyricsDisplayOptions() {
    _ready = _load();
  }
  static final instance = LyricsDisplayOptions();
  static const scaleKey = 'lyrics_text_scale_v1';
  static const meaningKey = 'lyrics_english_meaning_v1';

  late final Future<void> _ready;
  bool _meaningChanged = false;
  bool _englishMeaning = false;

  bool get englishMeaning => _englishMeaning;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    // Old preview-only font choices must not alter the default typography.
    if (prefs.containsKey(scaleKey)) await prefs.remove(scaleKey);
    if (!_meaningChanged) _englishMeaning = prefs.getBool(meaningKey) ?? false;
    notifyListeners();
  }

  Future<void> setEnglishMeaning(bool enabled) async {
    _meaningChanged = true;
    _englishMeaning = enabled;
    notifyListeners();
    await _ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(meaningKey, _englishMeaning);
  }
}
