/// Regenerates `lib/core/commands/skill/bundled_skills.dart` from `lib/skill/*.md`.
///
/// Usage:
///   task skill:bundle
///   dart run bin/generate_bundled_skills.dart
library;

import 'dart:io';

const _header = '''
// GENERATED FILE. Do not edit by hand: run `task skill:bundle` after editing lib/skill/*.md.

/// Embedded copies of `lib/skill/*.md` for standalone AOT builds (`dart install` / `dart compile exe`)
/// where package source files are not present on disk.
const Map<String, String> bundledSkillFiles = <String, String>{
''';

void main() {
  final root = Directory.fromUri(Platform.script.resolve('..'));
  final skillDir = Directory.fromUri(root.uri.resolve('lib/skill/'));
  final output = File.fromUri(root.uri.resolve('lib/core/commands/skill/bundled_skills.dart'));

  final files = skillDir.listSync().whereType<File>().where((f) => f.path.endsWith('.md')).toList()
    ..sort((a, b) => a.uri.pathSegments.last.compareTo(b.uri.pathSegments.last));

  final buffer = StringBuffer(_header);
  for (final file in files) {
    final name = file.uri.pathSegments.last;
    final content = file.readAsStringSync();
    // Each entry is a raw ''' string, which cannot contain ''' or end with a quote.
    if (content.contains("'''") || content.endsWith("'")) {
      stderr.writeln("ERROR: lib/skill/$name contains ''' or ends with ', which a raw ''' string cannot hold.");
      exit(1);
    }
    buffer
      ..writeln("  '$name': r'''")
      ..write(content)
      ..writeln("''',");
  }
  buffer.writeln('};');

  output.writeAsStringSync(buffer.toString());
  stdout.writeln('BUNDLED_SKILLS_WRITTEN=${files.length}');
}
