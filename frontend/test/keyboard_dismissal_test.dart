import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/widgets/keyboard_dismissal.dart';

void main() {
  testWidgets(
    'touch outside dismisses the keyboard without intercepting taps',
    (tester) async {
      const search = Key('search');
      const blank = Key('blank');
      const relatedControl = Key('related');
      var taps = 0;

      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => KeyboardDismissal(child: child!),
          home: Scaffold(
            body: Column(
              children: [
                const TextField(key: search),
                TextFieldTapRegion(
                  child: TextButton(
                    key: relatedControl,
                    onPressed: () => taps++,
                    child: const Text('Search option'),
                  ),
                ),
                const SizedBox(key: blank, width: 100, height: 100),
              ],
            ),
          ),
        ),
      );

      await tester.enterText(find.byKey(search), 'Wiz');
      await tester.tap(find.byKey(relatedControl));
      await tester.pump();
      expect(taps, 1);
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.tapAt(tester.getCenter(find.byKey(blank)));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.text('Wiz'), findsOneWidget);
    },
  );
}
