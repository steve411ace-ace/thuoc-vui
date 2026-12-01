import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thuoc_vui/main.dart';
import 'package:thuoc_vui/models.dart';
import 'package:thuoc_vui/purchases.dart';
import 'package:thuoc_vui/store.dart';
import 'package:thuoc_vui/strings.dart';

void main() {
  tearDown(() {
    Lang.current = AppLang.vi;
  });

  test('updateHomeWidget writes complete keys for fresh install + taken dose and empty state',
      () async {
    SharedPreferences.setMockInitialValues({});
    final widgetData = <String, Object?>{};
    var updateCalls = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('home_widget'),
        (call) async {
      if (call.method == 'saveWidgetData') {
        final args = call.arguments as Map;
        widgetData[args['id'] as String] = args['data'];
      } else if (call.method == 'updateWidget') {
        updateCalls++;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
        const MethodChannel('home_widget'), null));

    final store = ThuocStore()..loaded = true;
    final today = DateUtils.dateOnly(DateTime.now());

    // 1. Empty state (no medicines yet)
    await store.updateHomeWidget();
    expect(widgetData['is_empty'], '1');
    expect(widgetData['all_done'], '0');
    expect(widgetData['progress_pct'], '0');
    expect(widgetData['next_text'], 'Chưa có thuốc — chạm để thêm thuốc');
    expect(widgetData['widget_date'], todayKey(today));
    expect(updateCalls, 1);

    // 2. Add medicine "Viên" (1 viên, 09:00, Sau ăn) and mark taken
    final med = Medicine(
      id: 'med_vien',
      name: 'Viên',
      dose: '1 viên',
      form: 'vien',
      color: 0xFF0F766E,
      times: ['09:00'],
      weekdays: [1, 2, 3, 4, 5, 6, 7],
      startDate: todayKey(today),
      mealNote: 'sau_an',
      note: '',
      totalPills: 10,
      startPill: 5,
    );
    await store.addMedicine(med);
    expect(widgetData['is_empty'], '0');
    expect(widgetData['all_done'], '0');
    expect(widgetData['progress_pct'], '0');
    expect(widgetData['next_text'], '💊 Viên — 1 viên');

    final slot = store.slotsForDay(today).first;
    await store.markTaken(slot);
    expect(widgetData['is_empty'], '0');
    expect(widgetData['all_done'], '1');
    expect(widgetData['progress_pct'], '100');
    expect(widgetData['next_text'], '🎉 Đã xong hôm nay!');
    expect(widgetData['widget_date'], todayKey(today));
  });

  testWidgets('Purchase dialog formats price with thousands separator and saves integer',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final today = DateUtils.dateOnly(DateTime.now());
    final med = Medicine(
      id: 'm1',
      name: 'Viên',
      dose: '1 viên',
      form: 'vien',
      color: 0xFF0F766E,
      times: ['09:00'],
      weekdays: [1, 2, 3, 4, 5, 6, 7],
      startDate: todayKey(today),
      mealNote: 'sau_an',
      note: '',
    );
    final store = ThuocStore()
      ..loaded = true
      ..medicines = [med];

    await tester.pumpWidget(
      MaterialApp(
        home: PurchaseHistoryScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    // Open Add purchase dialog
    await tester.tap(find.byTooltip('Ghi lần mua'));
    await tester.pumpAndSettle();

    final priceField = find.widgetWithText(TextFormField, 'Đơn giá mỗi vỉ (đ)');
    await tester.enterText(priceField, '210000');
    await tester.pumpAndSettle();

    // Formatted with Vietnamese thousands separator
    expect(find.text('210.000'), findsOneWidget);

    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();

    // Saved as integer 210000
    expect(store.purchases.length, 1);
    expect(store.purchases.first.pricePerBox, 210000);

    // Open Add purchase dialog again -> suggested price should also be formatted as 210.000
    await tester.tap(find.byTooltip('Ghi lần mua'));
    await tester.pumpAndSettle();

    final priceWidget = tester.widget<TextFormField>(priceField);
    expect(priceWidget.controller?.text, '210.000');
  });

  testWidgets('Settings footer displays real app version from native channel',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('thuoc_vui/reminders'), (call) async {
      if (call.method == 'getAppVersion') {
        return {'version': '1.2.61', 'buildNumber': '65'};
      }
      if (call.method == 'consumeOpenAddMedicine') {
        return false;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
        const MethodChannel('thuoc_vui/reminders'), null));

    final store = ThuocStore()..loaded = true;
    await store.loadAppVersion();
    await tester.pumpWidget(ThuocVuiApp(store: store));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Cài đặt'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('1.2.61+65'), 400);
    expect(find.text('Thuốc Vui • Phiên bản 1.2.61+65'), findsOneWidget);
  });
}
