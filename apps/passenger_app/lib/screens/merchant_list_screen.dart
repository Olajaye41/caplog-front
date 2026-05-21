import 'package:flutter/material.dart';
import 'package:core/api_client.dart';
import 'package:core/models/merchant.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:core/theme.dart';
import '../api_config.dart';
import 'package:core/auth_store.dart';
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';

import 'package:core/ui_primitives.dart';

class MerchantListScreen extends StatefulWidget {
  const MerchantListScreen({super.key});

  @override
  State<MerchantListScreen> createState() => _MerchantListScreenState();
}

class _MerchantListScreenState extends State<MerchantListScreen> {
  List<Merchant> _merchants = [];
  bool _loading = false;
  String _selectedCategory = 'All';

  List<String> _categories = ['All'];

  @override
  void initState() {
    super.initState();
    _initLocationAndFetch();
  }

  Future<void> _initLocationAndFetch() async {
    double lat = 6.5244; // Default Lagos
    double lng = 3.3792;

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (serviceEnabled) {
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }

        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          final position = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.high,
            timeLimit: const Duration(seconds: 5),
          );
          lat = position.latitude;
          lng = position.longitude;
        }
      }
    } catch (e) {
      debugPrint('Error getting location for marketplace: $e');
    }

    _fetchMerchants(lat, lng);
  }

  Future<void> _fetchMerchants(double lat, double lng) async {
    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.get('/merchants?lat=$lat&lng=$lng&radius=100');
      setState(() {
        _merchants = (response['merchants'] as List)
            .map((j) => Merchant.fromJson(j))
            .toList();

        // Extract unique categories from response if available
        if (response['categories'] != null) {
          final cats = (response['categories'] as List)
              .map((c) => c['name'].toString())
              .toList();
          _categories = ['All', ...cats];
        } else {
          // Fallback to unique categories from loaded merchants if no explicit categories list
          final merchantCats =
              _merchants.map((m) => m.categoryName).toSet().toList();
          _categories = ['All', ...merchantCats];
        }
      });
    } catch (e) {
      debugPrint('Error fetching merchants: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _selectedCategory == 'All'
        ? _merchants
        : _merchants
            .where((m) =>
                m.categoryName.trim().toLowerCase() ==
                _selectedCategory.trim().toLowerCase())
            .toList();

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Marketplace',
            subtitle: 'Shop from your favorite local merchants',
            onBack: () => Navigator.pushReplacementNamed(context, '/home'),
          ),
          _buildCategoryFilter(),
          Expanded(
            child: _loading
                ? Center(child: ShimmerLoader(height: 300))
                : GridView.builder(
                    padding: const EdgeInsets.all(20),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                      childAspectRatio: 0.75,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final merchant = filtered[index];
                      return SlideUpItem(
                        index: index,
                        child: _MerchantCard(merchant: merchant),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryFilter() {
    return SizedBox(
      height: 60,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        itemCount: _categories.length,
        itemBuilder: (context, index) {
          final cat = _categories[index];
          final isSelected = _selectedCategory == cat;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(cat),
              selected: isSelected,
              onSelected: (v) => setState(() => _selectedCategory = cat),
              selectedColor: AppTheme.primary,
              labelStyle:
                  TextStyle(color: isSelected ? Colors.white : Colors.black),
            ),
          );
        },
      ),
    );
  }
}

class _MerchantCard extends StatelessWidget {
  final Merchant merchant;
  const _MerchantCard({required this.merchant});

  @override
  Widget build(BuildContext context) {
    final imageUrl = _resolveMerchantImageUrl(
      merchant.bannerUrl ?? merchant.logoUrl,
    );

    return InkWell(
      onTap: () => Navigator.pushNamed(context, '/store', arguments: {
        'id': merchant.id,
        'lat': merchant.lat,
        'lng': merchant.lng,
        'address': merchant.address,
      }),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imageUrl != null)
                    CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => _MerchantImageFallback(
                        isOpen: merchant.isOpen,
                      ),
                    )
                  else
                    _MerchantImageFallback(isOpen: merchant.isOpen),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                          color: merchant.isOpen ? Colors.green : Colors.red,
                          borderRadius: BorderRadius.circular(4)),
                      child: Text(merchant.isOpen ? 'OPEN' : 'CLOSED',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(merchant.businessName,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text(merchant.categoryName,
                      style: TextStyle(color: AppTheme.muted, fontSize: 12)),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.timer_outlined,
                          size: 14, color: AppTheme.primary),
                      const SizedBox(width: 4),
                      Text('${merchant.estimatedMinutes ?? 30} min',
                          style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _resolveMerchantImageUrl(String? raw) {
    final value = raw?.trim();
    if (value == null || value.isEmpty) return null;

    final apiUri = Uri.parse(apiBase);
    final base = '${apiUri.scheme}://${apiUri.host}'
        '${apiUri.hasPort ? ':${apiUri.port}' : ''}';

    if (value.startsWith('http://') || value.startsWith('https://')) {
      final uri = Uri.tryParse(value);
      if (uri == null) return value;
      final host = uri.host.toLowerCase();
      if (host == 'localhost' || host == '127.0.0.1' || host == '0.0.0.0') {
        final port = uri.hasPort ? ':${uri.port}' : '';
        final original = '${uri.scheme}://${uri.host}$port';
        return value.replaceFirst(original, base);
      }
      return value;
    }

    var path = value;
    if (path.startsWith('public/')) {
      path = 'storage/${path.substring('public/'.length)}';
    }
    if (!path.startsWith('/')) path = '/$path';
    return '$base$path';
  }
}

class _MerchantImageFallback extends StatelessWidget {
  const _MerchantImageFallback({required this.isOpen});

  final bool isOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: isOpen ? AppTheme.primarySoft : const Color(0xFFF1F5F9),
      ),
      child: const Center(
        child:
            Icon(Icons.storefront_rounded, size: 44, color: AppTheme.primary),
      ),
    );
  }
}
