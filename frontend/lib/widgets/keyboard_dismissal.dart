import 'package:flutter/material.dart';

/// Dismisses the keyboard on touch outside an input and its associated controls.
class KeyboardDismissal extends StatelessWidget {
  const KeyboardDismissal({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Actions(
      actions: {
        EditableTextTapOutsideIntent:
            CallbackAction<EditableTextTapOutsideIntent>(
              onInvoke: (intent) => intent.focusNode.unfocus(),
            ),
      },
      child: child,
    );
  }
}
