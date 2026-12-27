part of 'lyrics_service.dart';

/// The player consumes absolute offsets. Never estimate syllables from a line.
class LyricsFormats {
  static Duration? _time(String? value) {
    if (value == null || value.isEmpty) return null;
    if (value.endsWith('ms')) {
      final ms = double.tryParse(value.substring(0, value.length - 2));
      if (ms == null || !ms.isFinite || ms < 0 || ms > 86400000) return null;
      return Duration(milliseconds: ms.round());
    }
    final fields = value.replaceFirst(RegExp(r's$'), '').split(':');
    if (fields.length > 3) return null;
    var seconds = 0.0;
    for (final field in fields) {
      final n = double.tryParse(field);
      if (n == null || !n.isFinite || n < 0) return null;
      seconds = seconds * 60 + n;
    }
    if (seconds > 86400) return null;
    return Duration(milliseconds: (seconds * 1000).round());
  }

  static LyricsResult _result(List<LyricLine> lines, [String plain = '']) {
    final ordered = List<LyricLine>.of(lines)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return LyricsService.normalizeTimedResult(LyricsResult(
        syncedLines: ordered,
        isSynced: ordered.isNotEmpty,
        plainLyrics: plain));
  }

  /// The existing Apple/Better Lyrics TTML providers deliver absolute
  /// begin/end offsets, e.g. a paragraph and its child syllabus spans. A
  /// duration is relative to that element's supplied start.
  static Duration? _elementEnd(XmlElement node, Duration? start) {
    final rawEnd = node.getAttribute('end');
    final rawDuration = node.getAttribute('dur');
    final end = _time(rawEnd);
    final duration = _time(rawDuration);
    if ((rawEnd != null && end == null) ||
        (rawDuration != null &&
            (duration == null || duration <= Duration.zero))) {
      return null;
    }
    if (start == null) return end;
    if (end != null && end <= start) return null;
    final fromDuration = duration == null ? null : start + duration;
    if (fromDuration != null && fromDuration > const Duration(days: 1))
      return null;
    return end == null
        ? fromDuration
        : fromDuration == null || end <= fromDuration
            ? end
            : fromDuration;
  }

  static LyricsResult ttml(String input) {
    if (input.isEmpty || input.toUpperCase().contains('<!DOCTYPE')) {
      return const LyricsResult();
    }
    final elements =
        XmlDocument.parse(input).descendants.whereType<XmlElement>();
    final lines = <LyricLine>[];
    final plain = <String>[];
    for (final p in elements.where((node) => node.name.local == 'p')) {
      if (p.ancestors
          .whereType<XmlElement>()
          .any((e) => e.name.local == 'head')) continue;
      final start = _time(p.getAttribute('begin'));
      final lineEnd = _elementEnd(p, start);
      final words = <LyricWord>[];
      final buffer = StringBuffer();
      var completeTiming = p.getAttribute('begin') == null || start != null;
      var explicit = false;
      void walk(XmlNode node, Duration? at, Duration? until) {
        if (node is XmlElement) {
          if (node.attributes.any((a) =>
              a.name.local == 'role' &&
              ['x-translation', 'x-roman', 'x-bg'].contains(a.value))) {
            return;
          }
          final supplied = node.getAttribute('begin');
          final begin = _time(supplied);
          if (supplied != null && begin == null) completeTiming = false;
          final ownStart = begin ?? at;
          final ownEnd = _elementEnd(node, ownStart);
          final hasEnd = node.getAttribute('end') != null ||
              node.getAttribute('dur') != null;
          if (hasEnd &&
              (ownEnd == null || (ownStart != null && ownEnd <= ownStart)))
            completeTiming = false;
          if (begin != null) explicit = true;
          // A child onset is a new span, not permission to reuse the end
          // of a containing span as that child's precise vocal duration.
          final effectiveEnd = ownEnd ?? (begin == null ? until : null);
          for (final child in node.children) {
            walk(child, ownStart, effectiveEnd);
          }
        } else if (node is XmlText || node is XmlCDATA) {
          final text = (node.value ?? '').replaceAll(RegExp(r'\s+'), ' ');
          if (text.isEmpty) return;
          buffer.write(text);
          if (text.trim().isEmpty && words.isNotEmpty) {
            // Provider XML's inter-span whitespace is part of the text.
            final last = words.removeLast();
            words.add(LyricWord(
                timestamp: last.timestamp,
                text: last.text + text,
                endTimestamp: last.endTimestamp));
          } else if (text.trim().isNotEmpty) {
            if (at == null) {
              completeTiming = false;
            } else {
              words.add(
                  LyricWord(timestamp: at, text: text, endTimestamp: until));
            }
          }
        }
      }

      // Paragraph begin/end bound the line. Untimed visible text directly
      // under the paragraph must not inherit the paragraph's vocal onset.
      for (final child in p.children) {
        walk(child, null, null);
      }
      final text = buffer.toString().trim();
      if (text.isEmpty) continue;
      plain.add(text);
      final timestamp = start ?? (words.isEmpty ? null : words.first.timestamp);
      if (timestamp == null) continue;
      if (lineEnd != null && lineEnd <= timestamp) completeTiming = false;
      if ((p.getAttribute('end') != null || p.getAttribute('dur') != null) &&
          lineEnd == null) completeTiming = false;
      final complete = words.map((w) => w.text).join().trim() == text;
      lines.add(LyricLine(
          timestamp: timestamp,
          text: text,
          endTimestamp: lineEnd != null && lineEnd > timestamp ? lineEnd : null,
          words: explicit && complete && completeTiming ? words : const []));
    }
    return _result(lines, plain.join('\n'));
  }

  static int? _boundedMs(String value) {
    final number = int.tryParse(value);
    return number != null && number >= 0 && number <= 86400000 ? number : null;
  }

  static LyricsResult qrc(String input) {
    if (input.toUpperCase().contains('<!DOCTYPE')) return const LyricsResult();
    var data = input;
    if (input.trimLeft().startsWith('<')) {
      for (final e
          in XmlDocument.parse(input).descendants.whereType<XmlElement>()) {
        final content = e.getAttribute('LyricContent');
        if (content != null && content.isNotEmpty) {
          data = content;
          break;
        }
      }
    }
    final rows = RegExp(r'^\[(\d+),(\d+)\](.*)$', multiLine: true);
    final token = RegExp(r'\((-?\d+),(-?\d+)(?:,\d+)?\)');
    final lines = <LyricLine>[];
    for (final row in rows.allMatches(data)) {
      final start = _boundedMs(row[1]!);
      final duration = _boundedMs(row[2]!);
      if (start == null || duration == null || start + duration > 86400000)
        continue;
      final body = row[3]!;
      final words = <LyricWord>[];
      final buffer = StringBuffer();
      var offset = 0;
      var valid = true;
      for (final m in token.allMatches(body)) {
        final text = body.substring(offset, m.start);
        buffer.write(text);
        offset = m.end;
        final at = _boundedMs(m[1]!);
        final length = _boundedMs(m[2]!);
        // QRC start is absolute; its second field is a relative duration.
        // Zero-length placeholder markers have no explicit interval.
        if (at == null || length == null || at + length > 86400000) {
          valid = false;
          continue;
        }
        if (text.isEmpty) continue;
        words.add(LyricWord(
            timestamp: Duration(milliseconds: at),
            text: text,
            endTimestamp:
                length > 0 ? Duration(milliseconds: at + length) : null));
      }
      final tail = body.substring(offset);
      buffer.write(tail);
      // A visible suffix with no timed token cannot be made a timed word.
      if (tail.trim().isNotEmpty) valid = false;
      final text = buffer.toString().trim();
      if (text.isEmpty) continue;
      lines.add(LyricLine(
          timestamp: Duration(milliseconds: start),
          endTimestamp:
              duration > 0 ? Duration(milliseconds: start + duration) : null,
          text: text,
          words: valid ? words : const []));
    }
    return _result(lines);
  }

  static LyricsResult document(String input, {bool allowPlain = false}) {
    final text = input.trim();
    if (text.startsWith('<')) return ttml(text);
    final lines = LyricsService.parseLrc(text);
    return _result(lines, allowPlain && lines.isEmpty ? text : '');
  }

  static Iterable<dynamic> _values(dynamic node, String key) sync* {
    if (node is Map) {
      if (node.containsKey(key)) yield node[key];
      for (final v in node.values) {
        yield* _values(v, key);
      }
    } else if (node is List) {
      for (final v in node) {
        yield* _values(v, key);
      }
    }
  }

  static String? lyricsTab(Object? response) {
    for (final tab in _values(response, 'tabRenderer').whereType<Map>()) {
      final endpoint = tab['endpoint']?['browseEndpoint'];
      final id = endpoint?['browseId'];
      if (id is String &&
          (id.startsWith('MPLY') ||
              tab['title'] == 'Lyrics' ||
              _values(endpoint, 'pageType')
                  .contains('MUSIC_PAGE_TYPE_TRACK_LYRICS'))) {
        return id;
      }
    }
    return null;
  }

  static LyricsResult youtubeMusic(Object? response) {
    final lines = <LyricLine>[];
    final plain = <String>[];
    for (final block
        in _values(response, 'timedLyricsData').whereType<List>()) {
      for (final entry in block.whereType<Map>()) {
        final text = entry['lyricLine'];
        if (text is! String || text.trim().isEmpty) continue;
        plain.add(text);
        final start =
            int.tryParse('${entry['cueRange']?['startTimeMilliseconds']}');
        if (start != null && start >= 0) {
          final end =
              int.tryParse('${entry['cueRange']?['endTimeMilliseconds']}');
          lines.add(LyricLine(
              timestamp: Duration(milliseconds: start),
              text: text,
              endTimestamp: end != null && end > start
                  ? Duration(milliseconds: end)
                  : null));
        }
      }
    }
    if (plain.isEmpty) {
      for (final renderer in _values(response, 'musicDescriptionShelfRenderer')
          .whereType<Map>()) {
        final runs = renderer['description']?['runs'];
        if (runs is List) {
          plain.add(runs.whereType<Map>().map((r) => r['text'] ?? '').join());
          break;
        }
      }
    }
    return _result(lines, plain.join('\n'));
  }

  static LyricsResult genius(String page) {
    final lyrics = <String>[];
    final doc = html.parse(page);
    for (final section
        in doc.querySelectorAll('[data-lyrics-container="true"]')) {
      for (final extra in section.querySelectorAll(
          'script, style, button, [data-exclude-from-selection="true"]')) {
        extra.remove();
      }
      for (final br in section.querySelectorAll('br')) {
        br.replaceWith(dom.Text('\n'));
      }
      lyrics.add(section.text.trim());
    }
    return LyricsResult(plainLyrics: lyrics.join('\n').trim());
  }
}
