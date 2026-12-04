import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/app/workbench/view_models/document_template_view_model.dart';
import 'package:automated_qa_desktop/app/workbench/views/document_template_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Templates extends ChangeNotifier implements DocumentTemplateViewModel {
  _Templates(this.catalog);
  @override
  final List<Map<String, dynamic>> catalog;
  Map<String, dynamic>? captured;
  @override
  bool get busy => false;
  @override
  bool get current => false;
  @override
  String? get error => null;
  @override
  Map<String, dynamic>? get candidate => null;
  @override
  Future<void> load() async {}
  @override
  void clear() => captured = null;
  @override
  Future<void> generate(
    Map<String, dynamic> template,
    Map<String, dynamic> bindings,
  ) async {
    captured = bindings;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'a web project supplies its own URL, locator and expected input without a device',
    (tester) async {
      final bundle = jsonDecode(
        File('assets/desktop-authoring-contract.json').readAsStringSync(),
      );
      final vm = _Templates(
        (bundle['catalog']['templates'] as List).cast<Map<String, dynamic>>(),
      );
      addTearDown(vm.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<DocumentTemplateViewModel>.value(
          value: vm,
          child: const MaterialApp(
            home: Scaffold(body: DocumentTemplateDialog(webOnly: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final generate = find.byKey(const Key('template-generate'));
      expect(
        tester.widget<TextField>(field('웹 시작 URL')).controller!.text,
        isEmpty,
      );
      expect(find.textContaining('native-open-check'), findsNothing);
      await tap(generate);
      expect(find.textContaining('HTTP 또는 HTTPS'), findsOneWidget);
      expect(vm.captured, isNull);
      await tap(find.text('입력값 확인'));
      await tap(find.text('CSS 선택자'));
      await tester.enterText(
        field('웹 시작 URL'),
        'https://inventory.example.test/search',
      );
      await tester.enterText(field('검사할 요소'), '[name="query"]');
      final valueField = find.byType(TextField).last;
      await tester.enterText(valueField, 'SKU-42');
      await tap(generate);
      expect(vm.captured?['target']['platform'], 'web');
      expect(
        vm.captured?['target']['launchTargets']['main'],
        'https://inventory.example.test/search',
      );
      expect(vm.captured?['target']['allowedOrigins'], [
        'https://inventory.example.test',
      ]);
      expect(vm.captured?['selectors']['selectors']['element']['web'], {
        'strategy': 'css',
        'value': '[name="query"]',
      });
      expect(vm.captured?['value'], 'SKU-42');
    },
  );
}
