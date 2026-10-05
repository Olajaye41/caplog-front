import 'package:flutter/material.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/forgot_password_screen.dart';
import 'screens/register_screen.dart';
import 'screens/help_support_screen.dart';
import 'screens/terms_privacy_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/order_queue_screen.dart';
import 'screens/order_detail_screen.dart';
import 'screens/order_history_screen.dart';
import 'screens/menu_manager_screen.dart';
import 'screens/menu_item_form_screen.dart';
import 'screens/bulk_add_menu_items_screen.dart';
import 'screens/earnings_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/merchant_onboarding_profile_screen.dart';
import 'screens/merchant_onboarding_bank_screen.dart';
import 'screens/merchant_onboarding_review_screen.dart';
import 'screens/merchant_business_info_screen.dart';
import 'screens/merchant_payout_settings_screen.dart';
import 'widgets/merchant_nav_shell.dart';

final Map<String, WidgetBuilder> appRoutes = {
  '/splash': (_) => const MerchantSplashScreen(),
  '/login': (_) => const MerchantLoginScreen(),
  '/forgot-password': (_) => const MerchantForgotPasswordScreen(),
  '/help': (_) => const MerchantHelpSupportScreen(),
  '/terms': (_) => const MerchantTermsPrivacyScreen(),
  '/register': (_) => const MerchantRegisterScreen(),
  '/dashboard': (_) => _shell(0, const MerchantDashboardScreen()),
  '/orders': (_) => _shell(0, const OrderQueueScreen()),
  '/order-detail': (_) => _shell(0, const OrderDetailScreen()),
  '/order-history': (_) => _shell(0, const OrderHistoryScreen()),
  '/menu': (_) => _shell(1, const MenuManagerScreen()),
  '/menu-item-form': (_) => const MenuItemFormScreen(),
  '/bulk-menu-items': (_) => const BulkAddMenuItemsScreen(),
  '/earnings': (_) => _shell(2, const MerchantEarningsScreen()),
  '/notifications': (_) => _shell(3, const MerchantNotificationsScreen()),
  '/settings': (_) => _shell(4, const MerchantSettingsScreen()),
  '/onboarding/profile': (_) => const MerchantOnboardingProfileScreen(),
  '/onboarding/bank': (_) => const MerchantOnboardingBankScreen(),
  '/onboarding/review': (_) => const MerchantOnboardingReviewScreen(),
  '/settings/business': (_) => const MerchantBusinessInfoScreen(),
  '/settings/payout': (_) => const MerchantPayoutSettingsScreen(),
};

Widget _shell(int index, Widget child) =>
    MerchantNavShell(currentIndex: index, child: child);
