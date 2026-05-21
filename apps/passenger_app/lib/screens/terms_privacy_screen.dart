import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class PassengerTermsPrivacyScreen extends StatelessWidget {
  const PassengerTermsPrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Terms & Privacy',
            subtitle: 'Customer terms of service',
            onBack: () => Navigator.maybePop(context),
          ),
          const Expanded(
            child: _LegalContent(
              roleTitle: 'Terms of Service',
              intro:
                  'These terms apply when you use Caplog Deliveries to request, pay for, track, receive, or manage deliveries and related services.',
              serviceTerms: [
                _LegalItem(
                  title: 'Eligibility and account information',
                  body:
                      'You must provide accurate registration, contact, pickup, drop-off, recipient, and payment information. You are responsible for keeping your account secure and for activity performed through your account.',
                ),
                _LegalItem(
                  title: 'Delivery requests and prohibited items',
                  body:
                      'You may not request delivery of illegal, dangerous, hazardous, counterfeit, restricted, stolen, perishable without proper handling, or otherwise prohibited items. You are responsible for ensuring a package is lawful and safe to transport.',
                ),
                _LegalItem(
                  title: 'Pricing, payments, cancellations, and refunds',
                  body:
                      'Delivery prices may depend on distance, demand, service type, tolls, waiting time, payment method, and other disclosed fees. Cancellation fees, refunds, or adjustments may apply based on order status, rider arrival, and support review.',
                ),
                _LegalItem(
                  title: 'Delivery performance and limitations',
                  body:
                      'Estimated pickup and delivery times are not guarantees. Traffic, weather, road restrictions, safety events, inaccurate addresses, and recipient availability may affect completion. Caplog may cancel or refuse deliveries for safety, legal, fraud, or operational reasons.',
                ),
                _LegalItem(
                  title: 'Support, disputes, and account actions',
                  body:
                      'You can contact support through the app for delivery, payment, safety, privacy, or account issues. Caplog may investigate reports and may suspend or restrict accounts that misuse the service or violate these terms.',
                ),
              ],
              privacyTerms: [
                _LegalItem(
                  title: 'Information we collect',
                  body:
                      'We collect account details, contact information, delivery addresses, recipient details, payment references, support messages, app diagnostics, device identifiers, and location data needed to provide delivery services.',
                ),
                _LegalItem(
                  title: 'Location data',
                  body:
                      'We collect precise location data when you use map, pickup, drop-off, nearby rider, tracking, or safety features. Location may be processed while a delivery is active so you and the recipient can track delivery progress and support can help resolve issues.',
                ),
                _LegalItem(
                  title: 'How we use information',
                  body:
                      'We use information to create and secure accounts, estimate fares, match deliveries with riders, process payments, provide live tracking, send service updates, prevent fraud, improve service reliability, and respond to support requests.',
                ),
                _LegalItem(
                  title: 'Sharing information',
                  body:
                      'We share necessary delivery details with assigned riders, payment processors, support providers, analytics and infrastructure providers, and authorities where required by law or safety needs. We do not sell personal data to third-party advertisers.',
                ),
                _LegalItem(
                  title: 'Retention and deletion',
                  body:
                      'You may request account deletion or data access through Profile or Help & Support. Certain records may be retained where required for payments, tax, fraud prevention, safety, legal claims, or regulatory compliance.',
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
                'We use reasonable technical and organisational safeguards to protect account, location, and payment information. No system is completely secure, so please keep your login details private and report suspicious activity promptly.',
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
            'For delivery, account, privacy, safety, or legal questions.',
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
