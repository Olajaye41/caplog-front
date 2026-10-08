import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Driver App Password & Onboarding Validation Tests', () {
    test('Password length validator requires at least 6 characters on login', () {
      String? validatePassword(String? value) {
        if (value == null || value.isEmpty) {
          return 'Enter your password';
        }
        if (value.length < 6) {
          return 'Password must be at least 6 characters';
        }
        return null;
      }

      expect(validatePassword(null), 'Enter your password');
      expect(validatePassword(''), 'Enter your password');
      expect(validatePassword('123'), 'Password must be at least 6 characters');
      expect(validatePassword('12345'), 'Password must be at least 6 characters');
      expect(validatePassword('123456'), isNull);
      expect(validatePassword('securePass123'), isNull);
    });

    test('Onboarding status navigation logic correctly routes intermediate states', () {
      String determineRoute(String status) {
        final onboardedStatuses = [
          'pending_payout',
          'pending_safety',
          'pending_review',
          'approved',
          'completed'
        ];

        if (onboardedStatuses.contains(status)) {
          return '/dashboard';
        } else {
          String nextRoute = '/onboarding/profile';
          if (status == 'pending_vehicle') {
            nextRoute = '/onboarding/motorcycle';
          }
          if (status == 'pending_documents') {
            nextRoute = '/onboarding/documents';
          }
          return nextRoute;
        }
      }

      expect(determineRoute('pending_profile'), '/onboarding/profile');
      expect(determineRoute('pending_vehicle'), '/onboarding/motorcycle');
      expect(determineRoute('pending_documents'), '/onboarding/documents');
      expect(determineRoute('pending_payout'), '/dashboard');
      expect(determineRoute('pending_safety'), '/dashboard');
      expect(determineRoute('pending_review'), '/dashboard');
      expect(determineRoute('approved'), '/dashboard');
      expect(determineRoute('completed'), '/dashboard');
    });
  });
}
