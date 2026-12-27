import 'analytics_events.dart';
import 'analytics_runtime.dart';

enum DiagnosticEvent {
  playback('Playback failures'),
  download('Download failures'),
  recommendations('Home feed failures');

  const DiagnosticEvent(this.label);
  final String label;
}

class Diagnostics {
  static final _counts = <DiagnosticEvent, int>{};

  static void record(DiagnosticEvent event) {
    _counts.update(event, (count) => count + 1, ifAbsent: () => 1);
    // Keep local counts independent of optional Analytics. Only an enum
    // reaches the runtime, which requires an active, explicitly opted-in
    // foreground session and defers sending away from the caller.
    AnalyticsRuntime.instance.diagnosticFailure(switch (event) {
      DiagnosticEvent.playback => AnalyticsDiagnosticFailure.playback,
      DiagnosticEvent.download => AnalyticsDiagnosticFailure.download,
      DiagnosticEvent.recommendations =>
          AnalyticsDiagnosticFailure.recommendations,
    });
  }

  static Map<String, int> get counts => {
        for (final event in DiagnosticEvent.values)
          event.name: (_counts[event] ?? 0).clamp(0, 1000000),
      };

  static String report(int? androidApi) {
    return [
      if (androidApi != null) 'Android API $androidApi',
      for (final event in DiagnosticEvent.values)
        '${event.label}: ${_counts[event] ?? 0}',
    ].join('\n');
  }
}
