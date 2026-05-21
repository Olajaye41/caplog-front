import 'package:flutter/material.dart';
import 'screens/driver_login_screen.dart';
import 'screens/driver_registration_screen.dart';
import 'screens/driver_forgot_password_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/ride_request_sheet.dart';
import 'screens/earnings_screen.dart';
import 'screens/edit_profile_screen.dart';
import 'screens/help_support_screen.dart';
import 'screens/menu_screen.dart';
import 'screens/navigation_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/payment_settings_screen.dart';
import 'screens/ratings_reviews_screen.dart';
import 'screens/safety_screen.dart';
import 'screens/terms_privacy_screen.dart';
import 'screens/trip_history_screen.dart';
import 'screens/emergency_sos_screen.dart';
import 'screens/vehicle_information_screen.dart';
import 'screens/onboarding/driver_onboarding_profile_screen.dart';
import 'screens/onboarding/motorcycle_details_screen.dart';
import 'screens/onboarding/driver_documents_screen.dart';
import 'screens/onboarding/driver_bank_onboarding_screen.dart';
import 'screens/onboarding/motorcycle_safety_onboarding_screen.dart';
import 'screens/onboarding/driver_onboarding_review_screen.dart';
import 'screens/driver_otp_verification_screen.dart';
import 'screens/completed_trip_detail_screen.dart';
import 'screens/splash_screen.dart';
import 'widgets/driver_nav_shell.dart';

DriverNavShell _shell(int index, Widget child) {
  return DriverNavShell(currentIndex: index, child: child);
}

final Map<String, WidgetBuilder> appRoutes = {
  '/splash': (_) => const DriverSplashScreen(),
  '/dashboard': (_) => _shell(0, const DriverDashboardScreen()),
  '/login': (_) => const DriverLoginScreen(),
  '/register': (_) => const DriverRegistrationScreen(),
  '/driver-forgot-password': (_) => const DriverForgotPasswordScreen(),
  '/otp': (_) => const DriverOtpVerificationScreen(),
  '/ride-sheet': (_) => _shell(0, const RideRequestSheet()),
  '/earnings': (_) => _shell(2, const DriverEarningsScreen()),
  '/edit-profile': (_) => _shell(4, const DriverEditProfileScreen()),
  '/help': (_) => const DriverHelpSupportScreen(),
  '/menu': (_) => _shell(4, const DriverMenuScreen()),
  '/nav': (_) => _shell(0, const DriverNavigationScreen()),
  '/notifications': (_) => _shell(3, const DriverNotificationsScreen()),
  '/wallet': (_) => _shell(2, const DriverPaymentSettingsScreen()),
  '/ratings': (_) => _shell(4, const DriverRatingsReviewsScreen()),
  '/safety': (_) => _shell(4, const DriverSafetyScreen()),
  '/terms': (_) => const DriverTermsPrivacyScreen(),
  '/history': (_) => _shell(1, const DriverTripHistoryScreen()),
  '/ride-completed': (_) => _shell(1, const DriverCompletedTripDetailScreen()),
  '/sos': (_) => _shell(0, const DriverEmergencySosScreen()),
  '/vehicle-info': (_) => _shell(4, const VehicleInformationScreen()),
  // Onboarding routes
  '/onboarding/profile': (_) => const DriverOnboardingProfileScreen(),
  '/onboarding/motorcycle': (_) => const MotorcycleDetailsScreen(),
  '/onboarding/documents': (_) => const DriverDocumentsScreen(),
  '/onboarding/bank': (_) => const DriverBankOnboardingScreen(),
  '/onboarding/safety': (_) => const MotorcycleSafetyOnboardingScreen(),
  '/onboarding/review': (_) => const DriverOnboardingReviewScreen(),
};
