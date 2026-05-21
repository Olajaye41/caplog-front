// import 'package:flutter/material.dart';
// import 'package:provider/provider.dart';
// import 'package:core/wallet_provider.dart';
// import 'package:core/auth_provider.dart';
// import 'package:core/theme.dart';

// class WalletScreen extends StatefulWidget {
//   const WalletScreen({super.key});
//   @override
//   State<WalletScreen> createState() => _S();
// }

// class _S extends State<WalletScreen> {
//   final amt = TextEditingController(text: '1000');
//   @override
//   Widget build(BuildContext c) {
//     final wp = WalletProvider(context.read<AuthProvider>());
//     return ResponsiveScaffold(
//         appBar: AppBar(title: const Text('Wallet')),
//         body: FutureBuilder(
//             future: wp.fetch(),
//             builder: (c, s) {
//               return Column(
//                   crossAxisAlignment: CrossAxisAlignment.stretch,
//                   children: [
//                     const SizedBox(height: 16),
//                     Center(
//                         child: Column(children: [
//                       Text('Balance', style: Theme.of(c).textTheme.titleLarge),
//                       const SizedBox(height: 6),
//                       Text('₦${wp.balance.toStringAsFixed(0)}',
//                           style: Theme.of(c).textTheme.displaySmall),
//                     ])),
//                     Padding(
//                         padding: const EdgeInsets.all(16),
//                         child: Row(children: [
//                           Expanded(
//                               child: TextField(
//                                   controller: amt,
//                                   keyboardType: TextInputType.number,
//                                   decoration: const InputDecoration(
//                                       labelText: 'Amount'))),
//                           const SizedBox(width: 8),
//                           AppButton(
//                               label: 'Top up',
//                               onPressed: () async {
//                                 await wp.topup(double.tryParse(amt.text) ?? 0);
//                                 setState(() {});
//                               }),
//                           const SizedBox(width: 8),
//                           OutlinedButton(
//                               onPressed: () async {
//                                 await wp
//                                     .withdraw(double.tryParse(amt.text) ?? 0);
//                                 setState(() {});
//                               },
//                               child: const Text('Withdraw')),
//                         ])),
//                     const Divider(height: 1),
//                     Expanded(
//                         child: ListView.builder(
//                             itemCount: wp.txs.length,
//                             itemBuilder: (_, i) {
//                               final t = wp.txs[i];
//                               return ListTile(
//                                 leading: Icon(
//                                     t.type == 'credit'
//                                         ? Icons.south_west
//                                         : Icons.north_east,
//                                     color: t.type == 'credit'
//                                         ? Colors.green
//                                         : Colors.red),
//                                 title: Text(
//                                     '${t.type.toUpperCase()} • ₦${t.amount.toStringAsFixed(0)} ${t.currency}'),
//                                 subtitle: Text('${t.status} • ${t.createdAt}'),
//                               );
//                             }))
//                   ]);
//             }));
//   }
// }
