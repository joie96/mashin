import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import 'app_update_installer.dart';
import 'app_update_service.dart';

/// Checks after startup with bounded retries, without delaying navigation.
class AppUpdateHost extends StatefulWidget {
  const AppUpdateHost({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.isReady = true,
    this.service,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final bool isReady;
  final AppUpdateService? service;

  @override
  State<AppUpdateHost> createState() => _AppUpdateHostState();
}

class _AppUpdateHostState extends State<AppUpdateHost> {
  late final _service = widget.service ?? AppUpdateService();
  AppUpdate? _pendingUpdate;
  Timer? _checkRetryTimer;
  Timer? _dialogRetryTimer;
  int _checkAttempts = 0;
  bool _isChecking = false;
  bool _hasCompletedCheck = false;
  bool _hasScheduledDialog = false;

  // Startup and request lifetime.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkWhenReady());
  }

  @override
  void didUpdateWidget(covariant AppUpdateHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkWhenReady();
    _showWhenReady();
  }

  @override
  void dispose() {
    _checkRetryTimer?.cancel();
    _dialogRetryTimer?.cancel();
    _service.cancelDownload();
    super.dispose();
  }

  // Session restoration initializes the Android service and its native context.
  void _checkWhenReady() {
    if (!mounted ||
        !widget.isReady ||
        _isChecking ||
        _hasCompletedCheck ||
        _checkRetryTimer != null ||
        _checkAttempts >= 3) {
      return;
    }
    _isChecking = true;
    _checkAttempts++;
    unawaited(_checkForUpdate());
  }

  Future<void> _checkForUpdate() async {
    try {
      final update = await _service.checkForUpdate();
      if (!mounted) return;
      _pendingUpdate = update;
      _hasCompletedCheck = true;
      _showWhenReady();
    } catch (error) {
      debugPrint('Update check failed (attempt $_checkAttempts/3): $error');
      if (mounted && _checkAttempts < 3) {
        _checkRetryTimer = Timer(
          Duration(seconds: _checkAttempts == 1 ? 2 : 5),
          () {
            _checkRetryTimer = null;
            _checkWhenReady();
          },
        );
      }
    } finally {
      _isChecking = false;
    }
  }

  // Pageless dialogs must wait until the router has replaced its loading page.
  void _showWhenReady() {
    final update = _pendingUpdate;
    if (!mounted ||
        !widget.isReady ||
        update == null ||
        _hasScheduledDialog ||
        _dialogRetryTimer != null) {
      return;
    }
    _hasScheduledDialog = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _hasScheduledDialog = false;
      if (!mounted) return;
      if (!widget.isReady) return;
      final context = widget.navigatorKey.currentState?.overlay?.context;
      if (context == null || !context.mounted) {
        _dialogRetryTimer = Timer(const Duration(milliseconds: 250), () {
          _dialogRetryTimer = null;
          _showWhenReady();
        });
        return;
      }
      unawaited(
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => AppUpdateDialog(update: update, service: _service),
        ),
      );
      _pendingUpdate = null;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.update,
    required this.service,
    this.install = AppUpdateInstaller.install,
    this.isTv = false,
  });

  final AppUpdate update;
  final AppUpdateService service;
  final Future<void> Function(File file) install;
  final bool isTv;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  final _notesScrollController = ScrollController();
  final _cancelFocus = FocusNode();
  bool _areNotesFocused = false;
  bool _isDownloading = false;
  bool _isInstalling = false;
  double _progress = 0;
  String? _error;
  File? _installerFile;

  // Dialog lifetime and update commands.
  @override
  void dispose() {
    widget.service.cancelDownload();
    _notesScrollController.dispose();
    _cancelFocus.dispose();
    super.dispose();
  }

  Future<void> _startUpdate() async {
    if (widget.isTv && _installerFile == null) _cancelFocus.requestFocus();
    setState(() {
      _isDownloading = _installerFile == null;
      _isInstalling = _installerFile != null;
      _error = null;
      _progress = 0;
    });
    try {
      _installerFile ??= await widget.service.download(
        widget.update,
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _isInstalling = true;
      });
      await widget.install(_installerFile!);
      if (mounted) Navigator.of(context).pop();
    } on UpdateCancelled {
      return;
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _isInstalling = false;
        _error = switch (error) {
          PlatformException(:final message) =>
            message ?? 'Installation fehlgeschlagen.',
          _ => 'Update fehlgeschlagen. Bitte erneut versuchen.\n$error',
        };
      });
    }
  }

  Future<void> _openLink(String? href) async {
    final uri = Uri.tryParse(href ?? '');
    if (uri == null || uri.scheme != 'https') return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (error) {
      debugPrint('Release link failed: $error');
    }
    if (mounted) {
      setState(() => _error = 'Der Release-Link konnte nicht geöffnet werden.');
    }
  }

  // Release notes and download state.
  KeyEventResult _scrollNotes(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_notesScrollController.hasClients) {
      return KeyEventResult.ignored;
    }
    final position = _notesScrollController.position;
    final step = position.viewportDimension / 2;
    final offset = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => position.pixels - step,
      LogicalKeyboardKey.arrowDown => position.pixels + step,
      _ => position.pixels,
    }.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
    if (offset == position.pixels) return KeyEventResult.ignored;
    _notesScrollController.jumpTo(offset);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = _isDownloading || _isInstalling;
    final hasUpdatePackage = widget.update.package != null;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette =
        theme.extension<MashinColors>() ??
        (theme.brightness == Brightness.dark
            ? const MashinColors.dark()
            : const MashinColors.light());
    final viewport = MediaQuery.sizeOf(context);
    final isDesktop = viewport.width >= 720;
    final padding = viewport.height < 480 ? 12.0 : (isDesktop ? 28.0 : 20.0);
    final markdownTheme = theme.copyWith(
      colorScheme: colors.copyWith(primary: palette.textPrimary),
    );
    const changelogPrefix = '**Full Changelog**: ';
    final changelogLine = widget.update.notes
        .split('\n')
        .where((line) => line.startsWith(changelogPrefix))
        .firstOrNull;
    final changelogUrl = changelogLine == null
        ? 'https://github.com/joie96/mashin/releases/tag/v${widget.update.version}'
        : changelogLine.substring(changelogPrefix.length).trim();
    final notes = Scrollbar(
      controller: _notesScrollController,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: _notesScrollController,
        padding: EdgeInsets.all(padding),
        child: Theme(
          data: markdownTheme,
          child: MarkdownBody(
            data: widget.update.notes.isEmpty
                ? 'Keine Release-Notizen vorhanden.'
                : widget.update.notes,
            styleSheet: MarkdownStyleSheet.fromTheme(markdownTheme),
            selectable: !widget.isTv,
            onTapLink: (_, href, _) => unawaited(_openLink(href)),
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !_isInstalling,
      child: Dialog(
        backgroundColor: palette.bgSecondary,
        surfaceTintColor: Colors.transparent,
        insetPadding: EdgeInsets.symmetric(
          horizontal: isDesktop ? 40 : 16,
          vertical: 24,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        child: SizedBox(
          width: 880,
          height: (viewport.height * 0.84).clamp(0, 760).toDouble(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.all(padding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Update ${widget.update.version} verfügbar',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: palette.textPrimary,
                        fontSize: isDesktop ? 24 : 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Build ${widget.update.build}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: palette.border),
              Expanded(
                child: widget.isTv
                    ? Focus(
                        debugLabel: 'Release notes',
                        onFocusChange: (hasFocus) =>
                            setState(() => _areNotesFocused = hasFocus),
                        onKeyEvent: _scrollNotes,
                        child: DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            border: _areNotesFocused
                                ? Border.all(
                                    color: palette.textPrimary,
                                    width: 2,
                                  )
                                : null,
                          ),
                          child: notes,
                        ),
                      )
                    : notes,
              ),
              Divider(height: 1, color: palette.border),
              Padding(
                padding: EdgeInsets.all(padding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: widget.isTv
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => unawaited(_openLink(changelogUrl)),
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('See full changelog'),
                        style: widget.isTv
                            ? tvButtonStyle(context)
                            : TextButton.styleFrom(
                                foregroundColor: palette.textSecondary,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                      ),
                    ),
                    if (!hasUpdatePackage) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Für dieses Gerät ist kein automatischer Download verfügbar.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                    if (isBusy) ...[
                      const SizedBox(height: 12),
                      Text(
                        _isInstalling
                            ? 'Installation wird geöffnet ...'
                            : 'Download: ${(_progress * 100).floor()} %',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: palette.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      LinearProgressIndicator(
                        value: _isInstalling ? null : _progress,
                        minHeight: 6,
                        color: palette.textPrimary,
                        backgroundColor: palette.selection,
                        borderRadius: BorderRadius.circular(3),
                        stopIndicatorColor: Colors.transparent,
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 72),
                        child: SingleChildScrollView(
                          child: Text(
                            _error!,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      overflowAlignment: OverflowBarAlignment.end,
                      spacing: 12,
                      overflowSpacing: 8,
                      children: [
                        TextButton(
                          autofocus: widget.isTv,
                          focusNode: _cancelFocus,
                          onPressed: _isInstalling
                              ? null
                              : () {
                                  widget.service.cancelDownload();
                                  Navigator.of(context).pop();
                                },
                          style: widget.isTv
                              ? tvButtonStyle(context)
                              : TextButton.styleFrom(
                                  foregroundColor: palette.textSecondary,
                                ),
                          child: const Text('Abbrechen'),
                        ),
                        FilledButton(
                          onPressed: isBusy || !hasUpdatePackage
                              ? null
                              : _startUpdate,
                          style: widget.isTv && hasUpdatePackage
                              ? tvButtonStyle(context, isSelected: true)
                              : FilledButton.styleFrom(
                                  backgroundColor: colors.primary,
                                  foregroundColor: colors.onPrimary,
                                ),
                          child: const Text('Update'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
