import 'package:deterministic_todo/ui/link_text_editing_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a keyboard rewriting the linked word to add a space keeps the link',
    () {
      final controller = LinkTextEditingController.fromMarkdown(
        'Vedi [example.com › documento](https://example.com/documento)',
      );
      final before = controller.text;
      // The keyboard replaces "Vedi example.com › documento" with the same
      // words plus a space: the whole label sits inside the replaced range.
      controller.value = TextEditingValue(
        text: 'Vedi  example.com › documento ',
        selection: TextSelection.collapsed(offset: before.length + 2),
      );
      expect(
        controller.toMarkdown(),
        'Vedi  [example.com › documento](https://example.com/documento) ',
      );
      controller.dispose();
    },
  );

  test('a link deleted and typed back in two steps stays a link', () {
    final controller = LinkTextEditingController.fromMarkdown(
      'Leggi [Paper](https://example.com/paper) oggi',
    );
    // Step 1: the keyboard deletes the word around the caret...
    controller.value = const TextEditingValue(
      text: 'Leggi  oggi',
      selection: TextSelection.collapsed(offset: 6),
    );
    expect(controller.links, isEmpty);
    // ...step 2: and commits it again followed by a space.
    controller.value = const TextEditingValue(
      text: 'Leggi Paper  oggi',
      selection: TextSelection.collapsed(offset: 12),
    );
    expect(
      controller.toMarkdown(),
      'Leggi [Paper](https://example.com/paper)  oggi',
    );
    controller.dispose();
  });

  test('a link deleted on purpose does not come back with other text', () {
    final controller = LinkTextEditingController.fromMarkdown(
      'Leggi [Paper](https://example.com/paper) oggi',
    );
    controller.value = const TextEditingValue(
      text: 'Leggi  oggi',
      selection: TextSelection.collapsed(offset: 6),
    );
    controller.value = const TextEditingValue(
      text: 'Leggi Libro oggi',
      selection: TextSelection.collapsed(offset: 11),
    );
    // A later edit that retypes the old label is not a restoration.
    controller.value = const TextEditingValue(
      text: 'Leggi Libro oggi Paper',
      selection: TextSelection.collapsed(offset: 22),
    );
    expect(controller.links, isEmpty);
    expect(controller.toMarkdown(), 'Leggi Libro oggi Paper');
    controller.dispose();
  });

  test('a single space after a pasted link survives the next save', () {
    final first = LinkTextEditingController.fromMarkdown('');
    first.value = const TextEditingValue(
      text: 'Nota https://example.com/documento',
      selection: TextSelection.collapsed(offset: 34),
    );
    final saved = first.toMarkdown();
    final reopened = LinkTextEditingController.fromMarkdown(saved);
    reopened.value = TextEditingValue(
      text: '${reopened.text} ',
      selection: TextSelection.collapsed(offset: reopened.text.length + 1),
    );
    expect(reopened.toMarkdown(), '$saved ');
    first.dispose();
    reopened.dispose();
  });

  test('pasting over a selection does not inherit a previous link', () {
    final controller = LinkTextEditingController.fromMarkdown(
      'Nota Web [example.com › documento](https://example.com/old)',
    );
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
    controller.value = const TextEditingValue(
      text: 'Nota Web aggiornata https://example.com/documento',
      selection: TextSelection.collapsed(offset: 48),
    );
    expect(controller.links, isEmpty);
    expect(controller.toMarkdown(), isNot(contains('https://example.com/old')));
    expect(controller.toMarkdown(), contains('https://example.com/documento'));
    controller.dispose();
  });

  test('nasconde URL Markdown e li conserva al salvataggio', () {
    final controller = LinkTextEditingController.fromMarkdown(
      'Leggi [Paper1](https://example.com/paper) oggi',
    );

    expect(controller.text, 'Leggi Paper1 oggi');
    expect(controller.text, isNot(contains('https://')));
    expect(
      controller.toMarkdown(),
      'Leggi [Paper1](https://example.com/paper) oggi',
    );
  });

  test('aggiunge e rimuove un link dal testo selezionato', () {
    final controller = LinkTextEditingController.fromMarkdown('Apri ricerca');
    controller.selection = const TextSelection(baseOffset: 5, extentOffset: 12);

    expect(controller.addLink('https://example.com'), isTrue);
    expect(controller.toMarkdown(), 'Apri [ricerca](https://example.com)');
    expect(controller.removeSelectedLink(), isTrue);
    expect(controller.toMarkdown(), 'Apri ricerca');
  });

  test('rimuove direttamente un link importato dalla descrizione', () {
    final controller = LinkTextEditingController.fromMarkdown(
      '[Paper](https://example.com/paper)',
    );

    controller.removeLink(controller.links.single);

    expect(controller.text, 'Paper');
    expect(controller.links, isEmpty);
    expect(controller.toMarkdown(), 'Paper');
  });

  test('riconosce automaticamente URL completi e www', () {
    final controller = LinkTextEditingController.fromMarkdown(
      'Console https://play.google.com/console e www.example.com.',
    );

    expect(controller.links, hasLength(2));
    expect(controller.links.last.url, 'https://www.example.com');
    expect(
      controller.toMarkdown(),
      'Console [play.google.com › console](https://play.google.com/console) '
      'e [example.com](https://www.example.com).',
    );
  });

  test('identical labels retain distinct URLs after prefix insertion', () {
    final controller = LinkTextEditingController.fromMarkdown(
      '[Apri](https://example.com/a) e [Apri](https://example.com/b)',
    );
    controller.value = TextEditingValue(
      text: 'Prima ${controller.text}',
      selection: const TextSelection.collapsed(offset: 6),
    );
    expect(
      controller.toMarkdown(),
      'Prima [Apri](https://example.com/a) e [Apri](https://example.com/b)',
    );
    controller.dispose();
  });

  test('inserts a new link without selection and rejects an empty host', () {
    final controller = LinkTextEditingController.fromMarkdown('Leggi');
    expect(controller.insertLink('https://'), isFalse);
    expect(
      controller.insertLink('https://example.com/paper', label: 'Paper'),
      isTrue,
    );
    expect(controller.toMarkdown(), 'Leggi [Paper](https://example.com/paper)');
    controller.dispose();
  });

  test('sostituisce contenuto remoto conservando link leggibili', () {
    final controller = LinkTextEditingController.fromMarkdown('Prima');
    controller.replaceMarkdown(
      'Apri [documento](https://example.com/documento)',
    );

    expect(controller.text, 'Apri documento');
    expect(
      controller.toMarkdown(),
      'Apri [documento](https://example.com/documento)',
    );
    controller.dispose();
  });

  test(
    'incollare un indirizzo su parole selezionate crea un link (build 380)',
    () {
      final controller = LinkTextEditingController.fromMarkdown(
        'Leggi il protocollo oggi',
      );
      controller.selection = const TextSelection(
        baseOffset: 9,
        extentOffset: 19,
      );
      // What a paste over the selection produces.
      controller.value = const TextEditingValue(
        text: 'Leggi il https://example.com/protocollo oggi',
        selection: TextSelection.collapsed(offset: 39),
      );
      expect(controller.text, 'Leggi il protocollo oggi');
      expect(
        controller.toMarkdown(),
        'Leggi il [protocollo](https://example.com/protocollo) oggi',
      );
      expect(controller.selection, const TextSelection.collapsed(offset: 19));

      // Ordinary text still replaces the selection.
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 5,
      );
      controller.value = const TextEditingValue(
        text: 'Studia il protocollo oggi',
        selection: TextSelection.collapsed(offset: 6),
      );
      expect(controller.text, 'Studia il protocollo oggi');
      controller.dispose();
    },
  );
}
