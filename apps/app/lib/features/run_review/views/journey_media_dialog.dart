import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../app/workbench/view_models/desktop_workspace_view_model.dart';
import '../../../app/workbench/view_models/xml_block_workbench_view_model.dart';
import '../../../core/widgets/item_picker.dart';
import '../../project_workspace/models/workspace.dart';
import '../services/android_journey_recorder.dart';
import '../services/journey_report_media.dart';
import '../view_models/journey_recording_view_model.dart';

Future<void> showJourneyMedia(
  BuildContext context, {
  required String projectId,
  QaDocument? qa,
  JourneyTarget? manual,
  bool returnToInspector = false,
}) async {
  final desktop = context.read<DesktopWorkspaceViewModel>();
  final recording = desktop.journeys;
  final root = desktop.workspace.repository.projectPath(projectId);
  if (recording == null) return;
  final blocks = context.read<XmlBlockWorkbenchViewModel>();
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _MediaDialog(
      desktop: desktop,
      blocks: blocks,
      recording: recording,
      projectId: projectId,
      root: root,
      initialQa: qa,
      manual: manual,
      returnToInspector: returnToInspector,
    ),
  );
}

class _MediaDialog extends StatefulWidget {
  const _MediaDialog({
    required this.desktop,
    required this.blocks,
    required this.recording,
    required this.projectId,
    required this.root,
    this.initialQa,
    this.manual,
    required this.returnToInspector,
  });
  final DesktopWorkspaceViewModel desktop;
  final XmlBlockWorkbenchViewModel blocks;
  final JourneyRecordingViewModel recording;
  final String projectId;
  final String? root;
  final QaDocument? initialQa;
  final JourneyTarget? manual;
  final bool returnToInspector;
  @override
  State<_MediaDialog> createState() => _MediaDialogState();
}

class _MediaDialogState extends State<_MediaDialog> {
  late QaDocument? qa = widget.initialQa;
  List<AndroidJourneyReceipt> records = [];
  JourneyReportMedia? report;
  String? error, reportError;
  bool busy = false, ownsManual = false, loading = true, keepRecording = false;
  int generation = 0;
  JourneyRecordingViewModel get rec => widget.recording;
  DesktopWorkspaceViewModel get desktop => widget.desktop;
  bool get current =>
      desktop.workspace.projectId == widget.projectId &&
      desktop.workspace.repository.projectPath(widget.projectId) == widget.root;
  @override
  void initState() {
    super.initState();
    final saved = rec.target, manual = widget.manual;
    if (manual != null &&
        rec.active &&
        !rec.automatic &&
        saved != null &&
        saved.projectId == widget.projectId &&
        saved.serial == manual.serial &&
        saved.package == manual.package) {
      ownsManual = true;
      qa = project?.documents.where((q) => q.id == saved.qaId).firstOrNull;
    }
    unawaited(load());
  }

  @override
  void dispose() {
    generation++;
    if (ownsManual && !keepRecording) unawaited(rec.stop(outcome: 'cancelled'));
    super.dispose();
  }

  Future<void> load() async {
    final ticket = ++generation;
    setState(() {
      loading = true;
      report = null;
      reportError = null;
      records = [];
    });
    final latest = desktop.workspace.workspace.projects
        .where((p) => p.id == widget.projectId)
        .firstOrNull
        ?.documents
        .where((q) => q.id == qa?.id)
        .firstOrNull;
    try {
      final rows = widget.root == null
          ? <AndroidJourneyReceipt>[]
          : await rec.recorder.list(
              projectRoot: widget.root!,
              projectId: widget.projectId,
              qaId: qa?.id,
            );
      final manual = widget.manual;
      if (mounted && generation == ticket) {
        setState(
          () => records = manual == null
              ? rows
              : rows
                    .where(
                      (row) =>
                          row.package == manual.package &&
                          row.serial == manual.serial,
                    )
                    .toList(),
        );
      }
    } catch (e) {
      if (mounted && generation == ticket) setState(() => error = '녹화 기록 · $e');
    }
    if (latest?.lastRun case final run?) {
      try {
        final r = await JourneyReportMedia.read(run);
        if (mounted && generation == ticket) setState(() => report = r);
      } catch (e) {
        if (mounted && generation == ticket) {
          setState(() => reportError = '최근 실행 보고서 · $e');
        }
      }
    }
    if (mounted && generation == ticket) setState(() => loading = false);
  }

  Future<void> act(Future<void> Function() f) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await f();
    } catch (e) {
      if (mounted) {
        setState(() => error = e is FormatException ? e.message : e.toString());
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> arm() async {
    if (rec.armed != null &&
        rec.armed?.projectId == widget.projectId &&
        rec.armed?.qaId == qa?.id) {
      rec.disarm();
      return;
    }
    if (!current ||
        desktop.workspace.qaId != qa?.id ||
        qa == null ||
        desktop.busy ||
        desktop.dirty ||
        widget.blocks.dirty ||
        widget.blocks.busy) {
      throw const FormatException('저장한 QA를 작업실에 열고 실행 설정을 확인하세요.');
    }
    if (!desktop.work.canUsePlan) await widget.blocks.validateDocument();
    if (!mounted ||
        !current ||
        desktop.workspace.qaId != qa?.id ||
        !desktop.work.canUsePlan) {
      throw const FormatException('현재 Android QA를 먼저 검증하세요.');
    }
    final plan = desktop.work.run.plan!,
        config = desktop.work.settings.execution.appiumConfig;
    final value = await JourneyRecordingViewModel.fromPlan(
      projectRoot: widget.root!,
      projectId: widget.projectId,
      qaId: qa!.id,
      config: config,
      plan: plan,
    );
    if (!mounted ||
        !current ||
        !desktop.work.canUsePlan ||
        desktop.workspace.qaId != qa!.id ||
        desktop.work.run.plan != plan) {
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('다음 실행을 녹화할까요?'),
        content: Text(
          '${qa!.name}\n${value.package} · ${value.serial}\n로그인 또는 개인정보 입력을 포함하는 구간은 제외하세요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('다음 실행 녹화'),
          ),
        ],
      ),
    );
    if (ok == true &&
        mounted &&
        current &&
        desktop.workspace.qaId == qa!.id &&
        desktop.work.run.plan == plan &&
        desktop.work.canUsePlan) {
      rec.arm(value, config, plan['blueprintSnapshotHash']);
    }
  }

  Future<void> showImage(Future<Uint8List> bytes, String name) async {
    final data = await bytes;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(name),
        content: SizedBox(
          width: 720,
          height: 520,
          child: InteractiveViewer(
            maxScale: 6,
            child: Image.memory(
              data,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Text('이미지를 표시할 수 없습니다.'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }

  Future<void> manualStart() async {
    final target = widget.manual!;
    if (!current) throw const FormatException('대상 프로젝트가 변경되었습니다.');
    if (qa != null &&
        !JourneyRecordingViewModel.canLinkManual(qa!.source, target.package)) {
      throw const FormatException('현재 앱에서 녹화 가능한 QA를 선택하세요.');
    }
    await rec.startManual((
      projectRoot: target.projectRoot,
      projectId: target.projectId,
      qaId: qa?.id,
      serial: target.serial,
      package: target.package,
    ));
    if (!mounted) {
      await rec.stop(outcome: 'cancelled');
      return;
    }
    ownsManual = true;
  }

  Future<void> finish(bool failure) async {
    if (!ownsManual) return;
    await rec.stop(
      outcome: failure ? 'failed' : 'completed',
      captureFailure: failure,
    );
    ownsManual = false;
    if (mounted) await load();
  }

  Future<void> chooseQa() async {
    final options =
        project?.documents
            .where(
              (q) => JourneyRecordingViewModel.canLinkManual(
                q.source,
                widget.manual!.package,
              ),
            )
            .toList() ??
        [];
    final picked = await pickListItem(
      context,
      title: '녹화와 연결할 QA',
      labels: ['프로젝트에만 저장', for (final q in options) q.name],
      selected: qa == null ? 0 : 1 + options.indexWhere((d) => d.id == qa!.id),
      searchLabel: 'QA 이름 검색',
    );
    if (picked != null && mounted) {
      setState(() => qa = picked == 0 ? null : options[picked - 1]);
      await load();
    }
  }

  QaProject? get project => desktop.workspace.workspace.projects
      .where((p) => p.id == widget.projectId)
      .firstOrNull;
  String recordTitle(AndroidJourneyReceipt row) {
    final q = project?.documents.where((q) => q.id == row.qaId).firstOrNull;
    final title = q?.storyboardJourneyName ?? q?.name ?? row.qaId ?? '수동 여정';
    final result = switch (row.outcome) {
      'passed' => '통과',
      'failed' => '실패',
      'completed' => '종료',
      'cancelled' => '중단',
      'blocked' => '차단',
      'infra_error' => '환경 오류',
      _ => row.outcome,
    };
    return '$title · $result';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([rec, desktop, widget.blocks]),
    builder: (context, _) {
      final manual = widget.manual;
      final armed =
          rec.armed?.projectId == widget.projectId &&
          rec.armed?.qaId == qa?.id &&
          rec.armed != null;
      final showAuto =
          widget.root != null &&
          manual == null &&
          qa != null &&
          current &&
          desktop.workspace.qaId == qa?.id &&
          desktop.documentPlatform == 'android';
      final recordingHere =
          rec.target?.projectId == widget.projectId &&
          rec.target?.qaId == qa?.id;
      final locked = busy || rec.working;
      return PopScope(
        canPop: !locked && !ownsManual,
        child: AlertDialog(
          title: Text(qa == null ? '여정 영상·사진' : '${qa!.name} · 영상·사진'),
          scrollable: true,
          content: SizedBox(
            width: 700,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                if (manual != null) ...[
                  Text('${manual.package} · ${manual.serial}'),
                  const Text('로그인이나 개인정보를 입력하기 전에 녹화를 종료하세요.'),
                  Wrap(
                    spacing: 6,
                    children: [
                      if (!ownsManual)
                        TextButton(
                          onPressed: locked || rec.occupied
                              ? null
                              : () => act(chooseQa),
                          child: Text(qa == null ? 'QA 연결 (선택)' : '연결된 QA 변경'),
                        ),
                      if (!ownsManual)
                        FilledButton.tonalIcon(
                          onPressed: locked || rec.occupied || !current
                              ? null
                              : () => act(manualStart),
                          icon: const Icon(Icons.fiber_manual_record, size: 15),
                          label: const Text('수동 녹화 시작'),
                        ),
                      if (ownsManual)
                        FilledButton(
                          onPressed: locked
                              ? null
                              : () => act(() => finish(false)),
                          child: const Text('녹화 종료'),
                        ),
                      if (ownsManual)
                        OutlinedButton(
                          onPressed: locked
                              ? null
                              : () => act(() => finish(true)),
                          child: const Text('버그 사진과 종료'),
                        ),
                    ],
                  ),
                ] else if (showAuto)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('다음 기능 실행 녹화'),
                    subtitle: Text(
                      armed
                          ? '${rec.armed!.package} · ${rec.armed!.serial}'
                          : '기기에 대상 앱을 먼저 열고, 녹화를 설정한 뒤 QA를 실행하세요.',
                    ),
                    value: armed,
                    onChanged: locked || rec.occupied ? null : (_) => act(arm),
                  ),
                if (rec.active && recordingHere)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      rec.capturing
                          ? '녹화 중'
                          : '녹화가 멈췄습니다. 종료하면 저장된 구간과 중단 사유를 확인할 수 있습니다.',
                    ),
                  ),
                if (rec.issue != null && recordingHere)
                  SelectableText(rec.issue!),
                if (error != null)
                  SelectableText(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (loading) const LinearProgressIndicator(),
                if (reportError != null) SelectableText(reportError!),
                if (report case final r?) ...[
                  const Divider(),
                  Text(
                    '최근 실행 · ${r.run.outcome}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  for (final f in r.files)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        f.video ? Icons.movie_outlined : Icons.photo_outlined,
                      ),
                      title: Text(f.path),
                      onTap: locked
                          ? null
                          : () => act(() async {
                              if (f.video) {
                                await openJourneyLocation(
                                  await r.verifiedPath(f),
                                  video: true,
                                );
                              } else {
                                await showImage(r.png(f), f.path);
                              }
                            }),
                    ),
                  TextButton.icon(
                    onPressed: locked
                        ? null
                        : () => act(() => openJourneyLocation(r.directory)),
                    icon: const Icon(Icons.folder_open),
                    label: const Text('실행 보고서 폴더 열기'),
                  ),
                ],
                if (!loading && records.isEmpty)
                  Text(
                    widget.root == null
                        ? '프로젝트 폴더를 연결하면 여정 녹화를 저장할 수 있습니다.'
                        : '저장된 여정 녹화가 없습니다.',
                  ),
                for (final r in records)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(recordTitle(r)),
                    subtitle: Text(
                      '${r.startedAt.toLocal().toString().split(".").first} · ${r.phase == 'engine' ? '기능 실행' : '수동 점검'}\n${r.package} · ${r.serial}',
                    ),
                    children: [
                      if (r.status != 'complete')
                        Text(
                          r.status == 'partial'
                              ? '일부 구간만 저장되었습니다.'
                              : '저장된 영상이 없습니다.',
                        ),
                      if (r.runId != null) SelectableText('실행 ID · ${r.runId}'),
                      if (r.issues.isNotEmpty)
                        SelectableText(r.issues.join('\n')),
                      for (final (i, path) in r.videos.indexed)
                        ListTile(
                          leading: const Icon(Icons.play_circle_outline),
                          title: Text('여정 영상 ${i + 1} 재생'),
                          onTap: locked
                              ? null
                              : () => act(
                                  () async => openJourneyLocation(
                                    await r.verifiedFile(path),
                                    video: true,
                                  ),
                                ),
                        ),
                      if (r.failurePng != null)
                        ListTile(
                          leading: const Icon(Icons.photo_outlined),
                          title: const Text('녹화 종료 시점 사진'),
                          onTap: locked
                              ? null
                              : () => act(
                                  () => showImage(
                                    r.verifiedFailurePng(),
                                    '녹화 종료 시점 사진',
                                  ),
                                ),
                        ),
                      TextButton.icon(
                        onPressed: locked
                            ? null
                            : () => act(() => openJourneyLocation(r.directory)),
                        icon: const Icon(Icons.folder_open),
                        label: const Text('녹화 폴더 열기'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            if (ownsManual && widget.returnToInspector)
              TextButton.icon(
                onPressed: locked
                    ? null
                    : () {
                        keepRecording = true;
                        Navigator.pop(context);
                      },
                icon: const Icon(Icons.arrow_back),
                label: const Text('녹화하면서 검사'),
              ),
            TextButton(
              onPressed: locked ? null : () => act(load),
              child: const Text('새로 고침'),
            ),
            TextButton(
              onPressed: locked || ownsManual
                  ? null
                  : () => Navigator.pop(context),
              child: const Text('닫기'),
            ),
          ],
        ),
      );
    },
  );
}
