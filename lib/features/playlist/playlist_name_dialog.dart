import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/app_theme.dart';
import '../core/core_models.dart';
import '../shared/widgets/tv_action_button_style.dart';

Future<String?> showPlaylistNameDialog({
  required BuildContext context,
  Playlist? playlist,
  bool usesTvNavigation = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) => _PlaylistNameDialog(
      initialName: playlist?.name ?? '',
      isUpdate: playlist != null,
      usesTvNavigation: usesTvNavigation,
    ),
  );
}

Future<bool> showDeletePlaylistDialog({
  required BuildContext context,
  required String playlistName,
  bool usesTvNavigation = false,
}) async {
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('Wiedergabeliste löschen'),
      backgroundColor: usesTvNavigation
          ? dialogContext.mashinColors.bgSecondary
          : null,
      surfaceTintColor: usesTvNavigation ? Colors.transparent : null,
      content: Text('Möchtest du „$playlistName“ wirklich löschen?'),
      actions: <Widget>[
        if (usesTvNavigation) ...[
          OutlinedButton.icon(
            autofocus: true,
            style: tvActionButtonStyle(dialogContext),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            icon: const Icon(Icons.close),
            label: const Text('Abbrechen'),
          ),
          OutlinedButton.icon(
            style: tvActionButtonStyle(dialogContext),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Löschen'),
          ),
        ] else ...[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ],
    ),
  );
  return confirmed ?? false;
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.initialName,
    required this.isUpdate,
    required this.usesTvNavigation,
  });

  final String initialName;
  final bool isUpdate;
  final bool usesTvNavigation;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.initialName,
  );
  final _nameFocus = FocusNode();
  final _cancelFocus = FocusNode();
  final _submitFocus = FocusNode();

  bool get _hasName => _nameController.text.trim().isNotEmpty;

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    _cancelFocus.dispose();
    _submitFocus.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      return;
    }
    Navigator.of(context).pop(name);
  }

  KeyEventResult _moveTvFocus(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
        _nameFocus.hasFocus) {
      _cancelFocus.requestFocus();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
        (_cancelFocus.hasFocus || _submitFocus.hasFocus)) {
      _nameFocus.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tvStyle = widget.usesTvNavigation ? tvActionButtonStyle(context) : null;
    final String title = widget.isUpdate
        ? 'Wiedergabeliste umbenennen'
        : 'Wiedergabeliste erstellen';

    final submitLabel = widget.isUpdate ? 'Umbenennen' : 'Erstellen';
    final dialog = AlertDialog(
      title: Text(title),
      backgroundColor: widget.usesTvNavigation
          ? context.mashinColors.bgSecondary
          : null,
      surfaceTintColor: widget.usesTvNavigation ? Colors.transparent : null,
      content: SizedBox(
        width: 352,
        child: TextField(
          controller: _nameController,
          focusNode: _nameFocus,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'Name eingeben',
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: <Widget>[
        if (widget.usesTvNavigation) ...[
          OutlinedButton.icon(
            focusNode: _cancelFocus,
            style: tvStyle,
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close),
            label: const Text('Abbrechen'),
          ),
          OutlinedButton.icon(
            focusNode: _submitFocus,
            style: tvStyle,
            onPressed: _hasName ? _submit : null,
            icon: Icon(widget.isUpdate ? Icons.edit_outlined : Icons.add),
            label: Text(submitLabel),
          ),
        ] else ...[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: _hasName ? _submit : null,
            style: FilledButton.styleFrom(backgroundColor: colors.primary),
            child: Text(submitLabel),
          ),
        ],
      ],
    );
    return widget.usesTvNavigation
        ? Focus(canRequestFocus: false, onKeyEvent: _moveTvFocus, child: dialog)
        : dialog;
  }
}
