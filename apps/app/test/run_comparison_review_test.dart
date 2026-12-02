import 'dart:convert';

import 'package:automated_qa_desktop/features/run_review/models/engine_execution.dart';
import 'package:automated_qa_desktop/features/run_review/repositories/engine_repository.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/run_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/views/run_results.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Repository extends Fake implements EngineRepository {}

class _Run extends RunViewModel {
  _Run() : super(_Repository());

  @override
  final checks = <Map<String, dynamic>>[
    {
      'nodeId': 'login',
      'kind': 'image',
      'verdict': 'failed',
      'reason': 'pixel_difference',
      'expected': 0,
      'actual': 6,
      'tolerance': 2,
      'artifactRefs': [
        {'role': 'diff', 'path': '01.png'},
        {'role': 'actual', 'path': '02.png'},
        {'role': 'baseline', 'path': '03.png'},
      ],
    },
    {
      'nodeId': 'home',
      'kind': 'image',
      'verdict': 'blocked',
      'reason': 'profile_mismatch',
      'artifactRefs': [
        {'role': 'actual', 'path': '04.png'},
      ],
    },
  ];

  static final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=',
  );
  @override
  final images = [
    for (final path in ['01.png', '02.png', '03.png', '04.png', 'capture.png'])
      EvidenceImage(path, _png),
  ];
}

Future<void> _open(WidgetTester tester, String title) async {
  final control = find.text(title);
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

Future<void> _showRun(WidgetTester tester, double width) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1000);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ChangeNotifierProvider<RunViewModel>(
          create: (_) => _Run(),
          child: const SingleChildScrollView(child: RunResults(source: '')),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('groups report references by role and keeps unrelated captures', (
    tester,
  ) async {
    await _showRun(tester, 960);
    await _open(tester, '비교 이미지 · login');
    expect(find.text('기대값  0\n실제값  6\n허용 오차  2'), findsOneWidget);
    expect(find.text('04.png'), findsNothing);
    for (final label in [
      'login 기준 이미지 · 03.png',
      'login 실제 이미지 · 02.png',
      'login 차이 이미지 · 01.png',
    ]) {
      final image = tester.widget<Image>(
        find.byWidgetPredicate(
          (widget) => widget is Image && widget.semanticLabel == label,
        ),
      );
      expect(image.image, isA<MemoryImage>());
    }
    expect(
      tester.getTopLeft(find.text('기준 이미지')).dy,
      tester.getTopLeft(find.text('차이 이미지')).dy,
    );
    await _open(tester, '차이 이미지 확대');
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('차이 · 01.png'), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('검증된 PNG · 01.png'), findsNothing);
    await _open(tester, '검증된 PNG · capture.png');
    expect(find.byKey(const Key('evidence-image-capture.png')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stacks narrow comparisons and preserves absent roles', (
    tester,
  ) async {
    await _showRun(tester, 280);
    await _open(tester, '비교 이미지 · home');
    expect(
      find.text('home · image · blocked · profile_mismatch'),
      findsOneWidget,
    );
    expect(find.text('보고서에 이미지가 없습니다.'), findsNWidgets(2));
    expect(find.byType(Image), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('기준 이미지')).dy,
      lessThan(tester.getTopLeft(find.text('실제 이미지')).dy),
    );
    expect(
      tester.getTopLeft(find.text('실제 이미지')).dy,
      lessThan(tester.getTopLeft(find.text('차이 이미지')).dy),
    );
    expect(tester.takeException(), isNull);
  });
}
