import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class TerminalTabItem<T extends Object> {
  const TerminalTabItem(
    this.id,
    this.label, {
    required this.detail,
    required this.running,
    this.close,
  });
  final T id;
  final String label, detail;
  final bool running;
  final VoidCallback? close;
}

/// Keyboard bindings only apply to the focused tab, leaving shell input alone.
class TerminalTabStrip<T extends Object> extends StatefulWidget {
  const TerminalTabStrip({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
    this.onAdd,
    this.addKey,
    this.keyPrefix = 'terminal',
  });
  final List<TerminalTabItem<T>> tabs;
  final T? selected;
  final ValueChanged<T> onSelect;
  final VoidCallback? onAdd;
  final Key? addKey;
  final String keyPrefix;
  @override
  State<TerminalTabStrip<T>> createState() => _TerminalTabStripState<T>();
}

class _TerminalTabStripState<T extends Object>
    extends State<TerminalTabStrip<T>> {
  final scroll = ScrollController();
  final nodes = <T, FocusNode>{};
  double tabWidth = 160;
  static const foreground = Color(0xffd4d4d4), accent = Color(0xff75beff);

  @override
  void didUpdateWidget(TerminalTabStrip<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final removed = nodes.keys
        .where((id) => !widget.tabs.any((tab) => tab.id == id))
        .toList();
    for (final id in removed) {
      final node = nodes.remove(id)!;
      final hadFocus = node.hasFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (hadFocus && mounted) nodes[widget.selected]?.requestFocus();
        node.dispose();
      });
    }
    if (oldWidget.selected != widget.selected ||
        oldWidget.tabs.length != widget.tabs.length) {
      scheduleReveal();
    }
  }

  void scheduleReveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted ||
        !scroll.hasClients ||
        !scroll.position.hasContentDimensions) {
      return;
    }
    final index = widget.tabs.indexWhere((t) => t.id == widget.selected);
    if (index < 0) return;
    final start = tabWidth * index,
        end = start + tabWidth,
        position = scroll.position;
    if (start < position.pixels ||
        end > position.pixels + position.viewportDimension) {
      final offset = start < position.pixels
          ? start
          : end - position.viewportDimension;
      scroll.jumpTo(offset.clamp(0.0, position.maxScrollExtent));
    }
  });

  KeyEventResult onKey(int i, KeyEvent event) {
    if (event is! KeyDownEvent ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isAltPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.delete) {
      final close = widget.tabs[i].close;
      if (close == null) return KeyEventResult.ignored;
      close();
      return KeyEventResult.handled;
    }
    final n = widget.tabs.length;
    final target = key == LogicalKeyboardKey.arrowLeft
        ? (i - 1 + n) % n
        : key == LogicalKeyboardKey.arrowRight
        ? (i + 1) % n
        : key == LogicalKeyboardKey.home
        ? 0
        : key == LogicalKeyboardKey.end
        ? n - 1
        : -1;
    if (target < 0) return KeyEventResult.ignored;
    final id = widget.tabs[target].id;
    widget.onSelect(id);
    nodes[id]?.requestFocus();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    scroll.dispose();
    for (final node in nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xff202124),
    child: LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth < 420 ? 127.0 : 166.0;
        if (tabWidth != width) {
          tabWidth = width;
          scheduleReveal();
        }
        final overflow = widget.tabs.length * width > bounds.maxWidth - 32;
        return Row(
          children: [
            Expanded(
              child: widget.tabs.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        '열린 세션 없음',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: foreground),
                      ),
                    )
                  : SingleChildScrollView(
                      controller: scroll,
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (i, tab) in widget.tabs.indexed)
                            Container(
                              width: width,
                              height: 36,
                              decoration: BoxDecoration(
                                color: tab.id == widget.selected
                                    ? const Color(0xff303236)
                                    : const Color(0xff202124),
                                border: Border(
                                  top: BorderSide(
                                    width: 2,
                                    color: tab.id == widget.selected
                                        ? accent
                                        : Colors.transparent,
                                  ),
                                  right: const BorderSide(
                                    color: Color(0xff414447),
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Tooltip(
                                      message: '${tab.label} · ${tab.detail}',
                                      child: Semantics(
                                        selected: tab.id == widget.selected,
                                        child: Focus(
                                          canRequestFocus: false,
                                          onKeyEvent: (_, e) => onKey(i, e),
                                          child: TextButton(
                                            key: ValueKey(
                                              '${widget.keyPrefix}-tab-${tab.id}',
                                            ),
                                            focusNode: nodes.putIfAbsent(
                                              tab.id,
                                              FocusNode.new,
                                            ),
                                            style: TextButton.styleFrom(
                                              foregroundColor: foreground,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                  ),
                                              minimumSize: Size.zero,
                                              shape:
                                                  const RoundedRectangleBorder(),
                                            ),
                                            onPressed: () =>
                                                widget.onSelect(tab.id),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.terminal,
                                                  size: 15,
                                                  color: tab.running
                                                      ? const Color(0xff91c7a3)
                                                      : const Color(0xff9aa0a7),
                                                ),
                                                const SizedBox(width: 5),
                                                Expanded(
                                                  child: Text(
                                                    tab.label,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 26,
                                    child: IconButton(
                                      key: ValueKey(
                                        '${widget.keyPrefix}-tab-close-${tab.id}',
                                      ),
                                      tooltip: '${tab.label} 탭 닫기',
                                      padding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      iconSize: 14,
                                      color: foreground,
                                      disabledColor: const Color(0xff62666b),
                                      onPressed: tab.close,
                                      icon: const Icon(Icons.close),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
            if (overflow && widget.tabs.length > 1)
              SizedBox(
                width: 30,
                child: PopupMenuButton<T>(
                  tooltip: '열린 터미널 목록',
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.keyboard_arrow_down,
                    size: 18,
                    color: foreground,
                  ),
                  onSelected: widget.onSelect,
                  itemBuilder: (_) => [
                    for (final tab in widget.tabs)
                      CheckedPopupMenuItem<T>(
                        value: tab.id,
                        checked: tab.id == widget.selected,
                        child: Text(tab.label),
                      ),
                  ],
                ),
              ),
            SizedBox(
              width: 32,
              child: IconButton(
                key: widget.addKey,
                tooltip: '새 세션',
                padding: EdgeInsets.zero,
                color: foreground,
                disabledColor: const Color(0xff62666b),
                onPressed: widget.onAdd,
                icon: const Icon(Icons.add, size: 19),
              ),
            ),
          ],
        );
      },
    ),
  );
}
