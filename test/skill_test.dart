import 'dart:io';

import 'package:fdb/core/commands/skill/bundled_skills.dart';
import 'package:fdb/core/commands/skill/skill.dart';
import 'package:test/test.dart';

void main() {
  group('bundled skill files', () {
    test('bundledSkillFiles stays byte-for-byte in sync with lib/skill/*.md', () {
      final skillDir = Directory('lib/skill');
      expect(skillDir.existsSync(), isTrue, reason: 'lib/skill directory must exist');

      final diskFiles = <String, String>{
        for (final entity in skillDir.listSync().whereType<File>())
          if (entity.path.endsWith('.md')) entity.uri.pathSegments.last: entity.readAsStringSync(),
      };

      const fix = 'Run `task skill:bundle` (or `dart run bin/generate_bundled_skills.dart`) to regenerate it.';
      expect(
        bundledSkillFiles.keys.toSet(),
        diskFiles.keys.toSet(),
        reason: 'bundled_skills.dart must list every lib/skill/*.md file. $fix',
      );
      for (final entry in diskFiles.entries) {
        expect(
          bundledSkillFiles[entry.key],
          entry.value,
          reason: 'Bundled content for ${entry.key} must match lib/skill/${entry.key}. $fix',
        );
      }
    });

    test('resolveSkill falls back to embedded files when disk lookup is unavailable', () async {
      final coreResult = await resolveSkill(allowDiskLookup: false);
      expect(coreResult, isA<SkillContent>());
      expect((coreResult as SkillContent).content, bundledSkillFiles['SKILL.md']);

      for (final topic in ['launch', 'interact', 'data', 'diagnostics', 'memory', 'simulator']) {
        final result = await resolveSkill(topic: topic, allowDiskLookup: false);
        expect(result, isA<SkillContent>(), reason: 'topic $topic should resolve');
        expect((result as SkillContent).content, bundledSkillFiles['${topic.toUpperCase()}.md']);
      }

      final mixedCase = await resolveSkill(topic: 'InTeRaCt', allowDiskLookup: false);
      expect(mixedCase, isA<SkillContent>());
      expect((mixedCase as SkillContent).content, bundledSkillFiles['INTERACT.md']);

      final unknown = await resolveSkill(topic: 'nonexistent', allowDiskLookup: false);
      expect(unknown, isA<SkillTopicNotFound>());
      expect((unknown as SkillTopicNotFound).topic, 'nonexistent');
    });
  });
}
