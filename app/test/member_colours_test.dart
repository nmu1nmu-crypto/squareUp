import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/screens/home_screen.dart';

void main() {
  test('everyone in a group gets a different colour', () async {
    final repo = DemoRepository();
    for (final g in await repo.loadAllGroups()) {
      final colours = g.members.map((m) => m.color).toSet();
      expect(colours.length, g.members.length, reason: g.summary.name);
    }
  });

  test('up to 11 people never share a colour', () {
    final members = Member.slotted([
      for (var i = 0; i < 11; i++) Member(id: '$i', name: 'Same name'),
    ]);
    expect(members.map((m) => m.color).toSet().length, 11);
  });

  test("an expense's icon takes the colour of whoever paid", () async {
    final repo = DemoRepository();
    for (final g in await repo.loadAllGroups()) {
      for (final e in g.expenses) {
        expect(e.payers, isNotEmpty);
        final payer = g.members.firstWhere((m) => m.id == e.payers.first.id);
        expect(e.colorOr(const Color(0xFF000000)), payer.color);
      }
    }
  });

  test('greeting adds the first name when there is one', () {
    final morning = DateTime(2026, 12, 18, 9);
    final evening = DateTime(2026, 12, 18, 20);
    expect(greeting(morning), 'Good Morning!');
    expect(greeting(evening, 'Naeem'), 'Good Evening, Naeem!');
    expect(greetingName('naeem khan', 'n@example.com'), 'Naeem');
    expect(greetingName('  ', 'n@example.com'), isNull);
    // New accounts start with the email's local part, which isn't a name.
    expect(greetingName('nk123', 'nk123@example.com'), isNull);
    expect(greetingName('Alex', 'alex@example.com'), 'Alex');
  });
}
