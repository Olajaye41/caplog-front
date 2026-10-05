import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class MerchantTermsPrivacyScreen extends StatelessWidget {
  const MerchantTermsPrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Terms & Privacy',
            subtitle: 'Merchant terms of service',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
          ),
          const Expanded(
            child: _LegalContent(
              roleTitle: 'Merchant Terms of Service',
              intro:
                  'These terms apply to merchants using Caplog Deliveries to receive, manage, prepare, and fulfill customer orders.',
              serviceTerms: [
                _LegalItem(
                  title: 'Merchant account responsibilities',
                  body:
                      'You must provide accurate business, contact, location, tax, payout, menu, pricing, and availability information. You are responsible for keeping your account credentials secure and for all activity under your merchant account.',
                ),
                _LegalItem(
                  title: 'Orders, menu, and fulfillment',
                  body:
                      'You agree to accept, prepare, package, and hand over orders according to the information shown in the app. Prices, descriptions, item availability, preparation times, and cancellation decisions must be accurate and lawful.',
                ),
                _LegalItem(
                  title: 'Payments, fees, commissions, and payouts',
                  body:
                      'Caplog may collect customer payments, deduct applicable commissions, service fees, refunds, chargebacks, taxes, or adjustments, and pay the remaining settlement to your registered payout account according to the active payout schedule.',
                ),
                _LegalItem(
                  title: 'Compliance and prohibited items',
                  body:
                      'You are responsible for complying with applicable food safety, product safety, licensing, consumer protection, tax, and business laws. You may not list illegal, unsafe, counterfeit, restricted, or prohibited items.',
                ),
                _LegalItem(
                  title: 'Reviews, suspension, and termination',
                  body:
                      'Caplog may review merchant accounts, delay payouts, remove listings, suspend service, or terminate access where required for safety, fraud prevention, policy violations, legal compliance, or unresolved customer issues.',
                ),
              ],
              privacyTerms: [
                _LegalItem(
                  title: 'Information we collect',
                  body:
                      'We collect business profile information, owner or representative contact details, payout details, order history, menu data, support messages, device identifiers, app diagnostics, merchant-uploaded store or menu images selected from your device, and approximate or precise business location details needed to operate the service.',
                ),
                _LegalItem(
                  title: 'How we use merchant data',
                  body:
                      'We use data to verify merchants, display stores and menu items, process orders and payouts, prevent fraud, provide support, improve reliability, meet legal obligations, and send important service notices.',
                ),
                _LegalItem(
                  title: 'Data sharing',
                  body:
                      'We share only the information needed to complete orders, process payments, provide support, comply with law, prevent fraud, or operate trusted service providers. We do not sell personal data to third-party advertisers.',
                ),
                _LegalItem(
                  title: 'Retention and deletion',
                  body:
                      'You may request account deactivation or deletion through Help & Support. Some records, including payments, tax, fraud prevention, safety, and dispute records, may be retained where legally or operationally required.',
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
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: ListView(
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
                'We use reasonable technical and organisational safeguards to protect account and transaction information. No system is completely secure, so please keep your login details private and report suspicious activity promptly.',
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
        ),
      ),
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
            'For account, payout, privacy, safety, or legal questions.',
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
