import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:advanced_money_tracker/core/services/in_app_review_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('InAppReviewService tests', () {
    test('Does not prompt if transactionCount < 5 and not a milestone', () async {
      final prefs = await SharedPreferences.getInstance();
      await InAppReviewService.checkAndRequestMilestoneReview(transactionCount: 3);
      expect(prefs.getInt('in_app_review_prompt_count'), isNull);
    });

    test('Respects max 3 prompts cap', () async {
      SharedPreferences.setMockInitialValues({
        'in_app_review_prompt_count': 3,
        'in_app_review_last_prompt_time': 0,
      });
      final prefs = await SharedPreferences.getInstance();
      await InAppReviewService.checkAndRequestMilestoneReview(transactionCount: 10);
      expect(prefs.getInt('in_app_review_prompt_count'), 3);
    });

    test('Respects already rated flag', () async {
      SharedPreferences.setMockInitialValues({
        'in_app_review_has_rated': true,
      });
      final prefs = await SharedPreferences.getInstance();
      await InAppReviewService.checkAndRequestMilestoneReview(transactionCount: 10);
      expect(prefs.getInt('in_app_review_prompt_count'), isNull);
    });

    test('openStoreListing does not throw', () async {
      expect(() async => await InAppReviewService.openStoreListing(), returnsNormally);
    });
  });
}
