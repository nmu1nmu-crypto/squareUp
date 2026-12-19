import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/theme.dart';
import 'package:squared/src/widgets/common.dart';

import 'free_features_test.dart' show start;

/// A 1x1 PNG.
final _png = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0xF8,
  0xCF,
  0xC0,
  0xF0,
  0x1F,
  0x00,
  0x05,
  0x00,
  0x01,
  0xFF,
  0x89,
  0x99,
  0x3D,
  0x1D,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('my profile photo is used for me in every group', () async {
    final repo = DemoRepository();
    await repo.setMyPhoto(_png);
    for (final g in await repo.loadAllGroups()) {
      final me = g.members.firstWhere((m) => m.isMe);
      expect(me.photo, isNotNull, reason: g.summary.name);
      for (final m in g.members.where((m) => !m.isMe)) {
        expect(m.photo, isNull);
      }
    }
  });

  test('the photo keeps the member colour slot', () {
    final members = Member.slotted([
      const Member(id: 'a', name: 'A'),
      Member(id: 'b', name: 'B', photo: MemoryImage(_png)),
    ]);
    expect(members[1].photo, isNotNull);
    expect(members[1].colorSlot, 1);
    expect(members[1].withPhoto(null).color, members[1].color);
  });

  testWidgets('photo avatar sits in a ring of the member colour', (
    tester,
  ) async {
    final m = Member(
      id: 'x',
      name: 'Xavi',
      colorSlot: 2,
      photo: MemoryImage(_png),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Center(child: MemberAvatar(m, radius: 27)),
      ),
    );
    final ring = tester.widget<Container>(
      find.byKey(const Key('photo-avatar-x')),
    );
    expect((ring.decoration! as BoxDecoration).color, m.color);
    expect(find.text('X'), findsNothing);
  });

  testWidgets('group header shows my photo after I add one', (tester) async {
    final repo = await start(tester);
    await repo.setMyPhoto(_png);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Greece Trip'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('photo-avatar-me1')), findsWidgets);
  });
}
