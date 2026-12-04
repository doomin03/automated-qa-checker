import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';

import '../models/voice_qa_plan.dart';
import 'voice_playback_service.dart';

class VoiceQaStore {
  VoiceQaStore(this.projectRoot);
  final String projectRoot;

  Future<Directory> _dir(String section) async {
    final root = Directory(projectRoot);
    if (!root.isAbsolute || !await root.exists()) {
      throw const FormatException('연결된 프로젝트 폴더를 확인하세요.');
    }
    String normalize(String s) =>
        Platform.isWindows ? s.replaceAll('/', '\\').toLowerCase() : s;
    final resolved = await root.resolveSymbolicLinks();
    if (normalize(resolved) != normalize(root.absolute.path)) {
      throw const FormatException('연결된 프로젝트 폴더가 바뀌었습니다. 경로를 다시 확인하세요.');
    }
    var dir = Directory(resolved);
    for (final part in ['audio-qa', section]) {
      dir = Directory('${dir.path}/$part');
      if (await FileSystemEntity.type(dir.path, followLinks: false) ==
          FileSystemEntityType.notFound) {
        await dir.create();
      }
      if (await FileSystemEntity.type(dir.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          normalize(await dir.resolveSymbolicLinks()) !=
              normalize(dir.absolute.path)) {
        throw const FormatException('음성 QA 저장 경로에 일반 폴더가 필요합니다.');
      }
    }
    return dir;
  }

  Future<Uint8List> _bytes(File file, int limit) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FormatException('파일을 찾을 수 없습니다. ${file.uri.pathSegments.last}');
    }
    final handle = await file.open();
    try {
      final len = await handle.length();
      if (len < 1 || len > limit) {
        throw const FormatException('음성 QA 파일 크기를 확인하세요.');
      }
      final result = await handle.read(len);
      if (result.length != len || (await handle.read(1)).isNotEmpty) {
        throw const FormatException('읽는 동안 파일이 변경됐습니다. 다시 확인하세요.');
      }
      return result;
    } finally {
      await handle.close();
    }
  }

  Future<void> _publish(File file, List<int> bytes) async {
    final temp = File('${file.parent.path}/.pending-${newVoiceId()}');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  Future<VoiceSpeech?> pickFixture() async {
    final input = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'PCM 16비트 WAV', extensions: ['wav']),
      ],
    );
    return input == null ? null : importFixture(File(input.path));
  }

  Future<VoiceSpeech> importFixture(File source) async {
    final bytes = await _bytes(source, VoicePlaybackService.maxFileBytes);
    return saveFixture(bytes, source.uri.pathSegments.last);
  }

  Future<VoiceSpeech> saveFixture(Uint8List bytes, String name) async {
    if (name.trim().isEmpty || name.length > 255) {
      throw const FormatException('발화 이름을 확인하세요.');
    }
    VoicePlaybackService.inspect(bytes);
    final digest = sha256.convert(bytes).toString();
    final folder = await _dir('fixtures');
    final file = File('${folder.path}/$digest.wav');
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.notFound) {
      await _publish(file, bytes);
    }
    await fixture(digest);
    return VoiceSpeech(digest, name);
  }

  Future<Uint8List> fixture(String digest) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) || digest.length != 64) {
      throw const FormatException('발화 파일 참조를 확인하세요.');
    }
    final dir = await _dir('fixtures');
    final bytes = await _bytes(
      File('${dir.path}/$digest.wav'),
      VoicePlaybackService.maxFileBytes,
    );
    if (sha256.convert(bytes).toString() != digest) {
      throw const FormatException('저장한 발화 파일이 변경됐습니다.');
    }
    VoicePlaybackService.inspect(bytes);
    return bytes;
  }

  Future<VoiceQaPlan> readPlan(String id) async {
    if (!voiceIdIsValid(id)) throw const FormatException('음성 계획 ID를 확인하세요.');
    final dir = await _dir('plans');
    final plan = VoiceQaPlan.read(
      jsonDecode(
        utf8.decode(await _bytes(File('${dir.path}/$id.json'), 1048576)),
      ),
    );
    if (plan.id != id) throw const FormatException('음성 계획의 ID와 파일명이 다릅니다.');
    return plan;
  }

  Future<({List<VoiceQaPlan> plans, List<String> invalid})> listPlans() async {
    final dir = await _dir('plans');
    final plans = <VoiceQaPlan>[], invalid = <String>[];
    await for (final entry in dir.list(followLinks: false)) {
      final name = entry.uri.pathSegments.last;
      if (!name.endsWith('.json') ||
          !voiceIdIsValid(name.substring(0, name.length - 5))) {
        continue;
      }
      try {
        plans.add(await readPlan(name.substring(0, name.length - 5)));
      } on FormatException {
        invalid.add(name);
      }
    }
    plans.sort((a, b) => a.name.compareTo(b.name));
    return (plans: plans, invalid: invalid);
  }

  Future<void> savePlan(VoiceQaPlan plan, {VoiceQaPlan? previous}) async {
    final validated = VoiceQaPlan.read(plan.toJson());
    if (previous != null && previous.id != validated.id) {
      throw const FormatException('음성 계획 ID를 변경할 수 없습니다.');
    }
    for (final hash
        in validated.steps
            .whereType<VoiceSpeech>()
            .map((s) => s.fixture)
            .toSet()) {
      await fixture(hash);
    }
    final dir = await _dir('plans');
    final dest = File('${dir.path}/${plan.id}.json'),
        lock = File('${dir.path}/.plans.lock');
    final lockType = await FileSystemEntity.type(lock.path, followLinks: false);
    if (lockType != FileSystemEntityType.notFound &&
        lockType != FileSystemEntityType.file) {
      throw const FormatException('음성 계획 저장 잠금 경로를 확인하세요.');
    }
    final handle = await lock.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.exclusive);
      final type = await FileSystemEntity.type(dest.path, followLinks: false);
      if ((previous == null && type != FileSystemEntityType.notFound) ||
          (previous != null &&
              (type != FileSystemEntityType.file ||
                  (await readPlan(plan.id)).canonical != previous.canonical))) {
        throw const FormatException('다른 곳에서 계획이 변경됐습니다. 저장된 계획을 다시 여세요.');
      }
      await _publish(
        dest,
        utf8.encode(
          const JsonEncoder.withIndent('  ').convert(validated.toJson()),
        ),
      );
    } finally {
      await handle.close();
    }
  }

  Future<String> saveRun(Map<String, Object?> receipt) async {
    final dir = await _dir('runs');
    final file = File('${dir.path}/${newVoiceId()}.json');
    await _publish(
      file,
      utf8.encode(const JsonEncoder.withIndent('  ').convert(receipt)),
    );
    return file.path;
  }
}
