import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../core/core_bridge.dart';
import '../../core/core_models.dart';
import '../context_menu/context_menu_controller.dart';
import '../context_menu/context_menu_tv.dart';
import '../detail_provider_selection.dart';
import 'media_image.dart';
import 'media_item_provider_icon.dart';
import 'media_section_tv.dart';
import 'tv_action_button_style.dart';

class CollectionDetailHeaderTv extends StatelessWidget {
  const CollectionDetailHeaderTv({
    super.key,
    required this.item,
    required this.category,
    required this.metadata,
    required this.onPlay,
    required this.onShuffle,
    required this.menuActions,
    this.artwork,
    this.isFavorite = false,
    this.onToggleFavorite,
  });

  final MediaItem item;
  final String category;
  final List<String> metadata;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final List<ContextMenuAction> menuActions;
  final Widget? artwork;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    final textTheme = Theme.of(context).textTheme;
    final source = item.imageUriForSize(512);
    final fallback = ColoredBox(
      color: colors.bgTertiary,
      child: Icon(
        item is Playlist ? Icons.queue_music : Icons.album_outlined,
        size: 64,
        color: colors.textSecondary,
      ),
    );
    final content = Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 24,
        children: [
          SizedBox.square(
            dimension: 180,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child:
                  artwork ??
                  (source == null
                      ? fallback
                      : MediaImage(
                          source: source,
                          fit: BoxFit.cover,
                          fallback: fallback,
                        )),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(category, style: textTheme.labelMedium),
                Row(
                  spacing: 8,
                  children: [
                    Flexible(
                      child: Text(
                        item.name,
                        style: textTheme.headlineLarge,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    MediaItemProviderIcon(
                      item: item,
                      hitTargetSize: const Size.square(16),
                      canChangeProvider: false,
                    ),
                  ],
                ),
                if (metadata.isNotEmpty)
                  Text(
                    metadata.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                TvMediaSection(
                  children: [
                    OutlinedButton.icon(
                      style: tvActionButtonStyle(context),
                      autofocus: onPlay != null,
                      onPressed: onPlay,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Abspielen'),
                    ),
                    OutlinedButton.icon(
                      style: tvActionButtonStyle(context),
                      onPressed: onShuffle,
                      icon: const Icon(Icons.shuffle),
                      label: const Text('Zufällig'),
                    ),
                    if (onToggleFavorite != null)
                      IconButton(
                        style: tvActionButtonStyle(context),
                        tooltip: isFavorite
                            ? 'Favorit entfernen'
                            : 'Als Favorit markieren',
                        onPressed: onToggleFavorite,
                        icon: Icon(
                          isFavorite ? Icons.favorite : Icons.favorite_border,
                        ),
                      ),
                    IconButton(
                      style: tvActionButtonStyle(context),
                      tooltip: 'Weitere Optionen',
                      onPressed: menuActions.isEmpty
                          ? null
                          : () => _showMenu(context),
                      icon: const Icon(Icons.more_vert_outlined),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (source == null) return content;
    return ClipRect(
      child: Stack(
        children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: 18,
                  sigmaY: 18,
                  tileMode: TileMode.clamp,
                ),
                child: MediaImage(
                  source: source,
                  fit: BoxFit.cover,
                  fallback: const SizedBox.expand(),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colors.bgPrimary.withValues(alpha: 0.28),
                    colors.bgPrimary.withValues(alpha: 0.46),
                    colors.bgPrimary,
                  ],
                  stops: const [0, 0.58, 1],
                ),
              ),
            ),
          ),
          content,
        ],
      ),
    );
  }

  Future<void> _showMenu(BuildContext context) async {
    final toggleFavorite = onToggleFavorite;
    final action = await showTvContextMenu(
      context: context,
      title: item.name,
      actions: [
        ...menuActions,
        if (toggleFavorite != null) ...[
          const ContextMenuAction.separator(),
          ContextMenuAction(
            label: isFavorite
                ? 'Aus Favoriten entfernen'
                : 'Zu Favoriten hinzufügen',
            icon: isFavorite ? Icons.favorite : Icons.favorite_border_outlined,
            onSelected: toggleFavorite,
          ),
        ],
      ],
    );
    if (!context.mounted || action == null) return;
    try {
      await action.onSelected();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Aktion konnte nicht ausgeführt werden.'),
          ),
        );
      }
    }
  }
}

List<ContextMenuAction> collectionDetailMenuActionsTv({
  required MashinCoreBridgeApi bridge,
  required MediaItem item,
  required DetailProviderSelection selection,
  required Future<void> Function(ProviderMapping) onSelectProvider,
}) {
  final otherProviders = selection.mappings.where(
    (mapping) =>
        mapping.available &&
        mapping.providerInstance != selection.selectedProvider,
  );
  return [
    if (item is Album)
      ContextMenuAction(
        label: 'Radio starten',
        icon: Icons.radio_outlined,
        isEnabled: item.canPlay,
        onSelected: () => bridge.startRadio([item]),
      ),
    ContextMenuAction(
      label: 'Als Nächstes spielen',
      icon: Icons.keyboard_return,
      iconQuarterTurns: 2,
      isEnabled: item.canPlay,
      onSelected: () => bridge.queuePlayMedia([item], option: QueueOption.next),
    ),
    ContextMenuAction(
      label: 'Als Letztes spielen',
      icon: Icons.last_page,
      isEnabled: item.canPlay,
      onSelected: () => bridge.queuePlayMedia([item], option: QueueOption.add),
    ),
    if (otherProviders.isNotEmpty) ...[
      const ContextMenuAction.separator(),
      for (final mapping in otherProviders)
        ContextMenuAction(
          label: 'Quelle: ${mapping.providerDomain}',
          icon: Icons.swap_horiz,
          onSelected: () => onSelectProvider(mapping),
        ),
    ],
  ];
}

class CollectionDescriptionTv extends StatelessWidget {
  const CollectionDescriptionTv({
    super.key,
    required this.title,
    required this.text,
  });

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    style: tvActionButtonStyle(context),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        backgroundColor: context.mashinColors.bgSecondary,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        scrollable: true,
        content: Text(text),
        actions: [
          TextButton(
            autofocus: true,
            style: tvOverlayButtonStyle(context),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Schließen'),
          ),
        ],
      ),
    ),
    child: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis),
  );
}

class CollectionDetailRetryTv extends StatelessWidget {
  const CollectionDetailRetryTv({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => TvMediaSection(
    title: 'Titel konnten nicht geladen werden',
    children: [
      OutlinedButton(
        style: tvActionButtonStyle(context),
        onPressed: onRetry,
        child: const Text('Erneut versuchen'),
      ),
    ],
  );
}
