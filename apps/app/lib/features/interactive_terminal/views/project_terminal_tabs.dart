part of 'voice_plan_terminal.dart';

Widget _terminalDialog(Widget child) => Dialog(
  insetPadding: const EdgeInsets.all(12),
  child: SizedBox(width: 1000, height: 730, child: child),
);

Future<void> showProjectTerminalTabs(
  BuildContext context, {
  required ProjectAgentSessions sessions,
  required String projectId,
  required String projectRoot,
  required String title,
  required Widget Function(ProjectAgentTerminalModel) actions,
  String? initialProvider,
  String? initialModel,
  VoiceTerminalTask? voiceTask,
  Future<bool> Function(String)? chooseProvider,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _terminalDialog(
    _ProjectTerminalTabs(
      sessions,
      projectId,
      projectRoot,
      title,
      actions,
      initialProvider,
      initialModel,
      chooseProvider,
      voiceTask,
    ),
  ),
);

class _ProjectTerminalTabs extends StatefulWidget {
  const _ProjectTerminalTabs(
    this.pool,
    this.id,
    this.root,
    this.title,
    this.actions,
    this.initialProvider,
    this.initialModel,
    this.chooseProvider,
    this.voiceTask,
  );
  final ProjectAgentSessions pool;
  final VoiceTerminalTask? voiceTask;
  final String id, root, title;
  final Widget Function(ProjectAgentTerminalModel) actions;
  final String? initialProvider, initialModel;
  final Future<bool> Function(String)? chooseProvider;
  @override
  State<_ProjectTerminalTabs> createState() => _ProjectTerminalTabsState();
}

class _ProjectTerminalTabsState extends State<_ProjectTerminalTabs> {
  final panels = <ProjectAgentTerminalModel, GlobalKey<_AgentPanelState>>{};
  final closing = <ProjectAgentTerminalModel>{};
  final autoStart = <ProjectAgentTerminalModel>{};
  String? problem;
  @override
  void initState() {
    super.initState();
    autoStart.add(widget.pool.forProject(widget.id, widget.root));
  }

  Future<void> closeTab(ProjectAgentTerminalModel model) async {
    if (!closing.add(model)) return;
    setState(() => problem = null);
    try {
      await widget.pool.closeTab(widget.id, widget.root, model);
    } catch (_) {
      problem = '터미널 종료를 확인할 수 없습니다. 해당 탭에서 상태를 확인하세요.';
    } finally {
      closing.remove(model);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.pool,
    builder: (context, _) {
      final models = widget.pool.tabsForProject(widget.id, widget.root);
      final selected = widget.pool.selectedForProject(widget.id, widget.root);
      panels.removeWhere((m, _) => !models.contains(m));
      autoStart.removeWhere((m) => !models.contains(m));
      void select(int number, {bool focusInput = false}) {
        final model = models.singleWhere((tab) => tab.tabNumber == number);
        widget.pool.selectTab(widget.id, widget.root, model);
        if (focusInput) panels[model]?.currentState?.focusInput();
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 4),
            child: Row(
              children: [
                const Icon(Icons.terminal, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: '닫기',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 38,
            child: ListenableBuilder(
              listenable: Listenable.merge(models),
              builder: (context, _) => TerminalTabStrip<int>(
                keyPrefix: 'project',
                addKey: const Key('project-terminal-add'),
                selected: selected?.tabNumber,
                tabs: [
                  for (final m in models)
                    TerminalTabItem(
                      m.tabNumber,
                      '${m.providerId ?? '터미널'} ${m.tabNumber}',
                      running: m.running,
                      detail: m.running
                          ? '실행 중'
                          : m.busy
                          ? '준비 중'
                          : '대기',
                      close: closing.contains(m) ? null : () => closeTab(m),
                    ),
                ],
                onSelect: select,
                onActivate: (n) => select(n, focusInput: true),
                onAdd: widget.pool.canAddTab(widget.id, widget.root)
                    ? () {
                        final m = widget.pool.addTab(widget.id, widget.root);
                        autoStart.add(m);
                      }
                    : null,
              ),
            ),
          ),
          if (problem != null)
            Text(
              problem!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          Expanded(
            child: selected == null
                ? const Center(child: Text('새 세션(+)을 눌러 터미널을 여세요.'))
                : IndexedStack(
                    index: models.indexOf(selected),
                    sizing: StackFit.expand,
                    children: [
                      for (final m in models)
                        ExcludeFocus(
                          key: ObjectKey(m),
                          excluding: m != selected,
                          child: TickerMode(
                            enabled: m == selected,
                            child: _AgentPanel(
                              m,
                              widget.title,
                              m == widget.voiceTask?.primary
                                  ? widget.voiceTask?.apply
                                  : null,
                              autoStart.contains(m)
                                  ? widget.initialProvider
                                  : null,
                              widget.chooseProvider,
                              m == widget.voiceTask?.primary
                                  ? widget.voiceTask?.voice
                                  : null,
                              widget.actions(m),
                              projectTab: true,
                              voiceDraft: m == widget.voiceTask?.primary
                                  ? widget.voiceTask?.draft
                                  : null,
                              initialModel: widget.initialModel,
                              key: panels.putIfAbsent(
                                m,
                                GlobalKey<_AgentPanelState>.new,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}
