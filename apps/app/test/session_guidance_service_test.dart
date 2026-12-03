import 'dart:io';

import 'package:archive/archive.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/session_guidance_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  final service = SessionGuidanceService();

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('checker-guidance-');
  });
  tearDown(() => directory.delete(recursive: true));

  test('uses the project instruction the author edited, otherwise reads PROJECT.md', () async {
    expect(
      await service.readInternal(projectPath: directory.path, instructions: ''),
      isNull,
    );
    final docs = await Directory('${directory.path}/docs').create();
    await File('${docs.path}/PROJECT.md').writeAsString('로그인 실패도 검토한다.');
    expect(
      await service.readInternal(projectPath: directory.path, instructions: ''),
      ('docs/PROJECT.md', '로그인 실패도 검토한다.'),
    );
    expect(
      await service.readInternal(
        projectPath: directory.path,
        instructions: '팀에서 편집한 지침',
      ),
      ('프로젝트에 저장한 지침', '팀에서 편집한 지침'),
    );
  });

  test('only the selected external guidance is read and ordered paragraphs are retained', () async {
    final archive = Archive();
    for (final i in [10, 2]) {
      archive.addFile(
        ArchiveFile.string(
          'ppt/slides/slide$i.xml',
          '<slide><p><t>지침 $i</t></p></slide>',
        ),
      );
    }
    final file = File('${directory.path}/기준.pptx');
    await file.writeAsBytes(ZipEncoder().encode(archive));
    await File('${directory.path}/무관한 자료.md').writeAsString('다른 내용');
    expect(await service.readExternal(file.path), ('기준.pptx', '지침 2\n\n지침 10'));
  });

  test(
    'rejects unsupported files, empty guidance, and oversized UTF-8 text',
    () async {
      final empty = await File('${directory.path}/empty.md').writeAsString(' ');
      await expectLater(
        service.readExternal(empty.path),
        throwsFormatException,
      );
      await expectLater(
        service.readExternal('${directory.path}/picture.pdf'),
        throwsFormatException,
      );
      await expectLater(
        service.readInternal(projectPath: null, instructions: '가' * 90000),
        throwsFormatException,
      );
    },
  );
}
