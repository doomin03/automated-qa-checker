import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:automated_qa_desktop/features/run_review/services/android_inspector_service.dart';
import 'package:automated_qa_desktop/features/run_review/views/android_device_preview.dart';
import 'package:automated_qa_desktop/features/run_review/views/masked_device_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Frames extends AndroidInspectorService {
  _Frames(this.png);
  final Uint8List png;
  final modes = <bool>[];
  Completer<Uint8List>? pending;
  @override
  Future<Uint8List> previewPng(
    String serial,
    String package, {
    bool mosaic = true,
    AndroidDeviceScan? scan,
  }) async {
    expect(serial, 'test-device');
    expect(package, 'org.example.qa');
    modes.add(mosaic);
    return pending == null ? png : await pending!.future;
  }
}

void main() {
  testWidgets(
    'preview redraws the layout, masks again on run, and stops sampling on close',
    (tester) async {
      final fixture = await tester.runAsync(() async {
        final folder = await Directory.systemTemp.createTemp(
          'qa-preview-test-',
        );
        final config = File('${folder.path}/device.json');
        await config.writeAsString(
          jsonEncode({
            'endpoint': 'http://127.0.0.1:4723',
            'capabilities': {'appium:udid': 'test-device'},
          }),
        );
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder)
            .drawColor(const Color(0xffa8644c), ui.BlendMode.src);
        final picture = recorder.endRecording();
        final frame = await picture.toImage(16, 32);
        try {
          final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
          return (folder, config.path, bytes!.buffer.asUint8List());
        } finally {
          frame.dispose();
          picture.dispose();
        }
      });
      final (dir, config, bytes) = fixture!;
      addTearDown(() => dir.delete(recursive: true));
      final service = _Frames(bytes);
      final running = ValueNotifier(false);
      addTearDown(running.dispose);
      final source = jsonEncode({
        'target': {
          'platform': 'android',
          'launchTargets': {'app': 'org.example.qa'},
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Provider<AndroidInspectorService>.value(
              value: service,
              child: ValueListenableBuilder<bool>(
                valueListenable: running,
                builder: (context, value, _) => AndroidDevicePreview(
                  source: source,
                  config: config,
                  executing: value,
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );
      final raw = find.byKey(const Key('android-preview-frame'));
      Future<void> until(bool Function() condition) async {
        for (var i = 0; i < 100 && !condition(); i++) {
          await tester.pump(const Duration(milliseconds: 25));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(condition(), isTrue);
      }

      int frameHeight() => raw.evaluate().isEmpty
          ? 0
          : tester.widget<RawImage>(raw).image!.height;
      await until(() => frameHeight() == 96);
      expect(tester.widget<RawImage>(raw).image!.width, 48);
      await tester.tap(find.byTooltip('모자이크 해제'));
      await until(() => frameHeight() == 32);
      expect(service.modes.last, false);
      running.value = true;
      await tester.pump();
      expect(raw, findsNothing);
      await until(() => frameHeight() == 96);
      expect(service.modes.last, true);
      await tester.tap(find.byTooltip('미리보기 일시정지'));
      await tester.pump();
      final count = service.modes.length;
      await tester.pump(const Duration(seconds: 8));
      expect(raw, findsNothing);
      expect(service.modes.length, count);
      service.pending = Completer();
      await tester.tap(find.byTooltip('미리보기 재개'));
      await until(() => service.modes.length > count);
      await tester.pumpWidget(const SizedBox.shrink());
      service.pending!.complete(bytes);
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'masked controls move with the source and omit small glyphs and source colours',
    (tester) async {
      await tester.runAsync(() async {
        Future<Uint8List> pixels(double y, int glyphOffset) async {
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder);
          canvas.drawColor(Colors.white, ui.BlendMode.src);
          final paint = ui.Paint()..color = const Color(0xffed3028);
          canvas.drawRect(Rect.fromLTWH(10, y, 42, 12), paint);
          paint.color = Colors.black;
          for (var i = 0; i < 5; i++) {
            canvas.drawRect(
              Rect.fromLTWH(16.0 + i * 5 + glyphOffset, y + 5, 1, 2),
              paint,
            );
          }
          final picture = recorder.endRecording();
          final source = await picture.toImage(64, 100);
          try {
            final masked = await maskedDeviceFrame(source);
            try {
              final data = await masked.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              );
              return data!.buffer.asUint8List();
            } finally {
              masked.dispose();
            }
          } finally {
            source.dispose();
            picture.dispose();
          }
        }

        final first = await pixels(15, 0);
        final changedText = await pixels(15, 2);
        final moved = await pixels(45, 0);
        expect(first, orderedEquals(changedText));
        int red(Uint8List image, int x, int y) =>
            image[(y * 3 * 192 + x * 3) * 4];
        expect(red(first, 25, 18), 228);
        expect(red(first, 25, 48), 252);
        expect(red(moved, 25, 18), 252);
        expect(red(moved, 25, 48), 228);
      });
    },
  );
}
