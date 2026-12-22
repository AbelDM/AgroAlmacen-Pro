import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../models/product.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/product_avatar.dart';
import 'product_detail_screen.dart';
import 'product_form_screen.dart';

class CatalogScreen extends StatefulWidget {
  final int refreshToken;
  final VoidCallback onDataChanged;
  final VoidCallback onOpenDebtsTab;

  const CatalogScreen({
    super.key,
    required this.refreshToken,
    required this.onDataChanged,
    required this.onOpenDebtsTab,
  });

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _searchCtrl = TextEditingController();
  String _selectedFilter = 'Todos'; // 'Todos' | 'Fertilizante' | 'Agroquímico' | 'Stock Bajo'
  List<Product> _products = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CatalogScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) {
      _load();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await DatabaseHelper.instance.getProducts(
      searchQuery: _searchCtrl.text,
      category: (_selectedFilter == 'Fertilizante' || _selectedFilter == 'Agroquímico')
          ? _selectedFilter
          : null,
      onlyLowStock: _selectedFilter == 'Stock Bajo',
    );
    if (mounted) {
      setState(() {
        _products = list;
        _loading = false;
      });
    }
  }

  Future<void> _openCreateOrEdit({Product? product}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ProductFormScreen(product: product)),
    );
    if (saved == true) {
      await _load();
      widget.onDataChanged();
    }
  }

  Future<void> _openDetail(Product product) async {
    final result = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDetailScreen(productId: product.id!),
      ),
    );
    if (result == 'open_debts') {
      widget.onDataChanged();
      widget.onOpenDebtsTab();
    } else if (result == true) {
      await _load();
      widget.onDataChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Buscar producto (ej: Urea, Vitaris...)',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _searchCtrl.clear();
                          _load();
                        },
                      )
                    : null,
              ),
              onChanged: (_) => _load(),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: ['Todos', 'Fertilizante', 'Agroquímico', 'Stock Bajo']
                  .map((filter) {
                final selected = _selectedFilter == filter;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(filter),
                    selected: selected,
                    onSelected: (_) {
                      setState(() => _selectedFilter = filter);
                      _load();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _products.isEmpty
                    ? const Center(
                        child: Text(
                          'No se encontraron productos con ese filtro.',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 88),
                          itemCount: _products.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, i) => _buildProductCard(_products[i]),
                        ),
                      ),
          ),
        ],
      ),
      floatingActionButton:
          (AuthService.instance.currentUser?.role.canManageProducts ?? false)
              ? FloatingActionButton.extended(
                  onPressed: () => _openCreateOrEdit(),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Nuevo Producto'),
                )
              : null,
    );
  }

  Widget _buildProductCard(Product p) {
    final canManageProducts =
        AuthService.instance.currentUser?.role.canManageProducts ?? false;
    final stockColor = p.isLowStock
        ? AppColors.warning
        : (p.currentStock > 0 ? AppColors.primary : AppColors.textSecondary);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openDetail(p),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ProductAvatar(product: p, size: 54),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${p.category} • ${p.presentationSummary}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (p.hasDebt) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.dangerContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Deuda: ${Formatters.qtyWithUnit(p.activeDebtQty, p.baseUnit)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    Formatters.qtyWithUnit(p.currentStock, p.baseUnit),
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: stockColor,
                    ),
                  ),
                  Text(
                    p.stockBreakdownLabel,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!p.initialStockSet && canManageProducts)
                    const Text(
                      'Sin stock inicial',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.warning,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
              if (canManageProducts)
                IconButton(
                  tooltip: 'Editar',
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () => _openCreateOrEdit(product: p),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
