import 'package:flutter/material.dart';
import 'screens/onboarding_screen.dart';
import 'screens/phone_verification_screen.dart';
import 'screens/otp_verification_screen.dart';
import 'screens/login_screen.dart';
import 'screens/passenger_registration_screen.dart';
import 'screens/home_screen.dart';
import 'screens/menu_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/payment_methods_screen.dart';
import 'screens/ride_history_screen.dart';
import 'screens/safety_screen.dart';
import 'screens/sos_screen.dart';
import 'screens/terms_privacy_screen.dart';
import 'screens/trip_completed_rating_screen.dart';
import 'screens/ride_selection_screen.dart';
import 'screens/saved_places_screen.dart';
import 'screens/schedule_ride_screen.dart';
import 'screens/share_sheet_screen.dart';
import 'screens/live_tracking_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/ride_detail_screen.dart';
import 'screens/help_support_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/forgot_password_screen.dart';
import 'screens/categories_screen.dart';
import 'screens/marketplace_hub_screen.dart';
import 'screens/merchant_profile_screen.dart';
import 'screens/checkout_screen.dart';
import 'screens/merchant_order_tracking_screen.dart';
import 'screens/delivery_address_screen.dart';
import 'widgets/passenger_nav_shell.dart';

PassengerNavShell _shell(int index, Widget child) {
  return PassengerNavShell(currentIndex: index, child: child);
}

final Map<String, WidgetBuilder> appRoutes = {
  '/splash': (_) => const PassengerSplashScreen(),
  '/onboarding': (_) => const PassengerOnboardingScreen(),
  '/onboarding-phone': (_) => const PassengerPhoneVerificationScreen(),
  '/onboarding-otp': (_) => const PassengerOtpVerificationScreen(),
  '/login': (_) => const PassengerLoginScreen(),
  '/register': (_) => const PassengerRegistrationScreen(),
  '/forgot-password': (_) => const ForgotPasswordScreen(),
  '/home': (_) => _shell(0, const PassengerHomeScreen()),
  '/menu': (_) => _shell(4, const PassengerMenuScreen()),
  '/edit-profile': (_) => _shell(4, const PassengerEditProfileScreen()),
  '/notifications': (_) => _shell(3, const PassengerNotificationsScreen()),
  '/payments': (_) => _shell(4, const PassengerPaymentMethodsScreen()),
  '/history': (_) => _shell(1, const PassengerRideHistoryScreen()),
  '/safety': (_) => _shell(4, const PassengerSafetyScreen()),
  '/sos': (_) => _shell(4, const SosScreen()),
  '/terms': (_) => const PassengerTermsPrivacyScreen(),
  '/trip-done': (_) => _shell(1, const TripCompletedRatingScreen()),
  '/ride-select': (_) => _shell(0, const RideSelectionScreen()),
  '/saved': (_) => _shell(0, const SavedPlacesScreen()),
  '/schedule': (_) => _shell(0, const ScheduleRideScreen()),
  '/share': (_) => _shell(0, const ShareSheetScreen()),
  '/live-tracking': (_) => _shell(0, const LiveTrackingScreen()),
  '/ride-detail': (_) => _shell(1, const RideDetailScreen()),
  '/help': (_) => const PassengerHelpSupportScreen(),
  '/categories': (_) => _shell(2, const CategoriesScreen()),
  '/shop': (_) => _shell(2, const CategoriesScreen()),
  '/merchants': (_) => _shell(2, const MarketplaceHubScreen()),
  '/merchant': (_) => _shell(2, const MerchantProfileScreen()),
  '/store': (_) => _shell(2, const MerchantProfileScreen()),
  '/checkout': (_) => const CheckoutScreen(),
  '/order-tracking': (_) => _shell(2, const MerchantOrderTrackingScreen()),
  '/delivery-address': (_) => const DeliveryAddressScreen(),
};
