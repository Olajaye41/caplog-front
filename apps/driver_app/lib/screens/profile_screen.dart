// import 'package:flutter/material.dart';
// import 'package:provider/provider.dart';
// import 'package:core/profile_provider.dart';
// import 'package:core/auth_provider.dart';
// import 'package:core/theme.dart';

// class ProfileScreen extends StatefulWidget {
//   const ProfileScreen({super.key});
//   @override
//   State<ProfileScreen> createState() => _S();
// }

// class _S extends State<ProfileScreen> {
//   final name = TextEditingController();
//   final phone = TextEditingController();
//   bool loading = true;

//   @override
//   void initState() {
//     super.initState();
//     WidgetsBinding.instance.addPostFrameCallback((_) async {
//       final p = ProfileProvider(context.read<AuthProvider>());
//       await p.load();
//       name.text = p.me?.name ?? '';
//       phone.text = p.me?.phone ?? '';
//       if (mounted) setState(() => loading = false);
//     });
//   }

//   Future<void> _save() async {
//     final prov = ProfileProvider(context.read<AuthProvider>());
//     await prov.update({'name': name.text, 'phone': phone.text});
//     if (!mounted) return;
//     ScaffoldMessenger.of(context)
//         .showSnackBar(const SnackBar(content: Text('Profile updated')));
//   }

//   Future<void> _logout() async {
//     await context.read<AuthProvider>().logout();
//     if (!mounted) return;
//     Navigator.pushReplacementNamed(context, '/login');
//   }

//   @override
//   Widget build(BuildContext context) {
//     return ResponsiveScaffold(
//       appBar: AppBar(title: const Text('Profile')),
//       body: loading
//           ? const Center(child: CircularProgressIndicator())
//           : Padding(
//               padding: const EdgeInsets.all(16),
//               child: Column(children: [
//                 AppCard(
//                     child: Column(children: [
//                   TextField(
//                       controller: name,
//                       decoration:
//                           const InputDecoration(labelText: 'Full name')),
//                   const SizedBox(height: 12),
//                   TextField(
//                       controller: phone,
//                       decoration: const InputDecoration(labelText: 'Phone')),
//                 ])),
//                 const SizedBox(height: 16),
//                 AppButton(label: 'Save changes', onPressed: _save),
//                 const SizedBox(height: 12),
//                 OutlinedButton(
//                     onPressed: _logout,
//                     child: const Text('Sign out')),
//               ]),
//             ),
//     );
//   }
// }
