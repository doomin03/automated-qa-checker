import 'package:flutter/material.dart';

import 'workbench/views/scenario_editor_view.dart';
import 'workbench/views/desktop_workspace_view.dart';
import 'workbench/views/workbench_style.dart';

class QaApp extends StatelessWidget {
  const QaApp({this.legacyEditor = false, super.key});
  final bool legacyEditor;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Automated QA Desktop',
    debugShowCheckedModeBanner: false,
    theme: legacyEditor
        ? ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true)
        : ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: WorkbenchStyle.accent,
              brightness: Brightness.dark,
              surface: WorkbenchStyle.panel,
              primary: WorkbenchStyle.accent,
            ),
            useMaterial3: false,
            fontFamily: 'Segoe UI',
            fontFamilyFallback: const ['Malgun Gothic'],
            textTheme: const TextTheme(
              bodyMedium: TextStyle(fontSize: 13, color: WorkbenchStyle.ink),
              bodySmall: TextStyle(fontSize: 12, color: WorkbenchStyle.muted),
              titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                foregroundColor: WorkbenchStyle.ink,
                minimumSize: const Size(36, 30),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: const RoundedRectangleBorder(
                  borderRadius: WorkbenchStyle.radius,
                ),
              ),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                foregroundColor: WorkbenchStyle.ink,
                minimumSize: const Size(36, 30),
                side: const BorderSide(color: WorkbenchStyle.border),
                shape: const RoundedRectangleBorder(
                  borderRadius: WorkbenchStyle.radius,
                ),
              ),
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: WorkbenchStyle.accent,
                foregroundColor: WorkbenchStyle.chrome,
                minimumSize: const Size(36, 32),
                textStyle: const TextStyle(
                  fontFamily: 'Segoe UI',
                  fontFamilyFallback: ['Malgun Gothic'],
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                shape: const RoundedRectangleBorder(
                  borderRadius: WorkbenchStyle.radius,
                ),
              ),
            ),
            inputDecorationTheme: const InputDecorationTheme(
              isDense: true,
              filled: true,
              fillColor: WorkbenchStyle.canvas,
              hintStyle: TextStyle(color: WorkbenchStyle.muted),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(borderRadius: WorkbenchStyle.radius),
              enabledBorder: OutlineInputBorder(
                borderRadius: WorkbenchStyle.radius,
                borderSide: BorderSide(color: WorkbenchStyle.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: WorkbenchStyle.radius,
                borderSide: BorderSide(color: WorkbenchStyle.accent, width: 2),
              ),
            ),
            dividerColor: WorkbenchStyle.border,
            cardColor: WorkbenchStyle.panel,
            dialogTheme: const DialogThemeData(
              backgroundColor: WorkbenchStyle.panel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(14)),
              ),
            ),
            visualDensity: VisualDensity.compact,
            scaffoldBackgroundColor: WorkbenchStyle.canvas,
          ),
    home: legacyEditor
        ? const ScenarioEditorView()
        : const DesktopWorkspaceView(),
  );
}
