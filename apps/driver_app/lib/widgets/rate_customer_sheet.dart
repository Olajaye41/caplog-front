import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/user_message.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';

class RateCustomerSheet extends StatefulWidget {
  final int rideId;
  final String? customerName;
  final ApiClient? apiClient;
  final VoidCallback? onRated;

  const RateCustomerSheet({
    super.key,
    required this.rideId,
    this.customerName,
    this.apiClient,
    this.onRated,
  });

  static Future<bool?> show(
    BuildContext context, {
    required int rideId,
    String? customerName,
    ApiClient? apiClient,
    VoidCallback? onRated,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => RateCustomerSheet(
        rideId: rideId,
        customerName: customerName,
        apiClient: apiClient,
        onRated: onRated,
      ),
    );
  }

  @override
  State<RateCustomerSheet> createState() => _RateCustomerSheetState();
}

class _RateCustomerSheetState extends State<RateCustomerSheet> {
  int _rating = 0;
  final _feedbackController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);

    final token = context.read<AuthStore>().token;
    final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

    try {
      final feedback = _feedbackController.text.trim();
      final res = await api.post('/driver/rate-customer', {
        'ride_id': widget.rideId,
        'rating': _rating,
        if (feedback.isNotEmpty) 'feedback': feedback,
      });

      if (!mounted) return;
      if (res is Map && res['error'] != null) {
        throw Exception(res['error']);
      }
      widget.onRated?.call();
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Customer rating submitted')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userMessage(e, fallback: 'Unable to submit rating'))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SheetSurface(
      padding: EdgeInsets.fromLTRB(24, 16, 24, bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                widget.customerName != null && widget.customerName!.trim().isNotEmpty
                    ? 'Rate ${widget.customerName!.trim()}'
                    : 'Rate Customer',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              TextButton(
                onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
                child: const Text('Skip'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'How was your experience with this customer?',
            style: TextStyle(color: AppTheme.muted, fontSize: 14),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (index) {
              final star = index + 1;
              return IconButton(
                onPressed: _submitting ? null : () => setState(() => _rating = star),
                icon: Icon(
                  star <= _rating ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: star <= _rating ? Colors.amber : AppTheme.muted,
                  size: 36,
                ),
              );
            }),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _feedbackController,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'Optional notes (e.g. prompt, polite, clear directions)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: (_submitting || _rating == 0) ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('Submit Rating'),
          ),
        ],
      ),
    );
  }
}
