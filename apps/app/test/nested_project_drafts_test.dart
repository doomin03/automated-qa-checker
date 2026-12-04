import 'dart:io';

import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/project_folder_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '1234567890abcdef1234567890abcdef';
  late Directory temp, drafts;
  late ProjectFolderService folders;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('checker-nested-drafts-');
    final workspace = await Directory('${temp.path}/profile').create();
    final parent = await Directory('${temp.path}/projects').create();
    folders = ProjectFolderService(workspace, parent);
    final root = await folders.connect(
      QaProject(id: id, name: 'Nested'),
      parent.path,
    );
    drafts = Directory('$root/drafts');
  });
  tearDown(() => temp.delete(recursive: true));

  test(
    'keeps root names and distinguishes nested files sharing a basename',
    () async {
      for (final name in [
        'same.json',
        'web/same.json',
        '앱/가입/same.JSON',
        'web/other.Xml',
        '.private/secret.json',
        'web/.temp.xml',
        'web/image.png',
      ]) {
        final f = File('${drafts.path}/$name');
        await f.parent.create(recursive: true);
        await f.writeAsString(name);
      }
      final expected = [
        'same.json',
        'web/same.json',
        '앱/가입/same.JSON',
        'web/other.Xml',
      ]..sort();
      expect(await folders.agentDraftNames(id), expected);
      for (final name in expected) {
        expect(await folders.agentDraftSource(id, name), name);
      }
      for (final name in [
        '../other.json',
        'web/../same.json',
        '/same.json',
        'C:/same.json',
        r'web\same.json',
        'web//same.json',
        '.private/secret.json',
        'web/.temp.xml',
        'web/image.png',
      ]) {
        await expectLater(
          folders.agentDraftSource(id, name),
          throwsFormatException,
        );
      }
    },
  );

  test('does not list or read drafts through a linked directory', () async {
    final outside = await Directory('${temp.path}/outside').create();
    await File('${outside.path}/outside.json').writeAsString('outside');
    final linked = Link('${drafts.path}/group');
    if (Platform.isWindows) {
      final made = await Process.run('cmd.exe', [
        '/d',
        '/c',
        'mklink',
        '/J',
        linked.absolute.uri.toFilePath(),
        outside.absolute.uri.toFilePath().replaceFirst(RegExp(r'\\$'), ''),
      ]);
      expect(made.exitCode, 0, reason: '${made.stdout} ${made.stderr}');
    } else {
      await linked.create(outside.path);
    }
    try {
      expect(await folders.agentDraftNames(id), isEmpty);
      await expectLater(
        folders.agentDraftSource(id, 'group/outside.json'),
        throwsFormatException,
      );
      if (!Platform.isWindows) {
        final f = Link('${drafts.path}/staged.json');
        await f.create('${outside.path}/outside.json');
        expect(await folders.agentDraftNames(id), isEmpty);
        await expectLater(
          folders.agentDraftSource(id, 'staged.json'),
          throwsFormatException,
        );
      }
    } finally {
      await linked.delete();
    }
    expect(
      await File('${outside.path}/outside.json').readAsString(),
      'outside',
    );
  });
}
