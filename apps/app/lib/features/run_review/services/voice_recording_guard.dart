import 'dart:convert';

import 'android_inspector_service.dart';

/// The active recording list is distinct from AudioService's historical event
/// log. Historical starts cannot establish which app owns the microphone now.
class VoiceRecordingGuard {
  VoiceRecordingGuard(this.device);
  final AndroidInspectorService device;

  static bool isDedicatedEmulator(String serial) {
    final port = RegExp(r'^emulator-([1-9][0-9]{0,4})$').firstMatch(serial);
    return port != null && int.parse(port[1]!) < 65536;
  }

  Future<bool> targetIsRecording(String serial, String package) async {
    if (!isDedicatedEmulator(serial) ||
        !AndroidInspectorService.validPackage(package)) {
      return false;
    }
    // Keep all dumps in one selected ADB shell. Spawning a separate Windows
    // process for each one can outlast an app's short recording window.
    // No app, fixture, or user text is interpolated into the shell program.
    const marker = '__CHECKER_VOICE_SECTION__';
    const activity =
        "dumpsys activity activities | grep -E '^[[:space:]]*(mTopResumedActivity|topResumedActivity|mResumedActivity|ResumedActivity)[[:space:]]*[:=]'";
    const divider = "printf '\\n$marker\\n'";
    const sample =
        "dumpsys window policy | grep -E 'mShowingLockscreen|mInputRestricted'; $divider; $activity; $divider; dumpsys audio; $divider; $activity";
    final data = await device.command([
      '-s',
      serial,
      'shell',
      sample,
    ], limit: 4 * 1024 * 1024);
    final sections = utf8
        .decode(data, allowMalformed: true)
        .replaceAll('\r\n', '\n')
        .split('\n$marker\n');
    if (sections.length != 4 ||
        RegExp(
          r'^\s*(?:mShowingLockscreen|mInputRestricted)\s*=\s*true\s*$',
          multiLine: true,
        ).hasMatch(sections[0])) {
      return false;
    }
    try {
      return AndroidInspectorService.foregroundPackage(sections[1]) ==
              package &&
          ownsRecording(sections[2], package) &&
          AndroidInspectorService.foregroundPackage(sections[3]) == package;
    } on FormatException {
      return false;
    }
  }

  static bool ownsRecording(String dump, String package) {
    if (!AndroidInspectorService.validPackage(package)) return false;
    final section = dump.indexOf('RecordActivityMonitor dump time:');
    if (section < 0) return false;
    final owner = RegExp(r' -- pack:([^\s]+)\s+--');
    bool active = false;
    int count = 0, matching = 0;
    for (final line in const LineSplitter().convert(dump.substring(section))) {
      final text = line.trim();
      if (text.toLowerCase().startsWith('events log:') ||
          text.toLowerCase().startsWith('audio event log:')) {
        break;
      }
      if (text.startsWith('riid ')) {
        active = RegExp(r'^riid -?[0-9]+; active\? true$').hasMatch(text);
        if (active) count++;
      } else if (active && owner.hasMatch(text)) {
        if (owner.firstMatch(text)![1] == package &&
            text.contains(' -- silenced:false')) {
          matching++;
        }
        active = false;
      }
    }
    return count == 1 && matching == 1;
  }
}
