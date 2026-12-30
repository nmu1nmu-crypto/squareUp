import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/widgets/common.dart';

import 'support/fake_server.dart';

void main() {
  test('the reads for Home wait for at most three answers in a row', () async {
    final (repo, server) = await signedIn();
    // The same reads, in the same order, as HomeScreen.
    final groups = repo.loadAllGroups();
    final view = repo.loadSettleView();
    final profile = repo.loadProfile();
    await repo.pinnedGroups();
    await (groups, view, profile).wait;
    // Memberships, then the groups, then their pictures. Four or more means
    // something new is queuing behind another read.
    expect(server.longestChain, lessThanOrEqualTo(3));
  });

  test('profile photos are decoded small', () async {
    final (repo, _) = await signedIn();
    final photo = (await repo.loadProfile()).photo;
    expect(photo, isA<ResizeImage>());
    expect((photo! as ResizeImage).width, 256);
  });

  test('old answers are shown, but never handed out as new', () async {
    final (repo, server) = await signedIn();
    await repo.loadAllGroups();
    repo.refresh();
    // Something to show straight away...
    expect(repo.loadedAllGroups, hasLength(groupCount));
    expect(repo.loadedGroup('g1')?.summary.name, 'Group 1');
    // ...while the group itself is fetched again.
    final before = server.paths.length;
    final loading = repo.loadGroup('g1');
    expect(repo.loadedGroup('g1'), isNotNull);
    await loading;
    expect(server.paths.length, greaterThan(before));
  });

  test('after a write nothing old is shown', () async {
    final (repo, _) = await signedIn();
    await repo.loadAllGroups();
    await repo.setGroupNotes('g1', 'Flat 2');
    expect(repo.loadedAllGroups, isNull);
    expect(repo.loadedGroup('g1'), isNull);
  });

  testWidgets('a small cover decodes a small picture', (tester) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Future<ImageProvider> cover(Size size) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.fromSize(
              size: size,
              child: const GroupCover(kind: GroupKind.trip),
            ),
          ),
        ),
      );
      return tester.widget<Image>(find.byType(Image)).image;
    }

    expect((await cover(const Size(76, 66)) as ResizeImage).width, 500);
    expect(await cover(const Size(390, 300)), isNot(isA<ResizeImage>()));
  });
}
