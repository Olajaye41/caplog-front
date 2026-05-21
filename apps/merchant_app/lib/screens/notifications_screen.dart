import 'package:flutter/material.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:google_fonts/google_fonts.dart';

class MerchantNotificationsScreen extends StatelessWidget {
  const MerchantNotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Notifications',
            subtitle: 'Recent alerts and updates',
            onBack: () => Navigator.pop(context),
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    BounceIn(
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppTheme.primarySoft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.notifications_none_rounded, size: 64, color: AppTheme.primary.withOpacity(0.5)),
                      ),
                    ),
                    const SizedBox(height: 32),
                    Text(
                      'No new notifications',
                      style: GoogleFonts.inter(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.5),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "We'll notify you when you have new orders, status updates, or account alerts.",
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.muted, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
