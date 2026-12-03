import 'dart:async';

import 'package:flutter/material.dart';

import '../view_models/storyboard_authoring.dart';
import 'storyboard_agent_fields.dart';

class StoryboardSessionSetup extends StatefulWidget {
  const StoryboardSessionSetup(
    this.authoring, {
    required this.onCreated,
    required this.onBusy,
    super.key,
  });
  final StoryboardAuthoring authoring;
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
  final choices = <String, (String, bool)>{};
  bool custom = false, connecting = false, cancelling = false;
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
    choices[provider] = (model.text, custom);
    final previous = choices[next];
    setState(() {
      provider = next;
      model.text = previous?.$1 ?? (next == initialProvider ? savedModel : '');
      custom = previous?.$2 ?? false;
      error = '';
    });
  }

  Future<void> start() async {
    if (connecting) return;
    if (custom && model.text.trim().isEmpty) {
      setState(() => error = '사용할 모델 ID를 입력하세요.');
      return;
    }
    setState(() {
      connecting = true;
      cancelling = false;
      error = '';
    });
    widget.onBusy(true);
    try {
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
                '세션을 만들면 선택한 모델에 짧은 연결 요청을 보냅니다. 자료와 지침서는 다음 단계에서 추가합니다.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 26),
              StoryboardAgentFields(
                provider: provider,
                savedModel: initialProvider == provider ? savedModel : '',
                custom: custom,
                controller: model,
                busy: connecting,
                onProvider: select,
                onModel: (value) => setState(() {
                  custom = value == 'custom';
                  if (value == 'default') model.clear();
                  if (value == 'saved') model.text = savedModel;
                }),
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
                          ? (cancelling ? '취소 중…' : '에이전트 연결 중…')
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
