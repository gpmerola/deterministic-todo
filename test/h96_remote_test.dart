import 'package:deterministic_todo/features/h96_remote/h96_remote.dart';
import 'package:deterministic_todo/features/h96_remote/h96_remote_client.dart';
import 'package:deterministic_todo/features/h96_remote/h96_remote_page.dart';
import 'package:deterministic_todo/ui/bar_menu.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(H96RemoteClient.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late bool paired;
  Map<String, Object?>? light;

  setUp(() {
    calls = [];
    paired = true;
    light = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'status' => {
          'paired': paired,
          'name': 'H96 di prova',
          'host': '192.168.1.2',
          'state': 'IDLE',
        },
        'discover' => [
          {'name': 'RK3518', 'host': '192.168.1.2'},
        ],
        'send' ||
        'sendText' ||
        'hold' ||
        'launch' ||
        'lightCommand' ||
        'openWizApp' => true,
        'lightState' => light,
        _ => null,
      };
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> nativeEvent(String method, Map<String, Object?> args) async {
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );
  }

  test('feature is on by default and Android only', () {
    expect(h96RemoteEnabled, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(h96RemoteAvailable, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(h96RemoteAvailable, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });

  test('native state names map to client states', () {
    expect(H96RemoteClient.parseState('READY'), H96ConnectionState.ready);
    expect(H96RemoteClient.parseState('???'), H96ConnectionState.idle);
    expect(H96RemoteClient.parseFailure('NOT_PAIRED'), H96Failure.notPaired);
  });

  testWidgets('off Android it adds nothing to the menu', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => BarMenu(entries: h96MenuEntries(context)),
          ),
        ),
      ),
    );
    expect(tester.widget<BarMenu>(find.byType(BarMenu)).entries, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('unpaired page offers discovery and lists the box', (
    tester,
  ) async {
    paired = false;
    await tester.pumpWidget(const MaterialApp(home: H96RemotePage()));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), isNot(contains('connect')));
    await tester.tap(find.byKey(const ValueKey('h96-discover')));
    await tester.pumpAndSettle();
    expect(find.text('RK3518'), findsOneWidget);
  });

  testWidgets('paired page connects, sends keys only when ready, and text', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: H96RemotePage()));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), contains('connect'));

    // Not ready yet: the OK button is disabled, nothing is sent.
    await tester.tap(find.text('OK'));
    await tester.pump();
    expect(calls.where((c) => c.method == 'send'), isEmpty);

    await nativeEvent('state', {'state': 'READY', 'failure': 'NONE'});
    await nativeEvent('volume', {'level': 3, 'max': 15, 'muted': false});
    await tester.pump();
    // Connected: no banner, the controls are enough.
    expect(find.byKey(const ValueKey('h96-status')), findsNothing);

    await tester.tap(find.text('OK'));
    await tester.pump();
    final send = calls.lastWhere((c) => c.method == 'send');
    expect(send.arguments, {'command': 'OK'});

    await tester.ensureVisible(find.byTooltip('Invia alla TV'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('h96-text')), 'Città €');
    await tester.tap(find.byTooltip('Invia alla TV'));
    await tester.pump();
    final text = calls.lastWhere((c) => c.method == 'sendText');
    expect(text.arguments, {'text': 'Città €'});

    await nativeEvent('state', {'state': 'FAILED', 'failure': 'NOT_PAIRED'});
    await tester.pump();
    expect(find.text('Abbinamento non più valido'), findsOneWidget);
    expect(find.text('Abbina di nuovo'), findsOneWidget);
  });

  testWidgets('holding an arrow starts and ends a long press', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: H96RemotePage()));
    await tester.pumpAndSettle();
    await nativeEvent('state', {'state': 'READY', 'failure': 'NONE'});
    await tester.pump();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.keyboard_arrow_down)),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await tester.pump();
    final holds = calls.where((c) => c.method == 'hold').toList();
    expect(holds.map((c) => c.arguments), [
      {'command': 'DOWN', 'start': true},
      {'command': 'DOWN', 'start': false},
    ]);
    expect(calls.where((c) => c.method == 'send'), isEmpty);
  });

  testWidgets('app shortcuts open the chosen app', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: H96RemotePage()));
    await tester.pumpAndSettle();
    await nativeEvent('state', {'state': 'READY', 'failure': 'NONE'});
    await tester.pump();
    for (final label in ['YouTube', 'Netflix', 'Prime', 'Play']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pump();
    }
    expect(calls.where((c) => c.method == 'launch').map((c) => c.arguments), [
      {'app': 'YOUTUBE'},
      {'app': 'NETFLIX'},
      {'app': 'PRIME_VIDEO'},
      {'app': 'GOOGLE_PLAY'},
    ]);
  });

  testWidgets('settings show box, link speed, volume and forget', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: H96RemotePage()));
    await tester.pumpAndSettle();
    await nativeEvent('state', {'state': 'READY', 'failure': 'NONE'});
    await nativeEvent('latency', {'millis': 3200});
    await nativeEvent('volume', {'level': 3, 'max': 15, 'muted': false});
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('h96-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Connesso a H96 di prova'), findsOneWidget);
    expect(
      find.text('Apertura connessione 3200 ms: rete lenta'),
      findsOneWidget,
    );
    expect(find.text('Volume 3 su 15'), findsOneWidget);
    expect(find.byKey(const ValueKey('h96-forget')), findsOneWidget);
  });

  testWidgets('without a bulb the light card offers to connect one', (
    tester,
  ) async {
    light = {'known': false, 'reachable': false};
    await tester.pumpWidget(const MaterialApp(home: H96RemotePage()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('h96-light-connect')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Collega la lampadina WiZ'), findsOneWidget);
  });

  testWidgets('light switch and colour presets send commands', (tester) async {
    light = {'known': true, 'reachable': true, 'on': false, 'dimming': 60};
    await tester.pumpWidget(const MaterialApp(home: H96RemotePage()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('h96-light-switch')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('h96-light-switch')));
    await tester.pump();
    await tester.tap(find.byTooltip('Calda'));
    await tester.pump();
    final commands = calls
        .where((c) => c.method == 'lightCommand')
        .map((c) => c.arguments)
        .toList();
    expect(commands, [
      {'kind': 'power', 'on': true},
      {'kind': 'white', 'kelvin': 2700},
    ]);
  });

  testWidgets('away from home the card offers the WiZ app', (tester) async {
    light = {'known': true, 'reachable': false};
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => BarMenu(entries: h96MenuEntries(context)),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('bar-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Telecomando TV'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('h96-light-open')));
    await tester.pumpAndSettle();
    expect(find.text('Fuori dalla Wi-Fi di casa'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('h96-open-wiz')));
    await tester.pump();
    expect(calls.map((c) => c.method), contains('openWizApp'));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('leaving the page disconnects', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: H96RemotePage()));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    expect(calls.map((c) => c.method), contains('disconnect'));
  });
}
