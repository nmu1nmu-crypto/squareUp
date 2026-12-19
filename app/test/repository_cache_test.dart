import 'package:flutter_test/flutter_test.dart';
import 'package:squared/src/data/demo_repository.dart';

/// Demo data plus a counter, to see how often the "server" is asked.
class _Counting extends DemoRepository {
  int calls = 0;

  Future<int> slow() => remember('slow', () async {
    calls++;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return calls;
  });

  Future<int> failing() => remember('failing', () async {
    calls++;
    throw StateError('offline');
  });

  int? peekSlow() => peek<int>('slow');
}

void main() {
  test('screens asking at the same time share one load', () async {
    final repo = _Counting();
    final answers = await Future.wait([repo.slow(), repo.slow(), repo.slow()]);
    expect(answers, [1, 1, 1]);
    expect(repo.calls, 1);
    expect(repo.peekSlow(), 1);
    expect(await repo.slow(), 1);
    expect(repo.calls, 1);
  });

  test('a write forgets what was kept', () async {
    final repo = _Counting();
    await repo.slow();
    final group = (await repo.loadGroups()).first;
    await repo.setGroupNotes(group.id, 'Flat 2');
    expect(repo.peekSlow(), isNull);
    expect(await repo.slow(), 2);
  });

  test('refresh forgets what was kept', () async {
    final repo = _Counting();
    await repo.slow();
    repo.refresh();
    expect(await repo.slow(), 2);
  });

  test('a failed load is tried again next time', () async {
    final repo = _Counting();
    await expectLater(repo.failing(), throwsStateError);
    await expectLater(repo.failing(), throwsStateError);
    expect(repo.calls, 2);
  });

  test('activity is built once and shared', () async {
    final repo = DemoRepository();
    final a = repo.loadActivity();
    final b = repo.loadActivity();
    expect(identical(a, b), isTrue);
    expect(await a, isNotEmpty);
  });
}
