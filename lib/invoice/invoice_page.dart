import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/device_ids.dart';

/// إيصال بعرض 80mm — تصميم فاتورة البيع: اسم الشركة، جدول بحدود سودا،
/// وملخص الإجماليات (الخصم / ديون سابقة / المدفوع / المتبقي على العميل).
const double invoiceWidth = 302;

/// السطر اللي بيظهر فوق اسم المحل في الفاتورة.
const String invoiceCompanyLine = 'شركة الشرقية - ايسترن كومباني';

/// رقم بالأرقام العربية وفواصل الآلاف (٣,٤٣٠) من غير عملة، زي الفاتورة الورقية.
String _a(double v) {
  final whole = v == v.roundToDouble();
  final s = whole ? v.round().toString() : v.toStringAsFixed(2);
  final parts = s.split('.');
  final intPart = parts[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return arabicDigits(parts.length > 1 ? '$intPart.${parts[1]}' : intPart);
}

class InvoicePage extends StatelessWidget {
  const InvoicePage({
    super.key,
    required this.sale,
    required this.settings,
    required this.logo,
    this.customerPhone = '',
    this.previousDebt = 0,
  });

  final Sale sale;
  final AppSettings settings;
  final Uint8List? logo; // مبقاش بيظهر في التصميم الجديد، سايبينه علشان باقي الكود
  final String customerPhone;

  /// دين العميل قبل الفاتورة دي.
  final double previousDebt;

  static const _ink = Colors.black;

  Widget _line(String text, {double size = 13, bool bold = true}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Text(
          text,
          style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w500),
        ),
      );

  Widget _cell(String text, {TextAlign align = TextAlign.center, bool bold = false, double size = 11.5}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
        child: Text(
          text,
          textAlign: align,
          style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w600, height: 1.35),
        ),
      );

  TableRow _itemRow(int i, SaleItem it) {
    final bagInfo = (it.soldAs == soldBag && it.bagWeightKg > 0)
        ? ' (${num2(it.bagWeightKg)} كجم)'
        : (it.soldAs == soldPack ? ' (${num2(it.factor)} وحدة)' : '');
    final extras = <String>[
      if (it.partNo.isNotEmpty) 'رقم القطعة: ${it.partNo}',
      if (it.warrantyDays > 0) 'ضمان ${it.warrantyDays} يوم',
      if (it.note.isNotEmpty) it.note,
    ];
    return TableRow(children: [
      _cell('${i + 1}', size: 11),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '${it.name}$bagInfo',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.35),
            ),
            for (final e in extras)
              Text(e, textAlign: TextAlign.center, style: const TextStyle(fontSize: 9.5, height: 1.3)),
          ],
        ),
      ),
      _cell(num2(it.quantity)),
      _cell(_a(it.sellPrice)),
      _cell(_a(it.lineTotal), bold: true),
    ]);
  }

  String get _payMethod {
    final m = sale.paymentMethod.isEmpty ? 'نقدي' : sale.paymentMethod;
    if (!sale.isCredit) return m;
    return sale.paid > 0.004 ? '$m + آجل' : 'آجل';
  }

  @override
  Widget build(BuildContext context) {
    final customer = sale.customerName.isEmpty ? 'عميل نقدي' : sale.customerName;
    final finalTotal = sale.total + previousDebt;
    final remaining = finalTotal - sale.paid < 0 ? 0.0 : finalTotal - sale.paid;
    final footer = <String>[
      if (settings.thanksText.isNotEmpty) settings.thanksText,
      if (settings.storePhone.isNotEmpty) 'للتواصل: ${settings.storePhone}',
      if (settings.storeAddress.isNotEmpty) 'العنوان: ${settings.storeAddress}',
    ].join('\n');

    return Directionality(
      textDirection: TextDirection.rtl,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Container(
          width: invoiceWidth,
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
          child: DefaultTextStyle(
            style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: _ink, height: 1.5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  invoiceCompanyLine,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.4),
                ),
                const SizedBox(height: 2),
                Text(
                  settings.storeName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.4),
                ),
                const SizedBox(height: 8),
                const _Dashed(),
                const SizedBox(height: 10),
                const Text(
                  'فاتورة بيع',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                _line('رقم الفاتورة: ${invoiceLabel(sale.number)}'),
                _line('التاريخ: ${arDateTime(sale.date)}'),
                _line('العميل: $customer'),
                if (customerPhone.isNotEmpty) _line('هاتف العميل: $customerPhone', size: 12),
                if (sale.cashier.isNotEmpty) _line('الكاشير: ${sale.cashier}', size: 12),
                const SizedBox(height: 8),
                // جدول الأصناف بحدود سودا
                Table(
                  border: TableBorder.all(color: _ink, width: 1),
                  columnWidths: const {
                    0: FixedColumnWidth(24),
                    1: FlexColumnWidth(),
                    2: FixedColumnWidth(40),
                    3: FixedColumnWidth(52),
                    4: FixedColumnWidth(62),
                  },
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    TableRow(children: [
                      _cell('#', bold: true, size: 11),
                      _cell('المنتج', bold: true),
                      _cell('الكمية', bold: true, size: 10.5),
                      _cell('السعر', bold: true),
                      _cell('الإجمالي', bold: true),
                    ]),
                    for (var i = 0; i < sale.items.length; i++) _itemRow(i, sale.items[i]),
                    // صف الإجمالي: مجموع الكميات ومجموع المبالغ
                    TableRow(children: [
                      _cell(''),
                      _cell('الإجمالي', bold: true),
                      _cell(num2(sale.items.fold<double>(0, (a, it) => a + it.quantity)), bold: true),
                      _cell(''),
                      _cell(_a(sale.items.fold<double>(0, (a, it) => a + it.lineTotal)), bold: true),
                    ]),
                  ],
                ),
                const SizedBox(height: 8),
                _line('عدد الأصناف: ${sale.items.length}'),
                _line('طريقة الدفع: $_payMethod'),
                if (sale.note.isNotEmpty) _line('ملاحظة: ${sale.note}', size: 12),
                const SizedBox(height: 10),
                // ملخص الإجماليات
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    border: Border.all(color: _ink, width: 0.8),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _line('الخصم: ${_a(sale.discount)}'),
                      _line('إجمالي المنتجات: ${_a(sale.total)}'),
                      _line('ديون سابقة: ${_a(previousDebt)}'),
                      _line('الإجمالي النهائي: ${_a(finalTotal)}'),
                      _line('المدفوع: ${_a(sale.paid)}'),
                      _line('المتبقي على العميل: ${_a(remaining)}'),
                    ],
                  ),
                ),
                if (footer.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    footer,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, height: 1.7),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// خط منقّط تحت اسم الشركة.
class _Dashed extends StatelessWidget {
  const _Dashed();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) {
          final count = (c.maxWidth / 4).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < count; i++) Container(width: 1.5, height: 1.5, color: Colors.black),
            ],
          );
        },
      );
}
