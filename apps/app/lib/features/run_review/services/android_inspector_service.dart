import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:xml/xml.dart';

import 'android_golden_service.dart';

import 'android_recording_segment.dart';

typedef AndroidDevice = ({String serial, String state, String model});

/// Cancels the active ADB client for one device scan or preview frame.
class AndroidDeviceScan {
  bool _cancelled = false;
  void Function()? _stop;

  void cancel() {
    _cancelled = true;
    _stop?.call();
    _stop = null;
  }

  void _check() {
    if (_cancelled) throw const FormatException('기기 조회가 취소되었습니다.');
  }
}

class AndroidHierarchyInterrupted extends FormatException {
  const AndroidHierarchyInterrupted()
    : super('Android에서 화면 요소 조회가 중단되었습니다. 현재 화면과 동시에 실행 중인 검사 상태를 확인하세요.');
}

typedef AndroidApkInfo = ({
  String package,
  String versionName,
  String versionCode,
});
typedef _AndroidActivity = ({
  String package,
  String component,
  String user,
  String record,
});

enum AndroidSelectorStrategy { id, accessibilityId }

typedef AndroidSelector = ({AndroidSelectorStrategy strategy, String value});

enum AndroidTextField {
  visibleText('화면 문구', 'text'),
  accessibilityLabel('접근성 문구', 'content-desc');

  const AndroidTextField(this.label, this.attribute);
  final String label, attribute;
}

enum AndroidTextStatus {
  matched,
  mismatched,
  notFound,
  ambiguous,
  wrongApp,
  screenChanged,
  protectedElement,
  unavailableText,
}

class AndroidTextObservation {
  AndroidTextObservation(
    this.status,
    this.expected,
    this.foregroundPackage, {
    this.actual,
    this.elementClass,
    this.matches = 0,
    this.field = AndroidTextField.visibleText,
    this.targetTreeVisible = true,
  }) : observedAt = DateTime.now().toUtc();

  final AndroidTextStatus status;
  final AndroidTextField field;
  final bool targetTreeVisible;
  final String expected, foregroundPackage;
  final String? actual, elementClass;
  final int matches;
  final DateTime observedAt;
}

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
  static final _previewScanKey = Object();
  static final _packageName = RegExp(
    r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)*$',
  );
  static bool validPackage(String value) =>
      _packageName.hasMatch(value) && value.length <= 255;

  Iterable<String> get _sdkRoots sync* {
    final env = Platform.environment;
    for (final key in ['ANDROID_HOME', 'ANDROID_SDK_ROOT']) {
      final value = env[key];
      if (value != null && Directory(value).isAbsolute) yield value;
    }
    if (env['LOCALAPPDATA'] case final String local) yield '$local/Android/Sdk';
    if (env['HOME'] case final String home) {
      yield Platform.isMacOS
          ? '$home/Library/Android/sdk'
          : '$home/Android/Sdk';
    }
  }

  String _adb() {
    final env = Platform.environment;
    final exe = Platform.isWindows ? 'adb.exe' : 'adb';
    for (final base in [
      for (final sdk in _sdkRoots) '$sdk/platform-tools',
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

  Future<Uint8List> command(List<String> args, {int limit = 4 * 1024 * 1024}) {
    final scan = Zone.current[_previewScanKey];
    return _runTool(
      _adb(),
      args,
      limit: limit,
      scan: scan is AndroidDeviceScan ? scan : null,
    );
  }

  Future<Uint8List> _runTool(
    String executable,
    List<String> args, {
    required int limit,
    Duration? timeout,
    AndroidDeviceScan? scan,
  }) async {
    scan?._check();
    final process = await Process.start(executable, args, runInShell: false);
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
    final timer = Timer(
      timeout ??
          (installing
              ? const Duration(minutes: 5)
              : const Duration(seconds: 25)),
      () {
        timedOut = true;
        process.kill();
      },
    );
    if (scan != null) {
      scan._stop = () {
        timer.cancel();
        process.kill();
      };
      if (scan._cancelled) scan.cancel();
    }
    try {
      final (out, err, status) = await (
        collect(process.stdout, limit),
        collect(process.stderr, 64 * 1024),
        process.exitCode,
      ).wait;
      scan?._check();
      if (timedOut) {
        throw FormatException(
          installing
              ? 'APK 설치 응답 시간이 초과되었습니다. 재시도하기 전에 기기에서 설치 상태를 확인하세요.'
              : '기기 응답 시간이 초과되었습니다. 연결을 확인하세요.',
        );
      }
      if (status != 0) {
        if (status == 137 &&
            args.length == 6 &&
            args[2] == 'shell' &&
            args[3] == 'uiautomator' &&
            args[4] == 'dump') {
          throw const AndroidHierarchyInterrupted();
        }
        final message = utf8
            .decode(err.isEmpty && installing ? out : err, allowMalformed: true)
            .trim();
        throw FormatException(
          'ADB 요청 실패 ($status). ${message.isEmpty ? "기기 연결·USB 디버깅 승인을 확인하세요." : message}',
        );
      }
      return out;
    } finally {
      timer.cancel();
      scan?._stop = null;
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

  Future<List<AndroidDevice>> devices({AndroidDeviceScan? scan}) async {
    const args = ['devices', '-l'];
    final bytes = scan == null
        ? await command(args)
        : await _runTool(_adb(), args, limit: 1024 * 1024, scan: scan);
    return parseDevices(utf8.decode(bytes, allowMalformed: true));
  }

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

  static AndroidApkInfo? parseApkBadging(String output) {
    final line = const LineSplitter()
        .convert(output)
        .where((s) => s.startsWith("package: name='"))
        .firstOrNull;
    if (line == null) return null;
    final name = RegExp(r"^package: name='([^']+)'").firstMatch(line)?[1];
    if (name == null || !validPackage(name)) return null;
    final code =
        RegExp(r" versionCode='([0-9]{1,20})'").firstMatch(line)?[1] ?? '';
    final version =
        RegExp(r" versionName='([^'\x00-\x1f\x7f]{0,128})'")
            .firstMatch(line)?[1] ??
        '';
    return (package: name, versionCode: code, versionName: version);
  }

  Future<AndroidApkInfo?> apkInfo(String path) async {
    final apk = File(path);
    if (!apk.isAbsolute ||
        !path.toLowerCase().endsWith('.apk') ||
        !await apk.exists()) {
      return null;
    }
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    for (final sdk in _sdkRoots.toSet()) {
      try {
        final builds = Directory('$sdk/build-tools');
        if (!await builds.exists()) continue;
        final versions =
            (await builds
                  .list(followLinks: false)
                  .where((f) => f is Directory)
                  .toList())
              ..sort((a, b) => b.path.compareTo(a.path));
        for (final version in versions) {
          for (final name in ['aapt2', 'aapt']) {
            final tool = File(
              '${version.path}/$name${Platform.isWindows ? '.exe' : ''}',
            );
            if (!await tool.exists()) continue;
            final remaining = deadline.difference(DateTime.now());
            if (remaining <= Duration.zero) return null;
            try {
              final bytes = await _runTool(
                tool.path,
                ['dump', 'badging', path],
                limit: 2 * 1024 * 1024,
                timeout: remaining,
              );
              final info = parseApkBadging(
                utf8.decode(bytes, allowMalformed: true),
              );
              if (info != null) return info;
            } on ProcessException {
              continue;
            } on FormatException {
              continue;
            } on ParallelWaitError {
              continue;
            }
          }
        }
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }

  Future<void> _requireDevice(String serial) async {
    final connected = await devices();
    if (!connected.any((d) => d.serial == serial && d.state == 'device')) {
      throw const FormatException('선택한 기기 연결과 USB 디버깅 승인을 확인하고 기기를 다시 선택하세요.');
    }
  }

  Future<void> installApk(String serial, String path) async {
    await _requireDevice(serial);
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

  Future<void> openInstalledApp(String serial, String package) async {
    if (!validPackage(package)) {
      throw const FormatException('설치한 앱의 패키지를 확인하세요.');
    }
    await _requireDevice(serial);
    const intent = [
      '-a',
      'android.intent.action.MAIN',
      '-c',
      'android.intent.category.LAUNCHER',
    ];
    final shell = ['-s', serial, 'shell'];
    final resolved = utf8.decode(
      await command([
        ...shell,
        'cmd',
        'package',
        'resolve-activity',
        '--brief',
        '--user',
        'current',
        ...intent,
        '-p',
        package,
      ], limit: 64 * 1024),
      allowMalformed: true,
    );
    final rows = const LineSplitter().convert(resolved).map((s) => s.trim());
    final components = rows
        .where(
          RegExp(r'^[A-Za-z][A-Za-z0-9_.]*/\.?[A-Za-z_$][A-Za-z0-9_.$]*$')
              .hasMatch,
        )
        .toSet();
    final component = components.singleOrNull;
    if (component == null || !component.startsWith('$package/')) {
      throw FormatException(
        '현재 Android 사용자에서 $package 앱의 단일 런처를 확인하지 못했습니다. '
        '${components.isEmpty ? "Android가 실행 대상을 반환하지 않았습니다." : "동일 패키지의 실행 대상이 필요합니다."}',
      );
    }
    // adb shell joins arguments remotely. Quote a Java inner-class name containing a dollar sign.
    final argument = component.contains(r'$') ? "'$component'" : component;
    final response = utf8.decode(
      await command([
        ...shell,
        'am',
        'start',
        '-W',
        '--user',
        'current',
        ...intent,
        '-n',
        argument,
      ], limit: 64 * 1024),
      allowMalformed: true,
    );
    final output = const LineSplitter()
        .convert(response)
        .map((s) => s.trim())
        .toList();
    final status = output
        .where((s) => s.startsWith('Status:'))
        .firstOrNull
        ?.substring(7)
        .trim()
        .toLowerCase();
    final failed = output.any(
      (s) => RegExp(
        r'^(?:Error\b|Exception\b|SecurityException\b)',
        caseSensitive: false,
      ).hasMatch(s),
    );
    if (failed || (status != null && status != 'ok' && status != 'timeout')) {
      final reason =
          response.contains('Permission Denial') ||
              response.contains('SecurityException')
          ? 'Android 권한 거부'
          : response.contains('does not exist')
          ? '컴포넌트 없음'
          : response.contains('unable to resolve')
          ? '인텐트 해석 실패'
          : 'Android 시작 오류';
      throw FormatException('런처 $component · $reason');
    }
    final observed = await foreground(serial);
    if (observed != package) {
      throw FormatException(
        '전면 앱이 설치한 앱과 다릅니다. 현재 $observed · 런처 $component'
        '${status == 'timeout' ? ' · Android 시작 대기 시간 초과' : ''}',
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

  Future<void> scrollList(DeviceScreen screen, {required bool forward}) async {
    final (width, height) = AndroidGoldenService.size(screen.png);
    final original = await _resumed(screen.serial);
    if (original.package != screen.package) {
      throw const FormatException('검사한 앱을 다시 열고 화면을 확인하세요.');
    }
    final bounds = RegExp(r'^\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]$');
    final regions = <({int left, int top, int right, int bottom})>[];
    for (final node in _nodes(await _readHierarchy(screen.serial))) {
      if (node.getAttribute('package') != screen.package ||
          node.getAttribute('scrollable') != 'true' ||
          node.getAttribute('enabled') == 'false' ||
          node.getAttribute('displayed') == 'false' ||
          node.getAttribute('class')?.endsWith('HorizontalScrollView') ==
              true) {
        continue;
      }
      final match = bounds.firstMatch(node.getAttribute('bounds') ?? '');
      if (match == null) continue;
      final left = int.parse(match[1]!).clamp(0, width);
      final top = int.parse(match[2]!).clamp(0, height);
      final right = int.parse(match[3]!).clamp(0, width);
      final bottom = int.parse(match[4]!).clamp(0, height);
      if (right - left >= 48 && bottom - top >= 96) {
        regions.add((left: left, top: top, right: right, bottom: bottom));
      }
    }
    if (regions.isEmpty) {
      throw const FormatException('이 화면에서 세로로 이동할 목록을 찾지 못했습니다.');
    }
    int area(({int left, int top, int right, int bottom}) r) =>
        (r.right - r.left) * (r.bottom - r.top);
    regions.sort((a, b) => area(b).compareTo(area(a)));
    final region = regions.first;
    if (regions
        .skip(1)
        .any((other) => other != region && area(region) == area(other))) {
      throw const FormatException(
        '같은 크기의 목록이 여러 개입니다. 원하는 목록을 단독으로 연 뒤 다시 검사하세요.',
      );
    }
    final x = (region.left + region.right) ~/ 2;
    final inset = (region.bottom - region.top) ~/ 5;
    final top = region.top + inset, bottom = region.bottom - inset;
    await verifyJourneySurface(
      screen.serial,
      screen.package,
      checkFields: false,
    );
    if (await _resumed(screen.serial) != original) {
      throw const FormatException('검사 중 화면이 바뀌었습니다. 다시 검사하세요.');
    }
    await command([
      '-s',
      screen.serial,
      'shell',
      'input',
      'swipe',
      '$x',
      '${forward ? bottom : top}',
      '$x',
      '${forward ? top : bottom}',
      '420',
    ]);
  }

  Future<AndroidRecordingSegment> beginJourneySegment(
    String serial,
    String token,
    int seconds,
  ) => AdbRecordingSegment.start(_adb(), command, serial, token, seconds);

  Future<void> verifyJourneySurface(
    String serial,
    String package, {
    bool checkFields = true,
  }) async {
    if (!validPackage(package) || await foreground(serial) != package) {
      throw const FormatException('잠금 또는 다른 앱 화면에서 녹화를 중지합니다.');
    }
    final windows = utf8.decode(
      await command(['-s', serial, 'shell', 'dumpsys', 'window', 'windows']),
      allowMalformed: true,
    );
    final focusedWindow = RegExp(
      r'\bmCurrentFocus=Window\{[^\r\n}]*?\bu\d+\s+([A-Za-z][A-Za-z0-9_.]*)/',
    );
    final focus = focusedWindow.allMatches(windows).map((m) => m[1]).toSet();
    // Several Android releases expose mCurrentFocus only in the displays dump.
    if (focus.isEmpty) {
      final displays = utf8.decode(
        await command(['-s', serial, 'shell', 'dumpsys', 'window', 'displays']),
        allowMalformed: true,
      );
      focus.addAll(focusedWindow.allMatches(displays).map((m) => m[1]));
    }
    if (focus.length != 1 || focus.single != package) {
      throw const FormatException('현재 입력 창이 대상 앱인지 확인할 수 없어 녹화를 중지합니다.');
    }
    final ime = utf8.decode(
      await command(['-s', serial, 'shell', 'dumpsys', 'input_method']),
      allowMalformed: true,
    );
    final currentEditor =
        RegExp(
          r'\bm(?:CurAttribute|CurrentEditorInfo)[:=][^\n]*(?:\n[^\n]*){0,2}',
        ).firstMatch(ime)?[0] ??
        '';
    final type = RegExp(r'\binputType=0x([0-9a-fA-F]+)')
        .firstMatch(currentEditor)?[1];
    final variation = (int.tryParse(type ?? '', radix: 16) ?? 0) & 0xfff;
    if (!RegExp(r'\bmInputShown=false\b').hasMatch(ime) ||
        RegExp(r'\bmInputShown=true\b').hasMatch(ime) ||
        const {0x81, 0x91, 0xe1, 0x12, 0x21, 0xd1}.contains(variation)) {
      throw const FormatException('키보드 또는 입력 화면에서는 기록을 보존하지 않습니다.');
    }
    if (checkFields) {
      final nodes = _nodes(await _readHierarchy(serial)).toList();
      if (!nodes.any((n) => n.getAttribute('package') == package) ||
          nodes.any(
            (n) =>
                n.getAttribute('password') == 'true' ||
                n.getAttribute('class')?.endsWith('EditText') == true ||
                (n.getAttribute('package')?.isNotEmpty == true &&
                    n.getAttribute('package') != package),
          )) {
        throw const FormatException(
          '대상 앱의 단독 화면을 확인할 수 없거나 민감한 입력란이 있어 기록을 보존하지 않습니다.',
        );
      }
    }
  }

  Future<Uint8List> journeyFailurePng(String serial, String package) async {
    await verifyJourneySurface(serial, package);
    final png = await _capturePng(serial);
    await verifyJourneySurface(serial, package);
    return png;
  }

  /// Returns a transient target-app frame. Mosaic callers downsample it before
  /// display. Only explicit full-resolution previews inspect editable fields.
  Future<Uint8List> previewPng(
    String serial,
    String package, {
    bool mosaic = true,
    AndroidDeviceScan? scan,
  }) => runZoned(() async {
    scan?._check();
    if (serial.trim().isEmpty || !validPackage(package)) {
      throw const FormatException('미리 볼 기기와 대상 앱을 선택하세요.');
    }
    await verifyJourneySurface(serial, package, checkFields: !mosaic);
    scan?._check();
    final png = await _capturePng(serial);
    scan?._check();
    AndroidGoldenService.size(png);
    final data = ByteData.sublistView(png);
    if (data.getUint32(8) != 13 || data.getUint32(12) != 0x49484452) {
      throw const FormatException('기기 미리보기 PNG 헤더가 손상되었습니다.');
    }
    var offset = 33;
    var hasPixels = false, completed = false;
    while (offset + 12 <= png.length) {
      final length = data.getUint32(offset), type = data.getUint32(offset + 4);
      offset += length + 12;
      if (offset > png.length) break;
      if (type == 0x49444154 && length > 0) hasPixels = true;
      if (type == 0x49454e44) {
        completed = length == 0 && offset == png.length;
        break;
      }
    }
    if (!hasPixels || !completed) {
      throw const FormatException('기기 미리보기 PNG를 끝까지 받지 못했습니다.');
    }
    await verifyJourneySurface(serial, package, checkFields: !mosaic);
    scan?._check();
    return png;
  }, zoneValues: {_previewScanKey: scan});

  Future<Uint8List> _capturePng(String serial) async {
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
      throw const FormatException('완성된 기기 화면 PNG를 받지 못했습니다.');
    }
    return png;
  }

  Future<void> ensureUnlocked(String serial) async {
    final policy = utf8.decode(
      await command(['-s', serial, 'shell', 'dumpsys', 'window', 'policy']),
      allowMalformed: true,
    );
    if (RegExp(
      r'^\s*(?:mShowingLockscreen|mInputRestricted)\s*=\s*true\s*$',
      multiLine: true,
    ).hasMatch(policy)) {
      throw const FormatException('기기가 잠겨 있습니다. 휴대전화에서 잠금을 풀고 검사할 앱을 여세요.');
    }
  }

  Future<_AndroidActivity> _resumed(String serial) async {
    await ensureUnlocked(serial);
    return _foregroundActivity(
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
  }

  static Iterable<XmlElement> _nodes(String source) {
    try {
      final document = XmlDocument.parse(source);
      if (document.rootElement.name.local == 'hierarchy') {
        return document.findAllElements('node');
      }
    } on XmlException {
      throw const FormatException(
        'Android 화면 요소 XML을 읽을 수 없습니다. 화면을 다시 확인하세요.',
      );
    }
    throw const FormatException('Android 화면 요소를 읽을 수 없습니다.');
  }

  Future<String> _readHierarchy(String serial) async {
    try {
      return await _dumpHierarchy(serial);
    } on AndroidHierarchyInterrupted {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      return _dumpHierarchy(serial);
    }
  }

  Future<String> _dumpHierarchy(String serial) async {
    final nonce = Random.secure().nextInt(1 << 30);
    final tmp =
        '/data/local/tmp/automated-qa-${DateTime.now().microsecondsSinceEpoch}-$nonce.xml';
    try {
      await command(['-s', serial, 'shell', 'uiautomator', 'dump', tmp]);
      return utf8.decode(await command(['-s', serial, 'exec-out', 'cat', tmp]));
    } finally {
      // A cancelled preview still removes its one private UI dump.
      await runZoned(
        () => command(['-s', serial, 'shell', 'rm', '-f', tmp]),
        zoneValues: {_previewScanKey: false},
      );
    }
  }

  static List<AndroidSelector> uniqueSelectors(String source, String package) {
    final counts = <AndroidSelector, int>{};
    final owned = <AndroidSelector>{};
    for (final node in _nodes(source)) {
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

  Future<AndroidTextObservation> checkCurrentText(
    String serial,
    String package,
    AndroidSelector selector,
    String expected, {
    AndroidTextField field = AndroidTextField.visibleText,
  }) async {
    if (!validPackage(package) ||
        selector.value.trim().isEmpty ||
        selector.value.length > 4096 ||
        expected.trim().isEmpty ||
        expected.length > 4096) {
      throw const FormatException('대상 앱, 선택한 요소와 기대 문구를 확인하세요.');
    }
    AndroidTextObservation observed(
      AndroidTextStatus status, {
      String? foreground,
      String? actual,
      String? elementClass,
      int matches = 0,
      bool targetTreeVisible = true,
    }) => AndroidTextObservation(
      status,
      expected,
      foreground ?? package,
      field: field,
      actual: actual,
      elementClass: elementClass,
      matches: matches,
      targetTreeVisible: targetTreeVisible,
    );
    final before = await _resumed(serial);
    if (before.package != package) {
      return observed(AndroidTextStatus.wrongApp, foreground: before.package);
    }
    final xml = await _readHierarchy(serial);
    final after = await _resumed(serial);
    if (after.package != package) {
      return observed(AndroidTextStatus.wrongApp, foreground: after.package);
    }
    if (before != after) {
      return observed(AndroidTextStatus.screenChanged);
    }
    final attribute = selector.strategy == AndroidSelectorStrategy.id
        ? 'resource-id'
        : 'content-desc';
    final nodes = _nodes(xml).toList();
    // A system overlay can hide the app tree while its activity still reports
    // resumed. A missing target in that snapshot cannot establish absence.
    if (!nodes.any((node) => node.getAttribute('package') == package)) {
      return observed(AndroidTextStatus.notFound, targetTreeVisible: false);
    }
    final matches = nodes
        .where((node) => node.getAttribute(attribute) == selector.value)
        .toList();
    if (!matches.any((node) => node.getAttribute('package') == package)) {
      return observed(AndroidTextStatus.notFound);
    }
    if (matches.length != 1) {
      return observed(AndroidTextStatus.ambiguous, matches: matches.length);
    }
    final node = matches.single, elementClass = node.getAttribute('class');
    if (node.getAttribute('password') == 'true') {
      return observed(
        AndroidTextStatus.protectedElement,
        elementClass: elementClass,
        matches: 1,
      );
    }
    final actual = node.getAttribute(field.attribute);
    return observed(
      actual == null
          ? AndroidTextStatus.unavailableText
          : actual == expected
          ? AndroidTextStatus.matched
          : AndroidTextStatus.mismatched,
      actual: actual,
      elementClass: elementClass,
      matches: 1,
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
    final selectors = uniqueSelectors(await _readHierarchy(serial), package);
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
