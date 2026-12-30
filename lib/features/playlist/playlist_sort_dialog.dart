import 'package:flutter/material.dart';

import '../core/core_models.dart';
import 'playlist_detail_controller.dart';

Future<void> showPlaylistSortDialog({
  required BuildContext context,
  required PlaylistDetailController controller,
  required bool isDesktop,
}) => showDialog<void>(
  context: context,
  builder: (_) => _PlaylistSortDialog(
    sortPlaylist: controller.sortPlaylist,
    isDesktop: isDesktop,
  ),
);

const _labels = <PlaylistSortField, String>{
  PlaylistSortField.title: 'Titel',
  PlaylistSortField.artist: 'Künstler:in',
  PlaylistSortField.album: 'Album',
  PlaylistSortField.year: 'Jahr',
  PlaylistSortField.duration: 'Dauer',
  PlaylistSortField.random: 'Zufall',
};

class _PlaylistSortDialog extends StatefulWidget {
  const _PlaylistSortDialog({
    required this.sortPlaylist,
    required this.isDesktop,
  });

  final Future<void> Function(PlaylistSort) sortPlaylist;
  final bool isDesktop;

  @override
  State<_PlaylistSortDialog> createState() => _PlaylistSortDialogState();
}

class _PlaylistSortDialogState extends State<_PlaylistSortDialog> {
  PlaylistSortField _field = PlaylistSortField.title;
  bool _isDescending = false;
  bool _isSaving = false;
  bool _hasError = false;

  // Keep the dialog open until the client has read back the server's order.
  Future<void> _submit() async {
    setState(() => _isSaving = true);
    try {
      await widget.sortPlaylist(
        PlaylistSort(field: _field, isDescending: _isDescending),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _hasError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        scrollable: true,
        insetPadding: widget.isDesktop
            ? const EdgeInsets.symmetric(horizontal: 40, vertical: 24)
            : const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(widget.isDesktop ? 20 : 28),
        ),
        title: const Text('Inhalt sortieren'),
        content: SizedBox(
          width: widget.isDesktop ? 400 : 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Icon(Icons.info_outline, size: 20, color: colors.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Ändert die Reihenfolge dieser Wiedergabeliste dauerhaft. '
                          'Das lässt sich nicht rückgängig machen.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (widget.isDesktop)
                _buildDesktopOptions()
              else ...[
                for (final (index, field) in PlaylistSortField.values.indexed)
                  _buildMobileOption(field, index, colors),
              ],
              if (_isSaving) ...[
                const SizedBox(height: 16),
                const LinearProgressIndicator(semanticsLabel: 'Wird sortiert'),
              ],
              if (_hasError) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Sortierung nicht abgeschlossen. Die Reihenfolge kann sich bereits geändert haben.',
                    style: TextStyle(color: colors.error),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
            child: Text(_hasError ? 'Schließen' : 'Abbrechen'),
          ),
          if (!_hasError)
            if (widget.isDesktop)
              FilledButton(
                onPressed: _isSaving ? null : _submit,
                child: const Text('Sortieren'),
              )
            else
              TextButton(
                onPressed: _isSaving ? null : _submit,
                child: const Text('Sortieren'),
              ),
        ],
      ),
    );
  }

  // Mobile groups large touch targets and repeats a tap to reverse direction.
  Widget _buildMobileOption(
    PlaylistSortField field,
    int index,
    ColorScheme colors,
  ) {
    final isSelected = _field == field;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(index == 0 ? 24 : 4),
        bottom: Radius.circular(index == _labels.length - 1 ? 24 : 4),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: isSelected
            ? colors.primaryContainer
            : colors.surfaceContainerLow,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          selected: isSelected,
          child: ListTile(
            enabled: !_isSaving && !_hasError,
            title: Text(_labels[field]!),
            textColor: isSelected
                ? colors.onPrimaryContainer
                : colors.onSurface,
            trailing: isSelected && field != PlaylistSortField.random
                ? CircleAvatar(
                    radius: 17,
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    child: Icon(
                      _isDescending ? Icons.arrow_downward : Icons.arrow_upward,
                      size: 20,
                      semanticLabel: _isDescending
                          ? 'Absteigend'
                          : 'Aufsteigend',
                    ),
                  )
                : null,
            onTap: () => setState(() {
              _isDescending =
                  isSelected &&
                  field != PlaylistSortField.random &&
                  !_isDescending;
              _field = field;
            }),
          ),
        ),
      ),
    );
  }

  // Desktop keeps the field and direction independently editable.
  Widget _buildDesktopOptions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DropdownButtonFormField<PlaylistSortField>(
        initialValue: _field,
        decoration: const InputDecoration(
          labelText: 'Sortieren nach',
          border: OutlineInputBorder(),
        ),
        items: [
          for (final entry in _labels.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: _isSaving || _hasError
            ? null
            : (field) => setState(() {
                _field = field!;
                _isDescending = false;
              }),
      ),
      if (_field != PlaylistSortField.random) ...[
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('Aufsteigend'),
              icon: Icon(Icons.arrow_upward),
            ),
            ButtonSegment(
              value: true,
              label: Text('Absteigend'),
              icon: Icon(Icons.arrow_downward),
            ),
          ],
          selected: {_isDescending},
          onSelectionChanged: _isSaving || _hasError
              ? null
              : (selected) => setState(() => _isDescending = selected.single),
        ),
      ],
    ],
  );
}
