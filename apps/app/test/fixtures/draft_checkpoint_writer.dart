import 'dart:io';

import 'package:automated_qa_desktop/features/project_workspace/services/draft_checkpoint_store.dart';

Future<void> main(List<String> args) async {
  final store = DraftCheckpointStore(Directory(args[0]), args[1]);
  await store.save(0, {'writer': args[2]});
}
