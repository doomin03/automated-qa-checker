import 'package:flutter/material.dart';

import 'workbench/views/scenario_editor_view.dart';
import 'workbench/views/desktop_workspace_view.dart';


class QaApp extends StatefulWidget {
  const QaApp({this.legacyEditor = false, super.key});
  final bool legacyEditor;
  @override
  State<QaApp> createState() => _QaAppState();
}

class _QaAppState extends State<QaApp> {
  ThemeMode mode = ThemeMode.system;
  void toggle() {
    final now = mode == ThemeMode.system
        ? MediaQuery.platformBrightnessOf(context)
        : (mode == ThemeMode.dark ? Brightness.dark : Brightness.light);
    setState(
      () => mode = now == Brightness.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }

  ThemeData desktopTheme(Brightness mode) {
    final dark = mode == Brightness.dark;
    final base = dark ? const Color(0xff141413) : const Color(0xfff5f5f2);
    final ink = dark ? const Color(0xffecebe7) : const Color(0xff1c1b19);
    final accent = dark ? const Color(0xff7d94f2) : const Color(0xff3352d1);
    final colors = ColorScheme.fromSeed(seedColor: accent, brightness: mode)
        .copyWith(
          primary: accent,
          onSurface: ink,
          onSurfaceVariant: dark
              ? const Color(0xffa9a69f)
              : const Color(0xff5f5d57),
          surface: dark ? const Color(0xff1c1c1a) : Colors.white,
          outlineVariant: dark
              ? const Color(0xff3b3a36)
              : const Color(0xffd2d0ca),
          surfaceContainer: dark
              ? const Color(0xff242421)
              : const Color(0xffefeeea),
          error: dark ? const Color(0xffee6e62) : const Color(0xffc2352b),
        );
    final line = dark ? const Color(0xff2c2b28) : const Color(0xffe6e4df);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: colors.outlineVariant),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: base,
      visualDensity: VisualDensity.compact,
      // ux-v2 글꼴: Pretendard, 없으면 맑은 고딕.
      fontFamily: 'Pretendard',
      fontFamilyFallback: const ['Malgun Gothic', 'Segoe UI'],
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 52,
        titleSpacing: 8,
        shape: Border(bottom: BorderSide(color: line)),
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          fontFamily: 'Pretendard',
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: colors.onSurfaceVariant,
          shape: shape,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: line),
        ),
      ),
      listTileTheme: ListTileThemeData(
        selectedColor: ink,
        selectedTileColor: colors.surfaceContainer,
        shape: shape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant,
        thickness: 1,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size(36, 30),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: shape,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: base,
          minimumSize: const Size(40, 38),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(foregroundColor: ink, shape: shape),
      ),
      inputDecorationTheme: InputDecorationTheme(
        visualDensity: VisualDensity.standard,
        filled: true,
        fillColor: colors.surface,
        alignLabelWithHint: true,
        hintStyle: TextStyle(color: colors.onSurfaceVariant, fontSize: 14),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: accent, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'QA Checker',
    debugShowCheckedModeBanner: false,
    theme: widget.legacyEditor
        ? ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true)
        : desktopTheme(Brightness.light),
    darkTheme: widget.legacyEditor ? null : desktopTheme(Brightness.dark),
    themeMode: widget.legacyEditor ? ThemeMode.light : mode,
    home: widget.legacyEditor
        ? const ScenarioEditorView()
        : DesktopWorkspaceView(onToggleTheme: toggle),
  );
}
