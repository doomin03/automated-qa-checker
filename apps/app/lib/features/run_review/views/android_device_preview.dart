import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/android_inspector_service.dart';
import '../view_models/journey_recording_view_model.dart';
import 'masked_device_frame.dart';

class AndroidDevicePreview extends StatefulWidget {
  const AndroidDevicePreview({
    super.key,
    required this.source,
    required this.config,
    required this.executing,
    required this.onClose,
  });

  final String source, config;
  final bool executing;
  final VoidCallback onClose;

  @override
  State<AndroidDevicePreview> createState() => _AndroidDevicePreviewState();
}

class _AndroidDevicePreviewState extends State<AndroidDevicePreview>
    with WidgetsBindingObserver {
  Timer? _timer;
  AndroidDeviceScan? _scan;
  ui.Image? _image;
  String? _package, _serial, _issue;
  double _aspect = 9 / 19.5;
  bool _mosaic = true, _paused = false, _visible = true, _busy = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _visible = _isVisible(WidgetsBinding.instance.lifecycleState);
    _reset();
  }

  bool _isVisible(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = _isVisible(state);
    if (_visible == visible) return;
    setState(() {
      _visible = visible;
      _mosaic = true;
      _reset();
    });
  }

  @override
  void didUpdateWidget(AndroidDevicePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.config != oldWidget.config ||
        widget.source != oldWidget.source ||
        widget.executing && !oldWidget.executing && !_mosaic) {
      _mosaic = true;
      _reset();
    }
  }

  void _reset() {
    _revision++;
    _timer?.cancel();
    _scan?.cancel();
    _image?.dispose();
    _image = null;
    _issue = null;
    _serial = null;
    _package = JourneyRecordingViewModel.packageFromSource(widget.source);
    _schedule(Duration.zero);
  }

  void _schedule(Duration delay) {
    if (!mounted ||
        !_visible ||
        _paused ||
        _busy ||
        widget.config.isEmpty ||
        _package == null) {
      return;
    }
    _timer?.cancel();
    _timer = Timer(delay, _capture);
  }

  Future<void> _capture() async {
    if (_busy || !mounted || !_visible || _paused || _package == null) return;
    if (ModalRoute.of(context)?.isCurrent == false) {
      _schedule(const Duration(seconds: 1));
      return;
    }
    final service = context.read<AndroidInspectorService>();
    final token = _revision, mosaic = _mosaic, package = _package!;
    final scan = _scan = AndroidDeviceScan();
    _busy = true;
    ui.Image? next;
    try {
      final serial =
          _serial ??
          await JourneyRecordingViewModel.configuredSerial(widget.config);
      if (!mounted || token != _revision) return;
      _serial = serial;
      final bytes = await service.previewPng(
        serial,
        package,
        mosaic: mosaic,
        scan: scan,
      );
      if (!mounted || token != _revision) return;
      final header = ByteData.sublistView(bytes);
      final width = header.getUint32(16), height = header.getUint32(20);
      if (width == 0 ||
          height == 0 ||
          width > 8192 ||
          height > 8192 ||
          width * height > 20000000) {
        throw const FormatException('기기 화면의 크기를 확인할 수 없습니다.');
      }
      final longest = math.max(width, height);
      final scale = math.min(1.0, (mosaic ? 128 : 960) / longest);
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: math.max(1, (width * scale).round()),
        targetHeight: math.max(1, (height * scale).round()),
      );
      try {
        final sample = (await codec.getNextFrame()).image;
        if (mosaic) {
          try {
            next = await maskedDeviceFrame(sample);
          } finally {
            sample.dispose();
          }
        } else {
          next = sample;
        }
      } finally {
        codec.dispose();
      }
      if (!mounted || token != _revision) return;
      final previous = _image;
      setState(() {
        _image = next;
        next = null;
        _aspect = width / height;
        _issue = null;
      });
      previous?.dispose();
    } catch (e) {
      if (!mounted || token != _revision) return;
      final message = e is FormatException ? e.message : '기기 연결과 대상 앱을 확인하세요.';
      if (_image != null || _issue != message) {
        setState(() {
          _image?.dispose();
          _image = null;
          _issue = message;
        });
      }
    } finally {
      next?.dispose();
      _busy = false;
      _scan = null;
      _schedule(
        token != _revision
            ? Duration.zero
            : _issue == null
            ? const Duration(milliseconds: 300)
            : const Duration(seconds: 4),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _visible = false;
    _revision++;
    _timer?.cancel();
    _scan?.cancel();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final issue = widget.config.isEmpty
        ? '실행할 기기를 선택하세요.'
        : _package == null
        ? '미리보기에는 하나의 Android 대상 앱이 필요합니다.'
        : _paused
        ? '미리보기 일시정지'
        : _issue;
    return ColoredBox(
      color: colors.surface,
      child: Column(
        children: [
          SizedBox(
            height: 36,
            child: Row(
              children: [
                const SizedBox(width: 10),
                const Icon(Icons.phone_android_outlined, size: 16),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    '기기 화면',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _icon(
                  _mosaic ? Icons.grid_on : Icons.visibility_outlined,
                  _mosaic ? '모자이크 해제' : '모자이크 켜기',
                  widget.executing || widget.config.isEmpty || _package == null
                      ? null
                      : () => setState(() {
                          _mosaic = !_mosaic;
                          _reset();
                        }),
                ),
                _icon(
                  _paused ? Icons.play_arrow : Icons.pause,
                  _paused ? '미리보기 재개' : '미리보기 일시정지',
                  () => setState(() {
                    _paused = !_paused;
                    _mosaic = true;
                    _reset();
                  }),
                ),
                _icon(Icons.close, '기기 화면 닫기', widget.onClose),
              ],
            ),
          ),
          Expanded(
            child: ColoredBox(
              color: const Color(0xff111213),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: AspectRatio(
                    aspectRatio: _aspect,
                    child: ColoredBox(
                      key: const Key('android-preview-viewport'),
                      color: Colors.black,
                      child: _image != null
                          ? RawImage(
                              key: const Key('android-preview-frame'),
                              image: _image,
                              fit: BoxFit.fill,
                              filterQuality: _mosaic
                                  ? FilterQuality.none
                                  : FilterQuality.low,
                            )
                          : Center(
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Text(
                                  issue ?? '기기 화면 연결 중…',
                                  textAlign: TextAlign.center,
                                  maxLines: 5,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 27,
            child: Row(
              children: [
                const SizedBox(width: 10),
                Icon(
                  Icons.circle,
                  size: 7,
                  color: _image == null ? colors.outline : colors.primary,
                ),
                const SizedBox(width: 7),
                Text(
                  _image != null
                      ? '실시간'
                      : _paused
                      ? '일시정지'
                      : '대기',
                  style: theme.textTheme.labelSmall,
                ),
                const Spacer(),
                Text(
                  _mosaic ? '모자이크' : '원본',
                  style: theme.textTheme.labelSmall,
                ),
                const SizedBox(width: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _icon(IconData icon, String label, VoidCallback? onPressed) =>
      IconButton(
        tooltip: label,
        icon: Icon(icon, size: 16),
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 30, height: 30),
      );
}
