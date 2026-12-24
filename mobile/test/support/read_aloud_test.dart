import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'read_aloud.dart';

void main() {
  testWidgets('says each stop once, in order, with what it is and how it '
      'stands', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Semantics(header: true, child: const Text('Your card')),
              const ExcludeSemantics(child: Text('a drawing')),
              const Text('Visa\nending 4242'),
              const ElevatedButton(onPressed: null, child: Text('Remove')),
              Semantics(
                container: true,
                label: 'Email',
                child: TextField(
                  controller: TextEditingController(text: 'a@b'),
                ),
              ),
              CheckboxListTile(
                value: true,
                onChanged: (_) {},
                title: const Text('Renew'),
              ),
              Semantics(
                container: true,
                link: true,
                label: 'Terms',
                hint: 'Opens the website',
                onTap: () {},
                child: const SizedBox(width: 48, height: 48),
              ),
              Semantics(
                container: true,
                button: true,
                selected: true,
                label: '1 h',
                onTap: () {},
                child: const SizedBox(width: 48, height: 48),
              ),
              GestureDetector(
                onTap: () {},
                child: const SizedBox(width: 48, height: 48),
              ),
              Semantics(
                container: true,
                liveRegion: true,
                child: const Text('Nothing was charged.'),
              ),
            ],
          ),
        ),
      ),
    );
    expect(readAloud(t), [
      'Your card, heading',
      'Visa / ending 4242',
      'Remove, button, disabled',
      'Email, a@b, text field',
      'Renew, checked',
      'Terms, Opens the website, link',
      '1 h, button, selected',
      '(no words), can be tapped',
      '(told) Nothing was charged.',
    ]);
    h.dispose();
  });

  testWidgets('leaves out the page under a dialog', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const AlertDialog(
                title: Text('Sure?'),
                semanticLabel: 'A question',
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(readAloud(t), contains('Sure?'));
    expect(readAloud(t), isNot(contains('Open, button')));
    // The dialog's own name is told as it opens: no stop.
    expect(readAloud(t), isNot(contains(contains('A question'))));
    h.dispose();
  });
}
