import 'dart:async';
import 'dart:io';

import 'package:automated_qa_desktop/features/interactive_terminal/repositories/terminal_preferences_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Widget tests exercise the terminal surface even on a workstation with a
/// signed-in CLI. Native process acceptance has separate Windows coverage.
Future<void> isolateTerminalPrograms(String workspace, String temporary) async {
  final preferences = TerminalPreferencesRepository(workspace);
  for (final provider in ['codex', 'claude']) {
    await preferences.remember(
      provider,
      File('$temporary/uninstalled-$provider.exe').absolute.path,
    );
  }
}

Future<void> waitForTerminalWidget(
  WidgetTester tester,
  Finder finder, {
  bool present = true,
}) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (finder.evaluate().isNotEmpty != present &&
      DateTime.now().isBefore(end)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(finder, present ? findsWidgets : findsNothing);
}

Future<void> finishTerminalOperation(
  WidgetTester tester,
  String label,
  Future<void> Function() operation,
) async {
  var complete = false;
  Object? failure;
  StackTrace? failureStack;
  final end = DateTime.now().add(const Duration(seconds: 15));
  // Keep the widget's zone live while native stream cancellation returns
  // through the OS event loop. Waiting inside runAsync alone stalls futures
  // created in the widget-test zone.
  unawaited(
    operation().then<void>(
      (_) => complete = true,
      onError: (Object error, StackTrace stack) {
        failure = error;
        failureStack = stack;
        complete = true;
      },
    ),
  );
  while (!complete && DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
  }
  expect(complete, isTrue, reason: '$label did not release its resources');
  if (failure != null) Error.throwWithStackTrace(failure!, failureStack!);
}
