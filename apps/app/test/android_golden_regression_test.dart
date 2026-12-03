import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:automated_qa_desktop/features/project_workspace/repositories/workspace_repository.dart';
import 'package:automated_qa_desktop/features/project_workspace/services/workspace_file_service.dart';
import 'package:automated_qa_desktop/features/project_workspace/view_models/workspace_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_golden_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/android_inspector_view_model.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

final evidence = Directory('../../docs/qa-workbench/evidence');

class _Screen extends AndroidInspectorService {
  _Screen(this.image);
  Uint8List image;
  int capture = 0;
  @override
  Future<DeviceScreen> inspect(String serial, String package) async => (
    serial: serial,
    package: package,
    captured: DateTime.utc(2026).add(Duration(seconds: capture++)),
    png: image,
    selectors: <AndroidSelector>[],
    display: 'fixture',
  );
}

Future<String> pixelDigest(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  try {
    final frame = await codec.getNextFrame();
    try {
      final rgba = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      return sha256.convert(Uint8List.sublistView(rgba!)).toString();
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'full-screen PNG diff retains the original 2,073,600 RGBA pixels',
    () async {
      final reference = await File(
        '${evidence.path}/android-settings-baseline.png',
      ).readAsBytes();
      final actual = await File('${evidence.path}/android-settings-display.png')
          .readAsBytes();
      final result = await AndroidGoldenService.compare(reference, actual, '');
      expect(result.total, 2073600);
      expect(result.changed, 1879381);
      expect(
        await pixelDigest(result.png),
        '55fa421ce50118ed725ea1a0c744531eacf6df0c58faf3696955e9d7d1913b14',
      );
    },
  );
  test('recapture preserves the chosen region and requires a choice for multiple baselines', () async {
    final dir = await Directory.systemTemp.createTemp('qa-two-regions-');
    addTearDown(() => dir.delete(recursive: true));
    final repository = WorkspaceRepository(
      WorkspaceFileService(directory: Directory('${dir.path}/workspace')),
    );
    final workspace = WorkspaceViewModel(repository);
    addTearDown(workspace.dispose);
    expect(await workspace.initialize(), isTrue);
    expect(await workspace.createProject('golden', parent: dir.path), isTrue);
    final service = _Screen(
      await File('${evidence.path}/android-settings-baseline.png')
          .readAsBytes(),
    );
    final inspector = AndroidInspectorViewModel(
      service,
      repository,
      workspace.projectId!,
    );
    addTearDown(inspector.dispose);
    inspector.chooseDevice('fixture');
    inspector.setPackage('com.android.settings');
    await inspector.inspect();
    await inspector.approveGolden('Title', '205,139,290,57');
    expect(inspector.error, isNull);
    final title = inspector.goldenId!;
    await inspector.approveGolden('Top corner', '0,0,1,1');
    expect(inspector.error, isNull);
    inspector.selectGolden(title);
    service.image = await File('${evidence.path}/android-settings-display.png')
        .readAsBytes();
    await inspector.inspect();
    expect(inspector.goldenId, title);
    await inspector.compareGolden();
    expect(inspector.error, isNull);
    final record = jsonDecode(
      await File('${inspector.comparisonPath}/inspection.json').readAsString(),
    );
    expect(record['baseline'], title);
    expect(record['outcome'], 'failed');
    inspector.chooseDevice('fixture');
    inspector.setPackage('com.android.settings');
    await inspector.inspect();
    expect(inspector.goldens, hasLength(2));
    expect(inspector.goldenId, isNull);
  });

  test(
    'measure full-screen Android golden latency and UI-isolate heartbeat',
    () async {
      final reference = await File(
        '${evidence.path}/android-settings-baseline.png',
      ).readAsBytes();
      final actual = await File('${evidence.path}/android-settings-display.png')
          .readAsBytes();
      final rows = <Map<String, Object>>[];
      await AndroidGoldenService.compare(reference, actual, '');
      for (var i = 0; i < 7; i++) {
        final clock = Stopwatch()..start();
        var last = 0, maxGap = 0;
        void tick() {
          final now = clock.elapsedMicroseconds;
          final gap = now - last;
          if (gap > maxGap) maxGap = gap;
          last = now;
        }

        final timer = Timer.periodic(
          const Duration(milliseconds: 1),
          (_) => tick(),
        );
        final result = await AndroidGoldenService.compare(
          reference,
          actual,
          '',
        );
        tick();
        timer.cancel();
        final duration = clock.elapsedMicroseconds;
        rows.add({
          'durationUs': duration,
          'maxHeartbeatGapUs': maxGap,
          'total': result.total,
          'changed': result.changed,
          'rgbaSha256': await pixelDigest(result.png),
          'diffSha256': sha256.convert(result.png).toString(),
        });
      }
      final file = File(Platform.environment['QA_ANDROID_GOLDEN_BENCH']!);
      await file.parent.create(recursive: true);
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(rows),
      );
    },
    skip: !Platform.environment.containsKey('QA_ANDROID_GOLDEN_BENCH'),
  );
}
