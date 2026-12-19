import 'package:flutter_test/flutter_test.dart';
import 'package:squared/src/data/models.dart';

void main() {
  test('every group type starts expenses in a real category', () {
    for (final kind in GroupKind.values) {
      expect(categoryById(kind.defaultCategoryId).id, kind.defaultCategoryId);
    }
    expect(GroupKind.couple.label, 'Dinner');
    expect(GroupKind.couple.defaultCategoryId, 'food');
    expect(GroupKind.padel.defaultCategoryId, 'padel');
  });
}
