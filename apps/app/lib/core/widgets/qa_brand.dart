import 'package:flutter/material.dart';

/// 로고 「픽셀 Q」(ux-v2 logo-mark.svg). 칸은 글자색이라 밝은 테마에서 검정, 어두운 테마에서 흰색이다.
class QaLogo extends StatelessWidget {
  const QaLogo({this.size = 26, super.key});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _Mark(Theme.of(context).colorScheme.onSurface),
  );
}

class _Mark extends CustomPainter {
  _Mark(this.ink);
  final Color ink;
  static const cells = [
    (2.0, 2.0),
    (11.5, 2.0),
    (21.0, 2.0),
    (2.0, 11.5),
    (21.0, 11.5),
    (2.0, 21.0),
    (11.5, 21.0),
  ];
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32);
    void cell(double x, double y, Color c) => canvas.drawRRect(
      RRect.fromLTRBR(x, y, x + 8, y + 8, const Radius.circular(2.2)),
      Paint()..color = c,
    );
    for (final (x, y) in cells) {
      cell(x, y, ink);
    }
    cell(22.5, 22.5, const Color(0xff3dae6e));
  }

  @override
  bool shouldRepaint(_Mark old) => old.ink != ink;
}

/// 블루프린트 캔버스 색: 테마와 관계없이 어두운 격자(ux-v2 bp.css·bp-nodes.css).
abstract final class Bp {
  static const canvas = Color(0xff1b1c1f),
      gridMinor = Color(0x08ffffff),
      gridMajor = Color(0x0effffff);
  static const node = Color(0xff202125),
      nodeEdge = Color(0xff0b0b0d),
      field = Color(0xff151619),
      fieldEdge = Color(0xff303238);
  static const text = Color(0xffd6d7da),
      muted = Color(0xffa6a8ae),
      wire = Color(0xffe6e6e6),
      select = Color(0xfff2a93b);
  static const pass = Color(0xff55c287),
      fail = Color(0xffee6e62),
      running = Color(0xff7d94f2),
      infra = Color(0xffdda54c);

  /// 블록 종류별 머리 색: 열기 파랑, 입력 청록, 선택 주황, 확인 초록, 증거 보라, 시작·끝 회청.
  static Color head(Map<String, dynamic> node) {
    final a = '${node['action'] ?? ''}'.toLowerCase(), t = '${node['type']}';
    bool has(List<String> words) => words.any(a.contains);
    return Color(switch (t) {
      'start' || 'end' => 0xff4a5b76,
      'branch' => 0xff8a5a9e,
      'assertion' => 0xff3e8c50,
      _ when a.startsWith('assert') => 0xff3e8c50,
      _ when has(['input', 'fill', 'type']) => 0xff2d8a7e,
      _ when has(['tap', 'click', 'select']) => 0xffb07a2a,
      _ when has(['screenshot', 'capture']) => 0xff6b5ca5,
      _ => 0xff3d6fa5,
    });
  }
}

/// 상단 바 알약 탭(ux-v2 parts.css .tab). 선택되면 가라앉은 면과 굵은 글자.
class QaTab extends StatelessWidget {
  const QaTab({
    required this.label,
    this.icon,
    this.selected = false,
    this.onPressed,
    super.key,
  });
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final fg = selected ? c.onSurface : c.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: fg,
          backgroundColor: selected ? c.surfaceContainer : null,
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: const StadiumBorder(),
          textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}

/// 블루프린트 격자: 16px 옅은 칸 + 128px 짙은 칸(ux-v2 bp.css).
class BpGrid extends CustomPainter {
  const BpGrid();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Bp.canvas);
    for (final (step, color) in [(16.0, Bp.gridMinor), (128.0, Bp.gridMajor)]) {
      final pen = Paint()..color = color;
      for (double x = 0; x < size.width; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), pen);
      }
      for (double y = 0; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
      }
    }
  }

  @override
  bool shouldRepaint(BpGrid old) => false;
}
