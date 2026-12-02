import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/view_models/workspace_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

class _Screen extends AndroidInspectorService {
  String display = 'portrait-en';
  int capture = 0;

  @override
  Future<DeviceScreen> inspect(String serial, String package) async => (
    serial: serial,
    package: package,
    display: display,
    captured: DateTime.utc(2026).add(Duration(seconds: ++capture)),
    selectors: const <AndroidSelector>[],
    png: base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGMQVDL+j4wZSBcAAOAqFlEok64wAAAAAElFTkSuQmCC',
    ),
  );
}

void main() {
  test('a reused capture, a different display profile and changed baseline bytes cannot publish a comparison', () async {
    final folder = await Directory.systemTemp.createTemp(
      'qa-golden-integrity-',
    );
    addTearDown(() => folder.delete(recursive: true));
    final repository = WorkspaceRepository(
      WorkspaceFileService(directory: folder),
    );
    final workspace = WorkspaceViewModel(repository);
    addTearDown(workspace.dispose);
    expect(await workspace.initialize(), isTrue);
    expect(
      await workspace.createProject('Review', parent: folder.path),
      isTrue,
    );
    final project = workspace.projectId!;
    final screen = _Screen();
    final inspector = AndroidInspectorViewModel(screen, repository, project);
    addTearDown(inspector.dispose);
    inspector.chooseDevice('emulator-example');
    inspector.setPackage('org.example');
    await inspector.inspect();
    await inspector.approveGolden('Home', '');
    expect(inspector.error, isNull);
    final id = inspector.goldenId!;

    Future<void> rejected(String reason) async {
      await inspector.compareGolden();
      expect(inspector.error, contains(reason));
      expect(inspector.comparisonPath, isNull);
      expect(inspector.diff, isNull);
    }

    await rejected('승인에 사용한 캡처');
    screen.display = 'landscape-ko';
    await inspector.inspect();
    await rejected('화면 표시 조건');
    screen.display = 'portrait-en';
    await inspector.inspect();
    final evidence = Directory(
      '${repository.projectPath(project)}/android-inspections',
    );
    final reference = File('${evidence.path}/$id/screen.png');
    final bytes = await reference.readAsBytes();
    bytes[bytes.length - 1] ^= 1;
    await reference.writeAsBytes(bytes, flush: true);
    await rejected('기준 이미지가 승인 후 변경');
    expect(await evidence.list().length, 1);
  });
}
