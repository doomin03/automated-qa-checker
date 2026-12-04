import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:automated_qa_desktop/app/providers/app_providers.dart';
import 'package:automated_qa_desktop/app/workbench/view_models/workbench_view_model.dart';
import 'package:automated_qa_desktop/features/design_baselines/views/reference_form.dart';
import 'package:automated_qa_desktop/features/design_baselines/models/reference_region.dart';
import 'package:automated_qa_desktop/features/design_baselines/models/reference_input.dart';
import 'package:automated_qa_desktop/features/design_baselines/services/reference_file_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('an attachment cannot change the reference directory of other QAs', (tester) async {
    late WorkbenchViewModel work;
    await tester.pumpWidget(AppProviders(child: Builder(builder: (context) {
      work = context.read<WorkbenchViewModel>();
      return const SizedBox();
    })));
    work.settings.update(work.settings.value.copyWith(referenceRoot: '/existing'));
    work.editor.loadWorkspaceDocument('existing document');
    await work.attachReference(const ReferenceInput(
      root: '/different', id: 'design-v2', pngPath: 'baseline.png', measurementsPath: '',
      profileJson: '{}', channelTolerance: 0, maxDiffRatio: 0,
    ), work.stamp);
    expect(work.design.error, contains('기준 폴더'));
    expect(work.settings.execution.referenceRoot, '/existing');
    expect(work.source, 'existing document');
  });
  testWidgets(
    'reuses the current web capture profile and keeps input on a failed attachment',
    (tester) async {
      final profile = {
        'injectFonts': true,
        'viewport': {'width': 390, 'height': 844},
        'dpr': 2,
        'browserVersion': '122.0.1',
        'os': 'linux',
        'locale': 'ko-KR',
        'colorScheme': 'dark',
        'readiness': {'selector': 'submit', 'timeoutMs': 2300},
        'fonts': [
          {'family': 'Example', 'path': 'fonts/body.woff', 'sha256': 'a' * 64},
        ],
      };
      final inputs = <ReferenceInput>[];
      var picked = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<ReferenceInput>(
                  context: context,
                  builder: (_) => ReferenceForm(
                    root: '',
                    selectors: const ['submit'],
                    profile: profile,
                    existingIds: const {'design-v1', 'design-v2'},
                    chooseAsset: (root, kind) async {
                      if (kind == ReferenceAssetKind.json) {
                        throw const FormatException('기준 폴더 밖입니다.');
                      }
                      return switch (++picked) {
                        1 => (root: '/new-project', relativePath: 'missing.png'),
                        2 => null,
                        _ => (root: root, relativePath: 'checkout.png'),
                      };
                    },
                    onAttach: (input) async {
                      inputs.add(input);
                      return inputs.length == 1 ? 'PNG 파일이 없습니다.' : null;
                    },
                  ),
                ),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      final id = find.byKey(const Key('design-id'));
      expect(tester.widget<TextField>(id).controller!.text, 'design-v3');
      final tolerance = find.byKey(const Key('design-channelTolerance'));
      expect(tolerance, findsNothing);
      for (final entry in {
        'screenId': 'checkout',
        'stateId': 'ready',
        'sourceLabel': '시안 3',
      }.entries) {
        final field = find.byKey(Key('design-${entry.key}'));
        await tester.ensureVisible(field);
        await tester.enterText(field, entry.value);
      }
      Future<void> press(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      await press('PNG 파일 선택');
      expect(tolerance, findsOneWidget);
      await press('PNG 파일 선택');
      await press('수치 JSON 선택');
      expect(find.text('기준 폴더 밖입니다.'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('design-png'))).controller!.text, 'missing.png');
      expect(tester.widget<TextField>(find.byKey(const Key('design-root'))).controller!.text, '/new-project');
      await tester.tap(find.text('기준을 새 XML에 연결'));
      await tester.pumpAndSettle();
      expect(find.text('PNG 파일이 없습니다.'), findsOneWidget);
      await press('PNG 파일 선택');
      await tester.tap(find.text('기준을 새 XML에 연결'));
      await tester.pumpAndSettle();
      expect(find.byType(ReferenceForm), findsNothing);
      expect(inputs, hasLength(2));
      expect(inputs.last.id, 'design-v3');
      expect(inputs.last.root, '/new-project');
      expect(inputs.last.sourceLabel, '시안 3');
      expect(inputs.last.pngPath, 'checkout.png');
      expect(jsonDecode(inputs.last.profileJson), profile);
    },
  );
  test('file choices establish a root and only select files within it', () async {
    final dir = await Directory.systemTemp.createTemp('qa-baseline-picker-');
    addTearDown(() => dir.delete(recursive: true));
    final root = await Directory.fromUri(dir.uri.resolve('assets/')).create();
    final nested = await Directory.fromUri(root.uri.resolve('rules/')).create();
    final image = await File.fromUri(root.uri.resolve('login.PNG')).create();
    final json = await File.fromUri(nested.uri.resolve('mobile.json')).create();
    final outside = await File.fromUri(dir.uri.resolve('other.json')).create();
    final service = ReferenceFileService();
    expect(await service.resolveSelection('', image.path, ReferenceAssetKind.png),
        (root: image.parent.path, relativePath: 'login.PNG'));
    final selected = await service.resolveSelection(root.path, json.path, ReferenceAssetKind.json);
    expect(selected.relativePath, 'rules/mobile.json');
    await expectLater(service.resolveSelection(root.path, outside.path, ReferenceAssetKind.json), throwsFormatException);
    await expectLater(service.resolveSelection(root.path, image.path, ReferenceAssetKind.json), throwsFormatException);
  });
  testWidgets(
    'native reference form keeps the source and native screenshot profile',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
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
      expect(find.byType(DropdownButton<String>), findsNothing);
      final source = find.text('구현 화면 캡처');
      await tester.ensureVisible(source);
      await tester.tap(source);
      await tester.pumpAndSettle();
      final landscape = find.text('가로');
      await tester.ensureVisible(landscape);
      await tester.tap(landscape);
      await tester.pumpAndSettle();
      for (final field in {
        'screenId': 'login',
        'stateId': 'initial',
        'sourceLabel': 'mobile capture v1',
        'osVersion': '15',
        'png': 'login.png',
        'width': '2400',
        'height': '1080',
        'dpr': '2.75',
      }.entries) {
        final input = find.byKey(Key('design-${field.key}'));
        await tester.ensureVisible(input);
        await tester.enterText(input, field.value);
      }
      expect(tester.widget<TextField>(find.byKey(const Key('design-root'))).readOnly, isTrue);
      await tester.tap(find.text('기준을 새 XML에 연결'));
      await tester.pumpAndSettle();
      expect(result!.sourceLabel, 'mobile capture v1');
      expect(result!.sourceKind, 'implementation');
      expect(result!.stability, isNull);
      expect(jsonDecode(result!.profileJson), {
        'platform': 'android',
        'screenId': 'login',
        'stateId': 'initial',
        'orientation': 'LANDSCAPE',
        'osVersion': '15',
        'widthPx': 2400,
        'heightPx': 1080,
        'pixelRatio': 2.75,
        'sensitive': false,
      });
    },
  );
  testWidgets('removing the PNG lets metrics save independently of pixel settings', (
    tester,
  ) async {
    ReferenceInput? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: ReferenceForm(
          root: '/fixtures',
          selectors: const [],
          profile: const {},
          storyboardRow: (screen: 'login', state: 'ready'),
          onAttach: (input) async {
            saved = input;
            return '완료';
          },
        ),
      ),
    );
    Future<void> enter(String field, String value) async {
      final input = find.byKey(Key('design-$field'));
      await tester.ensureVisible(input);
      await tester.enterText(input, value);
      await tester.pumpAndSettle();
    }

    await enter('sourceLabel', 'login metrics');
    await enter('png', 'login.png');
    await enter('channelTolerance', 'invalid');
    await enter('png', '');
    expect(find.byKey(const Key('design-channelTolerance')), findsNothing);
    expect(find.byKey(const Key('design-maxDiffRatio')), findsNothing);
    await enter('rules', 'metrics.json');
    await tester.tap(find.text('기준을 새 XML에 연결'));
    await tester.pumpAndSettle();
    expect(saved?.measurementsPath, 'metrics.json');
    expect(saved?.pngPath, isEmpty);
    expect(saved?.channelTolerance, 0);
  });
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
