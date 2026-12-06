/// A composite component can tell which of its children show an error, so it
/// can reveal one it keeps off screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:formio/formio.dart';

import 'support/pump_form.dart';

/// Lists each child's key with whether it shows an error, and the error at
/// `box.name` read by path.
Widget _box(FormioFieldContext ctx) => Column(
      children: [
        for (final child in ctx.component['components'] as List)
          Text('${child['key']}: '
              '${ctx.hasErrorWithin(child as Map<String, dynamic>)}'),
        Text('errorAt: ${ctx.errorAt('box.name')?.rule}'),
      ],
    );

final _form = formOf([
  {
    'type': 'box',
    'key': 'box',
    'input': true,
    'components': [
      field('textfield', 'name'),
      {
        'type': 'panel',
        'key': 'details',
        'input': false,
        'components': [field('textfield', 'deep')],
      },
      field('textfield', 'other'),
    ],
  },
]);

Future<void> _pump(WidgetTester tester, List<FormLogicError> errors) =>
    pumpForm(
      tester,
      engine: FakeEngine(errors: errors),
      customComponents: {'box': _box},
      form: _form,
    );

Future<void> _submit(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(ElevatedButton, 'Submit'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('reports a child error once the form is submitted',
      (tester) async {
    await _pump(tester, const [
      FormLogicError(path: 'box.name', rule: 'required'),
    ]);

    expect(find.text('name: false'), findsOneWidget);
    expect(find.text('errorAt: null'), findsOneWidget);

    await _submit(tester);

    expect(find.text('name: true'), findsOneWidget);
    expect(find.text('details: false'), findsOneWidget);
    expect(find.text('other: false'), findsOneWidget);
    expect(find.text('errorAt: required'), findsOneWidget);
  });

  testWidgets('finds an error nested under a layout child', (tester) async {
    await _pump(tester, const [
      FormLogicError(path: 'box.deep', rule: 'required'),
    ]);

    await _submit(tester);

    expect(find.text('name: false'), findsOneWidget);
    expect(find.text('details: true'), findsOneWidget);
    expect(find.text('other: false'), findsOneWidget);
  });

  test('a context built without a renderer reports no child errors', () {
    final ctx = FormioFieldContext(
      context: _NoContext(),
      theme: const FormioTheme(),
      component: const {},
      path: 'box',
      data: () => const {},
      read: (_) => null,
      write: (_, __, {bool immediate = false}) {},
      errorFor: (_) => null,
      controllerFor: (_) => TextEditingController(),
      focusFor: (_) => FocusNode(),
      renderChild: (_) => const SizedBox.shrink(),
      builtin: (_) => const SizedBox.shrink(),
      chrome: (control, {bool showLabel = true}) => control,
      setActions: (_) {},
      releaseActions: (_) {},
    );

    expect(ctx.hasErrorWithin(field('textfield', 'name')), isFalse);
  });
}

class _NoContext extends Fake implements BuildContext {}
