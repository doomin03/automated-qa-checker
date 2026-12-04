import 'dart:async';

import 'package:flutter/material.dart';

import '../view_models/storyboard_authoring.dart';
import 'storyboard_agent_fields.dart';

class StoryboardSessionSetup extends StatefulWidget {
  const StoryboardSessionSetup(
    this.authoring, {
    required this.onCreated,
    required this.onBusy,
    this.prepareProject,
    super.key,
  });
  final StoryboardAuthoring authoring;
  final Future<bool> Function()? prepareProject;
  final VoidCallback onCreated;
  final ValueChanged<bool> onBusy;

  @override
  State<StoryboardSessionSetup> createState() => _StoryboardSessionSetupState();
}

class _StoryboardSessionSetupState extends State<StoryboardSessionSetup> {
  late String provider = widget.authoring.provider;
  late final initialProvider = provider;
  late final savedModel = widget.authoring.model;
  late final model = TextEditingController(text: savedModel);
  final choices = <String, String>{};
  bool connecting = false, cancelling = false;
  String error = '';

  @override
  void dispose() {
    if (connecting && widget.authoring.sessionId == null) {
      unawaited(widget.authoring.cancelDraft().catchError((Object _) {}));
    }
    model.dispose();
    super.dispose();
  }

  void select(String next) {
    if (provider == next) return;
    choices[provider] = model.text;
    setState(() {
      provider = next;
      model.text = choices[next] ?? (next == initialProvider ? savedModel : '');
      error = '';
    });
  }

  Future<void> start() async {
    if (connecting) return;
    setState(() {
      connecting = true;
      cancelling = false;
      error = '';
    });
    widget.onBusy(true);
    try {
      if (await widget.prepareProject?.call() == false ||
          !mounted ||
          cancelling) {
        return;
      }
      await widget.authoring.createSession(provider, model.text.trim());
      if (mounted) widget.onCreated();
    } catch (e) {
      if (mounted) {
        setState(() => error = cancelling ? '세션 연결을 취소했습니다.' : e.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          connecting = false;
          cancelling = false;
        });
        widget.onBusy(false);
      }
    }
  }

  Future<void> cancel() async {
    if (cancelling) return;
    setState(() => cancelling = true);
    try {
      await widget.authoring.cancelDraft();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          cancelling = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 32),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '새 QA 세션',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '프로젝트에 세션을 저장하고 에이전트 터미널을 엽니다. 터미널에서 직접 요청을 입력하고 Enter로 전송하세요.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 26),
              StoryboardAgentFields(
                provider: provider,
                savedModel: initialProvider == provider ? savedModel : '',
                controller: model,
                busy: connecting,
                onProvider: select,
              ),
              const SizedBox(height: 20),
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SelectableText(
                    error,
                    style: TextStyle(color: colors.error),
                  ),
                ),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (connecting)
                    TextButton(
                      onPressed: cancelling ? null : cancel,
                      child: const Text('연결 취소'),
                    ),
                  FilledButton.icon(
                    key: const ValueKey('create-agent-session'),
                    onPressed: connecting ? null : start,
                    icon: connecting
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.arrow_forward, size: 17),
                    label: Text(
                      connecting
                          ? (cancelling ? '취소 중…' : '세션 저장 중…')
                          : '세션 만들기',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
