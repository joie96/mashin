import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import 'media_image.dart';

class MediaArtwork extends StatelessWidget {
  const MediaArtwork({
    super.key,
    required this.coverUrl,
    required this.fallbackIcon,
    this.size = 48,
    this.radius = 8,
    this.onPlayTap,
  });

  final String? coverUrl;
  final IconData fallbackIcon;
  final double size;
  final double radius;
  final VoidCallback? onPlayTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final source = coverUrl?.trim();
    final fallback = Icon(
      fallbackIcon,
      color: colors.textSecondary,
      size: size * 0.5,
    );
    final artwork = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: colors.bgTertiary,
          child: source == null || source.isEmpty
              ? fallback
              : MediaImage(
                  source: source,
                  fit: BoxFit.cover,
                  fallback: fallback,
                ),
        ),
      ),
    );
    if (onPlayTap == null) return artwork;
    return Stack(
      alignment: Alignment.center,
      children: [
        artwork,
        IconButton(
          tooltip: 'Abspielen',
          onPressed: onPlayTap,
          style: IconButton.styleFrom(
            backgroundColor: colors.overlayPlayButtonBackground,
            foregroundColor: colors.overlayPlayButtonForeground,
          ),
          icon: const Icon(Icons.play_arrow, size: 18),
        ),
      ],
    );
  }
}
