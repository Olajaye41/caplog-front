// import 'package:flutter/material.dart';
// import 'package:provider/provider.dart';
// import 'package:geolocator/geolocator.dart';
// import 'package:core/sos_provider.dart';
// import 'package:core/auth_provider.dart';
// import 'package:core/theme.dart';

// class SosScreen extends StatefulWidget {
//   const SosScreen({super.key});
//   @override
//   State<SosScreen> createState() => _S();
// }

// class _S extends State<SosScreen> {
//   final name = TextEditingController();
//   final phone = TextEditingController();
//   @override
//   Widget build(BuildContext c) {
//     final sp = SosProvider(context.read<AuthProvider>());
//     return ResponsiveScaffold(
//         appBar: AppBar(title: const Text('Emergency SOS')),
//         body: FutureBuilder(
//             future: sp.list(),
//             builder: (c, s) {
//               return Padding(
//                   padding: const EdgeInsets.all(16),
//                   child: Column(children: [
//                     Row(children: [
//                       Expanded(
//                           child: TextField(
//                               controller: name,
//                               decoration:
//                                   const InputDecoration(labelText: 'Name'))),
//                       const SizedBox(width: 8),
//                       Expanded(
//                           child: TextField(
//                               controller: phone,
//                               decoration:
//                                   const InputDecoration(labelText: 'Phone'))),
//                       const SizedBox(width: 8),
//                       AppButton(
//                           label: 'Add',
//                           onPressed: () async {
//                             await sp.add(name.text, phone.text);
//                             name.clear();
//                             phone.clear();
//                             setState(() {});
//                           }),
//                     ]),
//                     const SizedBox(height: 12),
//                     Expanded(
//                         child: ListView.separated(
//                             itemCount: sp.contacts.length,
//                             separatorBuilder: (_, __) =>
//                                 const Divider(height: 1),
//                             itemBuilder: (_, i) {
//                               final c = sp.contacts[i];
//                               return ListTile(
//                                   title: Text(c.name),
//                                   subtitle: Text(c.phone),
//                                   trailing: IconButton(
//                                       icon: const Icon(Icons.delete_outline),
//                                       onPressed: () async {
//                                         await sp.remove(c.id);
//                                         setState(() {});
//                                       }));
//                             })),
//                     const SizedBox(height: 12),
//                     AppButton(
//                         color: AppTheme.danger,
//                         label: 'SEND SOS',
//                         onPressed: () async {
//                           final p = await Geolocator.getCurrentPosition();
//                           await sp.trigger(p.latitude, p.longitude);
//                           if (!mounted) return;
//                           ScaffoldMessenger.of(context).showSnackBar(
//                               const SnackBar(content: Text('SOS sent')));
//                         }),
//                   ]));
//             }));
//   }
// }
