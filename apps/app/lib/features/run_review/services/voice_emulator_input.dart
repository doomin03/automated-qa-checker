import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:xml/xml.dart';

import '../models/voice_qa_plan.dart';
import 'android_inspector_service.dart';
import 'voice_playback_service.dart';
import 'voice_recording_guard.dart';

/// The short-lived bearer remains inside the Android SDK instrumentation test.
/// No Gradle project, tool, or executable is loaded from the app under test.
class VoiceEmulatorInput {
  VoiceEmulatorInput(this.android);
  final AndroidInspectorService android;
  static final _activeSerials = <String>{};
  bool _cancelled = false, _busy = false;
  Process? _child;
  Future<void>? _childStop;
  String? _helper, _serial;

  Future<void> play({
    required String serial,
    required String package,
    required Uint8List wav,
    required void Function(String phase) onPhase,
  }) async {
    if (_busy) throw const FormatException('이 에뮬레이터 음성 작업이 진행 중입니다.');
    if (!Platform.isWindows ||
        !VoiceRecordingGuard.isDedicatedEmulator(serial) ||
        !AndroidInspectorService.validPackage(package)) {
      throw const FormatException('전용 Windows Android 에뮬레이터와 대상 앱을 선택하세요.');
    }
    final info = VoicePlaybackService.inspect(wav);
    if (info.sampleRate > 48000) {
      throw const FormatException('에뮬레이터에서는 48kHz 이하 PCM WAV가 필요합니다.');
    }
    if (!_activeSerials.add(serial)) {
      throw const FormatException('다른 음성 QA가 선택한 에뮬레이터를 사용하고 있습니다.');
    }
    _busy = true;
    _cancelled = false;
    Directory? scratch;
    RandomAccessFile? lease;
    try {
      final env = Platform.environment;
      final local = env['LOCALAPPDATA'];
      if (local == null ||
          !await Directory('$local/Temp/avd/running').exists()) {
        throw const FormatException(
          '인증된 AVD 등록을 찾을 수 없습니다. Android Studio 또는 로컬 JWT 제어를 활성화한 전용 에뮬레이터를 실행하세요.',
        );
      }
      final tools = '$local/AutomatedQA/emulator-voice';
      final locks = await Directory('$tools/leases').create(recursive: true);
      lease = await File('${locks.path}/$serial.lock')
          .open(mode: FileMode.append);
      try {
        await lease.lock(FileLock.exclusive);
      } on FileSystemException {
        throw const FormatException('다른 Checker 창에서 이 에뮬레이터의 음성 작업이 진행 중입니다.');
      }
      final installedGradle = '$tools/gradle-8.10.2';
      final gradle =
          await File('$installedGradle/lib/gradle-launcher-8.10.2.jar').exists()
          ? installedGradle
          : env['GRADLE_HOME'] ?? installedGradle;
      final cache = env['AUTOMATED_QA_VOICE_GRADLE_CACHE'] ?? '$tools/cache';
      final studioJava = "${env['ProgramFiles']}/Android/Android Studio/jbr";
      final java =
          env['AUTOMATED_QA_VOICE_JAVA_HOME'] ??
          (await File('$studioJava/bin/java.exe').exists()
              ? studioJava
              : env['JAVA_HOME'] ?? studioJava);
      final sdk =
          env['ANDROID_HOME'] ??
          env['ANDROID_SDK_ROOT'] ??
          '$local/Android/Sdk';
      final launcher = File('$gradle/lib/gradle-launcher-8.10.2.jar');
      if (!await launcher.exists() ||
          !await File('$java/bin/java.exe').exists() ||
          !await Directory('$cache/caches/modules-2').exists() ||
          !await File('$sdk/platforms/android-35/android.jar').exists()) {
        throw const FormatException(
          '가상 마이크에 필요한 Gradle 8.10.2, Android SDK 35, Java 17 이상 및 Checker 오프라인 도구 캐시를 확인하세요.',
        );
      }
      final isVirtual = utf8
          .decode(
            await android.command([
              '-s',
              serial,
              'shell',
              'getprop',
              'ro.kernel.qemu',
            ]),
          )
          .trim();
      if (isVirtual != '1' || await android.foreground(serial) != package) {
        throw const FormatException('선택한 에뮬레이터에서 대상 앱을 연 뒤 다시 실행하세요.');
      }
      _check();
      scratch = await Directory.systemTemp.createTemp(
        'checker-emulator-voice-',
      );
      final id = 's${newVoiceId()}';
      final helper = 'studio.qachecker.emulatorvoice.$id';
      _helper = helper;
      _serial = serial;
      Future<void> write(String path, List<int> bytes) async {
        final dest = File('${scratch!.path}/$path');
        await dest.parent.create(recursive: true);
        await dest.writeAsBytes(bytes, flush: true);
      }

      const assets = {
        'settings.gradle': 'settings.gradle',
        'gradle.properties': 'gradle.properties',
        'build.gradle': 'build.gradle',
        'AndroidManifest.xml': 'src/main/AndroidManifest.xml',
        'VoiceInputTest.java': 'src/androidTest/java/studio/qachecker/emulatorvoice/VoiceInputTest.java',
      };
      for (final item in assets.entries) {
        final source = await rootBundle.loadString(
          'assets/emulator_voice/${item.key}',
        );
        await write(
          item.value,
          utf8.encode(source.replaceAll('__SESSION__', id)),
        );
      }
      await write(
        'src/androidTest/assets/request.json',
        utf8.encode(
          jsonEncode({
            'package': package,
            'channels': info.channels,
            'rate': info.sampleRate,
          }),
        ),
      );
      await write('src/androidTest/assets/fixture.pcm', info.pcmSamples(wav));
      _check();
      onPhase('preparing');
      final child = _child = await Process.start(
        '$java/bin/java.exe',
        [
          '-cp',
          launcher.path,
          'org.gradle.launcher.GradleMain',
          '--offline',
          '--no-daemon',
          '--max-workers=1',
          '--console=plain',
          'connectedDebugAndroidTest',
        ],
        workingDirectory: scratch.path,
        environment: {
          'ANDROID_SERIAL': serial,
          'ANDROID_HOME': sdk,
          'ANDROID_SDK_ROOT': sdk,
          'GRADLE_USER_HOME': cache,
          'JAVA_HOME': java,
        },
      );
      // Read only the fixed runner markers. Device/Gradle output may contain
      // private diagnostics and must never reach the UI, logs, or receipt.
      var runningTest = false,
          ready = false,
          permitted = false,
          revoked = false,
          injecting = false;
      var pulses = 0;
      String? failure;
      void accept(String line) {
        if (line.contains('Starting 1 tests on')) runningTest = true;
        if (line.contains('UiAutomation') &&
            line.contains('already registered')) {
          failure = 'AUTOMATION_BUSY';
        }
        for (final code in [
          'AUTH',
          'WAIT',
          'RECORDING_LOST',
          'HEARTBEAT',
          'RPC',
          'RPC_UNAVAILABLE',
          'RPC_PERMISSION_DENIED',
          'RPC_UNAUTHENTICATED',
          'RPC_FAILED_PRECONDITION',
          'FORMAT',
          'CANCELLED',
        ]) {
          if (line.contains('CHECKER_VOICE_$code')) failure = code;
        }
      }

      Future<void> drain(Stream<List<int>> stream) => stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .forEach(accept);
      final pipes = Future.wait([drain(child.stdout), drain(child.stderr)]);
      int? exit;
      final finished = child.exitCode.then((code) {
        exit = code;
        return code;
      });
      final elapsed = Stopwatch()..start();
      while (exit == null) {
        _check();
        if (elapsed.elapsed > const Duration(minutes: 4)) {
          throw const FormatException('에뮬레이터 가상 마이크 세션이 제한 시간을 넘겼습니다.');
        }
        if (runningTest && !ready) {
          ready = await _privateCommand(serial, helper, [
            'test',
            '-f',
            'files/checker-ready',
          ]);
          if (ready) onPhase('awaiting-recording');
        }
        if (ready && !revoked) {
          final owns = await VoiceRecordingGuard(android)
              .targetIsRecording(serial, package);
          _check();
          if (owns) {
            permitted =
                await _privateCommand(serial, helper, [
                  'touch',
                  'files/checker-pulse-${++pulses}',
                ]) ||
                permitted;
            if (!injecting &&
                await _privateCommand(serial, helper, [
                  'test',
                  '-f',
                  'files/checker-injecting',
                ])) {
              injecting = true;
              onPhase('injecting');
            }
          } else if (permitted) {
            revoked = true;
            await _privateCommand(serial, helper, [
              'touch',
              'files/checker-owner-lost',
            ]);
          }
        }
        await Future.any([
          finished,
          Future<void>.delayed(
            Duration(milliseconds: ready && !revoked ? 80 : 350),
          ),
        ]);
      }
      await pipes;
      _check();
      if (exit != 0 || !await _confirmed(scratch)) {
        final message = switch (failure) {
          'AUTH' => '선택한 AVD에서 Android SDK가 가상 마이크 권한을 발급하지 않았습니다.',
          'WAIT' => '대기 시간 안에 대상 앱의 단독 녹음이 시작되지 않았습니다.',
          'RECORDING_LOST' => '전체 발화를 보내기 전에 대상 앱의 녹음이 종료됐습니다.',
          'HEARTBEAT' => '대상 앱의 녹음 상태를 제시간에 재확인할 수 없어 발화를 중단했습니다.',
          'AUTOMATION_BUSY' => '다른 기기 UI 자동화 세션과 충돌해 가상 마이크 계측이 종료됐습니다.',
          'RPC_UNAVAILABLE' => '게스트에서 에뮬레이터의 로컬 음성 서비스에 연결하지 못했습니다.',
          'RPC_PERMISSION_DENIED' ||
          'RPC_UNAUTHENTICATED' => '에뮬레이터가 SDK의 음성 입력 권한을 허용하지 않았습니다.',
          'RPC_FAILED_PRECONDITION' => '에뮬레이터에 가상 마이크를 등록할 수 없습니다.',
          'CANCELLED' => '가상 마이크 제어 연결이 끊어졌습니다.',
          'RPC' => '에뮬레이터가 전체 발화 수신을 확인하지 않았습니다.',
          _ => '가상 마이크 실행이 완료되지 않았습니다. Android SDK 인증 및 오프라인 도구 설치 상태를 확인하세요.',
        };
        throw FormatException(message);
      }
      onPhase('delivered');
    } finally {
      try {
        try {
          if (_child case final process?) {
            await (_childStop ??= _terminate(process));
          }
        } finally {
          // Normally UTP uninstalls this per-run, randomly named helper pair.
          if (_helper case final helper? when _serial != null) {
            for (final id in ['$helper.test', helper]) {
              try {
                await android.command(['-s', _serial!, 'uninstall', id]);
              } catch (_) {}
            }
          }
          if (scratch != null && await scratch.exists()) {
            await scratch.delete(recursive: true);
          }
        }
      } finally {
        _activeSerials.remove(serial);
        await lease?.close();
        _child = null;
        _childStop = null;
        _helper = _serial = null;
        _busy = false;
      }
    }
  }

  Future<bool> _confirmed(Directory project) async {
    final path = Directory(
      '${project.path}/build/outputs/androidTest-results/connected',
    );
    if (!await path.exists()) return false;
    final reports = await path
        .list(recursive: true, followLinks: false)
        .where((e) => e is File && e.path.endsWith('.xml'))
        .toList();
    if (reports.length != 1) return false;
    final f = reports.single as File;
    if (await f.length() > 1024 * 1024) return false;
    final suite = XmlDocument.parse(await f.readAsString()).rootElement;
    final cases = suite.findElements('testcase').toList();
    return suite.name.local == 'testsuite' &&
        suite.getAttribute('tests') == '1' &&
        suite.getAttribute('failures') == '0' &&
        suite.getAttribute('errors') == '0' &&
        cases.length == 1 &&
        cases.single.getAttribute('name') == 'sendProjectFixture' &&
        cases.single.getAttribute('classname') ==
            'studio.qachecker.emulatorvoice.VoiceInputTest' &&
        cases.single.childElements
            .where(
              (e) =>
                  const {'failure', 'error', 'skipped'}.contains(e.name.local),
            )
            .isEmpty;
  }

  Future<bool> _privateCommand(
    String serial,
    String helper,
    List<String> args,
  ) async {
    try {
      await android.command(['-s', serial, 'shell', 'run-as', helper, ...args]);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _check() {
    if (_cancelled) throw const VoicePlaybackCancelled();
  }

  Future<void> _terminate(Process process) async {
    final ended = await Future.any<bool>([
      process.exitCode.then((_) => true),
      Future<bool>.delayed(const Duration(milliseconds: 5), () => false),
    ]);
    if (!ended) {
      await Process.run(
        '${Platform.environment['SystemRoot']}/System32/taskkill.exe',
        ['/PID', process.pid.toString(), '/T', '/F'],
      );
      await process.exitCode.timeout(const Duration(seconds: 8));
    }
  }

  Future<void> cancel() async {
    _cancelled = true;
    if (_helper case final name? when _serial != null) {
      await _privateCommand(_serial!, name, ['touch', 'files/checker-stop']);
    }
    if (_child case final process?) await (_childStop ??= _terminate(process));
  }
}
