import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thuoc_vui/home_style.dart';
import 'package:thuoc_vui/models.dart';
import 'package:thuoc_vui/purchases.dart';
import 'package:thuoc_vui/store.dart';
import 'package:thuoc_vui/strings.dart';

Medicine _makeMedicine(String id, String name) => Medicine(
      id: id,
      name: name,
      dose: '1 viên',
      form: 'vien',
      color: 0xFF0F766E,
      times: const ['09:00'],
      weekdays: const [1, 2, 3, 4, 5, 6, 7],
      startDate: '2025-12-31',
      mealNote: 'sau_an',
      note: '',
      pillsPerDose: 1,
    );

void _mockHomeWidget() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('home_widget'),
    (call) async => true,
  );
  addTearDown(() => messenger.setMockMethodCallHandler(
        const MethodChannel('home_widget'),
        null,
      ));
}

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

  test('PurchaseRecord.fromJson reads legacy JSON without medicineName as null', () {
    final legacy = PurchaseRecord.fromJson({
      'id': 'p1',
      'medicineId': 'old_id',
      'date': '2025-12-31',
      'boxes': 33,
      'pricePerBox': 210000,
      'pillsPerBox': 10,
    });
    expect(legacy.medicineName, isNull);
    expect(legacy.total, 6930000);
    expect(legacy.toJson().containsKey('medicineName'), isFalse);

    final withSnapshot = legacy.copyWith(medicineName: 'Viên');
    expect(withSnapshot.toJson()['medicineName'], 'Viên');
    expect(PurchaseRecord.fromJson(withSnapshot.toJson()).medicineName, 'Viên');
  });

  testWidgets(
      '(a) recording a purchase then deleting the medicine keeps medicine name on Purchase screen',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    _mockHomeWidget();
    final med = _makeMedicine('med_1', 'Viên');
    final store = ThuocStore()
      ..loaded = true
      ..medicines = [med];
    addTearDown(store.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: HomePalette.light.themeWithCustomColor(HomePalette.defaultCustomColor),
        home: PurchaseHistoryScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    // Ghi lần mua qua form
    await tester.tap(find.byTooltip('Ghi lần mua'));
    await tester.pumpAndSettle();

    final priceField = find.widgetWithText(TextFormField, 'Đơn giá mỗi vỉ (đ)');
    await tester.enterText(priceField, '210000');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();

    expect(store.purchases.length, 1);
    expect(store.purchases.first.medicineName, 'Viên');

    // Xóa thuốc khỏi tủ
    await tester.runAsync(() => store.deleteMedicine('med_1'));
    await tester.pumpAndSettle();

    expect(store.medicines, isEmpty);
    expect(store.purchases.length, 1);
    expect(find.text('Viên'), findsOneWidget);
    expect(find.text('Thuốc đã xóa'), findsNothing);
  });

  testWidgets(
      '(b) legacy orphaned purchases without snapshot recover sole medicine name on load and persist snapshot',
      (tester) async {
    _mockHomeWidget();
    final soleMed = _makeMedicine('med_current', 'Viên');
    final initialPayload = {
      'medicines': [soleMed.toJson()],
      'purchases': [
        {
          'id': 'p_old_1',
          'medicineId': 'med_deleted_before',
          'date': '2025-12-31',
          'boxes': 33,
          'pricePerBox': 210000,
          'pillsPerBox': 10,
        },
        {
          'id': 'p_old_2',
          'medicineId': 'med_deleted_before',
          'date': '2026-11-26',
          'boxes': 1,
          'pricePerBox': 210000,
          'pillsPerBox': 10,
        },
      ],
      'logs': <String, dynamic>{},
      'settings': AppSettings().toJson(),
    };
    SharedPreferences.setMockInitialValues({
      'thuoc_vui_v1': jsonEncode(initialPayload),
    });

    final store = ThuocStore();
    await tester.runAsync(store.reload);
    addTearDown(store.dispose);

    // Migration gán snapshot và lưu lại vào SharedPreferences
    expect(store.purchases.length, 2);
    expect(store.purchases[0].medicineName, 'Viên');
    expect(store.purchases[1].medicineName, 'Viên');
    expect(store.totalPurchasedBoxes, 34);
    expect(store.totalPurchaseCost, 7140000);

    final rawSaved = await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('thuoc_vui_v1');
    });
    final saved = jsonDecode(rawSaved!) as Map<String, dynamic>;
    final savedPurchases = saved['purchases'] as List<dynamic>;
    expect((savedPurchases[0] as Map<String, dynamic>)['medicineName'], 'Viên');
    expect((savedPurchases[1] as Map<String, dynamic>)['medicineName'], 'Viên');

    // Thêm thuốc thứ 2 hoặc xóa thuốc duy nhất: snapshot đã lưu vẫn giữ nguyên tên
    await tester.runAsync(() => store.addMedicine(_makeMedicine('med_second', 'Thuốc B')));
    await tester.runAsync(() => store.deleteMedicine('med_current'));
    await tester.pumpWidget(
      MaterialApp(
        theme: HomePalette.light.themeWithCustomColor(HomePalette.defaultCustomColor),
        home: PurchaseHistoryScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Viên'), findsNWidgets(2));
    expect(find.text('Thuốc đã xóa'), findsNothing);
  });

  testWidgets(
      '(c) legacy orphaned purchase with >= 2 medicines in cabinet still shows "Thuốc đã xóa"',
      (tester) async {
    _mockHomeWidget();
    final initialPayload = {
      'medicines': [
        _makeMedicine('med_a', 'Thuốc A').toJson(),
        _makeMedicine('med_b', 'Thuốc B').toJson(),
      ],
      'purchases': [
        {
          'id': 'p_orphan',
          'medicineId': 'med_gone',
          'date': '2025-12-31',
          'boxes': 2,
          'pricePerBox': 150000,
          'pillsPerBox': 10,
        },
      ],
      'logs': <String, dynamic>{},
      'settings': AppSettings().toJson(),
    };
    SharedPreferences.setMockInitialValues({
      'thuoc_vui_v1': jsonEncode(initialPayload),
    });

    final store = ThuocStore();
    await tester.runAsync(store.reload);
    addTearDown(store.dispose);

    // Không đoán mò: snapshot vẫn null
    expect(store.purchases.single.medicineName, isNull);

    await tester.pumpWidget(
      MaterialApp(
        theme: HomePalette.light.themeWithCustomColor(HomePalette.defaultCustomColor),
        home: PurchaseHistoryScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Thuốc đã xóa'), findsOneWidget);
    expect(find.text('Thuốc A'), findsNothing);
    expect(find.text('Thuốc B'), findsNothing);
  });

  testWidgets('Render Purchase screen PNG with real data (2 purchases of Viên)',
      (tester) async {
    _mockHomeWidget();
    await tester.runAsync(_loadBeVietnamProFonts);

    final soleMed = _makeMedicine('med_current', 'Viên');
    final initialPayload = {
      'medicines': [soleMed.toJson()],
      'purchases': [
        {
          'id': 'p_1',
          'medicineId': 'med_deleted_old',
          'date': '2025-12-31',
          'boxes': 33,
          'pricePerBox': 210000,
          'pillsPerBox': 10,
        },
        {
          'id': 'p_2',
          'medicineId': 'med_deleted_old',
          'date': '2026-11-26',
          'boxes': 1,
          'pricePerBox': 210000,
          'pillsPerBox': 10,
        },
      ],
      'logs': <String, dynamic>{},
      'settings': AppSettings().toJson(),
    };
    SharedPreferences.setMockInitialValues({
      'thuoc_vui_v1': jsonEncode(initialPayload),
    });

    final store = ThuocStore();
    await tester.runAsync(store.reload);
    addTearDown(store.dispose);

    await tester.binding.setSurfaceSize(const Size(412, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: HomePalette.light.themeWithCustomColor(HomePalette.defaultCustomColor),
          home: PurchaseHistoryScreen(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Kiểm tra dữ liệu hiển thị trên màn hình
    expect(find.text('Viên'), findsNWidgets(2));
    expect(find.text('Thuốc đã xóa'), findsNothing);
    expect(find.text('31/12/2025'), findsNWidgets(2)); // Mua đầu tiên + dòng 33 vỉ
    expect(find.text('26/11/2026'), findsOneWidget);
    expect(find.text('34'), findsOneWidget);
    expect(find.text('7.140.000\u00A0đ'), findsOneWidget);
    expect(find.text('33 vỉ × 210.000\u00A0đ'), findsOneWidget);
    expect(find.text('1 vỉ × 210.000\u00A0đ'), findsOneWidget);
    expect(find.text('6.930.000\u00A0đ'), findsNWidgets(3)); // Tháng 12/2025, Năm 2025, dòng mua

    await tester.runAsync(() async {
      final boundary = boundaryKey.currentContext!.findRenderObject()
          as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final pngFile = File('test/goldens/purchase_history_verify.png');
      pngFile.parent.createSync(recursive: true);
      await pngFile.writeAsBytes(byteData!.buffer.asUint8List());
    });

    expect(File('test/goldens/purchase_history_verify.png').existsSync(), isTrue);
  });

  testWidgets(
      '(d) new purchase dialog pre-fills latest positive price for same medicine (skipping 0)',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    _mockHomeWidget();
    final med = _makeMedicine('med_1', 'Viên');
    final store = ThuocStore()
      ..loaded = true
      ..medicines = [med]
      ..purchases = const [
        PurchaseRecord(
          id: 'p1',
          medicineId: 'med_1',
          medicineName: 'Viên',
          date: '2025-12-31',
          boxes: 1,
          pricePerBox: 180000,
        ),
        PurchaseRecord(
          id: 'p2',
          medicineId: 'med_1',
          medicineName: 'Viên',
          date: '2026-11-26',
          boxes: 1,
          pricePerBox: 210000,
        ),
        PurchaseRecord(
          id: 'p3',
          medicineId: 'med_1',
          medicineName: 'Viên',
          date: '2026-12-01',
          boxes: 1,
          pricePerBox: 0,
        ),
      ];
    addTearDown(store.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: HomePalette.light.themeWithCustomColor(HomePalette.defaultCustomColor),
        home: PurchaseHistoryScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ghi lần mua'));
    await tester.pumpAndSettle();

    final priceField = find.widgetWithText(TextFormField, 'Đơn giá mỗi vỉ (đ)');
    expect(tester.widget<TextFormField>(priceField).controller?.text, '210.000');
  });

  testWidgets(
      '(e) new purchase dialog falls back to latest positive price when past purchases have different medicineId',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    _mockHomeWidget();
    final recreatedMed = _makeMedicine('med_new', 'Viên');
    final store = ThuocStore()
      ..loaded = true
      ..medicines = [recreatedMed]
      ..purchases = const [
        PurchaseRecord(
          id: 'p1',
          medicineId: 'med_deleted_old',
          medicineName: 'Viên',
          date: '2025-12-31',
          boxes: 33,
          pricePerBox: 190000,
        ),
        PurchaseRecord(
          id: 'p2',
          medicineId: 'med_deleted_old',
          medicineName: 'Viên',
          date: '2026-11-26',
          boxes: 1,
          pricePerBox: 210000,
        ),
      ];
    addTearDown(store.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: HomePalette.light.themeWithCustomColor(HomePalette.defaultCustomColor),
        home: PurchaseHistoryScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ghi lần mua'));
    await tester.pumpAndSettle();

    final priceField = find.widgetWithText(TextFormField, 'Đơn giá mỗi vỉ (đ)');
    expect(tester.widget<TextFormField>(priceField).controller?.text, '210.000');
  });

  testWidgets(
      '(f) switching dropdown to a medicine without history keeps current 210.000 price',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    _mockHomeWidget();
    final medA = _makeMedicine('med_a', 'Viên');
    final medB = _makeMedicine('med_b', 'Thuốc mới');
    final store = ThuocStore()
      ..loaded = true
      ..medicines = [medA, medB]
      ..purchases = const [
        PurchaseRecord(
          id: 'p1',
          medicineId: 'med_a',
          medicineName: 'Viên',
          date: '2026-11-26',
          boxes: 1,
          pricePerBox: 210000,
        ),
      ];
    addTearDown(store.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: HomePalette.light.themeWithCustomColor(HomePalette.defaultCustomColor),
        home: PurchaseHistoryScreen(store: store),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ghi lần mua'));
    await tester.pumpAndSettle();

    final priceField = find.widgetWithText(TextFormField, 'Đơn giá mỗi vỉ (đ)');
    expect(tester.widget<TextFormField>(priceField).controller?.text, '210.000');

    // Switch dropdown to med_b (no purchase history)
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thuốc mới').last);
    await tester.pumpAndSettle();

    expect(tester.widget<TextFormField>(priceField).controller?.text, '210.000');
  });
}
