import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_journey_recorder.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_recording_segment.dart';
import 'package:flutter_test/flutter_test.dart';

class _Segment implements AndroidRecordingSegment {
  final ended = Completer<int>();
  bool disposed = false, pulled = false, truncated = false;
  @override
  Future<int> get done => ended.future;
  @override
  Future<void> stop() async {
    if (!ended.isCompleted) ended.complete(0);
  }

  @override
  Future<void> dispose() async {
    await stop();
    disposed = true;
  }

  @override
  Future<void> copyTo(File f) async {
    pulled = true;
    await f.writeAsBytes([
      for (final box in ['ftyp', 'mdat', if (!truncated) 'moov']) ...[
        0,
        0,
        0,
        12,
        ...ascii.encode(box),
        0,
        0,
        0,
        0,
      ],
    ]);
  }
}

class _Device extends AndroidInspectorService {
  final parts = <_Segment>[];
  bool protected = false;
  int failures = 0;
  @override
  Future<void> verifyJourneySurface(
    String serial,
    String package, {
    bool checkFields = true,
  }) async {
    if (protected) throw const FormatException('fixture guard');
  }

  @override
  Future<AndroidRecordingSegment> beginJourneySegment(
    String serial,
    String token,
    int seconds,
  ) async {
    expect(token, matches(RegExp(r'^[a-f0-9]{32}$')));
    final part = _Segment();
    parts.add(part);
    return part;
  }

  @override
  Future<Uint8List> journeyFailurePng(String serial, String package) async {
    failures++;
    return base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
  }
}

class _Surface extends AndroidInspectorService {
  String
  focus = 'org.example.app',
  ime = 'mInputShown=false',
  xml =
      '<hierarchy><node package="org.example.app" class="android.view.View" /></hierarchy>';
  bool captured = false;
  @override
  Future<String> foreground(String serial) async => 'org.example.app';
  @override
  Future<Uint8List> command(
    List<String> args, {
    int limit = 4 * 1024 * 1024,
  }) async {
    if (args.contains('screencap')) {
      captured = true;
      return Uint8List(33);
    }
    final text = args.contains('windows')
        ? 'mCurrentFocus=Window{abc u0 $focus/.Main}'
        : args.contains('input_method')
        ? ime
        : args.contains('cat')
        ? xml
        : '';
    return Uint8List.fromList(utf8.encode(text));
  }
}

void main() {
  late Directory root;
  late _Device device;
  late AndroidJourneyRecorder recorder;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('qa-journey-');
    device = _Device();
    recorder = AndroidJourneyRecorder(
      device,
      pollInterval: const Duration(milliseconds: 2),
    );
  });
  tearDown(() => root.delete(recursive: true));
  Future<AndroidJourneySession> begin([String serial = 'device-1']) =>
      recorder.start(
        projectRoot: root.path,
        projectId: 'project-1',
        serial: serial,
        package: 'org.example.app',
        qaId: 'qa-1',
        phase: 'checkout',
      );
  Future<void> until(bool Function() check) async {
    final stop = DateTime.now().add(const Duration(seconds: 3));
    while (!check() && DateTime.now().isBefore(stop)) {
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
    expect(check(), true);
  }

  test('rolls over finalized segments, records a failure, verifies media on reopen and releases the device', () async {
    final s = await begin();
    await expectLater(begin(), throwsFormatException);
    await device.parts.first.stop();
    await until(() => device.parts.length == 2);
    final result = await s.finish(
      outcome: 'failed',
      runId: 'run-1',
      phase: 'assertion',
      captureFailure: true,
    );
    expect((await s.finish()).directory, result.directory);
    expect(result.status, 'complete');
    expect(result.videos, hasLength(2));
    expect(result.issues, isEmpty);
    expect(device.failures, 1);
    expect(device.parts.every((p) => p.disposed && p.pulled), true);
    final fromDisk = (await recorder.list(
      projectRoot: root.path,
      projectId: 'project-1',
      qaId: 'qa-1',
    )).single;
    expect(fromDisk.runId, 'run-1');
    expect(fromDisk.phase, 'assertion');
    expect(
      await File(await fromDisk.verifiedFile(fromDisk.failurePng!)).exists(),
      true,
    );
    expect((await fromDisk.verifiedFailurePng()).take(4), [137, 80, 78, 71]);
    await File(fromDisk.failurePng!).writeAsBytes([1, 2, 3, 4]);
    await expectLater(fromDisk.verifiedFailurePng(), throwsFormatException);
    expect(
      await fromDisk.verifiedFile(fromDisk.videos.first),
      fromDisk.videos.first,
    );
    expect(
      await recorder.list(projectRoot: root.path, projectId: 'another'),
      isEmpty,
    );
    expect(
      await recorder.list(
        projectRoot: root.path,
        projectId: 'project-1',
        qaId: 'another',
      ),
      isEmpty,
    );
    await File(fromDisk.videos.first).writeAsBytes([9, 8, 7]);
    await expectLater(
      fromDisk.verifiedFile(fromDisk.videos.first),
      throwsFormatException,
    );
    await expectLater(
      fromDisk.verifiedFile('${root.path}/other.mp4'),
      throwsFormatException,
    );
    final retry = await begin();
    expect((await retry.finish()).videos, hasLength(1));
  });

  test(
    'discard a protected in-flight interval and suppress its failure evidence',
    () async {
      final s = await begin();
      await device.parts.first.stop();
      await until(() => device.parts.length == 2);
      device.protected = true;
      await until(() => device.parts.last.disposed);
      final result = await s.finish(
        outcome: 'failed',
        runId: 'run-2',
        captureFailure: true,
      );
      expect(result.status, 'partial');
      expect(result.videos, hasLength(1));
      expect(result.issues.single, contains('폐기'));
      expect(result.failurePng, isNull);
      expect(device.parts.last.pulled, false);
      expect(device.failures, 0);
      await expectLater(begin(), throwsFormatException);
      device.protected = false;
      final retry = await begin();
      await retry.finish();
    },
  );

  test(
    'reject a truncated device video without leaving a pending local file',
    () async {
      final s = await begin();
      device.parts.single.truncated = true;
      final result = await s.finish();
      expect(result.status, 'unavailable');
      expect(result.videos, isEmpty);
      expect(
        Directory(result.directory)
            .listSync()
            .map((p) => p.uri.pathSegments.last),
        ['recording.json'],
      );
      expect(device.parts.single.disposed, true);
    },
  );

  test('block foreign input focus, active keyboard, protected editors and password fields before reading any PNG', () async {
    final surface = _Surface();
    Future<void> probe() =>
        surface.verifyJourneySurface('fixture', 'org.example.app');
    await probe();
    surface.focus = 'com.android.systemui';
    await expectLater(probe(), throwsFormatException);
    surface.focus = 'org.example.app';
    surface.ime = 'mInputShown=true';
    await expectLater(probe(), throwsFormatException);
    surface.ime = 'mInputShown=false\nmCurAttribute: inputType=0x81';
    await expectLater(probe(), throwsFormatException);
    surface.ime = 'mInputShown=false';
    surface.xml = '<hierarchy><node package="org.example.app" password="true" /></hierarchy>';
    await expectLater(
      surface.journeyFailurePng('fixture', 'org.example.app'),
      throwsFormatException,
    );
    expect(surface.captured, false);
  });
}
