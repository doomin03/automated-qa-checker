import 'package:flutter/material.dart';

abstract final class WorkbenchStyle {
  static const canvas = Color(0xff151a22);
  static const chrome = Color(0xff11161d);
  static const panel = Color(0xff1c232e);
  static const raised = Color(0xff252e3a);
  static const border = Color(0xff384455);
  static const ink = Color(0xffedf2f7);
  static const muted = Color(0xffb1becc);
  static const accent = Color(0xff8edbc8);
  static const active = Color(0xff203d3a);
  static const caution = Color(0xffedc581);
  static const radius = BorderRadius.all(Radius.circular(8));

  static String runLabel(String status) =>
      const {
        'not_started': '실행 전',
        'starting': '실행 준비 중',
        'running': '실행 중',
        'validated': '검증 완료',
        'validating': '검증 중',
        'validation_error': '검증 오류',
        'validation_stale': '다시 검증 필요',
        'checking_result': '실행 결과 확인 중',
        'passed': '통과',
        'failed': '실패',
        'blocked': '차단됨',
        'unsupported': '미지원',
        'unrun': '미실행',
        'cancel_requested': '취소 요청 중',
        'cancelling': '취소 요청 중',
        'cancelled_before_start': '실행 시작 전 취소됨',
        'cancelled': '취소됨',
        'infra_error': '실행 환경 오류',
        'error': '오류',
        'completed': '실행 완료',
      }[status] ??
      status;
}

class WorkbenchRunStatus extends StatelessWidget {
  const WorkbenchRunStatus(this.status, {super.key, this.style});
  final String status;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => Text(
    WorkbenchStyle.runLabel(status),
    style: style,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}
