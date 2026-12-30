import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../core/core_models.dart';
import 'playlist_detail_controller.dart';

enum PlaylistSortDialogLayout { mobile, desktop, tv }

Future<void> showPlaylistSortDialog({
  required BuildContext context,
  required PlaylistDetailController controller,
  required PlaylistSortDialogLayout layout,
}) => showDialog<void>(
  context: context,
  barrierDismissible: layout != PlaylistSortDialogLayout.tv,
  builder: (_) => _PlaylistSortDialog(
    sortPlaylist: controller.sortPlaylist,
    layout: layout,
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
  const _PlaylistSortDialog({required this.sortPlaylist, required this.layout});

  final Future<void> Function(PlaylistSort) sortPlaylist;
  final PlaylistSortDialogLayout layout;

  @override
  State<_PlaylistSortDialog> createState() => _PlaylistSortDialogState();
}

class _PlaylistSortDialogState extends State<_PlaylistSortDialog> {
  PlaylistSortField _field = PlaylistSortField.title;
  bool _isDescending = false;
  bool _isSaving = false;
  bool _hasError = false;

  bool get _canEditOptions => !_isSaving && !_hasError;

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
    final isMobile = widget.layout == PlaylistSortDialogLayout.mobile;
    final isTv = widget.layout == PlaylistSortDialogLayout.tv;
    return PopScope(
      canPop: !_isSaving,
      child: AlertDialog(
        scrollable: true,
        insetPadding: isMobile
            ? const EdgeInsets.symmetric(horizontal: 28, vertical: 20)
            : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        backgroundColor: isTv ? context.mashinColors.bgSecondary : null,
        surfaceTintColor: isTv ? Colors.transparent : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(isTv ? 8 : (isMobile ? 28 : 20)),
        ),
        title: const Text('Inhalt sortieren'),
        content: SizedBox(
          width: switch (widget.layout) {
            PlaylistSortDialogLayout.mobile => 320,
            PlaylistSortDialogLayout.desktop => 400,
            PlaylistSortDialogLayout.tv => 540,
          },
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
              if (isTv)
                _buildTvOptions()
              else if (!isMobile)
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
        actions: isTv
            ? _buildTvActions()
            : [
                TextButton(
                  onPressed: _isSaving
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(_hasError ? 'Schließen' : 'Abbrechen'),
                ),
                if (!_hasError)
                  if (!isMobile)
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
            enabled: _canEditOptions,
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
        onChanged: !_canEditOptions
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
          onSelectionChanged: !_canEditOptions
              ? null
              : (selected) => setState(() => _isDescending = selected.single),
        ),
      ],
    ],
  );

  // Remote focus moves through two rows of fields, then direction and actions.
  Widget _buildTvOptions() {
    final fields = PlaylistSortField.values;
    Widget buildField(PlaylistSortField field) => Expanded(
      child: Semantics(
        selected: field == _field,
        child: OutlinedButton(
          autofocus: field == PlaylistSortField.title,
          style: tvOverlayButtonStyle(context, isSelected: field == _field),
          onPressed: !_canEditOptions
              ? null
              : () => setState(() {
                  _field = field;
                  if (field == PlaylistSortField.random) _isDescending = false;
                }),
          child: Text(_labels[field]!),
        ),
      ),
    );
    Widget buildDirection(bool isDescending) => Expanded(
      child: Semantics(
        selected:
            _field != PlaylistSortField.random && _isDescending == isDescending,
        child: OutlinedButton.icon(
          style: tvOverlayButtonStyle(
            context,
            isSelected:
                _field != PlaylistSortField.random &&
                _isDescending == isDescending,
          ),
          onPressed: !_canEditOptions || _field == PlaylistSortField.random
              ? null
              : () => setState(() => _isDescending = isDescending),
          icon: Icon(isDescending ? Icons.arrow_downward : Icons.arrow_upward),
          label: Text(isDescending ? 'Absteigend' : 'Aufsteigend'),
        ),
      ),
    );
    return Column(
      spacing: 8,
      children: [
        for (var start = 0; start < fields.length; start += 3)
          Row(
            spacing: 8,
            children: fields.skip(start).take(3).map(buildField).toList(),
          ),
        const Divider(),
        Row(
          spacing: 8,
          children: [buildDirection(false), buildDirection(true)],
        ),
      ],
    );
  }

  List<Widget> _buildTvActions() => [
    OutlinedButton.icon(
      key: ValueKey(_hasError),
      autofocus: _hasError,
      style: tvActionButtonStyle(context),
      onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
      icon: const Icon(Icons.close),
      label: Text(_hasError ? 'Schließen' : 'Abbrechen'),
    ),
    if (!_hasError)
      OutlinedButton.icon(
        style: tvActionButtonStyle(context),
        onPressed: _isSaving ? null : _submit,
        icon: const Icon(Icons.sort),
        label: const Text('Sortieren'),
      ),
  ];
}
