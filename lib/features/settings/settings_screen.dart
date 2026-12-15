import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/session/app_session_controller.dart';
import '../../app/shell/session_shell.dart' show PlaybackDevicePicker;
import '../core/core_bridge.dart';
import '../core/core_models.dart';
import 'accent_color_settings.dart';

typedef SettingsPresentation = ({
  Widget accentColorContent,
  Widget cacheContent,
  bool isPageLoading,
  String musicAssistantUrl,
  VoidCallback? onLogout,
  ThemePreference themePreference,
  LogLevelPreference logLevel,
  ValueChanged<ThemePreference> onThemeChanged,
  ValueChanged<LogLevelPreference> onLogLevelChanged,
  Widget Function(InputDecoration decoration) buildPlaybackDevicesField,
});

typedef SettingsPresentationBuilder = Widget Function(SettingsPresentation);

// Keep the dropdown open while multiple devices are being selected.
class _PlaybackDevicesField extends StatefulWidget {
  const _PlaybackDevicesField({
    required this.decoration,
    required this.bridge,
    required this.selectedIds,
    required this.onSave,
  });

  final InputDecoration decoration;
  final MashinCoreBridgeApi bridge;
  final List<String> selectedIds;
  final ValueChanged<List<String>> onSave;

  @override
  State<_PlaybackDevicesField> createState() => _PlaybackDevicesFieldState();
}

class _PlaybackDevicesFieldState extends State<_PlaybackDevicesField> {
  final _menu = MenuController();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => MenuAnchor(
      controller: _menu,
      useRootOverlay: true,
      crossAxisUnconstrained: false,
      style: MenuStyle(
        alignment: AlignmentDirectional.bottomStart,
        backgroundColor: WidgetStatePropertyAll(Theme.of(context).canvasColor),
        elevation: const WidgetStatePropertyAll(8),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: 8),
        ),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(2)),
          ),
        ),
      ),
      menuChildren: [
        SizedBox(
          width: constraints.maxWidth,
          height: math.min(360, MediaQuery.sizeOf(context).height * .55),
          child: PrimaryScrollController.none(
            child: PlaybackDevicePicker(
              bridge: widget.bridge,
              selectedIds: widget.selectedIds,
              onSaveRoster: (roster) {
                _menu.close();
                widget.onSave(roster);
              },
            ),
          ),
        ),
      ],
      builder: (context, controller, _) => Semantics(
        expanded: controller.isOpen,
        child: InkWell(
          key: const Key('settings-playback-devices'),
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: InputDecorator(
            decoration: widget.decoration,
            isFocused: controller.isOpen,
            child: Row(
              children: [
                Expanded(
                  child: Text('${widget.selectedIds.length} ausgewählt'),
                ),
                Icon(Icons.arrow_drop_down, color: Theme.of(context).hintColor),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.session,
    required this.buildPresentation,
  });

  final AppSessionController session;
  final SettingsPresentationBuilder buildPresentation;

  @override
  Widget build(BuildContext context) => SettingsEditor(
    buildPresentation: buildPresentation,
    coreBridge: session.coreBridge,
    musicAssistantUrl: session.baseUrl,
    settings: SessionSettingsUpdate(
      themePreference: session.themePreference,
      accentColor: session.accentColor,
      logLevel: session.logLevel,
      selectedRemotePlayerIds: session.selectedRemotePlayerIds,
    ),
    onSave: session.saveSessionSettings,
    onLogout: session.logout,
  );
}

class SettingsEditor extends StatefulWidget {
  const SettingsEditor({
    super.key,
    required this.buildPresentation,
    required this.coreBridge,
    required this.musicAssistantUrl,
    required this.settings,
    required this.onSave,
    required this.onLogout,
  });

  final SettingsPresentationBuilder buildPresentation;
  final MashinCoreBridgeApi coreBridge;
  final String musicAssistantUrl;
  final SessionSettingsUpdate settings;
  final Future<void> Function(SessionSettingsUpdate) onSave;
  final Future<void> Function() onLogout;

  @override
  State<SettingsEditor> createState() => _SettingsEditorState();
}

enum _CacheArea { metadata, images }

class _SettingsEditorState extends State<SettingsEditor> {
  late SessionSettingsUpdate _savedSettings;
  late SessionSettingsUpdate _settings;
  Future<void> _pendingSave = Future<void>.value();
  bool _isLoggingOut = false;
  final _cacheContentKey = GlobalKey();
  CacheUsage? _cacheUsage;
  Timer? _cacheRefreshTimer;
  bool _isReadingCacheUsage = false;
  bool _hasCacheReadError = false;
  _CacheArea? _clearingCacheArea;

  // Editor construction and lifecycle.
  @override
  void initState() {
    super.initState();
    _savedSettings = widget.settings;
    _settings = widget.settings;
    unawaited(_refreshCacheUsage());
    _cacheRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final cacheContext = _cacheContentKey.currentContext;
      if (cacheContext != null && TickerMode.valuesOf(cacheContext).enabled) {
        unawaited(_refreshCacheUsage());
      }
    });
  }

  @override
  void dispose() {
    _cacheRefreshTimer?.cancel();
    super.dispose();
  }

  // Ordered settings persistence.
  void _saveSettings(SessionSettingsUpdate update) {
    if (update.themePreference == _settings.themePreference &&
        update.accentColor == _settings.accentColor &&
        update.logLevel == _settings.logLevel &&
        listEquals(
          update.selectedRemotePlayerIds,
          _settings.selectedRemotePlayerIds,
        )) {
      return;
    }
    _settings = update;
    _pendingSave = _pendingSave.then((_) async {
      try {
        await widget.onSave(update);
        _savedSettings = update;
      } catch (_) {
        if (mounted) {
          if (identical(_settings, update)) {
            setState(() => _settings = _savedSettings);
          }
          _showMessage(
            'Einstellungen konnten nicht gespeichert werden. Verbindung und Eingaben pruefen.',
          );
        }
      }
    });
  }

  void _saveTheme(ThemePreference value) {
    setState(() => _saveSettings(_settings.copyWith(themePreference: value)));
  }

  void _saveLogLevel(LogLevelPreference value) {
    setState(() => _saveSettings(_settings.copyWith(logLevel: value)));
  }

  void _savePlaybackDevices(List<String> selectedIds) {
    if (mounted) {
      setState(
        () => _saveSettings(
          _settings.copyWith(selectedRemotePlayerIds: selectedIds),
        ),
      );
    }
  }

  Future<void> _logout() async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);
    try {
      await _pendingSave;
      await widget.onLogout();
    } catch (_) {
      if (mounted) {
        _showMessage('Abmelden fehlgeschlagen. Bitte erneut versuchen.');
      }
    } finally {
      if (mounted) setState(() => _isLoggingOut = false);
    }
  }

  // Cache maintenance uses the native drain and invalidation commands.
  Future<void> _clearCache(_CacheArea area) async {
    if (_isReadingCacheUsage || _clearingCacheArea != null) return;
    setState(() => _clearingCacheArea = area);
    try {
      if (area == _CacheArea.metadata) {
        await widget.coreBridge.clearDatabaseCache();
      } else {
        await widget.coreBridge.clearImageCache();
      }
    } catch (_) {
      if (mounted) _showMessage('Cache konnte nicht geleert werden.');
    } finally {
      if (mounted) {
        setState(() => _clearingCacheArea = null);
        await _refreshCacheUsage();
      }
    }
  }

  // Physical usage can change again immediately while the cache refills.
  Future<void> _refreshCacheUsage() async {
    if (_isReadingCacheUsage || _clearingCacheArea != null) return;
    setState(() => _isReadingCacheUsage = true);
    try {
      final usage = await widget.coreBridge.getCacheUsage();
      if (mounted) {
        setState(() {
          _cacheUsage = usage;
          _hasCacheReadError = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _hasCacheReadError = true);
    } finally {
      if (mounted) setState(() => _isReadingCacheUsage = false);
    }
  }

  void _showMessage(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  // Presentation shares the same settings and persistence across build targets.
  @override
  Widget build(BuildContext context) {
    final accentColorContent = AccentColorSettings(
      preference: _settings.accentColor,
      onChanged: (value) =>
          setState(() => _saveSettings(_settings.copyWith(accentColor: value))),
    );
    return widget.buildPresentation((
      accentColorContent: accentColorContent,
      cacheContent: _buildCacheContent(),
        isPageLoading:
          _isReadingCacheUsage && _cacheUsage == null && !_hasCacheReadError,
      musicAssistantUrl: widget.musicAssistantUrl,
      onLogout: _isLoggingOut ? null : _logout,
      themePreference: _settings.themePreference ?? ThemePreference.system,
      logLevel: _settings.logLevel,
      onThemeChanged: _saveTheme,
      onLogLevelChanged: _saveLogLevel,
      buildPlaybackDevicesField: (decoration) => _PlaybackDevicesField(
        decoration: decoration,
        bridge: widget.coreBridge,
        selectedIds: _settings.selectedRemotePlayerIds,
        onSave: _savePlaybackDevices,
      ),
    ));
  }

  // Cache rows inherit the section spacing and indentation of each layout.
  Widget _buildCacheContent() => Column(
    key: _cacheContentKey,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _buildCacheRow(
        'Metadaten-Cache',
        _CacheArea.metadata,
        _cacheUsage?.metadataBytes,
      ),
      _buildCacheRow('Bild-Cache', _CacheArea.images, _cacheUsage?.imageBytes),
      if (_hasCacheReadError)
        Row(
          children: [
            const Expanded(child: Text('Cache-Größe nicht verfügbar.')),
            IconButton(
              tooltip: 'Cache-Größe erneut laden',
              onPressed: _isReadingCacheUsage ? null : _refreshCacheUsage,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
    ],
  );

  Widget _buildCacheRow(String title, _CacheArea area, int? bytes) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: Text(
      bytes == null
          ? (_hasCacheReadError ? 'Nicht verfügbar' : 'Wird ermittelt...')
          : _formatCacheBytes(bytes),
    ),
    trailing: SizedBox(
      width: 48,
      height: 48,
      child: _clearingCacheArea == area
          ? const Padding(
              padding: EdgeInsets.all(14),
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : IconButton(
              tooltip: '$title leeren',
              onPressed: _isReadingCacheUsage || _clearingCacheArea != null
                  ? null
                  : () => _clearCache(area),
              icon: const Icon(Icons.delete_outline),
            ),
    ),
  );

  // Byte-count presentation.
  String _formatCacheBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    var value = bytes.toDouble();
    const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(1).replaceAll('.', ',')} ${units[unit]}';
  }
}
