import '../../../features/project_workspace/services/project_story_sources.dart';

import 'package:flutter/material.dart';

import '../../../features/project_workspace/models/storyboard.dart';
import '../../../features/project_workspace/models/workspace.dart';
import '../view_models/storyboard_authoring.dart';
import 'project_folder_dialog.dart';

Future<void> showStoryboardAgent(
  BuildContext context,
  StoryboardAuthoring author, {
  StoryState? state,
  QaDocument? document,
  String? request,
  List<StorySource>? sources,
  String? journeyName,
  String? kind,
  String? target,
  String? platform,
}) => openProjectAgentTerminal(
  context,
  author.desktop.workspace,
  primary: true,
  author: author,
  scopeLabel: state != null
      ? '${state.screen} · ${state.state}'
      : author.session != null
      ? 'QA 세션 ${author.session!.number}'
      : null,
  document: document,
  row: state,
  request: request,
  sources: sources ?? author.board?.sources,
  journeyName: journeyName,
  kind: kind,
  expectedTarget: target,
  expectedPlatform: platform,
);

class StoryboardAgentWorkspace extends StatelessWidget {
  const StoryboardAgentWorkspace({
    super.key,
    required this.author,
    this.row,
    required this.child,
    required this.blocked,
  });
  final StoryboardAuthoring author;
  final StoryState? row;
  final Widget child;
  final bool blocked;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                row == null
                    ? 'QA 세션 ${author.session?.number ?? ''}'
                    : '${row!.screen} · ${row!.state}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton.icon(
              key: const Key('story-agent-terminal'),
              onPressed: blocked
                  ? null
                  : () => showStoryboardAgent(context, author, state: row),
              icon: const Icon(Icons.terminal, size: 17),
              label: const Text('에이전트 터미널'),
            ),
          ],
        ),
      ),
      const Divider(height: 1),
      Expanded(child: child),
    ],
  );
}

List<StorySource> terminalSources(ProjectStorySources snapshot) {
  final refs = snapshot.requiredReferences;
  if (refs.isEmpty) return snapshot.documents.values.toList();
  return [for (final ref in refs) ?snapshot.documents[ref]];
}
