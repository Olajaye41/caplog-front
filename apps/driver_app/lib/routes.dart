import 'package:flutter/material.dart';
import 'screens/rider_login_screen.dart';
import 'screens/rider_registration_screen.dart';
import 'screens/rider_forgot_password_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/earnings_screen.dart';
import 'screens/edit_profile_screen.dart';
import 'screens/help_support_screen.dart';
import 'screens/menu_screen.dart';
import 'screens/navigation_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/rider_packages_screen.dart';
import 'screens/payment_settings_screen.dart';
import 'screens/ratings_reviews_screen.dart';
import 'screens/safety_screen.dart';
import 'screens/terms_privacy_screen.dart';
import 'screens/trip_history_screen.dart';
import 'screens/emergency_sos_screen.dart';
import 'screens/vehicle_information_screen.dart';
import 'screens/onboarding/rider_onboarding_profile_screen.dart';
import 'screens/onboarding/motorcycle_details_screen.dart';
import 'screens/onboarding/rider_documents_screen.dart';
import 'screens/onboarding/rider_bank_onboarding_screen.dart';
import 'screens/onboarding/motorcycle_safety_onboarding_screen.dart';
import 'screens/onboarding/rider_onboarding_review_screen.dart';
import 'screens/rider_otp_verification_screen.dart';
import 'screens/completed_trip_detail_screen.dart';
import 'screens/splash_screen.dart';
import 'widgets/rider_nav_shell.dart';

RiderNavShell _shell(int index, Widget child) {
  return RiderNavShell(currentIndex: index, child: child);
}

final Map<String, WidgetBuilder> appRoutes = {
  '/splash': (_) => const RiderSplashScreen(),
  '/dashboard': (_) => _shell(0, const RiderDashboardScreen()),
  '/login': (_) => const RiderLoginScreen(),
  '/register': (_) => const RiderRegistrationScreen(),
  '/rider-forgot-password': (_) => const RiderForgotPasswordScreen(),
  '/otp': (_) => const RiderOtpVerificationScreen(),
  '/earnings': (_) => _shell(2, const RiderEarningsScreen()),
  '/edit-profile': (_) => _shell(4, const RiderEditProfileScreen()),
  '/help': (_) => const RiderHelpSupportScreen(),
  '/menu': (_) => _shell(4, const RiderMenuScreen()),
  '/nav': (_) => _shell(0, const RiderNavigationScreen()),
  '/notifications': (_) => const RiderNotificationsScreen(),
  '/packages': (_) => _shell(3, const RiderPackagesScreen()),
  '/wallet': (_) => _shell(2, const RiderPaymentSettingsScreen()),
  '/ratings': (_) => _shell(4, const RiderRatingsReviewsScreen()),
  '/safety': (_) => _shell(4, const RiderSafetyScreen()),
  '/terms': (_) => const RiderTermsPrivacyScreen(),
  '/history': (_) => _shell(1, const RiderTripHistoryScreen()),
  '/ride-completed': (_) => _shell(1, const RiderCompletedTripDetailScreen()),
  '/sos': (_) => const RiderEmergencySosScreen(),
  '/vehicle-info': (_) => _shell(4, const VehicleInformationScreen()),
  // Onboarding routes
  '/onboarding/profile': (_) => const RiderOnboardingProfileScreen(),
  '/onboarding/motorcycle': (_) => const MotorcycleDetailsScreen(),
  '/onboarding/documents': (_) => const RiderDocumentsScreen(),
  '/onboarding/bank': (_) => const RiderBankOnboardingScreen(),
  '/onboarding/safety': (_) => const MotorcycleSafetyOnboardingScreen(),
  '/onboarding/review': (_) => const RiderOnboardingReviewScreen(),
};
