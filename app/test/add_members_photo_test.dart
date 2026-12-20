import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/appearance.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';

late Uint8List _jpg;

class PhotoRepo extends DemoRepository {
  @override
  Future<GroupDetail> loadGroup(String groupId) async {
    final g = await super.loadGroup(groupId);
    return GroupDetail(
      summary: g.summary,
      members: [
        for (final m in g.members)
          m.isMe
              ? m
              : Member(
                  id: m.id,
                  name: m.name,
                  userId: 'u-${m.name}',
                  colorSlot: m.colorSlot,
                  photo: MemoryImage(_jpg),
                ),
      ],
      expenses: g.expenses,
      payments: g.payments,
      defaultCurrency: g.defaultCurrency,
      deletedExpenses: g.deletedExpenses,
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'picking someone with a profile photo shows them in People to add',
    (tester) async {
      _jpg = await tester.runAsync(
        () => File('assets/covers/friends.jpg').readAsBytes(),
      ) as Uint8List;
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final errors = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString());
      addTearDown(() => FlutterError.onError = old);
      final repo = PhotoRepo();
      await repo.createGroup(
        name: 'Lisbon',
        kind: GroupKind.trip,
        currency: 'GBP',
      );
      await tester.pumpWidget(
        SquaredApp(
          auth: DemoAuthService()..enterDemo(),
          repository: repo,
          appearance: Appearance(ThemeMode.dark),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Groups').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lisbon').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('only-you-add')));
      await tester.pumpAndSettle();
      final tiles = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('known-'),
      );
      expect(tiles, findsWidgets);
      await tester.tap(tiles.first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(errors, isEmpty);
      expect(find.text('People to add'), findsOneWidget);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pumpAndSettle();
      expect(errors, isEmpty);
    },
  );
}
