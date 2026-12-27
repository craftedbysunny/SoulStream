import 'package:flutter/material.dart';

import 'festive_atmosphere_host.dart';
import 'festive_scene_config.dart';

/// Pure visual data item for temporary seasonal shelves.
/// Track curation is owned by the integration/recommendations agent.
@immutable
class FestiveShelfItem {
  const FestiveShelfItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.accentStart,
    required this.accentEnd,
    this.artwork,
  });

  final String id;
  final String title;
  final String subtitle;
  final Color accentStart;
  final Color accentEnd;
  final Widget? artwork;
}

/// Frosted seasonal Home chip ("Christmas Special" -> "New Year Special")
/// with settled snow / New Year champagne-gold rim.
class FestiveSpecialChip extends StatelessWidget {
  const FestiveSpecialChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.stateOverride,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final FestiveSeasonState? stateOverride;

  @override
  Widget build(BuildContext context) {
    final engine = FestiveAtmosphereScope.maybeOf(context);
    final state =
        stateOverride ?? engine?.state ?? FestiveSeasonState.christmasFull;
    if (state.isOrdinarySoulStream) return const SizedBox.shrink();

    final morph = state.celebrationMorph.clamp(0.0, 1.0);
    final bg = Color.lerp(
      const Color(0xFF1F3347),
      const Color(0xFF42301E),
      morph,
    )!;
    final border = Color.lerp(
      const Color(0xFFC7E6FF),
      const Color(0xFFFFDC7A),
      morph,
    )!;

    return SnowSettledSurface(
      borderRadius: 18,
      seed: label.hashCode,
      stateOverride: state,
      child: Material(
        color: bg.withValues(alpha: selected ? 0.94 : 0.80),
        shape: StadiumBorder(
          side: BorderSide(
            color: border.withValues(alpha: selected ? 0.80 : 0.45),
            width: 1.1,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pure visual horizontal shelf for temporary "Christmas Special" and
/// "New Year Special" Home sections. Preserves artwork legibility and taps.
class FestiveSpecialShelf extends StatelessWidget {
  const FestiveSpecialShelf({
    super.key,
    required this.title,
    required this.items,
    required this.onItemTap,
    this.stateOverride,
  });

  final String title;
  final List<FestiveShelfItem> items;
  final ValueChanged<FestiveShelfItem> onItemTap;
  final FestiveSeasonState? stateOverride;

  @override
  Widget build(BuildContext context) {
    final engine = FestiveAtmosphereScope.maybeOf(context);
    final state =
        stateOverride ?? engine?.state ?? FestiveSeasonState.christmasFull;
    if (state.isOrdinarySoulStream || items.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
        ),
        SizedBox(
          height: 164,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              return SnowSettledSurface(
                borderRadius: 16,
                seed: 400 + index * 19,
                stateOverride: state,
                child: SizedBox(
                  width: 152,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Material(
                      color: const Color(0xFF141418),
                      child: InkWell(
                        onTap: () => onItemTap(item),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            item.artwork ??
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        item.accentStart,
                                        item.accentEnd
                                      ],
                                    ),
                                  ),
                                ),
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Color(0xCC000000),
                                  ],
                                  stops: [0.42, 1.0],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(11),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFD0D5DE),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
