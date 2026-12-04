import 'dart:io';

import 'package:automated_qa_desktop/features/run_review/models/voice_qa_plan.dart';
import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_playback_service.dart';
import 'package:automated_qa_desktop/features/run_review/services/voice_qa_store.dart';
import 'package:automated_qa_desktop/features/run_review/view_models/voice_qa_view_model.dart';
import 'package:automated_qa_desktop/features/run_review/views/voice_qa_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Plans extends VoiceQaStore {
  _Plans() : super(Directory.systemTemp.path);
  final plans = <String, VoiceQaPlan>{};
  @override
  Future<void> savePlan(VoiceQaPlan plan, {VoiceQaPlan? previous}) async {
    plans[plan.id] = plan;
  }

  @override
  Future<({List<VoiceQaPlan> plans, List<String> invalid})> listPlans() async =>
      (plans: plans.values.toList(), invalid: const <String>[]);
}

void main() {
  testWidgets(
    'narrow screen creates and reopens a TC voice plan and exposes the agent terminal',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(440, 740);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _Plans(),
          vm = VoiceQaViewModel(
            store,
            AndroidInspectorService(),
            VoicePlaybackService(),
          );
      addTearDown(vm.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChangeNotifierProvider.value(
              value: vm,
              child: const VoiceQaDialog(
                projectId: 'test-project',
                name: '발화 후 문구',
                package: 'org.example.app',
                tc: 'TC 4',
                expected: '다시 말해요',
                selector: (
                  strategy: AndroidSelectorStrategy.accessibilityId,
                  value: 'prompt',
                ),
                field: AndroidTextField.accessibilityLabel,
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        final item = find.text(label).last;
        await tester.ensureVisible(item);
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await tap('침묵');
      await tap('단계 추가');
      await tap('화면 확인');
      await tap('단계 추가');
      await tap('계획 저장');
      expect(store.plans.values.single.tc, 'TC 4');
      expect(store.plans.values.single.steps, hasLength(2));
      expect(find.text('에이전트 터미널'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '음성 검사 실행'))
            .onPressed,
        isNull,
      );
      await tap('새 계획');
      expect(find.text('에이전트 터미널'), findsNothing);
      await tap('계획 열기');
      await tap('발화 후 문구 · TC 4');
      expect(find.text('에이전트 터미널'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
