import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thuoc_vui/main.dart';
import 'package:thuoc_vui/models.dart';
import 'package:thuoc_vui/store.dart';
import 'package:thuoc_vui/strings.dart';

Future<void> _loadBeVietnamProFonts() async {
  final loader = FontLoader('Be Vietnam Pro');
  for (final path in const [
    'assets/fonts/BeVietnamPro-Regular.ttf',
    'assets/fonts/BeVietnamPro-Medium.ttf',
    'assets/fonts/BeVietnamPro-SemiBold.ttf',
    'assets/fonts/BeVietnamPro-Bold.ttf',
  ]) {
    final file = File(path);
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
  }
  await loader.load();
}

void main() {
  tearDown(() {
    Lang.current = AppLang.vi;
  });

  test(
      'Widget done_detail and next_time show buy prompt (VI + EN) at 0 pills and never "Còn 0 viên" / "(đủ 0 ngày)"',
      () async {
    SharedPreferences.setMockInitialValues({});
    final widgetData = <String, Object?>{};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('home_widget'),
        (call) async {
      if (call.method == 'saveWidgetData') {
        final args = call.arguments as Map;
        widgetData[args['id'] as String] = args['data'];
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
        const MethodChannel('home_widget'), null));

    final today = DateUtils.dateOnly(DateTime.now());
    final todayStr = todayKey(today);

    // Case A: Next dose pending with 0 pills remaining (next_out_of_stock == "1")
    final medZero = Medicine(
      id: 'med_vien',
      name: 'Viên',
      dose: '1 viên',
      form: 'vien',
      color: 0xFF0F766E,
      times: const ['09:00'],
      weekdays: const [1, 2, 3, 4, 5, 6, 7],
      startDate: todayStr,
      mealNote: 'sau_an',
      note: '',
      totalPills: 1,
      startPill: 2, // capacity = 0 -> remaining == 0 before today's dose
    );
    final store = ThuocStore()
      ..loaded = true
      ..medicines = [medZero];
    addTearDown(store.dispose);

    expect(store.remainingPills(medZero), 0);
    expect(store.isLowStock(medZero), isTrue);

    // VI — Next dose out of stock
    await store.updateHomeWidget();
    expect(widgetData['next_out_of_stock'], '1');
    expect(widgetData['out_of_stock_med_id'], 'med_vien');
    expect(
      widgetData['next_time'],
      'Lúc 09:00 • Uống sau ăn • 🛒 Hết thuốc — chạm để mua hộp mới',
    );
    expect(widgetData['next_time'].toString(), isNot(contains('Còn 0 viên')));

    // EN — Next dose out of stock
    await store.updateLanguage(AppLang.en);
    expect(
      widgetData['next_time'],
      'At 09:00 • Take after meal • 🛒 Out of stock — tap to buy a new box',
    );
    expect(widgetData['next_time'].toString(), isNot(contains('0 pills left')));

    // Case B: Today's 1/1 dose taken late at 10:12, leaving 0 pills (An's exact screenshot scenario)
    await store.updateLanguage(AppLang.vi);
    medZero.startPill = 1; // capacity = 1 pill
    store.logs['med_vien|$todayStr|09:00'] = DoseLog(
      status: 'late',
      at: DateTime(today.year, today.month, today.day, 10, 12).toIso8601String(),
    );
    expect(store.remainingPills(medZero), 0);

    await store.updateHomeWidget();
    final doneVi = widgetData['done_detail'] as String;
    expect(widgetData['all_done'], '1');
    expect(widgetData['done_out_med_ids'], 'med_vien');
    expect(widgetData['out_of_stock_med_id'], 'med_vien');
    expect(
      doneVi,
      contains('Đã uống trễ lúc 10:12 • 🛒 Hết thuốc — chạm để mua hộp mới'),
    );
    expect(doneVi, isNot(contains('Còn 0 viên')));
    expect(doneVi, isNot(contains('đủ 0 ngày')));
    expect(
      widgetData['pip_message'] as String,
      contains('🛒 Hết thuốc Viên rồi! Mua hộp mới ngay nhé!'),
    );

    // EN — All done with 0 pills remaining
    await store.updateLanguage(AppLang.en);
    final doneEn = widgetData['done_detail'] as String;
    expect(
      doneEn,
      contains('Taken late at 10:12 • 🛒 Out of stock — tap to buy a new box'),
    );
    expect(doneEn, isNot(contains('0 pills left')));
    expect(doneEn, isNot(contains('enough for 0 days')));
    expect(
      widgetData['pip_message'] as String,
      contains('🛒 Viên is out of stock! Buy a new box soon!'),
    );
  });

  test(
      'Medicines with 1-3 days supply keep pill count + buyPrompt, and untracked medicines stay unchanged',
      () async {
    SharedPreferences.setMockInitialValues({});
    final widgetData = <String, Object?>{};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('home_widget'),
        (call) async {
      if (call.method == 'saveWidgetData') {
        final args = call.arguments as Map;
        widgetData[args['id'] as String] = args['data'];
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
        const MethodChannel('home_widget'), null));

    final today = DateUtils.dateOnly(DateTime.now());
    final todayStr = todayKey(today);

    // 2 pills left (2 days supply) after taking today's dose
    final medLow = Medicine(
      id: 'med_low',
      name: 'Omega 3',
      dose: '1 viên',
      form: 'vien',
      color: 0xFF0F766E,
      times: const ['08:00'],
      weekdays: const [1, 2, 3, 4, 5, 6, 7],
      startDate: todayStr,
      mealNote: 'sau_an',
      note: '',
      totalPills: 3,
      startPill: 1,
    );
    final store = ThuocStore()
      ..loaded = true
      ..medicines = [medLow]
      ..logs = {
        'med_low|$todayStr|08:00': DoseLog(
          status: 'taken',
          at: DateTime(today.year, today.month, today.day, 8, 5)
              .toIso8601String(),
        ),
      };
    addTearDown(store.dispose);

    expect(store.remainingPills(medLow), 2);
    expect(store.daysSupply(medLow), 2);
    expect(store.isLowStock(medLow), isTrue);

    await store.updateHomeWidget();
    expect(widgetData['done_detail'] as String, contains('• Còn 2 viên (đủ 2 ngày)'));
    expect(
      widgetData['pip_message'] as String,
      contains('🛒 Sắp hết thuốc Omega 3, còn 2 viên — nhớ mua trước nhé!'),
    );

    await store.updateLanguage(AppLang.en);
    expect(
      widgetData['done_detail'] as String,
      contains('• 2 pills left (enough for 2 days)'),
    );
    expect(
      widgetData['pip_message'] as String,
      contains('🛒 Low on Omega 3: 2 pills left — remember to refill!'),
    );

    // Untracked medicine (totalPills == 0 => remaining == null)
    await store.updateLanguage(AppLang.vi);
    final medUntracked = Medicine(
      id: 'med_untracked',
      name: 'Men vi sinh',
      dose: '1 gói',
      form: 'khac',
      color: 0xFF0F766E,
      times: const ['09:00'],
      weekdays: const [1, 2, 3, 4, 5, 6, 7],
      startDate: todayStr,
      mealNote: 'truoc_an',
      note: '',
      totalPills: 0,
    );
    store
      ..medicines = [medUntracked]
      ..logs = {
        'med_untracked|$todayStr|09:00': DoseLog(
          status: 'taken',
          at: DateTime(today.year, today.month, today.day, 9, 0)
              .toIso8601String(),
        ),
      };
    expect(store.remainingPills(medUntracked), isNull);
    expect(store.isLowStock(medUntracked), isFalse);

    await store.updateHomeWidget();
    expect(widgetData['done_detail'] as String, isNot(contains('Còn ')));
    expect(widgetData['done_detail'] as String, isNot(contains('🛒')));
    expect(widgetData['out_of_stock_med_id'], '');
  });

  testWidgets(
      'App cabinet card shows "Hết thuốc" + "Mua hộp mới" (VI) and "Out of stock" + "Buy a new box" (EN) at 0 pills',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(_loadBeVietnamProFonts);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async => true,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('thuoc_vui/reminders'),
      (call) async {
        if (call.method == 'consumeOpenAddMedicine') return false;
        if (call.method == 'consumeOpenRefill') return null;
        return null;
      },
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(const MethodChannel('home_widget'), null);
      messenger.setMockMethodCallHandler(
          const MethodChannel('thuoc_vui/reminders'), null);
    });

    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final today = DateUtils.dateOnly(DateTime.now());
    final todayStr = todayKey(today);
    final medZero = Medicine(
      id: 'med_vien',
      name: 'Viên',
      dose: '1 viên',
      form: 'vien',
      color: 0xFF0F766E,
      times: const ['09:00'],
      weekdays: const [1, 2, 3, 4, 5, 6, 7],
      startDate: todayStr,
      mealNote: 'sau_an',
      note: '',
      totalPills: 10,
      startPill: 10, // capacity 1 pill
    );
    final medLow = Medicine(
      id: 'med_low',
      name: 'Vitamin D3',
      dose: '1 viên',
      form: 'vien',
      color: 0xFF0EA5E9,
      times: const ['12:00'],
      weekdays: const [1, 2, 3, 4, 5, 6, 7],
      startDate: todayStr,
      mealNote: 'sau_an',
      note: '',
      totalPills: 10,
      startPill: 9, // remaining = 2 pills (low stock, > 0)
    );
    final store = ThuocStore()
      ..loaded = true
      ..medicines = [medZero, medLow]
      ..logs = {
        'med_vien|$todayStr|09:00': DoseLog(
          status: 'late',
          at: DateTime(today.year, today.month, today.day, 10, 12)
              .toIso8601String(),
        ),
      };
    addTearDown(store.dispose);

    expect(store.remainingPills(medZero), 0);
    expect(store.isLowStock(medZero), isTrue);
    expect(store.remainingPills(medLow), 2);
    expect(store.isLowStock(medLow), isTrue);

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: ThuocVuiApp(store: store),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Cabinet tab (Tủ thuốc)
    await tester.tap(find.text('Tủ thuốc'));
    await tester.pumpAndSettle();

    // VI checks: 0-pill card shows "Hết thuốc" + "Mua hộp mới", low-stock card keeps "+ Nạp"
    expect(find.text('Hết thuốc'), findsOneWidget);
    expect(find.text('Mua hộp mới'), findsOneWidget);
    expect(
      find.text('🛒 Hết thuốc Viên rồi! Mua hộp mới ngay nhé!'),
      findsOneWidget,
    );
    expect(find.text('Còn 2/10 viên'), findsOneWidget);
    expect(find.text('+ Nạp'), findsOneWidget);
    expect(find.textContaining('Còn 0'), findsNothing);
    expect(find.textContaining('Đủ 0 ngày'), findsNothing);

    await tester.runAsync(() async {
      final boundary = boundaryKey.currentContext!.findRenderObject()
          as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final pngVi = File('test/goldens/out_of_stock_cabinet_vi.png');
      pngVi.parent.createSync(recursive: true);
      await pngVi.writeAsBytes(byteData!.buffer.asUint8List());
    });

    // Switch to EN and verify bilingual strings
    await store.updateLanguage(AppLang.en);
    await tester.pumpAndSettle();

    expect(find.text('Out of stock'), findsOneWidget);
    expect(find.text('Buy a new box'), findsOneWidget);
    expect(
      find.text('🛒 Viên is out of stock! Buy a new box soon!'),
      findsOneWidget,
    );
    expect(find.text('2/10 pills left'), findsOneWidget);
    expect(find.text('+ Refill'), findsOneWidget);
    expect(find.text('0/10 pills left'), findsNothing);
    expect(find.textContaining(RegExp(r'(^|\s)0 pills? left')), findsNothing);
    expect(find.textContaining('Enough for 0 days'), findsNothing);

    await tester.runAsync(() async {
      final boundary = boundaryKey.currentContext!.findRenderObject()
          as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final pngEn = File('test/goldens/out_of_stock_cabinet_en.png');
      pngEn.parent.createSync(recursive: true);
      await pngEn.writeAsBytes(byteData!.buffer.asUint8List());
    });

    // Tap "Buy a new box" -> reuses _handleRefill, replenishes 10 pills & opens purchase prompt
    await tester.tap(find.text('Buy a new box'));
    await tester.pumpAndSettle();

    expect(store.remainingPills(medZero), 10);
    expect(find.text('Record this purchase?'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();

    expect(find.text('10/10 pills left'), findsOneWidget);
  });

  testWidgets(
      'Tapping out-of-stock widget launches app directly into _handleRefill flow for that medicine',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    var pendingRefillMedId = 'med_vien';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('home_widget'),
      (call) async => true,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('thuoc_vui/reminders'),
      (call) async {
        if (call.method == 'consumeOpenAddMedicine') return false;
        if (call.method == 'consumeOpenRefill') {
          final id = pendingRefillMedId;
          pendingRefillMedId = '';
          return id.isEmpty ? null : id;
        }
        return null;
      },
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(const MethodChannel('home_widget'), null);
      messenger.setMockMethodCallHandler(
          const MethodChannel('thuoc_vui/reminders'), null);
    });

    final today = DateUtils.dateOnly(DateTime.now());
    final todayStr = todayKey(today);
    final medZero = Medicine(
      id: 'med_vien',
      name: 'Viên',
      dose: '1 viên',
      form: 'vien',
      color: 0xFF0F766E,
      times: const ['09:00'],
      weekdays: const [1, 2, 3, 4, 5, 6, 7],
      startDate: todayStr,
      mealNote: 'sau_an',
      note: '',
      totalPills: 10,
      startPill: 11, // remaining == 0
    );
    final store = ThuocStore()
      ..loaded = true
      ..medicines = [medZero];
    addTearDown(store.dispose);

    expect(store.remainingPills(medZero), 0);

    await tester.pumpWidget(ThuocVuiApp(store: store));
    await tester.pumpAndSettle();

    // App navigated to Cabinet tab and executed _handleRefill(medZero)
    expect(find.text('TỦ THUỐC THÔNG MINH'), findsOneWidget);
    expect(store.remainingPills(medZero), 10);
    expect(find.text('Ghi lần mua này không?'), findsOneWidget);

    // Tapping "Ghi lần mua" opens showPurchaseForm pre-selected for medZero
    await tester.tap(find.text('Ghi lần mua'));
    await tester.pumpAndSettle();
    expect(find.text('Đơn giá mỗi vỉ (đ)'), findsOneWidget);
  });
}
