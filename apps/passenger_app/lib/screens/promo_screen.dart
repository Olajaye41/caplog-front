// import 'package:flutter/material.dart';
// import 'package:provider/provider.dart';
// import 'package:core/promo_provider.dart';
// import 'package:core/auth_provider.dart';
// import 'package:core/theme.dart';

// class PromoScreen extends StatefulWidget {
//   const PromoScreen({super.key});
//   @override
//   State<PromoScreen> createState() => _S();
// }

// class _S extends State<PromoScreen> {
//   final code = TextEditingController();
//   @override
//   Widget build(BuildContext c) {
//     final pp = PromoProvider(context.read<AuthProvider>());
//     return ResponsiveScaffold(
//         appBar: AppBar(title: const Text('Promos')),
//         body: FutureBuilder(
//             future: pp.list(),
//             builder: (c, s) {
//               return Column(children: [
//                 Padding(
//                     padding: const EdgeInsets.all(16),
//                     child: Row(children: [
//                       Expanded(
//                           child: TextField(
//                               controller: code,
//                               decoration: const InputDecoration(
//                                   labelText: 'Enter promo code'))),
//                       const SizedBox(width: 8),
//                       AppButton(
//                           label: 'Apply',
//                           onPressed: () async {
//                             final ok = await pp.apply(code.text.trim());
//                             if (!mounted) return;
//                             ScaffoldMessenger.of(context).showSnackBar(SnackBar(
//                                 content:
//                                     Text(ok ? 'Applied' : 'Invalid code')));
//                           })
//                     ])),
//                 const Divider(height: 1),
//                 Expanded(
//                     child: ListView.separated(
//                         itemCount: pp.active.length,
//                         separatorBuilder: (_, __) => const Divider(height: 1),
//                         itemBuilder: (_, i) {
//                           final p = pp.active[i];
//                           final d = p.discountAmount != null
//                               ? '-₦${p.discountAmount!.toStringAsFixed(0)}'
//                               : p.discountPercent != null
//                                   ? '-${p.discountPercent!.toStringAsFixed(0)}%'
//                                   : '';
//                           return ListTile(
//                               title: Text(p.code),
//                               subtitle: Text(p.description),
//                               trailing: Text(d));
//                         }))
//               ]);
//             }));
//   }
// }
