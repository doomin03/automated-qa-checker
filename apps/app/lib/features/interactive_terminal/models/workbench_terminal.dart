import 'dart:async';

import 'package:xterm2/xterm.dart';

// Resizing ends a synchronized terminal update. xterm can notify its renderer
// while that renderer is still laying out the viewport. Keep the PTY size
// synchronous and deliver that repaint after the current layout returns.
class WorkbenchTerminal extends Terminal {
  WorkbenchTerminal() : super(maxLines: 10000);
  bool _resizing = false;
  bool _notificationQueued = false;

  @override
  void resize(
    int newWidth,
    int newHeight, [
    int? pixelWidth,
    int? pixelHeight,
  ]) {
    _resizing = true;
    try {
      super.resize(newWidth, newHeight, pixelWidth, pixelHeight);
    } finally {
      _resizing = false;
    }
  }

  @override
  void notifyListeners() {
    if (!_resizing) {
      super.notifyListeners();
      return;
    }
    if (_notificationQueued) return;
    _notificationQueued = true;
    scheduleMicrotask(() {
      _notificationQueued = false;
      super.notifyListeners();
    });
  }
}
