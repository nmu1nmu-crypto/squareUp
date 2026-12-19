import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';

/// iPhone Duo screens, in points: the cover screen, the inner screen, and
/// the inner screen on its side.
const cover = Size(466, 678);
const inner = Size(626, 890);
const side = Size(890, 626);

void _resize(WidgetTester t, Size points) {
  t.view.physicalSize = points * 3;
  t.view.devicePixelRatio = 3;
}

Future<GoRouter> _start(WidgetTester t, Size points) async {
  _resize(t, points);
  t.view.padding = const FakeViewPadding(top: 150, bottom: 60);
  t.platformDispatcher.localeTestValue = const Locale('en', 'GB');
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearLocaleTestValue);
  await t.pumpWidget(
    SquaredApp(
      auth: DemoAuthService()..enterDemo(),
      repository: DemoRepository(),
    ),
  );
  await t.pumpAndSettle();
  return GoRouter.of(t.element(find.byType(Scaffold).first));
}

final _list = find.byKey(const ValueKey('groups-list-pane'));
final _sideBar = find.byKey(const ValueKey('side-bar'));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final size in [cover, inner]) {
    testWidgets('$size: bottom tabs, one page at a time', (t) async {
      final router = await _start(t, size);
      router.go('/groups/g-greece');
      await t.pumpAndSettle();
      expect(_sideBar, findsNothing);
      expect(find.text('Home'), findsOneWidget);
      expect(_list, findsNothing);
      expect(find.byTooltip('Back'), findsWidgets);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('on its side: side bar, group list beside the group', (t) async {
    final router = await _start(t, side);
    expect(_sideBar, findsOneWidget);

    router.go('/groups');
    await t.pumpAndSettle();
    expect(_list, findsOneWidget);
    expect(find.byKey(const Key('groups-pick-one')), findsOneWidget);

    // Tapping a group in the list opens it on the right; the list stays.
    await t.tap(
      find.descendant(of: _list, matching: find.text('Greece Trip')).first,
    );
    await t.pumpAndSettle();
    expect(_list, findsOneWidget);
    expect(find.text('Expenses'), findsOneWidget);
    // Nothing to go back to: the list is already on screen.
    expect(find.byTooltip('Back'), findsNothing);

    // The side bar + still adds to the open group.
    await t.tap(find.byKey(const Key('nav-add')));
    await t.pumpAndSettle();
    expect(router.state.uri.toString(), '/add?group=g-greece');
  });

  testWidgets('unfolding keeps the open group and where you were', (t) async {
    final router = await _start(t, cover);
    router.go('/groups/g-greece');
    await t.pumpAndSettle();
    final scroll = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .last;
    await t.drag(scroll, const Offset(0, -300));
    await t.pumpAndSettle();
    final state = t.state<ScrollableState>(scroll);
    var before = state.position.pixels;
    expect(before, greaterThan(0));

    for (final size in [inner, side, cover]) {
      _resize(t, size);
      await t.pumpAndSettle();
      expect(router.state.uri.path, '/groups/g-greece');
      // Same page object, same scroll position: nothing was rebuilt.
      expect(t.state<ScrollableState>(scroll), same(state));
      // Still scrolled, unless a taller screen fits more of the page.
      final p = state.position;
      expect(p.pixels, closeTo(before.clamp(0, p.maxScrollExtent), 1));
      expect(p.pixels, greaterThan(0));
      before = p.pixels;
    }
  });

  testWidgets('unfolding keeps a half-typed expense', (t) async {
    final router = await _start(t, cover);
    router.push('/add?group=g-greece');
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('description')), 'Ferry tick');

    for (final size in [inner, side, cover]) {
      _resize(t, size);
      await t.pumpAndSettle();
      expect(find.text('Ferry tick'), findsOneWidget);
    }
  });
}
