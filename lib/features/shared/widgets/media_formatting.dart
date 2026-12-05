import 'package:flutter/material.dart';

import '../../core/core_models.dart';

String firstArtistName(List<Artist> artists) {
  if (artists.isEmpty) {
    return '-';
  }

  return artists.first.name;
}

String formatDuration(int seconds) {
  if (seconds <= 0) {
    return '0:00';
  }

  final int minutes = seconds ~/ 60;
  final int remainingSeconds = seconds % 60;
  return '$minutes:${remainingSeconds.toString().padLeft(2, '0')}';
}

Color accentColorFromText(String text) {
  final String normalized = text.trim();
  if (normalized.isEmpty) {
    return const Color(0xFF7CA8FF);
  }

  final int hash = _stableTextHash('121212:$normalized');
  final double hue = (hash & 0xFFFF) % 360;
  final double saturation = 0.56 + (((hash >> 16) & 0xFF) / 255 * 0.16);
  final double lightness = 0.50 + (((hash >> 24) & 0xFF) / 255 * 0.12);
  return HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
}

int _stableTextHash(String text) {
  int hash = 2166136261;
  for (final int unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 16777619) & 0xFFFFFFFF;
  }
  return hash;
}
