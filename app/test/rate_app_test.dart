import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Scrollable, Offset;
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_review_platform_interface/in_app_review_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'free_features_test.dart' show start;

/// Records what "Rate squareUp" asks the store plugin to do.
class _FakeReview extends InAppReviewPlatform with MockPlatformInterfaceMixin {
  final calls = <String>[];
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<void> requestReview() async => calls.add('requestReview');
  @override
  Future<void> openStoreListing({
    String? appStoreId,
    String? microsoftStoreId,
  }) async => calls.add('openStoreListing:$appStoreId');
}

Future<void> _tapRate(WidgetTester tester) async {
  await start(tester);
  await tester.tap(find.text('Profile'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.byKey(const Key('rate-app')), 200);
  // Scroll a little more so the row is clear of the bottom tab bar.
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('rate-app')));
  await tester.pumpAndSettle();
}

void main() {
  late _FakeReview review;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    review = _FakeReview();
    InAppReviewPlatform.instance = review;
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('Android: Rate squareUp opens the Play listing', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _tapRate(tester);
    expect(find.text('Write a review on Google Play'), findsOneWidget);
    expect(review.calls, ['openStoreListing:6848791455']);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('iPhone: Rate squareUp opens Write a Review in the App Store', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _tapRate(tester);
    expect(find.text('Write a review on the App Store'), findsOneWidget);
    expect(review.calls, ['openStoreListing:6848791455']);
    debugDefaultTargetPlatformOverride = null;
  });
}
