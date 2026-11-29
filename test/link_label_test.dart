import 'package:deterministic_todo/domain/link_syntax.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('identifiers and generic file names show only the site', () {
    expect(
      friendlyLinkLabel(
        'https://chatgpt.com/c/6ac22c33-b194-83ed-91d1-2b4bef0a1338',
      ),
      'chatgpt.com',
    );
    expect(
      friendlyLinkLabel('https://leap.slam.nhs.uk/index.php'),
      'leap.slam.nhs.uk',
    );
    expect(friendlyLinkLabel('https://example.com/12345'), 'example.com');
    expect(friendlyLinkLabel('https://www.example.com/'), 'example.com');
  });

  test('readable segments stay, without file extensions', () {
    expect(
      friendlyLinkLabel(
        'https://emckclac.sharepoint.com/sites/x/Expenses.aspx',
      ),
      'emckclac.sharepoint.com › Expenses',
    );
    expect(
      friendlyLinkLabel('https://member.rcpsych.ac.uk/cpd-cycle-home'),
      'member.rcpsych.ac.uk › cpd cycle home',
    );
    expect(
      friendlyLinkLabel(
        'https://example.com/a-very-long-readable-segment-that-goes-on',
      ),
      'example.com',
    );
  });

  test('distinct links to one site stay distinguishable (build 350)', () {
    const a = 'https://www.amazon.it/dp/B0AAA/ref=sr_1_5';
    const b = 'https://www.amazon.it/dp/B0BBB/ref=sr_1_15';
    expect(
      displayLinkLabels([('amazon.it › ref=sr 1 5', a), ('amazon.it', b)]),
      ['amazon.it › 1', 'amazon.it › 2'],
    );
    // Readable page names are used when they differ.
    expect(
      displayLinkLabels([
        ('example.com', 'https://example.com/ricetta-torta'),
        ('example.com', 'https://example.com/lista-spesa'),
      ]),
      ['example.com › ricetta torta', 'example.com › lista spesa'],
    );
    // One link per site keeps the short name; custom labels are untouched.
    expect(
      displayLinkLabels([
        ('amazon.it', a),
        ('chatgpt.com', 'https://chatgpt.com/c/123'),
        ('Mio link', b),
      ]),
      ['amazon.it', 'chatgpt.com', 'Mio link'],
    );
  });

  test('stored automatic labels follow the new rule, custom ones stay', () {
    const url = 'https://chatgpt.com/c/6ac22c33-b194-83ed-91d1-2b4bef0a1338';
    expect(
      displayLinkLabel(
        'chatgpt.com › 6ac22c33 b194 83ed 91d1 2b4bef0a1338',
        url,
      ),
      'chatgpt.com',
    );
    expect(displayLinkLabel('Bozza tesi', url), 'Bozza tesi');
    // Build 349: generated labels with a readable page name also shrink to
    // the site in lists.
    expect(
      displayLinkLabel(
        'amazon.it › ref=sr 1 5',
        'https://www.amazon.it/dp/B0X/ref=sr_1_5',
      ),
      'amazon.it',
    );
  });
}
