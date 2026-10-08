import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class RiderTermsPrivacyScreen extends StatelessWidget {
  const RiderTermsPrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Terms & Privacy',
            subtitle: 'Rider terms of service',
            onBack: () => Navigator.maybePop(context),
          ),
          const Expanded(
            child: _LegalContent(
              roleTitle: 'Rider Terms of Service',
              intro:
                  'These terms apply to riders and delivery partners using Caplog Deliveries to receive, accept, navigate, complete, and manage delivery jobs.',
              serviceTerms: [
                _LegalItem(
                  title: 'Eligibility, onboarding, and account accuracy',
                  body:
                      'You must provide accurate identity, contact, vehicle, license, insurance, bank, and safety information during onboarding and keep it current. You are responsible for activity under your account and must not share your login credentials.',
                ),
                _LegalItem(
                  title: 'Safe and lawful delivery service',
                  body:
                      'You must follow traffic laws, wear required safety gear, use a roadworthy vehicle, handle packages responsibly, and avoid accepting or continuing deliveries where conditions are unsafe or unlawful.',
                ),
                _LegalItem(
                  title: 'Availability, job acceptance, and completion',
                  body:
                      'When you go online, Caplog may use your location and app activity to offer jobs. You should accept only jobs you can complete safely and professionally, follow in-app instructions, and contact support if a pickup, drop-off, customer, or safety issue occurs.',
                ),
                _LegalItem(
                  title: 'Earnings, payouts, and adjustments',
                  body:
                      'Earnings may depend on completed deliveries, distance, incentives, deductions, cancellations, refunds, chargebacks, taxes, or policy adjustments. Payouts are made to your registered account according to the active payout schedule.',
                ),
                _LegalItem(
                  title: 'Suspension and account termination',
                  body:
                      'Caplog may review, restrict, suspend, or terminate rider access for safety concerns, fraud, repeated cancellations, customer complaints, inaccurate documents, legal requirements, or violations of these terms.',
                ),
              ],
              privacyTerms: [
                _LegalItem(
                  title: 'Information we collect',
                  body:
                      'We collect account details, onboarding documents, vehicle details, payout details, job history, support messages, app diagnostics, device identifiers, and location data needed to operate rider services.',
                ),
                _LegalItem(
                  title: 'Background location disclosure',
                  body:
                      'We collect precise location data, including in the background when you are online, available, assigned to a job, navigating, or completing a delivery. This is required for dispatch matching, live tracking, route support, safety monitoring, and delivery verification.',
                ),
                _LegalItem(
                  title: 'How we use information',
                  body:
                      'We use information to verify riders, offer jobs, calculate fares and payouts, provide navigation and tracking, prevent fraud, improve reliability, investigate incidents, provide support, and meet legal obligations.',
                ),
                _LegalItem(
                  title: 'Sharing information',
                  body:
                      'We may share necessary rider details and live delivery status with customers, recipients, merchants, payment providers, support providers, infrastructure providers, insurers, and authorities where required by law or safety needs. We do not sell personal data to third-party advertisers.',
                ),
                _LegalItem(
                  title: 'Retention and deletion',
                  body:
                      'You may request account deactivation or deletion through Help & Support. Certain records may be retained where required for payments, tax, fraud prevention, safety investigations, legal claims, or regulatory compliance.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegalContent extends StatelessWidget {
  const _LegalContent({
    required this.roleTitle,
    required this.intro,
    required this.serviceTerms,
    required this.privacyTerms,
  });

  final String roleTitle;
  final String intro;
  final List<_LegalItem> serviceTerms;
  final List<_LegalItem> privacyTerms;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      children: [
        _Section(title: roleTitle, body: intro),
        ...serviceTerms.map((item) => _SubSection(item: item)),
        const SizedBox(height: 20),
        const _Section(
          title: 'Privacy Policy',
          body:
              'This Privacy Policy explains how Caplog Deliveries collects, uses, shares, retains, and protects information when you use the app.',
        ),
        ...privacyTerms.map((item) => _SubSection(item: item)),
        const _SubSection(
          item: _LegalItem(
            title: 'Security',
            body:
                'We use reasonable technical and organisational safeguards to protect account, location, document, and payment information. No system is completely secure, so please keep your login details private and report suspicious activity promptly.',
          ),
        ),
        const _SubSection(
          item: _LegalItem(
            title: 'Changes to these terms',
            body:
                'We may update these terms or this policy from time to time. Material changes will be posted in the app or communicated through reasonable channels before they take effect where required.',
          ),
        ),
        const SizedBox(height: 20),
        const _ContactCard(),
        const SizedBox(height: 48),
      ],
    );
  }
}

class _LegalItem {
  const _LegalItem({required this.title, required this.body});
  final String title;
  final String body;
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.primary,
            ),
          ),
          const SizedBox(height: 12),
          Text(body, style: const TextStyle(fontSize: 15, height: 1.5)),
        ],
      ),
    );
  }
}

class _SubSection extends StatelessWidget {
  const _SubSection({required this.item});
  final _LegalItem item;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            item.body,
            style: const TextStyle(
              fontSize: 14,
              color: AppTheme.muted,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard();

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Contact Support',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          const SizedBox(height: 12),
          const Text(
            'For rider, account, payout, privacy, safety, or legal questions.',
            style: TextStyle(color: AppTheme.muted, fontSize: 13),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => _launch('mailto:info@caplogdeliveries.com'),
            icon: const Icon(Icons.email_outlined, size: 18),
            label: const Text('info@caplogdeliveries.com'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _launch('https://wa.me/2348037530050'),
            icon: const Icon(Icons.chat_bubble_outline, size: 18),
            label: const Text('WhatsApp Support'),
          ),
        ],
      ),
    );
  }

  Future<void> _launch(String uriString) async {
    final uri = Uri.parse(uriString);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
