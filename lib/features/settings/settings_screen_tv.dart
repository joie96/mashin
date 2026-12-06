import 'package:flutter/material.dart';

import '../core/core_bridge.dart';
import '../core/core_models.dart';
import '../shared/widgets/media_section_tv.dart';

class SettingsScreenTv extends StatefulWidget {
  const SettingsScreenTv({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
    required this.serverUrl,
    required this.onLogout,
    required this.coreBridge,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final String serverUrl;
  final Future<void> Function() onLogout;
  final MashinCoreBridgeApi coreBridge;

  @override
  State<SettingsScreenTv> createState() => _SettingsScreenTvState();
}

enum _SettingsTab { allgemein, log, info }

class _SettingsScreenTvState extends State<SettingsScreenTv> {
  _SettingsTab _tab = _SettingsTab.allgemein;
  bool _isLoggingOut = false;
  bool _hasLogoutFailed = false;
  bool _isUpdatingCache = false;
  CacheUsage? _cacheUsage;
  String? _cacheError;

  @override
  void initState() {
    super.initState();
    _updateCache();
  }

  Future<void> _updateCache({Future<void> Function()? clear}) async {
    if (_isUpdatingCache) return;
    setState(() {
      _isUpdatingCache = true;
      _cacheError = null;
    });
    try {
      if (clear != null) await clear();
      final usage = await widget.coreBridge.getCacheUsage();
      if (mounted) setState(() => _cacheUsage = usage);
    } catch (_) {
      if (mounted) {
        setState(
          () => _cacheError = clear == null
              ? 'Cache-Größe nicht verfügbar.'
              : 'Cache konnte nicht aktualisiert werden.',
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdatingCache = false);
    }
  }

  Future<void> _logout() async {
    setState(() {
      _isLoggingOut = true;
      _hasLogoutFailed = false;
    });
    try {
      await widget.onLogout();
    } catch (_) {
      if (mounted) setState(() => _hasLogoutFailed = true);
    } finally {
      if (mounted) setState(() => _isLoggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) => TvPage(
    title: 'Einstellungen',
    sections: [
      TvMediaSection(
        children: [
          for (final (tab, label, icon) in const [
            (_SettingsTab.allgemein, 'Allgemein', Icons.settings_outlined),
            (_SettingsTab.log, 'Log', Icons.receipt_long_outlined),
            (_SettingsTab.info, 'Info', Icons.info_outline),
          ])
            FilledButton.icon(
              onPressed: () => setState(() => _tab = tab),
              style: tvButtonStyle(context, isSelected: _tab == tab),
              icon: Icon(icon),
              label: Text(label),
            ),
        ],
      ),
      ...switch (_tab) {
        _SettingsTab.allgemein => [
          TvMediaSection(
            title: 'Verbindung',
            children: [
              FilledButton.icon(
                onPressed: _isLoggingOut ? null : _logout,
                style: tvButtonStyle(context),
                icon: const Icon(Icons.logout_outlined),
                label: Text(_isLoggingOut ? 'Abmeldung...' : 'Abmelden'),
              ),
            ],
          ),
          if (widget.serverUrl.isNotEmpty) Text(widget.serverUrl),
          if (_hasLogoutFailed) const Text('Abmeldung fehlgeschlagen.'),
          TvMediaSection(
            title: 'Darstellung',
            children: [
              for (final (mode, label, icon) in const [
                (ThemeMode.light, 'Hell', Icons.light_mode_outlined),
                (ThemeMode.dark, 'Dunkel', Icons.dark_mode_outlined),
                (ThemeMode.system, 'Auto', Icons.brightness_auto_outlined),
              ])
                FilledButton.icon(
                  onPressed: () => widget.onThemeChanged(mode),
                  style: tvButtonStyle(
                    context,
                    isSelected: widget.themeMode == mode,
                  ),
                  icon: Icon(icon),
                  label: Text(label),
                ),
            ],
          ),
          TvMediaSection(
            title: 'Cache',
            children: [
              for (final (label, bytes, clear) in [
                (
                  'Metadaten-Cache',
                  _cacheUsage?.metadataBytes,
                  widget.coreBridge.clearDatabaseCache,
                ),
                (
                  'Bild-Cache',
                  _cacheUsage?.imageBytes,
                  widget.coreBridge.clearImageCache,
                ),
              ])
                OutlinedButton.icon(
                  onPressed: _isUpdatingCache || bytes == null
                      ? null
                      : () => _updateCache(clear: clear),
                  style: tvButtonStyle(context),
                  icon: const Icon(Icons.delete_outline),
                  label: Text('$label leeren (${_cacheSize(bytes)})'),
                ),
              IconButton(
                tooltip: 'Cache-Größe aktualisieren',
                onPressed: _isUpdatingCache ? null : () => _updateCache(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (_cacheError case final error?) Text(error),
        ],
        _SettingsTab.log => const [
          TvMediaSection(
            title: 'Protokollierung',
            emptyText: 'Keine Server-Protokollierung verfügbar',
            children: [],
          ),
          TvMediaSection(
            title: 'Logausgabe',
            emptyText: 'Keine Einträge',
            children: [],
          ),
        ],
        _SettingsTab.info => const [
          TvMediaSection(
            title: 'Mashin TV',
            emptyText: 'Android TV',
            children: [],
          ),
        ],
      },
    ],
  );

  String _cacheSize(int? bytes) {
    if (bytes == null)
      return _isUpdatingCache ? 'Wird ermittelt…' : 'Unbekannt';
    if (bytes < 1024) return '$bytes B';
    final isMebibytes = bytes >= 1024 * 1024;
    final value = bytes / (isMebibytes ? 1024 * 1024 : 1024);
    return '${value.toStringAsFixed(1).replaceAll('.', ',')} ${isMebibytes ? 'MiB' : 'KiB'}';
  }
}
