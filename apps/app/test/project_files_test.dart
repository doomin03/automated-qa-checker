import 'dart:io';

import 'package:automated_qa_desktop/features/project_workspace/models/workspace.dart';
import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/view_models/workspace_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temporary, app;
  late WorkspaceFileService storage;
  late WorkspaceViewModel vm;
  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('project-files-');
    app = await Directory('${temporary.path}/테스트 앱').create();
    storage = WorkspaceFileService(
      directory: Directory('${temporary.path}/internal'),
    );
    vm = WorkspaceViewModel(WorkspaceRepository(storage));
  });
  tearDown(() async {
    vm.dispose();
    await temporary.delete(recursive: true);
  });

  test(
    'project, two formats, version isolation, restart and external edits',
    () async {
      expect(await vm.initialize(), isTrue);
      expect(
        await vm.createProject('로그인 / QA', parent: app.path),
        isTrue,
        reason: vm.error,
      );
      final id = vm.projectId!, project = vm.repository.projectPath(id)!;
      expect(
        await FileSystemEntity.identical(
          Directory(project).parent.parent.path,
          app.path,
        ),
        isTrue,
      );
      final guide = File('$project/docs/PROJECT.md');
      await guide.writeAsString('프로젝트별 지침');
      expect((await vm.repository.guides(id))['PROJECT.md'], '프로젝트별 지침');
      expect((await vm.repository.guides(id))['QA-XML.md'], contains('XML'));
      expect(
        await vm.createQa('로그인', '{"name":"login"}'),
        isTrue,
        reason: vm.error,
      );
      final first = File(vm.repository.sourcePath(id, vm.qa!)!);
      expect(first.path, endsWith('scenario.json'));
      expect(await first.readAsString(), '{"name":"login"}');
      expect(
        await vm.save('<qa/>', projectName: '이름 변경'),
        isTrue,
        reason: vm.error,
      );
      final second = File(vm.repository.sourcePath(id, vm.qa!)!);
      expect(second.path, endsWith('scenario.xml'));
      expect(await first.readAsString(), '{"name":"login"}');
      expect(await second.readAsString(), '<qa/>');
      expect(await guide.readAsString(), '프로젝트별 지침');
      final fresh = WorkspaceRepository(
        WorkspaceFileService(directory: storage.directory),
      );
      final restored = await fresh.load();
      expect(fresh.projectPath(id), project);
      expect(
        fresh.sourcePath(id, restored.projects.single.documents.single),
        second.path,
      );
      await second.writeAsString('외부 수정');
      final rev = vm.workspace.revision;
      expect(await vm.save('<qa/>'), isFalse);
      expect(await second.readAsString(), '외부 수정');
      expect((await storage.read()).revision, rev);
    },
  );

  test('legacy workspace stays internal until explicit connection', () async {
    final old = await storage.write(
      Workspace(
        projects: [
          QaProject(
            id: 'legacy-id',
            name: '이전 프로젝트',
            documents: [
              const QaDocument(
                id: 'legacy/qa',
                name: '예전 QA',
                source: '<old/>',
              ),
            ],
          ),
        ],
      ),
    );
    expect(await vm.initialize(), isTrue);
    vm.select('legacy-id', 'legacy/qa');
    expect(vm.repository.projectPath(vm.projectId!), isNull);
    expect(vm.qa!.source, '<old/>');
    expect(await vm.connectFolder('relative'), isFalse);
    expect((await storage.read()).revision, old.revision);
    expect(await vm.connectFolder(app.path), isTrue, reason: vm.error);
    expect(
      await File(vm.repository.sourcePath(vm.projectId!, vm.qa!)!)
          .readAsString(),
      '<old/>',
    );
    expect((await storage.read()).toJson()['version'], 1);
  });
}
