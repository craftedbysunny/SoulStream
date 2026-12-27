import 'dart:async';

import 'package:flutter/material.dart';

import '../first_ferry/first_ferry_scene.dart';
import '../first_ferry/first_ferry_environment.dart';
import '../festive_motion/winter_hero_scene.dart';
import 'solstice_integration.dart';

/// The 2026 Solstice remains through January 4 in the listener's local calendar.
/// This is a one-time release transition, not an annual holiday recurrence.
bool firstFerryAt(DateTime instant) {
  final local = instant.toLocal();
  return !local.isBefore(DateTime(2027, 1, 5));
}

/// Private previews may show First Ferry before the cutoff. Official and
/// ordinary builds always follow the local calendar.
bool useFirstFerryAt(DateTime instant) =>
    firstFerryPreview || firstFerryAt(instant);

class VisualSeasonHost extends StatefulWidget {
  const VisualSeasonHost({
    super.key,
    required this.child,
    this.clock,
    this.winterArtLoader,
    this.ferryArtLoader,
  });
  final Widget child;
  final DateTime Function()? clock;
  final Future<WinterArt> Function(bool compact)? winterArtLoader;
  final Future<FerryArtwork> Function(bool compact)? ferryArtLoader;

  @override
  State<VisualSeasonHost> createState() => _VisualSeasonHostState();
}

class _VisualSeasonHostState extends State<VisualSeasonHost>
    with WidgetsBindingObserver {
  final _contentKey = GlobalKey();
  Timer? _timer;
  late bool _ferry;
  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ferry = useFirstFerryAt(_now());
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    // Wake exactly at local midnight even if the app opened at an arbitrary
    // second; bounded rechecks also handle foreground wall-clock changes.
    final now = _now().toLocal();
    final until = DateTime(2027, 1, 5).difference(now);
    final interval =
        !_ferry && until > Duration.zero && until < const Duration(minutes: 1)
            ? until
            : const Duration(minutes: 1);
    _timer = Timer(interval, _refresh);
  }

  void _refresh() {
    if (!mounted) return;
    final next = useFirstFerryAt(_now());
    if (next != _ferry) setState(() => _ferry = next);
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The existing Navigator, routes and player remain the same elements
    // while the exclusive decorative host is disposed and replaced.
    final child = KeyedSubtree(key: _contentKey, child: widget.child);
    return _ferry
        ? FirstFerryHost(
            clock: widget.clock,
            artLoader: widget.ferryArtLoader,
            child: child,
          )
        : SolsticeIntegrationHost(
            clock: widget.clock,
            artLoader: widget.winterArtLoader,
            child: child,
          );
  }
}
