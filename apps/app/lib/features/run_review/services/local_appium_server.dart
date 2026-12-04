import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/engine_execution.dart';
import 'android_inspector_service.dart';

/// Starts the bundled Windows server on the first local Android run.
class LocalAppiumServer {
  LocalAppiumServer({AndroidInspectorService? inspector})
    : _inspector = inspector ?? AndroidInspectorService();
  final AndroidInspectorService _inspector;
  Process? _owned;
  bool _closed = false;
  Process? _starting;

  Future<void> ensureFor(
    Map<dynamic, dynamic> config,
    String executableDirectory,
  ) async {
    final endpoint = Uri.tryParse(config['endpoint']?.toString() ?? '');
    if (!Platform.isWindows ||
        endpoint == null ||
        endpoint.scheme != 'http' ||
        endpoint.host != '127.0.0.1' ||
        endpoint.port != 4723 ||
        !{'', '/'}.contains(endpoint.path) ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasQuery ||
        endpoint.hasFragment) {
      return;
    }
    if (_closed) throw const EngineException('엔진 연결이 종료되었습니다.');
    final caps = config['capabilities'];
    if (caps is Map &&
        caps['appium:uiautomator2ServerInstallTimeout'] == 120000 &&
        caps['appium:udid'] is String) {
      final devices = await _inspector.devices();
      final selected = devices
          .where((d) => d.serial == caps['appium:udid'])
          .firstOrNull;
      if (selected?.state != 'device') {
        throw EngineException(
          selected?.state == 'unauthorized'
              ? '선택한 실기기에서 USB 디버깅을 승인한 뒤 다시 실행하세요.'
              : '선택한 기기가 오프라인입니다. 실행 기기 줄에서 연결 상태를 확인하세요.',
        );
      }
      await _inspector.ensureUnlocked(selected!.serial);
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    client.findProxy = (_) => 'DIRECT';
    try {
      final request = await client.getUrl(endpoint.resolve('/status'));
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 3),
      );
      final bytes = await response
          .fold<List<int>>(<int>[], (bytes, chunk) {
            if (bytes.length + chunk.length > 65536) {
              throw const FormatException('Appium 상태 응답 크기 초과');
            }
            return bytes..addAll(chunk);
          })
          .timeout(const Duration(seconds: 3));
      final status = jsonDecode(utf8.decode(bytes));
      if (response.statusCode != 200 ||
          status is! Map ||
          status['value'] is! Map ||
          status['value']['ready'] != true) {
        throw const EngineException('로컬 4723 포트에서 Appium이 준비되지 않았습니다.');
      }
      return;
    } on SocketException {
      // Windows reports a closed loopback port with several socket codes.
      // The launcher probes it again and starts a server only on refusal.
    } on FormatException {
      throw const EngineException('로컬 4723 포트가 Appium 상태를 반환하지 않았습니다.');
    } on TimeoutException {
      throw const EngineException('로컬 Appium 상태 확인 시간이 초과되었습니다.');
    } finally {
      client.close(force: true);
    }

    final install = jsonDecode(
      await rootBundle.loadString('assets/desktop-installation.json'),
    );
    final portable = install['portable'] == true;
    final node = portable
        ? '$executableDirectory/runtime/node/node.exe'
        : install['nodePath'];
    Directory? root;
    if (portable) {
      root = Directory(executableDirectory);
    } else if (install['cliPath'] is String) {
      var directory = File(install['cliPath'] as String).parent;
      while (directory.parent.path != directory.path) {
        if (directory.uri.pathSegments.where((s) => s.isNotEmpty).last ==
                'desktop-engine' &&
            directory.parent.uri.pathSegments.where((s) => s.isNotEmpty).last ==
                '.local') {
          root = directory.parent.parent;
          break;
        }
        directory = directory.parent;
      }
    }
    final helper = root == null
        ? null
        : File('${root.path}/scripts/start-android-qa.mjs');
    if (node is! String ||
        helper == null ||
        !await helper.exists() ||
        !await File(node).exists()) {
      throw const EngineException(
        'Appium 실행 도구를 찾을 수 없습니다. Android QA 배포 패키지를 확인하세요.',
      );
    }
    if (_closed) throw const EngineException('엔진 연결이 종료되었습니다.');
    final process = await Process.start(node, [helper.path, '--serve-stdio']);
    if (_closed) {
      process.kill();
      throw const EngineException('엔진 연결이 종료되었습니다.');
    }
    _owned = process;
    _starting = process;
    final ready = Completer<void>();
    String? diagnostic;
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (line.isNotEmpty && line.length <= 500) diagnostic = line;
        }, onError: (Object _) {});
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (line == 'CHECKER_APPIUM_READY' && !ready.isCompleted) {
            ready.complete();
          }
        }, onError: (Object _) {});
    unawaited(
      process.exitCode.then((_) {
        if (identical(_owned, process)) _owned = null;
        if (!ready.isCompleted) {
          ready.completeError(
            EngineException(
              diagnostic ??
                  'Appium 시작에 실패했습니다. Android SDK와 배포 패키지의 Android 도구를 확인하세요.',
            ),
          );
        }
      }),
    );
    try {
      await ready.future.timeout(const Duration(seconds: 90));
    } on TimeoutException {
      process.kill();
      throw const EngineException('로컬 Appium 시작 시간이 초과되었습니다.');
    } finally {
      if (identical(_starting, process)) _starting = null;
    }
  }

  void cancelStartup() => _starting?.kill();

  void dispose() {
    _closed = true;
    _owned?.kill();
    _owned = null;
  }
}
