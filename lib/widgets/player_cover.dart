import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/playback_artwork.dart';

class PlayerCover extends StatelessWidget {
  const PlayerCover(
      {super.key,
      required this.artwork,
      required this.song,
      required this.placeholder,
      this.edgeFade = 0});
  final PlaybackArtwork artwork;
  final Song song;
  final Widget placeholder;
  final double edgeFade;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: artwork,
        builder: (context, _) {
          final frame = artwork.frameForSong(song);
          if (frame == null) return placeholder;
          // RenderImage holds its own image clone. The service owns only the
          // active validated frame and releases it when the recording changes.
          if (edgeFade > 0) {
            // Fade only the actual, uncropped image rectangle. A landscape or
            // portrait cover cannot end in an opaque strip inside the stage.
            return LayoutBuilder(builder: (context, bounds) {
              final box = Size(bounds.maxWidth, bounds.maxHeight);
              final fitted = applyBoxFit(
                      BoxFit.contain,
                      Size(frame.image.width.toDouble(),
                          frame.image.height.toDouble()),
                      box)
                  .destination;
              return Align(
                alignment: Alignment.topCenter,
                child: SizedBox.fromSize(
                  size: fitted,
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (rect) => LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white,
                        Colors.white,
                        Colors.white.withValues(alpha: 1 - edgeFade)
                      ],
                      stops: const [0, .58, 1],
                    ).createShader(rect),
                    child: RawImage(
                        image: frame.image,
                        scale: frame.scale,
                        fit: BoxFit.contain,
                        alignment: Alignment.topCenter),
                  ),
                ),
              );
            });
          }
          return RawImage(
            key: ObjectKey(song),
            image: frame.image,
            scale: frame.scale,
            fit: BoxFit.cover,
          );
        },
      );
}
