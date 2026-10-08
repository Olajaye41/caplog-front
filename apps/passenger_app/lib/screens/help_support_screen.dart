import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/config.dart';
import 'package:core/theme.dart';
import 'package:core/user_message.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:core/ui_primitives.dart';
import 'terms_privacy_screen.dart';

class PassengerHelpSupportScreen extends StatefulWidget {
  const PassengerHelpSupportScreen({super.key});

  @override
  State<PassengerHelpSupportScreen> createState() =>
      _PassengerHelpSupportScreenState();
}

class _PassengerHelpSupportScreenState
    extends State<PassengerHelpSupportScreen> {
  bool _loading = true;
  String? _error;
  SupportMeta? _meta;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final token = context.read<AuthStore>().token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = null;
        _meta = SupportMeta.fallback(role: 'passenger');
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ApiClient(baseUrl: CoreConfig.apiBase, authToken: token);
      final res = await api.get('/support/meta');
      final map = safeMap(res);
      if (!mounted) return;
      setState(() {
        _meta = SupportMeta.fromJson(map, role: 'passenger');
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = userMessage(err, fallback: 'Unable to load support options right now.');
        _meta = SupportMeta.fallback(role: 'passenger');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = _meta ?? SupportMeta.fallback(role: 'passenger');
    return ResponsiveScaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Help & Support',
            subtitle: 'We\'re here to help you 24/7',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              color: AppTheme.primary,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: ListView(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                    children: [
                  _QuickActions(
                    contact: meta.contact,
                    loading: _loading,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Showing offline support details.',
                      style: TextStyle(
                        color: AppTheme.muted.withValues(alpha: 0.8),
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  _Section(
                    title: 'Popular Issues',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Most common topics reported by users',
                          style: TextStyle(color: AppTheme.muted, fontSize: 13),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: meta.reasons.map((reason) {
                            return ActionChip(
                              label: Text(reason.label),
                              backgroundColor: Colors.white,
                              side: BorderSide(color: Colors.grey.shade200),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              onPressed: () => _openTicketSheet(reason),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  _Section(
                    title: 'Frequently asked questions',
                    child: Column(
                      children: meta.faqs
                          .map(
                            (faq) => Theme(
                              data: Theme.of(context)
                                  .copyWith(dividerColor: Colors.transparent),
                              child: ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                title: Text(
                                  faq.question,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15),
                                ),
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Text(
                                      faq.answer,
                                      style: const TextStyle(
                                          color: AppTheme.muted, height: 1.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                  const SizedBox(height: 24),
                  SurfaceCard(
                    padding: const EdgeInsets.all(12),
                    child: ListTile(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (c) =>
                                const PassengerTermsPrivacyScreen()),
                      ),
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.description_outlined,
                            color: AppTheme.primary, size: 20),
                      ),
                      title: const Text('Terms & Privacy Policy',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                    ),
                  ),
                  const SizedBox(height: 48),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  ),
);
  }

  Future<void> _openTicketSheet(SupportReason reason) async {
    final token = context.read<AuthStore>().token;
    if (token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in to submit a ticket.')),
      );
      return;
    }
    final noteController = TextEditingController();
    var submitting = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final bottom = MediaQuery.of(sheetCtx).viewInsets.bottom;
        return SheetSurface(
          padding: EdgeInsets.fromLTRB(20, 8, 20, bottom + 20),
          child: StatefulBuilder(
            builder: (ctx, setModalState) {
              Future<void> submit() async {
                if (submitting) return;
                setModalState(() => submitting = true);
                final note = noteController.text.trim();
                final message =
                    note.isNotEmpty ? note : 'Support reason: ${reason.label}';
                try {
                  final api = ApiClient(
                    baseUrl: CoreConfig.apiBase,
                    authToken: token,
                  );
                  await api.post('/support/tickets', {
                    'type': reason.value,
                    'subject': reason.label,
                    'message': message,
                    'channel': 'passenger_app',
                    'priority': 'normal',
                  });
                  if (!sheetCtx.mounted) return;
                  Navigator.of(sheetCtx).pop();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Support ticket submitted.'),
                    ),
                  );
                } catch (err) {
                  if (!sheetCtx.mounted) return;
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(
                      content: Text(
                        userMessage(
                          err,
                          fallback: 'Unable to submit ticket. Please try again.',
                        ),
                      ),
                    ),
                  );
                } finally {
                  if (sheetCtx.mounted) {
                    setModalState(() => submitting = false);
                  }
                }
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reason.label,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteController,
                    maxLines: 4,
                    style: const TextStyle(fontSize: 16),
                    decoration: InputDecoration(
                      hintText: 'Tell us what happened...',
                      filled: true,
                      fillColor: AppTheme.bg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(
                          color: AppTheme.primary,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: submitting ? null : submit,
                      child: submitting
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Submit ticket'),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );

    noteController.dispose();
  }
}

class SupportMeta {
  SupportMeta({
    required this.contact,
    required this.faqs,
    required this.reasons,
  });

  final SupportContact contact;
  final List<SupportFaq> faqs;
  final List<SupportReason> reasons;

  factory SupportMeta.fromJson(Map<String, dynamic> json,
      {required String role}) {
    final contacts = safeMap(json['contacts']);
    final faqs = (json['faqs'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => SupportFaq.fromJson(safeMap(item)))
        .toList();
    final reasons = _parseReasons(json['reasons'], role);
    return SupportMeta(
      contact: SupportContact.fromJson(contacts),
      faqs: faqs,
      reasons: reasons,
    );
  }

  factory SupportMeta.fallback({required String role}) {
    return SupportMeta(
      contact: const SupportContact(
        email: 'info@caplogdeliveries.com',
        phone: '+2348037530050',
        whatsapp: '+2348037530050',
        hours: '24/7 Support Available',
      ),
      faqs: const [
        SupportFaq(
          question: 'How do I report an issue?',
          answer:
              'Open the completed trip details and tap "Report an issue" to submit a ticket.',
        ),
      ],
      reasons: _fallbackReasons(role),
    );
  }

  static List<SupportReason> _parseReasons(dynamic raw, String role) {
    if (raw is Map) {
      final list = raw[role];
      if (list is List) {
        return list
            .whereType<Map>()
            .map((item) => SupportReason.fromJson(safeMap(item)))
            .toList();
      }
    }
    return _fallbackReasons(role);
  }

  static List<SupportReason> _fallbackReasons(String role) {
    if (role == 'driver') {
      return const [
        SupportReason('pickup_issue', 'Pickup issue'),
        SupportReason('dropoff_issue', 'Drop-off issue'),
        SupportReason('recipient_unreachable', 'Recipient unreachable'),
        SupportReason('payment_issue', 'Payment issue'),
        SupportReason('safety_concern', 'Safety concern'),
        SupportReason('app_bug', 'App issue'),
        SupportReason('other', 'Other'),
      ];
    }
    return const [
      SupportReason('driver_late', 'Rider late'),
      SupportReason('package_issue', 'Package issue'),
      SupportReason('wrong_driver', 'Wrong rider'),
      SupportReason('payment_issue', 'Payment issue'),
      SupportReason('safety_concern', 'Safety concern'),
      SupportReason('app_bug', 'App issue'),
      SupportReason('other', 'Other'),
    ];
  }
}

class SupportContact {
  const SupportContact({
    required this.email,
    required this.phone,
    required this.whatsapp,
    required this.hours,
  });

  final String email;
  final String phone;
  final String whatsapp;
  final String hours;

  factory SupportContact.fromJson(Map<String, dynamic> json) {
    return SupportContact(
      email: json['email']?.toString() ?? 'info@caplogdeliveries.com',
      phone: json['phone']?.toString() ?? '+2348037530050',
      whatsapp: json['whatsapp']?.toString() ?? '+2348037530050',
      hours: json['hours']?.toString() ?? '24/7 Support Available',
    );
  }
}

class SupportFaq {
  const SupportFaq({required this.question, required this.answer});
  final String question;
  final String answer;

  factory SupportFaq.fromJson(Map<String, dynamic> json) {
    return SupportFaq(
      question: json['question']?.toString() ?? 'Support question',
      answer: json['answer']?.toString() ?? '',
    );
  }
}

class SupportReason {
  const SupportReason(this.value, this.label);
  final String value;
  final String label;

  factory SupportReason.fromJson(Map<String, dynamic> json) {
    return SupportReason(
      json['value']?.toString() ?? 'other',
      json['label']?.toString() ?? 'Other',
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.contact,
    required this.loading,
  });

  final SupportContact contact;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ActionCard(
            title: 'Call',
            subtitle: 'Tap to call',
            icon: Icons.call,
            onTap: () => _launchUri('tel:${contact.phone}'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _ActionCard(
            title: 'Email',
            subtitle: 'Tap to email',
            icon: Icons.email_outlined,
            onTap: () => _launchUri('mailto:${contact.email}'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _ActionCard(
            title: 'WhatsApp',
            subtitle: 'Chat now',
            icon: Icons.chat_bubble_outline,
            onTap: () => _launchUri('https://wa.me/${contact.whatsapp}'),
          ),
        ),
      ],
    );
  }

  Future<void> _launchUri(String uriString) async {
    final uri = Uri.parse(uriString);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0F000000),
              blurRadius: 12,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppTheme.primary),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppTheme.muted),
            ),
          ],
        ),
      ),
    );
  }
}
