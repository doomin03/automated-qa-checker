import 'package:flutter/material.dart';

/// A separate caption can wrap without shrinking into an input's outline.
class FieldCaption extends StatelessWidget {
  const FieldCaption(this.caption, {required this.child, super.key});

  final String caption;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Text(caption, style: Theme.of(context).textTheme.labelLarge),
      ),
      const SizedBox(height: 6),
      Semantics(label: caption, child: child),
    ],
  );
}
