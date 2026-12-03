import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:xml/xml.dart';

typedef AndroidDevice = ({String serial, String state, String model});
typedef _AndroidActivity = ({
  String package,
  String component,
  String user,
  String record,
});

enum AndroidSelectorStrategy { id, accessibilityId }

typedef AndroidSelector = ({AndroidSelectorStrategy strategy, String value});
typedef DeviceScreen = ({
  String serial,
  String package,
  DateTime captured,
  Uint8List png,
  List<AndroidSelector> selectors,
  String display,
});

extension AndroidScreenResourceIds on DeviceScreen {
  Iterable<String> get ids => selectors
      .where((s) => s.strategy == AndroidSelectorStrategy.id)
      .map((s) => s.value);
}

class AndroidInspectorService {
  static final _packageName = RegExp(
    r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)*$',
  );
  static bool validPackage(String value) =>
      _packageName.hasMatch(value) && value.length <= 255;

  String _adb() {
    final env = Platform.environment;
    final exe = Platform.isWindows ? 'adb.exe' : 'adb';
    for (final base in [
      for (final key in ['ANDROID_HOME', 'ANDROID_SDK_ROOT'])
        if (env[key] case final String sdk) '$sdk/platform-tools',
      if (env['LOCALAPPDATA'] case final String local)
        '$local/Android/Sdk/platform-tools',
      ...?env['PATH']?.split(Platform.isWindows ? ';' : ':'),
    ]) {
      final clean = base.replaceAll('"', '');
      final file = File('$clean/$exe');
      if (clean.isNotEmpty &&
          Directory(clean).isAbsolute &&
          file.existsSync()) {
        return file.path;
      }
    }
    throw const FormatException(
      'Android SDK Platform Tools에서 ADB를 찾을 수 없습니다. ANDROID_HOME을 확인하세요.',
    );
  }

  Future<Uint8List> command(
    List<String> args, {
    int limit = 4 * 1024 * 1024,
  }) async {
    final process = await Process.start(_adb(), args, runInShell: false);
    Future<Uint8List> collect(Stream<List<int>> stream, int max) async {
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in stream) {
        if (bytes.length + chunk.length > max) {
          process.kill();
          throw const FormatException('기기 응답이 크기 제한을 초과했습니다.');
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    }

    final installing = args.length >= 3 && args[2] == 'install';
    var timedOut = false;
    final timeout = Timer(
      installing ? const Duration(minutes: 5) : const Duration(seconds: 25),
      () {
        timedOut = true;
        process.kill();
      },
    );
    try {
      final (out, err, status) = await (
        collect(process.stdout, limit),
        collect(process.stderr, 64 * 1024),
        process.exitCode,
      ).wait;
      if (timedOut) {
        throw FormatException(
          installing
              ? 'APK 설치 응답 시간이 초과되었습니다. 재시도하기 전에 기기에서 설치 상태를 확인하세요.'
              : '기기 응답 시간이 초과되었습니다. 연결을 확인하세요.',
        );
      }
      if (status != 0) {
        final message = utf8
            .decode(err.isEmpty && installing ? out : err, allowMalformed: true)
            .trim();
        throw FormatException(
          'ADB 요청 실패 ($status). ${message.isEmpty ? "기기 연결·USB 디버깅 승인을 확인하세요." : message}',
        );
      }
      return out;
    } finally {
      timeout.cancel();
    }
  }

  static List<AndroidDevice> parseDevices(String output) {
    final result = <AndroidDevice>[];
    for (final line in const LineSplitter().convert(output)) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length < 2 || parts[0] == 'List' || parts[0].startsWith('*')) {
        continue;
      }
      final model = parts.where((v) => v.startsWith('model:')).firstOrNull;
      result.add((
        serial: parts[0],
        state: parts[1],
        model: model?.substring(6) ?? '',
      ));
    }
    return result;
  }

  Future<List<AndroidDevice>> devices() async => parseDevices(
    utf8.decode(await command(['devices', '-l']), allowMalformed: true),
  );

  Future<String?> chooseApk() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'Android APK', extensions: ['apk']),
      ],
    );
    return file?.path;
  }

  Future<String> apkDigest(String path) async {
    final file = File(path);
    if (!file.isAbsolute ||
        !path.toLowerCase().endsWith('.apk') ||
        !await file.exists() ||
        await file.length() == 0) {
      throw const FormatException('설치할 단일 APK 파일을 다시 선택하세요.');
    }
    return (await sha256.bind(file.openRead()).first).toString();
  }

  Future<void> installApk(String serial, String path) async {
    final connected = await devices();
    if (!connected.any((d) => d.serial == serial && d.state == 'device')) {
      throw const FormatException('선택한 기기 연결과 USB 디버깅 승인을 확인하고 기기를 다시 선택하세요.');
    }
    try {
      final result = utf8.decode(
        await command(['-s', serial, 'install', '-r', path]),
        allowMalformed: true,
      );
      if (!const LineSplitter()
          .convert(result)
          .any((line) => line.trim() == 'Success')) {
        throw FormatException(
          result.trim().isEmpty ? '설치 결과를 확인할 수 없습니다.' : result.trim(),
        );
      }
    } on FormatException catch (e) {
      final detail = e.message;
      final guidance = switch (detail) {
        _ when detail.contains('UPDATE_INCOMPATIBLE') =>
          '현재 설치된 앱과 같은 서명 키의 APK를 선택하세요.',
        _ when detail.contains('VERSION_DOWNGRADE') =>
          '기존 앱 이상의 버전 코드로 빌드한 APK를 선택하세요.',
        _ when detail.contains('MISSING_SPLIT') =>
          '해당 기기용 단일 APK 또는 universal APK를 선택하세요.',
        _
            when detail.contains('NO_MATCHING_ABIS') ||
                detail.contains('OLDER_SDK') =>
          '기기의 CPU와 Android 버전을 지원하는 APK를 선택하세요.',
        _ when detail.contains('USER_RESTRICTED') =>
          '기기 화면의 USB 설치 허용과 관리 정책을 확인하세요.',
        _ => '',
      };
      throw FormatException(
        [detail, if (guidance.isNotEmpty) guidance].join('\n'),
      );
    }
  }

  static String foregroundPackage(String output) =>
      _foregroundActivity(output).package;

  static _AndroidActivity _foregroundActivity(String output) {
    for (final pattern in [
      r'(?:mTopResumedActivity|topResumedActivity|mResumedActivity)',
      r'ResumedActivity',
    ]) {
      final records =
          RegExp(
                '^\\s*$pattern\\s*[:=]\\s*ActivityRecord\\{(\\S+)[^\\r\\n]*?\\b(u\\d+)\\s+([A-Za-z][A-Za-z0-9_.]*)/([^\\s}]+)',
                multiLine: true,
              )
              .allMatches(output)
              .map(
                (m) => (
                  record: m[1]!,
                  user: m[2]!,
                  package: m[3]!,
                  component: m[4]!,
                ),
              )
              .toSet();
      if (records.length == 1) return records.single;
      if (records.length > 1) break;
    }
    throw const FormatException(
      '전면 앱을 한 개로 확인할 수 없습니다. 기기 잠금을 풀고 단일 창에서 대상 앱을 여세요.',
    );
  }

  Future<String> foreground(String serial) async =>
      (await _resumed(serial)).package;

  Future<_AndroidActivity> _resumed(String serial) async => _foregroundActivity(
    utf8.decode(
      await command([
        '-s',
        serial,
        'shell',
        'dumpsys',
        'activity',
        'activities',
      ]),
      allowMalformed: true,
    ),
  );

  static List<AndroidSelector> uniqueSelectors(String source, String package) {
    final counts = <AndroidSelector, int>{};
    final document = XmlDocument.parse(source);
    if (document.rootElement.name.local != 'hierarchy') {
      throw const FormatException('Android 화면 요소를 읽을 수 없습니다.');
    }
    final owned = <AndroidSelector>{};
    for (final node in document.findAllElements('node')) {
      final eligible =
          node.getAttribute('package') == package &&
          node.getAttribute('password') != 'true';
      for (final (strategy, attribute) in const [
        (AndroidSelectorStrategy.id, 'resource-id'),
        (AndroidSelectorStrategy.accessibilityId, 'content-desc'),
      ]) {
        final value = node.getAttribute(attribute);
        if (value == null || value.trim().isEmpty || value.length > 4096) {
          continue;
        }
        final selector = (strategy: strategy, value: value);
        counts[selector] = (counts[selector] ?? 0) + 1;
        if (eligible) owned.add(selector);
      }
    }
    return owned.where((s) => counts[s] == 1).toList()..sort(
      (a, b) => a.strategy == b.strategy
          ? a.value.compareTo(b.value)
          : a.strategy.index.compareTo(b.strategy.index),
    );
  }

  Future<DeviceScreen> inspect(String serial, String package) async {
    if (!validPackage(package)) {
      throw const FormatException('올바른 앱 패키지명을 입력하세요.');
    }
    final activity = await _resumed(serial);
    if (activity.package != package) {
      throw FormatException('기기에 $package 앱을 단독으로 띄운 뒤 다시 확인하세요.');
    }
    Future<void> match() async {
      if (await _resumed(serial) != activity) {
        throw FormatException('$package 화면이 촬영 중 바뀌었습니다. 다시 검사하세요.');
      }
    }

    Future<String> displayProfile() async {
      Future<String> read(List<String> args) async => utf8
          .decode(
            await command(['-s', serial, 'shell', ...args]),
            allowMalformed: true,
          )
          .trim();
      final values = await Future.wait([
        read(['am', 'get-config']),
        read(['getprop', 'ro.build.fingerprint']),
        read(['settings', 'get', 'system', 'font_scale']),
      ]);
      final config = RegExp(
        r'^config:\s*(.+)$',
        multiLine: true,
      ).firstMatch(values[0])?.group(1)?.trim();
      if (config == null ||
          config.isEmpty ||
          values[1].isEmpty ||
          values[2].isEmpty) {
        return '';
      }
      return jsonEncode([
        config,
        values[1],
        values[2] == 'null' ? '1.0' : values[2],
      ]);
    }

    final display = await displayProfile();
    final nonce = Random.secure().nextInt(1 << 30);
    final tmp =
        '/data/local/tmp/automated-qa-${DateTime.now().microsecondsSinceEpoch}-$nonce.xml';
    late List<AndroidSelector> selectors;
    try {
      await command(['-s', serial, 'shell', 'uiautomator', 'dump', tmp]);
      final raw = await command(['-s', serial, 'exec-out', 'cat', tmp]);
      selectors = uniqueSelectors(utf8.decode(raw), package);
    } finally {
      await command(['-s', serial, 'shell', 'rm', '-f', tmp]);
    }
    await match();
    final png = await command([
      '-s',
      serial,
      'exec-out',
      'screencap',
      '-p',
    ], limit: 32 * 1024 * 1024);
    if (png.length < 33 ||
        ByteData.sublistView(png).getUint32(0) != 0x89504e47 ||
        ByteData.sublistView(png).getUint32(4) != 0x0d0a1a0a ||
        ByteData.sublistView(png).getUint32(png.length - 8) != 0x49454e44) {
      throw const FormatException('기기에서 완성된 PNG를 받지 못했습니다.');
    }
    await match();
    final finalDisplay = await displayProfile();
    if (display != finalDisplay) {
      throw const FormatException('화면 표시 조건이 바뀌었습니다. 다시 검사하세요.');
    }
    return (
      serial: serial,
      package: package,
      captured: DateTime.now().toUtc(),
      png: png,
      selectors: selectors,
      display: display,
    );
  }
}
