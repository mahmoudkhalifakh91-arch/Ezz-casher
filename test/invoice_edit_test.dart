import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:khalifa_pos/core/global_ids.dart';
import 'package:khalifa_pos/core/models.dart';
import 'package:khalifa_pos/core/pos_data.dart';
import 'package:khalifa_pos/main.dart';
import 'package:khalifa_pos/store.dart';
import 'package:khalifa_pos/widgets.dart';

CartLine line(PosData d, int productId, double qty, {int id = 1}) {
  final p = d.product(productId)!;
  return CartLine(
    id: id,
    productId: productId,
    soldAs: soldUnit,
    quantity: qty,
    unitPrice: p.sellPrice,
    unitCost: p.buyPrice,
    unitLabel: p.unitName,
    productName: p.name,
    partNo: p.partNo,
    warrantyDays: p.warrantyDays,
  );
}

void main() {
  test('تعديل الفاتورة الكامل يغيّر البنود والعميل والدفع ويحافظ على الرقم والتاريخ', () {
    final d = PosData.sample();
    final date = DateTime(2026, 12, 19, 10, 30);
    final sale = d.completeSale(
      [line(d, 1, 2)],
      customerId: 6,
      paid: 100,
      cashier: 'ahmed',
      paymentMethod: 'نقدي',
      note: 'ملاحظة قديمة',
      now: date,
    );
    expect(d.product(1)!.stock, 23);
    expect(d.customerDebt(6), 60);

    final updated = d.replaceSale(
      sale.number,
      [line(d, 1, 1, id: 10), line(d, 2, 3, id: 11)],
      discount: 10,
      customerId: 7,
      paid: 50,
      paymentMethod: 'فيزا',
      note: 'ملاحظة جديدة',
    );

    expect(updated.number, sale.number);
    expect(updated.date, date);
    expect(updated.cashier, 'ahmed');
    expect(updated.items.map((i) => i.productId), [1, 2]);
    expect(updated.total, 175);
    expect(updated.paid, 50);
    expect(updated.due, 125);
    expect(updated.customerId, 7);
    expect(updated.paymentMethod, 'فيزا');
    expect(updated.note, 'ملاحظة جديدة');
    expect(d.product(1)!.stock, 24);
    expect(d.product(2)!.stock, 37);
    expect(d.customerDebt(6), 0);
    expect(d.customerDebt(7), 125);
  });

  test('معاينة تعديل الفاتورة لا تغيّر المخزون ولا تضيف عميلاً', () {
    final d = PosData.sample();
    final sale = d.completeSale([line(d, 1, 2)], customerId: 6, paid: 100);
    final customersBefore = d.customers.length;

    final draft = d.previewReplaceSale(
      sale.number,
      [line(d, 1, 1), line(d, 2, 1, id: 2)],
      customerName: 'عميل جديد',
      paid: 20,
      paymentMethod: 'محفظة إلكترونية',
      note: 'معاينة',
    );

    expect(draft.number, sale.number);
    expect(draft.customerName, 'عميل جديد');
    expect(d.customers.length, customersBefore);
    expect(d.product(1)!.stock, 23);
    expect(d.product(2)!.stock, 40);
    expect(d.sales.first.items.single.quantity, 2);
  });

  test('الموظف المأذون له يعدّل الفاتورة كاملة مرة واحدة', () {
    final d = PosData.sample();
    final sale = d.completeSale([line(d, 1, 2)], customerId: 6, paid: 100);
    d.actor = 'المدير';
    d.openSaleEdit(sale.number);

    d.actor = 'كاشير';
    d.actorIsManager = false;
    final updated = d.replaceSale(
      sale.number,
      [line(d, 1, 1), line(d, 3, 4, id: 2)],
      customerId: 7,
      paid: 90,
      paymentMethod: 'تحويل بنكي',
      note: 'اتعدلت بإذن المدير',
    );

    expect(updated.customerId, 7);
    expect(updated.paymentMethod, 'تحويل بنكي');
    expect(updated.note, 'اتعدلت بإذن المدير');
    expect(updated.editOpen, false);
    expect(
      () => d.replaceSale(sale.number, [line(d, 1, 1)]),
      throwsA(isA<PosException>()),
    );
  });

  test('تعديل بند صنفه اتحذف من المخزون يستخدم بيانات الفاتورة المحفوظة', () {
    final d = PosData.sample();
    final sale = d.completeSale([line(d, 1, 2)]);
    d.deleteProduct(1);
    final item = sale.items.single;
    CartLine snapshot(double qty) => CartLine(
          id: 99,
          productId: item.productId,
          soldAs: item.soldAs,
          quantity: qty,
          unitPrice: item.sellPrice,
          unitCost: item.buyPrice,
          unitLabel: item.unitLabel,
          productName: item.name,
          partNo: item.partNo,
          warrantyDays: item.warrantyDays,
        );

    expect(() => d.replaceSale(sale.number, [snapshot(3)]), throwsA(isA<PosException>()));
    final updated = d.replaceSale(sale.number, [snapshot(1)]);
    expect(updated.items.single.name, 'صنبور مياه');
    expect(updated.items.single.quantity, 1);
  });

  test('فتح التعديل يحفظ الفاتورة الجديدة الحالية ويرجّعها بعد الإلغاء والحفظ', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final data = PosData.sample();
    final sale = data.completeSale(
      [line(data, 1, 2)],
      customerId: 6,
      discount: 5,
      paid: 100,
      paymentMethod: 'فيزا',
      note: 'ملاحظة الفاتورة',
    );
    final store = PosStore.forTest(
      prefs,
      data,
      user: const AppUser(id: 1, username: 'manager', role: roleManager, salt: '', hash: ''),
    );
    store.addToCart(2);
    store.updateInvoiceDraft(
      InvoiceDraft(customerName: 'مسودة جديدة', discountText: '7', note: 'لسه بتتكتب'),
    );

    store.beginEditSale(sale);
    expect(store.isEditingSale, true);
    expect(store.cart.single.productId, 1);
    expect(store.cart.single.quantity, 2);
    expect(store.invoiceDraft.customerId, 6);
    expect(store.invoiceDraft.discountText, '5');
    expect(store.invoiceDraft.paidText, '100');
    expect(store.invoiceDraft.paymentMethod, 'فيزا');
    expect(store.invoiceDraft.note, 'ملاحظة الفاتورة');

    store.cancelEditSale();
    expect(store.isEditingSale, false);
    expect(store.cart.single.productId, 2);
    expect(store.invoiceDraft.customerName, 'مسودة جديدة');
    expect(store.invoiceDraft.discountText, '7');
    expect(store.invoiceDraft.note, 'لسه بتتكتب');

    store.beginEditSale(sale);
    store.setLineQuantity(store.cart.single.id, 1);
    final updated = store.saveEditedSale(
      discount: 5,
      customerId: 6,
      paid: 75,
      paymentMethod: 'فيزا',
      note: 'ملاحظة الفاتورة',
    );
    expect(updated.number, sale.number);
    expect(updated.items.single.quantity, 1);
    expect(store.isEditingSale, false);
    expect(store.cart.single.productId, 2);
    expect(store.invoiceDraft.customerName, 'مسودة جديدة');
  });

  testWidgets('حقل الرقم يحدد قيمته كلها عند الضغط عليه', (tester) async {
    final controller = TextEditingController(text: '123');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NumberTextField(controller: controller)),
      ),
    );

    await tester.tap(find.byType(NumberTextField));
    await tester.pump();

    expect(controller.selection.baseOffset, 0);
    expect(controller.selection.extentOffset, 3);
  });

  testWidgets('زر تعديل الفاتورة يفتحها كاملة في نموذج البيع', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final data = PosData.sample()..settings.alertsOn = false;
    final sale = data.completeSale(
      [line(data, 1, 3), line(data, 2, 1, id: 2)],
      customerId: 6,
      discount: 10,
      paid: 200,
      cashier: 'ahmed',
      paymentMethod: 'فيزا',
      note: 'ملاحظة مهمة',
    );
    final store = PosStore.forTest(
      prefs,
      data,
      user: const AppUser(id: 1, username: 'manager', role: roleManager, salt: '', hash: ''),
    );
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(PosApp(store: store));
    await tester.tap(find.text('التقارير').first);
    await tester.pump();
    expect(find.text('فاتورة #${invoiceLabel(sale.number, sale.invoiceNo)}'), findsOneWidget);

    final editButton = find.widgetWithText(TextButton, 'تعديل');
    await tester.ensureVisible(editButton);
    await tester.pump();
    await tester.tap(editButton);
    await tester.pump();

    expect(store.isEditingSale, true);
    expect(find.text('تعديل فاتورة #${invoiceLabel(sale.number, sale.invoiceNo)}'), findsOneWidget);
    expect(find.text('بنود الفاتورة'), findsOneWidget);
    expect(find.text('صنبور مياه'), findsWidgets);
    expect(find.text('خرطوم مياه 1/2'), findsWidgets);
    expect(find.text('أحمد محمد'), findsWidgets);
    expect(find.text('حفظ تعديل الفاتورة', skipOffstage: false), findsOneWidget);
    expect(find.text('إلغاء التعديل والرجوع للفواتير', skipOffstage: false), findsOneWidget);
  });
}
