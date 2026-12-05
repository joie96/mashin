import 'package:flutter/material.dart';

import 'app/theme/app_theme.dart';

void main() => runApp(const MashinTvApp());

class MashinTvApp extends StatelessWidget {
  const MashinTvApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Mashin TV',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark(),
    home: const _TvHome(),
  );
}

enum _TvSection {
  library('Bibliothek', Icons.library_music_outlined, 'Keine Musik verbunden'),
  player('Wiedergabe', Icons.play_circle_outline, 'Kein Titel aktiv');

  const _TvSection(this.label, this.icon, this.emptyState);

  final String label;
  final IconData icon;
  final String emptyState;
}

class _TvHome extends StatefulWidget {
  const _TvHome();

  @override
  State<_TvHome> createState() => _TvHomeState();
}

class _TvHomeState extends State<_TvHome> {
  _TvSection _section = _TvSection.library;

  @override
  Widget build(BuildContext context) {
    final colors = context.mashinColors;
    return Scaffold(
      body: SafeArea(
        minimum: const EdgeInsets.all(32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Mashin TV',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 24),
            FocusTraversalGroup(
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final section in _TvSection.values)
                    OutlinedButton.icon(
                      autofocus: section == _TvSection.library,
                      onPressed: () => setState(() => _section = section),
                      style:
                          OutlinedButton.styleFrom(
                            minimumSize: const Size(160, 52),
                            foregroundColor: colors.textPrimary,
                            backgroundColor: _section == section
                                ? colors.bgTertiary
                                : colors.bgSecondary,
                          ).copyWith(
                            side: WidgetStateProperty.resolveWith(
                              (states) => BorderSide(
                                color: states.contains(WidgetState.focused)
                                    ? colors.accent
                                    : colors.border,
                                width: 2,
                              ),
                            ),
                          ),
                      icon: Icon(section.icon),
                      label: Text(section.label),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_section.icon, size: 64, color: colors.accent),
                    const SizedBox(height: 12),
                    Text(_section.emptyState, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
