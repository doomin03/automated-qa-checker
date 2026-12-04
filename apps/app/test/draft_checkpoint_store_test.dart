import 'dart:convert';
import 'dart:io';

import 'package:automated_qa_desktop/features/project_workspace/services/draft_checkpoint_store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart_runtime.dart';

void main() {
  late Directory root;
  late DraftCheckpointStore store;
  final fingerprint = 'a' * 64;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('qa-draft-checkpoints-');
    store = DraftCheckpointStore(root, fingerprint);
  });
  tearDown(() => root.delete(recursive: true));

  test(
    'selection and completed batches survive reopening for the same input only',
    () async {
      final selection = {
            'references': ['plan.md'],
          },
          batch = {
            'journeys': ['one'],
          };
      expect(await store.read(0), isNull);
      await store.save(DraftCheckpointStore.selection, selection);
      await store.save(0, batch);
      final reopened = DraftCheckpointStore(root, fingerprint);
      expect(await reopened.read(DraftCheckpointStore.selection), selection);
      expect(await reopened.read(0), batch);
      expect(await reopened.read(1), isNull);
      expect(await DraftCheckpointStore(root, 'b' * 64).read(0), isNull);
      expect(
        () => DraftCheckpointStore(root, '../escape'),
        throwsArgumentError,
      );
      await expectLater(store.save(-2, {}), throwsRangeError);
    },
  );

  test('wrong-key, wrong-slot, corrupt, oversized or modified records miss and can be repaired', () async {
    final value = {
      'journeys': ['one'],
    };
    await store.save(1, value);
    final file = File(
      '${root.path}/draft-checkpoints-v1/$fingerprint/batch-1.json',
    );
    final original = jsonDecode(await file.readAsString()) as Map;
    for (final bad in [
      utf8.encode('{'),
      [0xff],
      List<int>.filled(2 * 1024 * 1024 + 8192, 32),
      for (final edit in [
        {'version': 0},
        {'index': 0},
        {'fingerprint': 'b' * 64},
        {
          'result': {'journeys': []},
        },
      ])
        utf8.encode(jsonEncode({...original, ...edit})),
    ]) {
      await file.writeAsBytes(bad);
      expect(await store.read(1), isNull);
      await store.save(1, value);
      expect(await store.read(1), value);
    }
    await expectLater(
      store.save(2, {'text': 'x' * (2 * 1024 * 1024 + 8192)}),
      throwsFormatException,
    );
    expect(await store.read(2), isNull);
  });

  test('concurrent writers publish one complete response and subsequent saves preserve it', () async {
    final candidates = [
      for (var n = 0; n < 6; n++) {'writer': n},
    ];
    await Future.wait([
      for (final candidate in candidates)
        DraftCheckpointStore(root, fingerprint).save(7, candidate),
    ]);
    final first = await store.read(7);
    expect(first, isNotNull);
    expect(first!['writer'], inInclusiveRange(0, candidates.length - 1));
    await store.save(7, {'writer': 'later'});
    expect(await store.read(7), first);
    final files = await root.list(recursive: true).toList();
    expect(files.where((entry) => entry.path.contains('.writing-')), isEmpty);
  });

  test('two desktop processes can publish the same slot without replacing its first complete result', () async {
    final processes = await Future.wait([
      for (final writer in ['A', 'B'])
        Process.run(testDartExecutable(), [
          'test/fixtures/draft_checkpoint_writer.dart',
          root.path,
          fingerprint,
          writer,
        ]),
    ]);
    for (final process in processes) {
      expect(process.exitCode, 0, reason: process.stderr as String);
    }
    final first = await store.read(0);
    expect(first!['writer'], anyOf('A', 'B'));
    await store.save(0, {'writer': 'C'});
    expect(await store.read(0), first);
  });
}
