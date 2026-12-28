import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';

/// The products this dealer or distributor sold, and how long each stays covered.
class WarrantyScreen extends StatefulWidget {
  const WarrantyScreen({super.key, required this.api});

  final Api api;

  @override
  State<WarrantyScreen> createState() => _WarrantyScreenState();
}

class _WarrantyScreenState extends State<WarrantyScreen> {
  List<Json> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final body = await widget.api.get('/v1/customer-products/sold', {'limit': '100', 'sort': 'warrantyEndDate', 'order': 'asc'});
      if (mounted) setState(() => _items = listOf(body is Map ? body['data'] : null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  (String, Color) _warranty(Json p) {
    final left = p['warrantyDaysLeft'];
    return switch ('${p['warrantyState']}') {
      'active' => (left == null ? 'Under warranty' : '$left days left', left is num && left <= 30 ? Colors.orange : Palette.green),
      'expired' || 'not_covered' => ('Out of warranty', Palette.red),
      _ => ('Not checked yet', Palette.muted),
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Warranty')),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (_loading && _items.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (_error != null && _items.isEmpty)
              Message(_error!, icon: Icons.cloud_off, onRetry: _load)
            else if (_items.isEmpty)
              const Message('No products registered against your shop yet.', icon: Icons.verified_user_outlined)
            else
              for (final p in _items)
                Tile(
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${p['customerName']} · ${p['model']}', style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800)),
                        Text('S/N ${p['serialNo']}', style: const TextStyle(color: Palette.muted, fontSize: 12.5)),
                        if (p['warrantyEndDate'] != null) Text('Covered until ${day(p['warrantyEndDate'])}', style: const TextStyle(color: Palette.muted, fontSize: 12.5)),
                      ]),
                    ),
                    Pill(_warranty(p)),
                  ]),
                ),
          ]),
        ),
      );
}
