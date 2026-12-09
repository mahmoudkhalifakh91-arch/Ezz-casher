import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../product_image.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';

/// نافذة اختيار وحدة البيع لمنتج له أكتر من وحدة (قاروصة / علبة / سيجارة).
Future<void> showUnitDialog(BuildContext context, PosStore store, Product p, {SellUnit? initial}) => showDialog<void>(
      context: context,
      builder: (_) => _UnitDialog(store: store, product: p, initial: initial),
    );

class _UnitDialog extends StatefulWidget {
  const _UnitDialog({required this.store, required this.product, this.initial});
  final PosStore store;
  final Product product;
  final SellUnit? initial;
  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  late int _index = _initialIndex();
  final _qty = TextEditingController(text: '1');

  Product get p => widget.product;
  List<SellUnit> get _units => p.sellUnits.reversed.toList(); // الأكبر أولاً
  SellUnit get _unit => _units[_index];

  int _initialIndex() {
    final list = widget.product.sellUnits.reversed.toList();
    final want = widget.initial;
    if (want != null) {
      final i = list.indexWhere((u) => u.factor == want.factor);
      if (i >= 0) return i;
    }
    // الافتراضي: الوحدة قبل الأصغر (العلبة لو فيه قاروصة)، ولو وحدتين بس فالأكبر
    return list.length >= 3 ? list.length - 2 : 0;
  }

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  double get _available =>
      (p.stock - widget.store.reservedStock(p.id)).clamp(0.0, double.infinity).toDouble();

  int get _count {
    final v = parseNum(_qty.text) ?? 0;
    return (v > 0 && v == v.roundToDouble()) ? v.toInt() : 0;
  }

  void _setCount(int v) => setState(() => _qty.text = '${v < 1 ? 1 : v}');

  void _confirm() {
    final ok = guard(context, () => widget.store.addUnitLine(p, _unit, _count.toDouble()));
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = isDark(context);
    final hint = Theme.of(context).hintColor;
    final u = _unit;
    final use = _count * u.factor;
    final exceeds = use > _available + 0.0001;
    final valid = _count > 0 && !exceeds;
    final total = money(_count * u.price);
    final left = money((_available - use).clamp(0.0, double.infinity));

    Widget unitCard(int i) {
      final x = _units[i];
      final sel = i == _index;
      final canSell = (_available / x.factor + 0.0000001).floor();
      return Material(
        color: sel ? scheme.primary : (dark ? Brand.navy800 : Brand.navy50),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: canSell < 1 ? null : () => setState(() => _index = i),
          child: Container(
            width: 104,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: sel ? scheme.primary : cardBorder(context), width: sel ? 2 : 1),
            ),
            child: Opacity(
              opacity: canSell < 1 ? 0.4 : 1,
              child: Column(
                children: [
                  Text(
                    x.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: sel ? scheme.onPrimary : null,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    egp(x.price),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: sel ? Brand.gold200 : scheme.primary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    x.isBase ? 'متاح $canSell' : '${num2(x.factor)} ${p.unitName} • متاح $canSell',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: sel ? scheme.onPrimary : hint),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget qtyBtn(IconData icon, VoidCallback? onTap) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              border: Border.all(color: cardBorder(context)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: onTap == null ? Theme.of(context).disabledColor : null),
          ),
        );

    Widget sumRow(String k, String v, {bool big = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(k, style: TextStyle(fontSize: big ? 15 : 13, fontWeight: big ? FontWeight.w800 : null)),
              Flexible(
                child: Text(
                  v,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: big ? 22 : 13, fontWeight: FontWeight.w800, color: color),
                ),
              ),
            ],
          ),
        );

    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: dark ? Brand.navy600 : Brand.navy700,
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Brand.gold300, width: 1.5),
                      ),
                      child: ProductImage(image: p.image, width: 52, height: 52, radius: 8),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'المتاح: ${p.qtyText(_available)}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Brand.gold200, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('اختار وحدة البيع', style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [for (var i = 0; i < _units.length; i++) unitCard(i)],
                    ),
                    const SizedBox(height: 14),
                    Text('العدد (${u.name})', style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        qtyBtn(Icons.remove, _count > 1 ? () => _setCount(_count - 1) : null),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _qty,
                            autofocus: true,
                            textAlign: TextAlign.center,
                            keyboardType: const TextInputType.numberWithOptions(decimal: false),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) {
                              if (valid) _confirm();
                            },
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 8),
                        qtyBtn(Icons.add, () => _setCount(_count + 1)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: dark ? Brand.darkBg : Brand.slate50,
                        border: Border.all(color: cardBorder(context)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          sumRow('السعر', '${egp(u.price)} / ${u.name}'),
                          if (!u.isBase) sumRow('بيتخصم من المخزن', '${num2(use)} ${p.unitName}'),
                          sumRow('هيفضل بعد البيع', exceeds ? '—' : p.qtyText(left)),
                          if (widget.store.user?.isManager ?? false)
                            sumRow(
                              'الربح',
                              egp(money(total - u.cost * _count)),
                              color: Colors.green.shade700,
                            ),
                          const Divider(height: 16),
                          sumRow('الإجمالي', egp(total), big: true, color: scheme.primary),
                        ],
                      ),
                    ),
                    if (exceeds)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'الكمية أكبر من المتاح في المخزن',
                          style: TextStyle(color: Colors.red.shade600, fontWeight: FontWeight.w700),
                        ),
                      ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      icon: const Icon(Icons.add_shopping_cart, color: Brand.gold300),
                      onPressed: valid ? _confirm : null,
                      label: const Text('إضافة للسلة', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
