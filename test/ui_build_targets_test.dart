import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

enum _UiTarget { desktop, mobile, tv }

final _directives = RegExp(
  r'^\s*(?:import|export|part)\s+([\x27"][^;]+);',
  multiLine: true,
);
final _uriLiteral = RegExp(r'''['"]([^'"]+)['"]''');
final _targetToken = RegExp(r'(?:^|_)(desktop|mobile|tv)(?:_|\.)');

void main() {
  final lib = Directory('lib').absolute.uri;
  for (final target in _UiTarget.values) {
    test('${target.name} reaches only its own presentation libraries', () {
      final entrypoint = lib.resolve('main_${target.name}.dart');
      final visited = <Uri>{};

      void visit(Uri source, List<String> parents) {
        if (!visited.add(source)) return;
        final path = source.path.substring(lib.path.length);
        final chain = [...parents, path];
        final owner = _presentationTarget(path);
        expect(
          owner == null || owner == target,
          isTrue,
          reason: chain.join(' -> '),
        );
        final contents = File.fromUri(source).readAsStringSync();
        for (final directive in _directives.allMatches(contents)) {
          for (final literal in _uriLiteral.allMatches(directive.group(1)!)) {
            final import = literal.group(1)!;
            final Uri dependency;
            if (import.startsWith('package:mashin/')) {
              dependency = lib.resolve(
                import.substring('package:mashin/'.length),
              );
            } else if (Uri.parse(import).hasScheme) {
              continue;
            } else {
              dependency = source.resolve(import);
            }
            if (dependency.path.startsWith(lib.path)) visit(dependency, chain);
          }
        }
      }

      visit(entrypoint, []);
      expect(visited.length, greaterThan(1));
    });
  }
}

_UiTarget? _presentationTarget(String path) {
  if (path == 'features/playerbar/playerbar_overlay.dart' ||
      path == 'features/shared/selection/selection_overlay.dart') {
    return _UiTarget.mobile;
  }
  final token = _targetToken.firstMatch(path.split('/').last)?.group(1);
  return token == null ? null : _UiTarget.values.byName(token);
}
