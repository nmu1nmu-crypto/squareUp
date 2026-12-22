import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/data/payout.dart';
import 'package:squared/src/widgets/settle_sheet.dart';
import 'package:squared_core/squared_core.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _FakeLauncher extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  final opened = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

/// Set SCREENSHOTS=dir to save PNGs of each step.
final _shots = Platform.environment['SCREENSHOTS'];

Future<void> _loadFonts(WidgetTester tester) async {
  if (_shots == null) return;
  await tester.runAsync(_readFonts);
}

Future<void> _readFonts() async {
  final root =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
    roboto.addFont(
      File('$root/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
    );
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      File('$root/MaterialIcons-Regular.otf')
          .readAsBytes()
          .then(ByteData.sublistView),
    );
  await icons.load();
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shots == null) return;
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final view = tester.view;
    final image = await layer.toImage(Offset.zero & view.physicalSize);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

const _me = Member(id: 'me3', name: 'Alex', userId: 'me', isMe: true);
const _priya = Member(id: 'priya3', name: 'Priya', userId: 'priya');
const _sarah = Member(id: 'sarah1', name: 'Sarah');

Future<DemoRepository> _start(WidgetTester tester) async {
  await _loadFonts(tester);
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.localeTestValue = const Locale('en', 'GB');
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  final repo = DemoRepository();
  await tester.pumpWidget(
    SquaredApp(auth: DemoAuthService(), repository: repo),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Try the demo'));
  await tester.pumpAndSettle();
  return repo;
}

Future<void> _open(
  WidgetTester tester, {
  required Member from,
  required Member to,
  int pence = 5500,
}) async {
  final context = tester.element(find.byType(Scaffold).first);
  showSettleSheet(
    context,
    groupId: 'g-house',
    from: from,
    to: to,
    amount: Money(pence, 'GBP'),
    groupName: 'House Bills',
  );
  await tester.pumpAndSettle();
}

void main() {
  late _FakeLauncher launcher;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
  });

  test('pay links carry the amount where the service supports it', () {
    final amount = Money(5500, 'GBP');
    expect(
      const PayoutMethod.handle(
        PayoutKind.monzo,
        'priya',
      ).link(amount, reference: 'squareUp365 Trip').toString(),
      'https://monzo.me/priya/55.00?d=squareUp365+Trip',
    );
    expect(
      const PayoutMethod.handle(
        PayoutKind.paypal,
        'tom',
      ).link(amount).toString(),
      'https://paypal.me/tom/55.00GBP',
    );
    expect(
      const PayoutMethod.handle(
        PayoutKind.revolut,
        'j',
      ).link(amount).toString(),
      'https://revolut.me/j',
    );
    // Monzo only takes pounds.
    expect(
      const PayoutMethod.handle(
        PayoutKind.monzo,
        'priya',
      ).fillsAmount(Money(5500, 'EUR')),
      isFalse,
    );
    expect(
      PayoutMethod.cleanHandle(PayoutKind.monzo, 'https://monzo.me/Priya/10'),
      'Priya',
    );
    expect(PayoutMethod.cleanHandle(PayoutKind.paypal, '@tom.w'), 'tom.w');
    // Revolut's own share text.
    expect(
      PayoutMethod.cleanHandle(
        PayoutKind.revolut,
        'Revolut: https://revolut.me/realnaeem_m',
      ),
      'realnaeem_m',
    );
    expect(
      PayoutMethod.cleanHandle(
        PayoutKind.paypal,
        'https://www.paypal.com/paypalme/tomw',
      ),
      'tomw',
    );
    expect(
      PayoutMethod.cleanHandle(
        PayoutKind.monzo,
        'Pay me on Monzo: monzo.me/priya?d=x',
      ),
      'priya',
    );
    expect(PayoutMethod.cleanHandle(PayoutKind.paypal, 'bad name'), isNull);
  });

  testWidgets('I pay: Monzo link opens, then one tap records it', (
    tester,
  ) async {
    final repo = await _start(tester);
    final before = (await repo.loadGroup('g-house')).payments.length;
    await _open(tester, from: _me, to: _priya);
    await _shot(tester, '1-pay-choose');

    expect(find.text('Pay with Monzo'), findsOneWidget);
    expect(find.text('Bank transfer'), findsOneWidget);
    await tester.tap(find.byKey(const Key('settle-pay-primary')));
    await tester.pumpAndSettle();
    expect(
      launcher.opened.single,
      startsWith('https://monzo.me/priyashah/55.00'),
    );
    expect(find.textContaining('Did you pay Priya £55.00'), findsOneWidget);
    await _shot(tester, '3-pay-confirm');

    await tester.tap(find.byKey(const Key('settle-confirm-paid')));
    await tester.pumpAndSettle();
    final g = await repo.loadGroup('g-house');
    expect(g.payments.length, before + 1);
    expect(find.textContaining('Recorded: You paid £55.00'), findsOneWidget);
  });

  testWidgets('I pay by bank: copy each detail', (tester) async {
    await _start(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await _open(tester, from: _me, to: _priya);
    await tester.tap(find.byKey(const Key('settle-method-bank')));
    await tester.pumpAndSettle();
    await _shot(tester, '2-pay-bank');
    await tester.tap(find.byTooltip('Copy Sort code'));
    await tester.pump();
    expect(copied, '040004');
  });

  testWidgets('paid another way: record cash, part payment', (tester) async {
    final repo = await _start(tester);
    await _open(tester, from: _me, to: _priya);
    await tester.tap(find.byKey(const Key('settle-other-way')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('record-amount')), '20');
    await tester.pumpAndSettle();
    expect(find.text('Part payment. The rest stays owed.'), findsOneWidget);
    await _shot(tester, '4-record-cash');
    await tester.tap(find.byKey(const Key('record-submit')));
    await tester.pumpAndSettle();
    final p = (await repo.loadGroup('g-house')).payments.last;
    expect(p.amount, Money(2000, 'GBP'));
  });

  testWidgets('someone pays me: request link and QR code', (tester) async {
    await _start(tester);
    await _open(tester, from: _priya, to: _me);
    expect(find.text('Request £55.00'), findsOneWidget);
    // Three ways to get paid: a choice, starting with the one that fills in
    // the amount (Monzo, for pounds).
    expect(find.byKey(const Key('request-with-monzo')), findsOneWidget);
    expect(find.byKey(const Key('request-with-paypal')), findsOneWidget);
    expect(find.byKey(const Key('request-with-revolut')), findsOneWidget);
    await tester.tap(find.byKey(const Key('settle-show-qr')));
    await tester.pumpAndSettle();
    String qr() =>
        tester.widget<Text>(find.byKey(const Key('settle-qr-link'))).data!;
    expect(qr(), 'monzo.me/alexsmith/55.00');
    await _shot(tester, '5-get-paid-qr');

    // Picking PayPal switches the QR code, and is remembered next time.
    await tester.tap(find.byKey(const Key('request-with-paypal')));
    await tester.pumpAndSettle();
    expect(qr(), 'paypal.me/alexsmith/55.00GBP');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('request_payout_kind'), 'paypal');
  });

  testWidgets('only one way to get paid: no choice shown', (tester) async {
    final repo = await _start(tester);
    await repo.removePayoutMethod(PayoutKind.revolut);
    await repo.removePayoutMethod(PayoutKind.paypal);
    await _open(tester, from: _priya, to: _me);
    expect(find.byKey(const Key('request-with-monzo')), findsNothing);
    expect(find.text('Show QR code to scan'), findsOneWidget);
  });

  testWidgets('payee with no details: record, or ask for them', (tester) async {
    await _start(tester);
    await _open(tester, from: _me, to: _sarah);
    expect(find.textContaining("Sarah hasn't added"), findsOneWidget);
    expect(find.byKey(const Key('settle-ask-details')), findsOneWidget);
    await _shot(tester, '6-pay-no-details');
  });

  testWidgets('Profile > Get paid: add a PayPal username', (tester) async {
    final repo = await _start(tester);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('get-paid')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('get-paid')));
    await tester.pumpAndSettle();
    await _shot(tester, '7-get-paid-list');
    await tester.tap(find.byKey(const Key('get-paid-paypal')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('payout-handle')), 'alexsmith');
    await tester.pumpAndSettle();
    await _shot(tester, '8-get-paid-edit');
    await tester.tap(find.byKey(const Key('payout-save')));
    await tester.pumpAndSettle();
    final mine = await repo.loadMyPayoutMethods();
    expect(
      mine.any((m) => m.kind == PayoutKind.paypal && m.handle == 'alexsmith'),
      isTrue,
    );
    expect(find.text('paypal.me/alexsmith'), findsOneWidget);
  });
}
