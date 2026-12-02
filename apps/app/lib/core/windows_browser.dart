import 'dart:async';
import 'dart:io';

Future<void> openWindowsBrowser(String url) async {
  if (!Platform.isWindows) {
    throw const FormatException('현재 기본 브라우저 실행은 Windows Desktop에서 지원합니다.');
  }
  final process = await Process.start('rundll32.exe', [
    'url.dll,FileProtocolHandler',
    url,
  ], runInShell: false);
  unawaited(process.stdout.drain<void>());
  unawaited(process.stderr.drain<void>());
}
