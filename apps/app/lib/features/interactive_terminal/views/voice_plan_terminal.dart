import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:xterm2/xterm.dart';

import '../../../app/workbench/views/workbench_style.dart';

import '../../run_review/models/voice_qa_plan.dart';
import '../../run_review/view_models/voice_agent_run_bridge.dart';
import '../../run_review/view_models/voice_qa_view_model.dart';

import '../repositories/terminal_preferences_repository.dart';
import '../services/terminal_profile_service.dart';
import '../view_models/project_agent_terminal_model.dart';
import '../view_models/project_agent_sessions.dart';
import 'terminal_tab_strip.dart';

part 'project_terminal_tabs.dart';

Future<void> showVoicePlanTerminal(
  BuildContext context, {
  required Map<String, dynamic> plan,
  required Future<void> Function(Map<String, dynamic>) apply,
  VoiceQaViewModel? voice,
}) async {
  final model = ProjectAgentTerminalModel(
    plan,
    context.read<TerminalProfileService>(),
    context.read<TerminalPreferencesRepository>(),
  );
  final bridge = voice == null ? null : VoiceAgentRunBridge(voice);
  try {
    await showAgentTerminalPanel(
      context,
      model,
      title: '음성 QA · ${plan['name']}',
      apply: apply,
      voiceBridge: bridge,
    );
  } finally {
    try {
      await bridge?.close();
    } finally {
      bridge?.dispose();
      try {
        await model.close();
      } finally {
        model.dispose();
      }
    }
  }
}

Future<void> showAgentTerminalPanel(
  BuildContext context,
  ProjectAgentTerminalModel model, {
  required String title,
  Future<void> Function(Map<String, dynamic>)? apply,
  String? initialProvider,
  Future<bool> Function(String)? chooseProvider,
  VoiceAgentRunBridge? voiceBridge,
  Widget? projectActions,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _AgentPanel(
    model,
    title,
    apply,
    initialProvider,
    chooseProvider,
    voiceBridge,
    projectActions,
  ),
);

class _AgentPanel extends StatefulWidget {
  const _AgentPanel(
    this.model,
    this.title,
    this.apply,
    this.initialProvider,
    this.chooseProvider,
    this.voiceBridge,
    this.projectActions, {
    this.projectTab = false,
  });
  final ProjectAgentTerminalModel model;
  final String title;
  final Future<void> Function(Map<String, dynamic>)? apply;
  final String? initialProvider;
  final Future<bool> Function(String)? chooseProvider;
  final VoiceAgentRunBridge? voiceBridge;
  final Widget? projectActions;
  final bool projectTab;
  @override
  State<_AgentPanel> createState() => _AgentPanelState();
}

class _AgentPanelState extends State<_AgentPanel> {
  late final request = TextEditingController(text: widget.model.requestDraft);
  void syncSentRequest() {
    if (widget.model.requestDraft.isEmpty && request.text.isNotEmpty) {
      request.clear();
    }
  }

  final focus = FocusNode();
  final controller = TerminalController();
  VoiceQaPlan? reviewed;
  bool changingPermission = false;
  String? permissionProblem;
  void terminalChanged() {
    final bridge = widget.voiceBridge;
    if (bridge != null && bridge.enabled && !widget.model.running) {
      unawaited(permission(false));
    }
  }

  Future<void> permission(bool on) async {
    final bridge = widget.voiceBridge,
        plan = reviewed,
        dir = widget.model.directory;
    if (bridge == null || plan == null || dir == null || changingPermission) {
      return;
    }
    setState(() {
      changingPermission = true;
      permissionProblem = null;
    });
    try {
      if (on) {
        await bridge.enable(dir, plan);
        if (!widget.model.running) await bridge.disable();
      } else {
        await bridge.disable();
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => permissionProblem = e is FormatException
              ? e.message
              : e.toString(),
        );
      }
    } finally {
      if (mounted) setState(() => changingPermission = false);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.model.addListener(syncSentRequest);
    if (widget.voiceBridge != null) {
      reviewed = VoiceQaPlan.read(widget.model.plan);
      widget.model.addListener(terminalChanged);
    }
    final provider = widget.initialProvider;
    if (!widget.model.running && provider != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(widget.model.start(provider));
      });
    }
  }

  @override
  void dispose() {
    widget.model.removeListener(syncSentRequest);
    if (widget.voiceBridge != null) {
      widget.model.removeListener(terminalChanged);
    }
    request.dispose();
    focus.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.model;
    return ListenableBuilder(
      listenable: Listenable.merge([
        m,
        widget.voiceBridge,
        widget.voiceBridge?.voice,
      ]),
      builder: (context, _) => _panelFrame(
        embedded: widget.projectTab,
        insetPadding: const EdgeInsets.all(12),
        child: SizedBox(
          width: 1000,
          height: 730,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: (MediaQuery.sizeOf(context).height * .44).clamp(
                      80.0,
                      280.0,
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!widget.projectTab)
                          Row(
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(right: 8),
                                child: CircleAvatar(
                                  radius: 16,
                                  backgroundColor: WorkbenchStyle.active,
                                  child: Icon(
                                    Icons.terminal,
                                    size: 18,
                                    color: WorkbenchStyle.accent,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  widget.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                              ),
                              IconButton(
                                tooltip: '닫기',
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (!m.running)
                              for (final item in const [
                                ('codex', 'Codex'),
                                ('claude', 'Claude'),
                              ])
                                TextButton(
                                  onPressed: m.busy || m.service.active
                                      ? null
                                      : () async {
                                          if (await widget.chooseProvider?.call(
                                                    item.$1,
                                                  ) !=
                                                  false &&
                                              mounted) {
                                            await m.start(item.$1);
                                          }
                                        },
                                  child: Text('${item.$2} 시작'),
                                ),
                            if (m.running)
                              Wrap(
                                spacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.circle,
                                    size: 8,
                                    color: WorkbenchStyle.accent,
                                  ),
                                  Text('${m.providerId} · 실행 중'),
                                ],
                              ),
                            if (m.running &&
                                widget.apply == null &&
                                !widget.projectTab)
                              TextButton(
                                onPressed: m.busy ? null : m.service.close,
                                child: const Text('세션 종료'),
                              ),
                            if (m.busy)
                              const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                          ],
                        ),
                        if (m.issue != null)
                          Text(
                            m.issue!,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ?widget.projectActions,
                        if (widget.voiceBridge case final bridge?
                            when m.running)
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SwitchListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: const Text('이 세션에서 저장한 계획 실행 허용'),
                                subtitle: Text(
                                  bridge.device == null
                                      ? 'Android 앱 검사에서 실행할 기기를 선택하세요.'
                                      : '${reviewed!.name} · ${reviewed!.package} · ${bridge.device}',
                                ),
                                value: bridge.enabled,
                                onChanged:
                                    changingPermission || bridge.device == null
                                    ? null
                                    : permission,
                              ),
                              if (bridge.running)
                                const LinearProgressIndicator(),
                              if (bridge.running ||
                                  bridge.voice.observedPlan ==
                                      reviewed?.canonical)
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    bridge.running
                                        ? bridge.voice.progress
                                        : '최근 실행 · ${bridge.voice.result}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              if (permissionProblem ?? bridge.issue
                                  case final message?)
                                Text(
                                  message,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Colors.black,
                      border: Border.all(color: WorkbenchStyle.border),
                      borderRadius: WorkbenchStyle.radius,
                    ),
                    child: TerminalView(
                      m.terminal,
                      key: const Key('project-agent-pty'),
                      focusNode: focus,
                      controller: controller,
                      readOnly: !m.running,
                      textStyle: const TerminalStyle(fontSize: 13),
                      onCopy: (s) => Clipboard.setData(ClipboardData(text: s)),
                      onPaste: () async {
                        final value = (await Clipboard.getData(
                          Clipboard.kTextPlain,
                        ))?.text;
                        if (mounted && m.running && value != null) {
                          m.input(value);
                        }
                      },
                    ),
                  ),
                ),
                if (m.running)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('project-agent-request'),
                            controller: request,
                            onChanged: (text) => m.requestDraft = text,
                            minLines: 1,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              hintText: '에이전트에게 요청',
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius: WorkbenchStyle.radius,
                              ),
                              prefixIcon: Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 17,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          tooltip: '요청 보내기',
                          onPressed: m.busy
                              ? null
                              : () => m.sendRequest(request.text),
                          icon: const Icon(Icons.send),
                        ),
                      ],
                    ),
                  ),
                if (widget.apply != null && m.started)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      icon: const Icon(Icons.difference_outlined),
                      onPressed:
                          m.busy ||
                              changingPermission ||
                              widget.voiceBridge?.running == true
                          ? null
                          : () async {
                              await m.preview();
                              final value = m.candidate;
                              if (!context.mounted || value == null) return;
                              final yes = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('음성 계획 변경 확인'),
                                  scrollable: true,
                                  content: SizedBox(
                                    width: 580,
                                    child: SelectableText(
                                      const JsonEncoder.withIndent('  ')
                                          .convert(value),
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('돌아가기'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(ctx, true),
                                      child: const Text('프로젝트에 적용'),
                                    ),
                                  ],
                                ),
                              );
                              if (yes != true || !context.mounted) return;
                              final bridge = widget.voiceBridge;
                              if (bridge != null && bridge.enabled) {
                                await permission(false);
                                if (!context.mounted || bridge.enabled) return;
                              }
                              if (!await m.apply(widget.apply!) ||
                                  !context.mounted) {
                                return;
                              }
                              if (bridge == null) {
                                Navigator.pop(context);
                              } else {
                                setState(
                                  () => reviewed = VoiceQaPlan.read(value),
                                );
                              }
                            },
                      label: const Text('변경 확인'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _panelFrame({
  required bool embedded,
  required EdgeInsets insetPadding,
  required Widget child,
}) => embedded ? child : Dialog(insetPadding: insetPadding, child: child);
