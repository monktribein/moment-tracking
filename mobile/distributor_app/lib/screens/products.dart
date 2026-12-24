import 'package:flutter/material.dart';

import '../data.dart';
import '../ui.dart';

/// One product's picture, or a placeholder when it has none.
class ProductImage extends StatelessWidget {
  const ProductImage(this.product, {super.key, this.size = 56});

  final Json product;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = '${product['imageUrl'] ?? ''}';
    final placeholder = Container(width: size, height: size, color: const Color(0xFFD7EFEB), child: Icon(Icons.inventory_2_rounded, size: size * 0.45, color: Palette.brand));
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: url.isEmpty
          ? placeholder
          : Image.network(url, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder, loadingBuilder: (_, child, progress) => progress == null ? child : placeholder),
    );
  }
}

void showProduct(BuildContext context, Json product) {
  final detail = [product['model'], product['sku']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ');
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          ProductImage(product, size: 84),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${product['name'] ?? 'Product'}', style: const TextStyle(color: Palette.ink, fontSize: 18, fontWeight: FontWeight.w800)),
              if (detail.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(detail, style: const TextStyle(color: Palette.muted, fontSize: 13))),
              if ('${product['category'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Pill((words(product['category']), Palette.brand))),
            ]),
          ),
        ]),
        if ('${product['description'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('${product['description']}', style: const TextStyle(color: Palette.ink, height: 1.4)),
        ],
      ]),
    ),
  );
}

/// Every product, with a search box.
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key, required this.store});

  final OrderStore store;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  String _query = '';
  String? _category;

  OrderStore get store => widget.store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final q = _query.trim().toLowerCase();
          final categories = {
            for (final p in store.products)
              if ('${p['category'] ?? ''}'.isNotEmpty) '${p['category']}',
          }.toList()
            ..sort();
          // A category that no longer exists (the list was refreshed) shows everything.
          final category = categories.contains(_category) ? _category : null;
          final rows = [
            for (final p in store.products)
              if ((category == null || '${p['category']}' == category) &&
                  (q.isEmpty || ['name', 'model', 'sku', 'category'].any((k) => '${p[k] ?? ''}'.toLowerCase().contains(q)))) p,
          ];
          return Scaffold(
            appBar: AppBar(title: const Text('Products')),
            body: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(hintText: 'Search name, model or SKU', prefixIcon: Icon(Icons.search), contentPadding: EdgeInsets.symmetric(vertical: 12)),
                ),
              ),
              if (categories.length > 1)
                ChipRow(
                  labels: ['All', for (final c in categories) words(c)],
                  selected: category == null ? 0 : categories.indexOf(category) + 1,
                  onSelected: (i) => setState(() => _category = i == 0 ? null : categories[i - 1]),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: store.loadProducts,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                    if (store.productsLoading && !store.productsLoaded)
                      const Padding(padding: EdgeInsets.only(top: 80), child: Center(child: CircularProgressIndicator()))
                    else if (store.productsError != null && !store.productsLoaded)
                      Message(store.productsError!, icon: Icons.cloud_off, onRetry: store.loadProducts)
                    else if (rows.isEmpty)
                      const Message('No products found.', icon: Icons.inventory_2_outlined)
                    else ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('${rows.length} ${rows.length == 1 ? 'product' : 'products'}', style: const TextStyle(color: Palette.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.82,
                        children: [for (final p in rows) ProductCard(p)],
                      ),
                    ],
                  ]),
                ),
              ),
            ]),
          );
        },
      );
}

class ProductRow extends StatelessWidget {
  const ProductRow(this.product, {super.key});

  final Json product;

  @override
  Widget build(BuildContext context) {
    final detail = [product['model'], product['sku']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ');
    return Tile(
      padding: const EdgeInsets.all(12),
      onTap: () => showProduct(context, product),
      child: Row(children: [
        ProductImage(product),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${product['name'] ?? 'Product'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800)),
            if (detail.isNotEmpty) Text(detail, style: const TextStyle(color: Palette.muted, fontSize: 12.5)),
          ]),
        ),
        const Icon(Icons.chevron_right, color: Palette.muted),
      ]),
    );
  }
}

/// A product in the grid: picture on top, then name, model and category.
class ProductCard extends StatelessWidget {
  const ProductCard(this.product, {super.key});

  final Json product;

  @override
  Widget build(BuildContext context) {
    final detail = [product['model'], product['sku']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · ');
    final category = '${product['category'] ?? ''}';
    return Material(
      color: Colors.white,
      elevation: 0.6,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showProduct(context, product),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => ProductImage(product, size: box.maxWidth),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${product['name'] ?? 'Product'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.ink, fontWeight: FontWeight.w800, height: 1.2)),
              if (detail.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.muted, fontSize: 12))),
              if (category.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Pill((words(category), Palette.brand))),
            ]),
          ),
        ]),
      ),
    );
  }
}
