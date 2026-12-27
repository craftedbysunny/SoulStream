import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soulstream/services/analytics_consent.dart';
import 'package:soulstream/services/analytics_events.dart';
import 'package:soulstream/services/analytics_transport_config.dart';
import 'package:soulstream/services/firebase_analytics_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const native = MethodChannel('com.soulstream.app/local_audio');

  for (final metadata in <Map<String, Object?>>[
    {'package': 'com.soulstream.app', 'analyticsAppId': null},
    {'package': 'com.soulstream.app', 'analyticsAppId': '1:123:android:fedcba'},
    {'package': 'com.soulstream.app.preview.analytics', 'analyticsAppId': '1:123:android:abcdef'},
  ]) {
    test('Official analytics rejects invalid native metadata ${metadata.keys.join(",")} ${metadata.values.last}', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() {
        messenger.setMockMethodCallHandler(native, null);
        debugDefaultTargetPlatformOverride = null;
      });
      expect(AnalyticsTransportConfig.available, true);
      SharedPreferences.setMockInitialValues({});
      final consent = AnalyticsConsent();
      await consent.ready;
      var nativeCalls = 0;
      messenger.setMockMethodCallHandler(native, (call) async {
        expect(call.method, 'getAppBuild');
        nativeCalls++;
        return metadata;
      });
      AnalyticsEventSink installed = const NoopAnalyticsEventSink();
      final adapter = FirebaseAnalyticsAdapter.configured(
        consent: consent,
        installSink: (sink) => installed = sink,
      );
      adapter.start();
      await adapter.settleForTesting();
      expect(nativeCalls, 0, reason: 'No native configuration lookup before Allow');
      expect(installed, isA<NoopAnalyticsEventSink>());
      await consent.setDecision(true);
      await adapter.settleForTesting();
      expect(nativeCalls, 1);
      expect(adapter.active, false);
      expect(installed, isA<NoopAnalyticsEventSink>());
      await adapter.stop();
    }, skip: !AnalyticsTransportConfig.officialRequested);
  }
}
