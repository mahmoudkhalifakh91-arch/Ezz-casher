import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/pos_data.dart' show PosException;
import '../invoice/invoice_preview.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'bulk_dialog.dart';
import 'unit_dialog.dart';

/// شاشة البيع بتلات أقسام: فاتورة جديدة | بنود الفاتورة | الدفع.
class SalesDesk extends StatefulWidget {
  const SalesDesk({super.key, required this.store});
  final PosStore store;
  @override
  State<SalesDesk> createState() => _SalesDeskState();
}

class _SalesDeskState extends State<SalesDesk> {
  static const _payMethods = ['نقدي', 'فيزا', 'تحويل بنكي', 'محفظة إلكترونية'];

  final _custSearch = TextEditingController();
  final _cashName = TextEditingController();
  final _cashPhone = TextEditingController();
  final _prodSearch = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _discount = TextEditingController();
  final _paid = TextEditingController();
  final _note = TextEditingController();

  int? _customerId;
  int? _productId;
  bool _credit = false; // نوع البيع: كاش / آجل
  String _payMethod = _payMethods.first;

  PosStore get store => widget.store;

  @override
  void dispose() {
    for (final c in [_custSearch, _cashName, _cashPhone, _prodSearch, _qty, _discount, _paid, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------- العميل ----------
  List<Customer> get _customers {
    final q = _custSearch.text.trim().toLowerCase();
    final all = store.data.customers;
    if (q.isEmpty) return all;
    return all.where((c) => c.id == _customerId || c.name.toLowerCase().contains(q) || c.phone.contains(q)).toList();
  }

  void _pickCustomer() {
    final q = _custSearch.text.trim().toLowerCase();
    if (q.isEmpty) return;
    final hit = store.data.customers.where((c) => c.name.toLowerCase().contains(q) || c.phone.contains(q)).firstOrNull;
    if (hit == null) {
      toast(context, 'مفيش عميل بالاسم أو الرقم ده', error: true);
      return;
    }
    setState(() => _customerId = hit.id);
  }

  // ---------- المنتج ----------
  List<Product> get _products {
    final q = _prodSearch.text.trim().toLowerCase();
    final all = store.data.products;
    if (q.isEmpty) return all;
    return all.where((p) => p.id == _productId || p.searchText.contains(q)).toList();
  }

  void _pickProduct() {
    final q = _prodSearch.text.trim().toLowerCase();
    if (q.isEmpty) return;
    final hit = store.data.products.where((p) => p.searchText.contains(q)).firstOrNull;
    if (hit == null) {
      toast(context, 'مفيش منتج بالاسم أو الكود ده', error: true);
      return;
    }
    setState(() => _productId = hit.id);
  }

  /// قارئ الباركود: الكود + Enter بيضيف المنتج على طول.
  void _onProductSubmit(String value) {
    final code = value.trim();
    if (code.isEmpty) return;
    final hit = store.data.products.where((p) => p.barcode == code || p.units.any((u) => u.barcode == code)).firstOrNull;
    if (hit == null) {
      _pickProduct();
      return;
    }
    final unit = hit.hasUnits ? hit.sellUnits.where((u) => u.barcode == code && !u.isBase).firstOrNull : null;
    if (unit != null) {
      guard(context, () => store.addUnitLine(hit, unit, 1));
    } else {
      _addProduct(hit, 1);
    }
    _prodSearch.clear();
    setState(() {});
  }

  void _addProduct(Product p, double qty) {
    if (p.isBulk) {
      showBulkDialog(context, store, p);
      return;
    }
    if (p.hasUnits) {
      showUnitDialog(context, store, p);
      return;
    }
    guard(context, () {
      final before = store.cart.where((l) => l.productId == p.id).firstOrNull;
      final beforeQty = before?.quantity ?? 0;
      store.addToCart(p.id);
      if (qty == 1) return;
      final line = store.cart.where((l) => l.productId == p.id).firstOrNull;
      if (line == null) return;
      try {
        store.setLineQuantity(line.id, beforeQty + qty);
      } on PosException {
        // الكمية مش متاحة: نرجّع البند زي ما كان قبل الإضافة
        store.setLineQuantity(line.id, beforeQty);
        rethrow;
      }
    });
  }

  void _addSelected() {
    final p = _productId == null ? null : store.data.product(_productId!);
    if (p == null) {
      toast(context, 'اختار المنتج الأول', error: true);
      return;
    }
    final q = parseNum(_qty.text);
    if (q == null || q <= 0) {
      toast(context, 'ادخل كمية صحيحة', error: true);
      return;
    }
    _addProduct(p, q);
    _qty.text = '1';
    setState(() {});
  }

  Future<void> _editQuantity(CartLine l, Product p) async {
    final c = TextEditingController(text: num2(l.quantity));
    final value = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(p.name),
        content: field(c, 'الكمية (${l.label(p)})', number: true, onSubmitted: (v) => Navigator.pop(d, v)),
        actions: [FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('حفظ'))],
      ),
    );
    if (value == null || !mounted) return;
    final q = parseNum(value);
    if (q == null) {
      toast(context, 'ادخل رقم صحيح', error: true);
    } else {
      guard(context, () => store.setLineQuantity(l.id, q));
    }
  }

  // ---------- الدفع ----------
  double? get _discountValue {
    if (_discount.text.trim().isEmpty) return 0;
    final d = parseNum(_discount.text);
    return (d == null || d < 0 || d > store.cartTotal) ? null : d;
  }

  void _reset() {
    _custSearch.clear();
    _cashName.clear();
    _cashPhone.clear();
    _prodSearch.clear();
    _qty.text = '1';
    _discount.clear();
    _paid.clear();
    _note.clear();
    _customerId = null;
    _productId = null;
    _credit = false;
    _payMethod = _payMethods.first;
  }

  /// بيانات الفاتورة من الشاشة، أو null (مع رسالة) لو فيه حاجة ناقصة أو غلط.
  ({double discount, double? paid})? _args() {
    final discount = _discountValue;
    if (store.cart.isEmpty) {
      toast(context, 'أضف منتجات للفاتورة الأول', error: true);
      return null;
    }
    if (discount == null) {
      toast(context, 'الخصم غير صحيح', error: true);
      return null;
    }
    final net = money(store.cartTotal - discount);
    final typed = _paid.text.trim().isEmpty ? null : parseNum(_paid.text);
    if (_paid.text.trim().isNotEmpty && typed == null) {
      toast(context, 'المبلغ المدفوع غير صحيح', error: true);
      return null;
    }
    // آجل: اللي اتدفع بس (أو صفر)، كاش: فاضي = دفع كامل
    final paid = _credit ? (typed ?? 0) : typed;
    return (discount: discount, paid: paid != null && paid >= net ? null : paid);
  }

  /// معاينة قبل الحفظ: مفيش بيع بيتسجّل هنا.
  Future<void> _preview() async {
    final a = _args();
    if (a == null) return;
    final Sale draft;
    try {
      draft = store.previewCheckout(
        discount: a.discount,
        customerId: _customerId,
        customerName: _customerId == null ? _cashName.text.trim() : '',
        customerPhone: _customerId == null ? _cashPhone.text.trim() : '',
        paid: a.paid,
        paymentMethod: _payMethod,
        note: _note.text,
      );
    } catch (e) {
      toast(context, e is PosException ? e.message : '$e', error: true);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoicePreview(store: store, sale: draft, onCommit: _commit),
      ),
    );
  }

  /// تسجيل البيع فعلاً (بيتنادى من زراير الطباعة / الحفظ). بيرجّع الفاتورة المحفوظة.
  Future<Sale?> _commit() async {
    final a = _args();
    if (a == null) return null;
    final Sale sale;
    try {
      sale = store.checkout(
        discount: a.discount,
        customerId: _customerId,
        customerName: _customerId == null ? _cashName.text.trim() : '',
        customerPhone: _customerId == null ? _cashPhone.text.trim() : '',
        paid: a.paid,
        paymentMethod: _payMethod,
        note: _note.text,
      );
    } catch (e) {
      toast(context, e is PosException ? e.message : '$e', error: true);
      return null;
    }
    if (mounted) {
      setState(_reset);
      toast(context, 'اكتملت عملية البيع');
    }
    return sale;
  }

  /// زرار "طباعة" المباشر: يسجّل البيع ويفتح الطباعة.
  Future<void> _saveAndPrint() async {
    final sale = await _commit();
    if (sale == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => InvoicePreview(store: store, sale: sale, autoPrint: true)),
    );
  }

  // ---------- عناصر الواجهة ----------
  Widget _lbl(String text, Widget child) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            child,
          ],
        ),
      );

  Widget _box<T>({required T value, required List<DropdownMenuItem<T>> items, required ValueChanged<T?> onChanged, String? hint}) =>
      InputDecorator(
        decoration: const InputDecoration(isDense: true),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            hint: hint == null ? null : Text(hint),
            items: items,
            onChanged: onChanged,
            isExpanded: true,
            isDense: true,
          ),
        ),
      );

  Widget _panel(String title, IconData icon, Widget body, {Widget? trailing}) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PanelHeader(icon: icon, title: title, trailing: trailing),
            Expanded(child: body),
          ],
        ),
      );

  Widget _row(String label, String value, {bool strong = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(fontSize: strong ? 15 : 13.5, fontWeight: strong ? FontWeight.w800 : FontWeight.w600, color: color)),
            Text(value, style: TextStyle(fontSize: strong ? 17 : 14, fontWeight: FontWeight.w800, color: color)),
          ],
        ),
      );

  Widget _newInvoice() {
    final scheme = Theme.of(context).colorScheme;
    final debtors = store.data.customers.where((c) => store.data.customerDebt(c.id) > 0.004).length;
    final products = _products;
    final customers = _customers;
    return _panel(
      'فاتورة جديدة',
      Icons.receipt_long,
      ListView(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        children: [
          _lbl(
            'بحث عميل للفاتورة',
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _custSearch,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _pickCustomer(),
                    decoration: const InputDecoration(hintText: 'اكتب اسم العميل أو الهاتف', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(onPressed: _pickCustomer, child: const Text('تحديد العميل')),
              ],
            ),
          ),
          _lbl(
            'العميل',
            _box<int?>(
              value: customers.any((c) => c.id == _customerId) ? _customerId : null,
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('عميل نقدي')),
                for (final c in customers) DropdownMenuItem<int?>(value: c.id, child: Text(c.phone.isEmpty ? c.name : '${c.name} - ${c.phone}')),
              ],
              onChanged: (v) => setState(() => _customerId = v),
            ),
          ),
          if (_customerId == null)
            _lbl(
              'اسم العميل النقدي (اختياري)',
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _cashName,
                      decoration: const InputDecoration(hintText: 'اسم يظهر في الفاتورة', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _cashPhone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(hintText: 'الهاتف', isDense: true),
                    ),
                  ),
                ],
              ),
            ),
          _lbl(
            'نوع البيع',
            _box<bool>(
              value: _credit,
              items: const [
                DropdownMenuItem(value: false, child: Text('كاش')),
                DropdownMenuItem(value: true, child: Text('آجل')),
              ],
              onChanged: (v) => setState(() => _credit = v ?? false),
            ),
          ),
          _lbl(
            'بحث المنتج بالكود أو الاسم',
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _prodSearch,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: _onProductSubmit,
                    decoration: const InputDecoration(hintText: 'اكتب حرفين أو أكتر من الاسم أو الكود', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(onPressed: _pickProduct, child: const Text('تحديد المنتج')),
              ],
            ),
          ),
          _lbl(
            'المنتج',
            _box<int?>(
              value: products.any((p) => p.id == _productId) ? _productId : null,
              hint: 'اختار المنتج',
              items: [
                for (final p in products) DropdownMenuItem<int?>(value: p.id, child: Text('${p.name} (${p.stockShort})', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _productId = v),
            ),
          ),
          _lbl(
            'الكمية',
            TextField(
              controller: _qty,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onSubmitted: (_) => _addSelected(),
              decoration: const InputDecoration(isDense: true),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              onPressed: _addSelected,
              icon: const Icon(Icons.add, color: Brand.gold300),
              label: const Text('إضافة'),
            ),
          ),
          if (debtors > 0) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                border: Border.all(color: cardBorder(context)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('توصية ذكية: يوجد $debtors عميل مديون، راقب حدود الائتمان', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _items() {
    final border = cardBorder(context);
    final hint = Theme.of(context).hintColor;
    final head = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: isDark(context) ? Colors.white : Brand.navy700);
    Widget headCell(String t, int flex) => Expanded(flex: flex, child: Text(t, textAlign: TextAlign.center, style: head));

    final lines = store.cart.toList();
    return _panel(
      'بنود الفاتورة',
      Icons.list_alt,
      Column(
        children: [
          Container(
            color: Theme.of(context).colorScheme.primaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                headCell('منتج', 5),
                headCell('كمية', 4),
                headCell('الإجمالي', 3),
                headCell('حذف', 2),
              ],
            ),
          ),
          Expanded(
            child: lines.isEmpty
                ? const Align(alignment: Alignment.topRight, child: Padding(padding: EdgeInsets.all(14), child: Text('لا يوجد')))
                : ListView(
                    children: [
                      for (final l in lines)
                        if (store.data.product(l.productId) case final Product p)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border))),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 5,
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                                          Text('${egp(l.unitPrice)} / ${l.label(p)}', style: TextStyle(fontSize: 11, color: hint)),
                                          if (l.note.isNotEmpty) Text(l.note, style: const TextStyle(fontSize: 11, color: Brand.gold700)),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      flex: 4,
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          _MiniBtn(Icons.remove, () => guard(context, () => store.setLineQuantity(l.id, l.quantity - ((l.soldAs == soldKilo || l.soldAs == soldMeter) ? 0.5 : 1)))),
                                          InkWell(
                                            onTap: () => _editQuantity(l, p),
                                            child: Container(
                                              constraints: const BoxConstraints(minWidth: 34),
                                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                              alignment: Alignment.center,
                                              child: Text(num2(l.quantity), style: const TextStyle(fontWeight: FontWeight.w800)),
                                            ),
                                          ),
                                          _MiniBtn(Icons.add, () => guard(context, () => store.setLineQuantity(l.id, l.quantity + ((l.soldAs == soldKilo || l.soldAs == soldMeter) ? 0.5 : 1)))),
                                        ],
                                      ),
                                    ),
                                    Expanded(flex: 3, child: Text(egp(l.lineTotal), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800))),
                                    Expanded(
                                      flex: 2,
                                      child: IconButton(
                                        tooltip: 'حذف',
                                        onPressed: () => store.removeLine(l.id),
                                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                                      ),
                                    ),
                                  ],
                                ),
                                if (p.hasUnits)
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        for (final u in p.sellUnits.reversed)
                                          Padding(
                                            padding: const EdgeInsetsDirectional.only(end: 6, top: 4),
                                            child: ChoiceChip(
                                              visualDensity: VisualDensity.compact,
                                              label: Text('${u.name} • ${egp(u.price)}', style: const TextStyle(fontSize: 11.5)),
                                              selected: (l.stockFactor - u.factor).abs() < 0.0001,
                                              onSelected: (l.stockFactor - u.factor).abs() < 0.0001 ? null : (_) => guard(context, () => store.changeLineUnit(l.id, u)),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                    ],
                  ),
          ),
        ],
      ),
      trailing: lines.isEmpty ? null : Text('عدد الأصناف: ${lines.length}', style: const TextStyle(color: Brand.gold200, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }

  Widget _payment() {
    final discount = _discountValue;
    final before = store.cartTotal;
    final net = money(before - (discount ?? 0));
    final prevDebt = _customerId == null ? 0.0 : store.data.customerDebt(_customerId!);
    final finalTotal = money(net + prevDebt);
    final typed = parseNum(_paid.text);
    final paidNow = _paid.text.trim().isEmpty ? (_credit ? 0.0 : net) : (typed ?? 0);
    final remaining = money(finalTotal - paidNow);
    final scheme = Theme.of(context).colorScheme;

    return _panel(
      'الدفع',
      Icons.payments_outlined,
      ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        children: [
          _row('عدد الأصناف:', '${store.cart.length}'),
          _row('إجمالي الكمية:', num2(store.cart.fold<double>(0, (a, l) => a + l.quantity))),
          _row('ديون سابقة:', egp(prevDebt), color: prevDebt > 0 ? Brand.gold700 : null),
          _row('إجمالي جديد قبل الخصم:', egp(before)),
          _lbl(
            'خصم على الفاتورة كلها',
            TextField(
              controller: _discount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(isDense: true, errorText: discount == null ? 'خصم غير صحيح' : null),
            ),
          ),
          const SizedBox(height: 6),
          _row('إجمالي بعد الخصم:', egp(net)),
          Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: isDark(context) ? Brand.navy800 : Brand.navy50,
              border: Border.all(color: cardBorder(context)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: _row('الإجمالي النهائي:', egp(finalTotal), strong: true, color: scheme.primary),
          ),
          _lbl(
            'طريقة الدفع للمدفوع الآن',
            _box<String>(
              value: _payMethod,
              items: [for (final m in _payMethods) DropdownMenuItem(value: m, child: Text(m))],
              onChanged: (v) => setState(() => _payMethod = v ?? _payMethods.first),
            ),
          ),
          _lbl(
            'المبلغ المراد دفعه (جزئي/كامل)',
            TextField(
              controller: _paid,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(isDense: true, hintText: _credit ? 'اتركه فارغ = آجل بالكامل' : 'اتركه فارغ = دفع كامل'),
            ),
          ),
          if (store.cart.isNotEmpty) ...[
            const SizedBox(height: 8),
            if (paidNow > net + 0.004)
              _row('الباقي للعميل:', egp(money(paidNow - net)), color: Colors.green.shade700)
            else
              _row('المتبقي على العميل:', egp(remaining < 0 ? 0 : remaining), color: remaining > 0.004 ? Brand.gold700 : Colors.green.shade700),
          ],
          if (store.user?.isManager ?? false) _row('الربح المتوقع:', egp(money(store.cartProfit - (discount ?? 0))), color: Colors.green.shade700),
          _lbl(
            'ملاحظة',
            TextField(controller: _note, minLines: 3, maxLines: 4, decoration: const InputDecoration(isDense: true)),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: _preview,
            icon: const Icon(Icons.visibility_outlined, size: 18),
            label: const Text('معاينة الفاتورة'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  onPressed: _saveAndPrint,
                  icon: const Icon(Icons.print, size: 18),
                  label: const FittedBox(fit: BoxFit.scaleDown, child: Text('طباعة')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                  onPressed: () => _commit(),
                  child: const FittedBox(fit: BoxFit.scaleDown, child: Text('حفظ بدون طباعة')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 4, child: _newInvoice()),
              const SizedBox(width: 8),
              Expanded(flex: 5, child: _items()),
              const SizedBox(width: 8),
              Expanded(flex: 4, child: _payment()),
            ],
          ),
        ),
      );
}

class _MiniBtn extends StatelessWidget {
  const _MiniBtn(this.icon, this.onTap);
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(border: Border.all(color: cardBorder(context)), borderRadius: BorderRadius.circular(6)),
          child: Icon(icon, size: 16),
        ),
      );
}
