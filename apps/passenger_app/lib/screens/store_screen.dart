import 'package:flutter/material.dart';
import 'package:core/api_client.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/theme.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:core/auth_store.dart';
import 'package:provider/provider.dart';
import '../api_config.dart';
import 'package:core/ui_primitives.dart';

class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key});

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen> {
  static const _paystackOpenChannelId = 'paystack-open-channel';

  int? _merchantId;
  double? _merchantLat;
  double? _merchantLng;
  String? _merchantAddress;
  List<MenuItem> _items = [];
  Map<String, List<MenuItem>> _groupedItems = {};
  bool _loading = false;
  bool _loadingPaymentMethods = false;
  List<Map<String, String>> _paymentMethods = [];
  String? _selectedPaymentId;
  final Map<int, int> _cart = {}; // itemId -> quantity

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadPaymentMethods();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map && _merchantId == null) {
      _merchantId = args['id'];
      _merchantLat = args['lat'];
      _merchantLng = args['lng'];
      _merchantAddress = args['address'];
      _fetchMenu();
    } else if (args is int && _merchantId == null) {
      _merchantId = args;
      _fetchMenu();
    }
  }

  Future<void> _fetchMenu() async {
    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.get('/merchants/$_merchantId/menu');
      final menuData = response['menu'] ?? response['items'] ?? [];

      Map<String, List<MenuItem>> grouped = {};

      if (menuData is Map) {
        menuData.forEach((category, items) {
          if (items is List) {
            grouped[category.toString()] =
                items.map((j) => MenuItem.fromJson(j)).toList();
          }
        });
      } else if (menuData is List) {
        final items = menuData.map((j) => MenuItem.fromJson(j)).toList();
        for (var item in items) {
          final cat = item.category ?? 'Uncategorized';
          grouped.putIfAbsent(cat, () => []).add(item);
        }
      }

      setState(() {
        _groupedItems = grouped;
        _items = grouped.values.expand((e) => e).toList();
      });
    } catch (e) {
      debugPrint('Error fetching menu: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  void _addToCart(int itemId) {
    setState(() {
      _cart[itemId] = (_cart[itemId] ?? 0) + 1;
    });
  }

  void _removeFromCart(int itemId) {
    setState(() {
      if (_cart.containsKey(itemId)) {
        if (_cart[itemId]! > 1) {
          _cart[itemId] = _cart[itemId]! - 1;
        } else {
          _cart.remove(itemId);
        }
      }
    });
  }

  double get _totalPrice {
    double total = 0;
    _cart.forEach((id, qty) {
      final item = _items.firstWhere((i) => i.id == id);
      total += item.price * qty;
    });
    return total;
  }

  Future<void> _placeOrder() async {
    if (_cart.isEmpty) return;
    final selectedPaymentId = _selectedPaymentId;
    if (selectedPaymentId == null) {
      final chosenPaymentId = await _showPaymentMethodSheet();
      if (!mounted || chosenPaymentId == null) return;
      setState(() => _selectedPaymentId = chosenPaymentId);
      _continueToDeliveryAddress(chosenPaymentId);
      return;
    }
    _continueToDeliveryAddress(selectedPaymentId);
  }

  void _continueToDeliveryAddress(String paymentMethodId) {
    // Navigate to address picker, passing the order payload
    Navigator.pushNamed(
      context,
      '/delivery-address',
      arguments: {
        'merchant_id': _merchantId,
        'merchant_lat': _merchantLat,
        'merchant_lng': _merchantLng,
        'merchant_address': _merchantAddress,
        'items': _cart.entries
            .map((e) => {'menu_item_id': e.key, 'quantity': e.value})
            .toList(),
        'payment_method_id': _normalizedPaymentMethodId(paymentMethodId),
      },
    );
  }

  Future<void> _loadPaymentMethods() async {
    if (_loadingPaymentMethods) return;
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    setState(() => _loadingPaymentMethods = true);
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.get('/passenger/payments');
      final rawMethods = response is Map
          ? (response['methods'] ?? response['payments'])
          : null;
      final methods = <Map<String, String>>[];
      if (rawMethods is List) {
        for (final item in rawMethods) {
          if (item is! Map) continue;
          final id =
              (item['id'] ?? item['code'] ?? item['slug'] ?? '').toString();
          if (id.isEmpty) continue;
          final label = (item['title'] ??
                  item['label'] ??
                  item['name'] ??
                  'Payment method')
              .toString();
          final type = _normalizePaymentCategory(
            (item['type'] ?? item['category'] ?? 'card').toString(),
          );
          if (type == 'bank' || type == 'cash') continue;
          methods.add({'id': id, 'label': label, 'type': type});
        }
      }
      if (!mounted) return;
      setState(() => _paymentMethods = _withPaystackFallback(methods));
    } catch (e) {
      debugPrint('Error loading payment methods: $e');
      if (!mounted) return;
      setState(() => _paymentMethods = [_buildPaystackDefault()]);
    } finally {
      if (mounted) setState(() => _loadingPaymentMethods = false);
    }
  }

  Future<String?> _showPaymentMethodSheet() {
    var pendingPaymentId = _selectedPaymentId;
    final methods = _paymentMethods.isNotEmpty
        ? _paymentMethods
        : [_buildPaystackDefault()];
    final cardMethods = methods
        .where((method) =>
            _normalizePaymentCategory(method['type'] ?? 'card') == 'card')
        .toList();
    final posMethods = [
      {'id': 'cash_atm', 'label': 'ATM Card', 'type': 'cash'},
      {'id': 'cash_transfer', 'label': 'Transfer', 'type': 'cash'},
    ];

    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                20 + MediaQuery.of(context).padding.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Center(child: SheetHandle()),
                  const SizedBox(height: 16),
                  Text(
                    'Select payment method',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: AppTheme.text,
                        ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Choose how you want to pay before selecting delivery type.',
                    style: TextStyle(color: AppTheme.muted, height: 1.4),
                  ),
                  const SizedBox(height: 18),
                  if (_loadingPaymentMethods)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 18),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else ...[
                    _PaymentMethodGroup(
                      title: 'Card',
                      methods: cardMethods.isNotEmpty
                          ? cardMethods
                          : [_buildPaystackDefault()],
                      selectedId: pendingPaymentId,
                      onSelected: (id) {
                        setSheetState(() => pendingPaymentId = id);
                      },
                    ),
                    const SizedBox(height: 14),
                    _PaymentMethodGroup(
                      title: 'POS',
                      methods: posMethods,
                      selectedId: pendingPaymentId,
                      onSelected: (id) {
                        setSheetState(() => pendingPaymentId = id);
                      },
                    ),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: pendingPaymentId == null
                          ? null
                          : () =>
                              Navigator.of(sheetContext).pop(pendingPaymentId),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppTheme.rMd),
                        ),
                      ),
                      child: const Text('Continue'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  String _normalizePaymentCategory(String input) {
    final lower = input.toLowerCase();
    if (lower.contains('cash')) return 'cash';
    if (lower.contains('bank')) return 'bank';
    if (lower.contains('pos')) return 'pos';
    return 'card';
  }

  String _normalizedPaymentMethodId(String id) {
    final lower = id.toLowerCase();
    if (lower.contains('cash_transfer')) return 'cash_transfer';
    if (lower.contains('cash_atm')) return 'cash_atm';
    if (lower == 'cash') return 'cash';
    return id;
  }

  String _paymentLabelFor(String id) {
    for (final method in [
      ..._paymentMethods,
      {'id': 'cash_atm', 'label': 'ATM Card', 'type': 'cash'},
      {'id': 'cash_transfer', 'label': 'Transfer', 'type': 'cash'},
    ]) {
      if (method['id'] == id) return method['label'] ?? 'Payment selected';
    }
    return 'Payment selected';
  }

  Map<String, String> _buildPaystackDefault() {
    return {
      'id': _paystackOpenChannelId,
      'label': 'Pay with Paystack',
      'type': 'card',
    };
  }

  List<Map<String, String>> _withPaystackFallback(
    List<Map<String, String>> methods,
  ) {
    final filtered = methods
        .where((method) => method['id'] != _paystackOpenChannelId)
        .toList();
    return [_buildPaystackDefault(), ...filtered];
  }

  void _showItemDetails(MenuItem item) {
    final imageUrl = _resolveMerchantImageUrl(item.imageUrl);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Center(child: SheetHandle()),
            const SizedBox(height: 16),
            if (imageUrl != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: CachedNetworkImage(
                  imageUrl: imageUrl,
                  width: double.infinity,
                  height: 200,
                  fit: BoxFit.cover,
                ),
              ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    style: Theme.of(context)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  '₦${item.price.toStringAsFixed(2)}',
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primary),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              item.description ?? 'No description available.',
              style:
                  TextStyle(color: AppTheme.muted, height: 1.5, fontSize: 16),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  _addToCart(item.id);
                  Navigator.pop(context);
                },
                child: const Text('Add to Cart'),
              ),
            ),
            SizedBox(height: MediaQuery.of(context).padding.bottom),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Menu',
            subtitle: 'Choose your items and place order',
            onBack: () => Navigator.pop(context),
          ),
          Expanded(
            child: _loading
                ? Center(child: ShimmerLoader(height: 300))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 10),
                    itemCount: _groupedItems.length,
                    itemBuilder: (context, catIndex) {
                      final category = _groupedItems.keys.elementAt(catIndex);
                      final items = _groupedItems[category]!;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              category,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(
                                      fontWeight: FontWeight.w900,
                                      color: AppTheme.primary),
                            ),
                          ),
                          ...items.asMap().entries.map((entry) {
                            final index = entry.key;
                            final item = entry.value;
                            return SlideUpItem(
                              index: index,
                              child: _MenuItemTile(
                                item: item,
                                imageUrl: _resolveMerchantImageUrl(
                                  item.imageUrl,
                                ),
                                quantity: _cart[item.id] ?? 0,
                                onAdd: () => _addToCart(item.id),
                                onRemove: () => _removeFromCart(item.id),
                                onTap: () => _showItemDetails(item),
                              ),
                            );
                          }),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
      bottomNavigationBar: _cart.isNotEmpty ? _buildCartBar() : null,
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

  Widget _buildCartBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
              color: Colors.black12,
              blurRadius: 10,
              offset: const Offset(0, -2))
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${_cart.length} items',
                    style: TextStyle(color: AppTheme.muted)),
                if (_selectedPaymentId != null)
                  Text(
                    _paymentLabelFor(_selectedPaymentId!),
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                Text('₦${_totalPrice.toStringAsFixed(2)}',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
            const Spacer(),
            ElevatedButton(
              onPressed: _placeOrder,
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 32, vertical: 12)),
              child: const Text('Place Order'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentMethodGroup extends StatelessWidget {
  const _PaymentMethodGroup({
    required this.title,
    required this.methods,
    required this.selectedId,
    required this.onSelected,
  });

  final String title;
  final List<Map<String, String>> methods;
  final String? selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: AppTheme.text,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: methods.map((method) {
            final id = method['id'] ?? '';
            final label = method['label'] ?? 'Payment method';
            final selected = selectedId == id;
            return ChoiceChip(
              label: Text(label),
              selected: selected,
              onSelected: (_) => onSelected(id),
              selectedColor: AppTheme.accent,
              labelStyle: const TextStyle(color: AppTheme.text),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _MenuItemTile extends StatelessWidget {
  final MenuItem item;
  final String? imageUrl;
  final int quantity;
  final VoidCallback onAdd, onRemove, onTap;

  const _MenuItemTile(
      {required this.item,
      required this.imageUrl,
      required this.quantity,
      required this.onAdd,
      required this.onRemove,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: imageUrl != null
                    ? CachedNetworkImage(
                        imageUrl: imageUrl!,
                        width: 60,
                        height: 60,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          width: 60,
                          height: 60,
                          color: AppTheme.bg,
                          child: const Icon(Icons.restaurant),
                        ),
                      )
                    : Container(
                        width: 60,
                        height: 60,
                        color: AppTheme.bg,
                        child: const Icon(Icons.restaurant)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text('₦${item.price.toStringAsFixed(2)}',
                        style: const TextStyle(color: AppTheme.primary)),
                  ],
                ),
              ),
              if (quantity > 0) ...[
                IconButton(
                    onPressed: onRemove,
                    icon: const Icon(Icons.remove_circle_outline,
                        color: Colors.red)),
                Text('$quantity',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                IconButton(
                    onPressed: onAdd,
                    icon:
                        const Icon(Icons.add_circle, color: AppTheme.primary)),
              ] else
                ElevatedButton(
                  onPressed: onAdd,
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(40, 40),
                      padding: EdgeInsets.zero),
                  child: const Icon(Icons.add, size: 20),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
