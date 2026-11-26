import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:automated_qa_desktop/features/design_baselines/views/reference_form.dart';
import 'package:automated_qa_desktop/features/design_baselines/models/reference_region.dart';
import 'package:automated_qa_desktop/features/design_baselines/models/reference_input.dart';
import 'package:automated_qa_desktop/features/design_baselines/services/reference_file_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native reference form keeps the source and native screenshot profile',
    (tester) async {
      ReferenceInput? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await showDialog<ReferenceInput>(
                      context: context,
                      builder: (_) => const ReferenceForm(
                        root: '/fixtures',
                        selectors: [],
                        platform: 'android',
                        supportsStableCapture: true,
                      ),
                    );
                  },
                  child: const Text('열기'),
                ),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      for (final field in {
        'screenId': 'login',
        'stateId': 'initial',
        'sourceLabel': 'mobile design v1',
        'osVersion': '15',
        'png': 'login.png',
        'width': '1080',
        'height': '2400',
        'dpr': '2.75',
      }.entries) {
        final input = find.byKey(Key('design-${field.key}'));
        await tester.ensureVisible(input);
        await tester.enterText(input, field.value);
      }
      await tester.tap(find.text('기준을 새 XML에 연결'));
      await tester.pumpAndSettle();
      expect(result!.sourceLabel, 'mobile design v1');
      expect(result!.stability, isNull);
      expect(jsonDecode(result!.profileJson), {
        'platform': 'android',
        'screenId': 'login',
        'stateId': 'initial',
        'orientation': 'PORTRAIT',
        'osVersion': '15',
        'widthPx': 1080,
        'heightPx': 2400,
        'pixelRatio': 2.75,
        'sensitive': false,
      });
    },
  );
  test('zoomed reverse drag restores original pixel boundaries and rejects empty/outside areas', () {
    final r = ReferenceRegion.fromDrag(
      const ui.Offset(75, 25),
      const ui.Offset(25, 0),
      const ui.Size(100, 50),
      400,
      200,
    );
    expect(r, const Rectangle(100, 0, 200, 100));
    expect(ReferenceRegion('cta', r, 'hash').toCss(2), {
      'x': 50,
      'y': 0,
      'width': 100,
      'height': 50,
    });
    for (final end in [const ui.Offset(-1, 5), const ui.Offset(2, 2)]) {
      expect(
        () => ReferenceRegion.fromDrag(
          const ui.Offset(2, 2),
          end,
          const ui.Size(100, 50),
          400,
          200,
        ),
        throwsFormatException,
      );
    }
  });
  test('reference source stays intact and repeated authoring reopens the same cropped PNG', () async {
    final dir = await Directory.systemTemp.createTemp('qa-region-');
    addTearDown(() => dir.delete(recursive: true));
    final recorder = ui.PictureRecorder(), canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xff113355), ui.BlendMode.src);
    final picture = recorder.endRecording(),
        image = await picture.toImage(40, 20);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    final bytes = Uint8List.sublistView(data!);
    final original = await File('${dir.path}/source.png').writeAsBytes(bytes);
    final service = ReferenceFileService(),
        preview = await service.preview(dir.path, 'source.png');
    ReferenceInput input(String hash) => ReferenceInput(
      root: dir.path,
      id: 'design',
      pngPath: 'source.png',
      measurementsPath: '',
      profileJson: '{"viewport":{"width":20,"height":10},"dpr":2}',
      channelTolerance: 0,
      maxDiffRatio: 0,
      region: ReferenceRegion('button', const Rectangle(2, 4, 12, 8), hash),
    );
    final ref = await service.read(input(preview.hash));
    final entry = ref['images'].single;
    expect(entry['id'], 'button');
    expect(entry['region'], {'x': 1.0, 'y': 2.0, 'width': 6.0, 'height': 4.0});
    expect(await service.read(input(preview.hash)), ref);
    final crop = await service.preview(dir.path, entry['path']);
    expect([crop.width, crop.height, crop.hash], [12, 8, entry['sha256']]);
    expect(await original.readAsBytes(), bytes);
    await expectLater(service.read(input('stale')), throwsFormatException);
  });
}
