import 'package:flutter/material.dart';
import 'settings_screen.dart';

import '../../app/theme/app_theme.dart';
import '../core/core_models.dart';
import 'settings_info_view.dart';
import 'settings_log_view.dart';

class SettingsScreenMobile extends StatelessWidget {
  static Widget fromPresentation(SettingsPresentation presentation) =>
      SettingsScreenMobile(
        accentColorContent: presentation.accentColorContent,
        cacheContent: presentation.cacheContent,
        musicAssistantUrl: presentation.musicAssistantUrl,
        onLogout: presentation.onLogout,
        themePreference: presentation.themePreference,
        logLevel: presentation.logLevel,
        onThemeChanged: presentation.onThemeChanged,
        onLogLevelChanged: presentation.onLogLevelChanged,
        shouldShowMultiDeviceButton: presentation.shouldShowMultiDeviceButton,
        onMultiDeviceButtonVisibilityChanged:
            presentation.onMultiDeviceButtonVisibilityChanged,
      );

  const SettingsScreenMobile({
    super.key,
    required this.cacheContent,
    required this.accentColorContent,
    required this.musicAssistantUrl,
    required this.onLogout,
    required this.themePreference,
    required this.logLevel,
    required this.onThemeChanged,
    required this.onLogLevelChanged,
    required this.shouldShowMultiDeviceButton,
    required this.onMultiDeviceButtonVisibilityChanged,
  });

  final Widget cacheContent;
  final Widget accentColorContent;
  final String musicAssistantUrl;
  final VoidCallback? onLogout;
  final ThemePreference themePreference;
  final LogLevelPreference logLevel;
  final ValueChanged<ThemePreference> onThemeChanged;
  final ValueChanged<LogLevelPreference> onLogLevelChanged;
  final bool shouldShowMultiDeviceButton;
  final ValueChanged<bool> onMultiDeviceButtonVisibilityChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: colors.bgPrimary,
        appBar: AppBar(
          title: const Text('Einstellungen'),
          backgroundColor: colors.bgPrimary,
          surfaceTintColor: Colors.transparent,
          bottom: const TabBar(
            tabs: <Widget>[
              Tab(text: 'Allgemein'),
              Tab(text: 'Log'),
              Tab(text: 'Info'),
            ],
          ),
        ),
        body: TabBarView(
          children: <Widget>[
            ListView(
              padding: const EdgeInsets.all(20),
              children: <Widget>[
                Text('Server', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: musicAssistantUrl,
                  readOnly: true,
                  decoration: const InputDecoration(
                    labelText: 'Music Assistant URL',
                    prefixIcon: Icon(Icons.dns_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Die URL wird mit der Anmeldung gespeichert.',
                  style: TextStyle(color: colors.textSecondary),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: onLogout,
                    icon: const Icon(Icons.logout_outlined, size: 18),
                    label: const Text('Abmelden'),
                  ),
                ),
                const SizedBox(height: 32),
                Text('Theme', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                SegmentedButton<ThemePreference>(
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    backgroundColor: WidgetStateProperty.resolveWith<Color?>(
                      (Set<WidgetState> states) =>
                          states.contains(WidgetState.selected)
                          ? colors.selection
                          : colors.bgSecondary,
                    ),
                    foregroundColor: WidgetStateProperty.resolveWith<Color?>(
                      (states) => states.contains(WidgetState.selected)
                          ? colors.onSelection
                          : colors.textPrimary,
                    ),
                  ),
                  segments: const <ButtonSegment<ThemePreference>>[
                    ButtonSegment<ThemePreference>(
                      value: ThemePreference.light,
                      icon: Icon(Icons.light_mode_outlined),
                      label: Text('Hell'),
                    ),
                    ButtonSegment<ThemePreference>(
                      value: ThemePreference.dark,
                      icon: Icon(Icons.dark_mode_outlined),
                      label: Text('Dunkel'),
                    ),
                    ButtonSegment<ThemePreference>(
                      value: ThemePreference.system,
                      icon: Icon(Icons.brightness_auto_outlined),
                      label: Text('Auto'),
                    ),
                  ],
                  selected: <ThemePreference>{themePreference},
                  onSelectionChanged: (Set<ThemePreference> selection) =>
                      onThemeChanged(selection.first),
                ),
                const SizedBox(height: 24),
                accentColorContent,
                const SizedBox(height: 24),
                MergeSemantics(
                  child: ListTile(
                    key: const Key('settings-multi-device-button'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mehrgeräte-Button anzeigen'),
                    onTap: () => onMultiDeviceButtonVisibilityChanged(
                      !shouldShowMultiDeviceButton,
                    ),
                    trailing: Transform.scale(
                      scale: .7,
                      alignment: Alignment.centerRight,
                      child: Switch(
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        value: shouldShowMultiDeviceButton,
                        onChanged: onMultiDeviceButtonVisibilityChanged,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                Text('Cache', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                cacheContent,
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Protokollierung',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  SettingsLogLevelField(
                    logLevel: logLevel,
                    onChanged: onLogLevelChanged,
                  ),
                  const SizedBox(height: 32),
                  Text(
                    'Logausgabe',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  const Expanded(child: SettingsLogOutput()),
                ],
              ),
            ),
            const SettingsInfoView(),
          ],
        ),
      ),
    );
  }
}
