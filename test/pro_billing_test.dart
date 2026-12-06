import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thuoc_vui/main.dart';
import 'package:thuoc_vui/models.dart';
import 'package:thuoc_vui/screens/pro_paywall_screen.dart';
import 'package:thuoc_vui/services/pro_code_service.dart';
import 'package:thuoc_vui/services/revenuecat_service.dart';
import 'package:thuoc_vui/store.dart';
import 'package:thuoc_vui/strings.dart';

class _FakeProCodeGateway implements ProCodeGateway {
  final Map<String, ProCodeRecord> records;
  final List<String> fetchedIds = [];
  int transactionCount = 0;

  _FakeProCodeGateway(this.records);

  @override
  Future<ProCodeRecord?> getCodeDocument(String normalizedCode) async {
    fetchedIds.add(normalizedCode);
    return records[normalizedCode];
  }

  @override
  Future<ProCodeTransactionOutcome> incrementUsedCountInTransaction(
    String normalizedCode,
  ) async {
    transactionCount++;
    final record = records[normalizedCode];
    if (record == null) return ProCodeTransactionOutcome.notFound;
    if (!record.active) return ProCodeTransactionOutcome.inactive;
    if (!record.hasRemainingUses) return ProCodeTransactionOutcome.exhausted;
    records[normalizedCode] = ProCodeRecord(
      code: record.code,
      active: record.active,
      usedCount: record.usedCount + 1,
      maxUses: record.maxUses,
    );
    return ProCodeTransactionOutcome.incremented;
  }
}

Medicine _sampleMedicine(String id, String name) => Medicine(
      id: id,
      name: name,
      dose: '1 viên',
      form: 'vien',
      color: 0xFF0F766E,
      times: const ['08:00'],
      weekdays: const [1, 2, 3, 4, 5, 6, 7],
      startDate: todayKey(DateTime.now()),
      mealNote: 'sau_an',
      note: '',
    );

void _mockPlatformChannels() {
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
      return null;
    },
  );
  addTearDown(() {
    messenger.setMockMethodCallHandler(const MethodChannel('home_widget'), null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('thuoc_vui/reminders'), null);
  });
}

void main() {
  tearDown(() {
    Lang.current = AppLang.vi;
  });

  test('RevenueCatService identifiers and placeholder guard match specification', () {
    expect(RevenueCatService.entitlementPro, 'pro');
    expect(RevenueCatService.defaultOfferingId, 'default');
    expect(RevenueCatService.productMonthlyId, 'thuocvui_pro_monthly');
    expect(RevenueCatService.productYearlyId, 'thuocvui_pro_yearly');
    expect(RevenueCatService.productLifetimeId, 'thuocvui_pro_lifetime');
    expect(RevenueCatService.isValidApiKey('REVENUECAT_API_KEY'), isFalse);
    expect(RevenueCatService.isValidApiKey(''), isFalse);
    expect(RevenueCatService.isValidApiKey('goog_live_sample_key'), isTrue);
    expect(ProCodeService.collectionName, 'thuocvui_pro_codes');
  });

  test('ProCodeService normalizes input, validates states, increments usedCount by 1, and never leaks code',
      () async {
    final gateway = _FakeProCodeGateway({
      'THUOCVUI-TEST-001': const ProCodeRecord(
        code: 'THUOCVUI-TEST-001',
        active: true,
        usedCount: 0,
        maxUses: 2,
      ),
      'INACTIVE-CODE': const ProCodeRecord(
        code: 'INACTIVE-CODE',
        active: false,
        usedCount: 0,
        maxUses: 5,
      ),
      'USED-UP': const ProCodeRecord(
        code: 'USED-UP',
        active: true,
        usedCount: 1,
        maxUses: 1,
      ),
    });
    final service = ProCodeService(gateway: gateway);

    final empty = await service.redeemCode('   ');
    expect(empty.success, isFalse);
    expect(empty.status, ProCodeRedeemStatus.emptyCode);

    final missing = await service.redeemCode('wrong-code');
    expect(missing.success, isFalse);
    expect(missing.status, ProCodeRedeemStatus.notFound);
    expect(gateway.fetchedIds.last, 'WRONG-CODE');

    final inactive = await service.redeemCode('inactive-code');
    expect(inactive.success, isFalse);
    expect(inactive.status, ProCodeRedeemStatus.inactive);

    final exhausted = await service.redeemCode('used-up');
    expect(exhausted.success, isFalse);
    expect(exhausted.status, ProCodeRedeemStatus.exhausted);

    final ok = await service.redeemCode('  thuocvui-test-001  ');
    expect(ok.success, isTrue);
    expect(ok.status, ProCodeRedeemStatus.success);
    expect(ok.message, 'Đã mở Pro bằng mã Pro');
    expect(ok.message.contains('THUOCVUI-TEST-001'), isFalse);
    expect(ok.messageEn.contains('THUOCVUI-TEST-001'), isFalse);
    expect(gateway.records['THUOCVUI-TEST-001']!.usedCount, 1);
    expect(gateway.transactionCount, 1);
  });

  test('ThuocStore enforces Free limit of 1 medicine and persists Pro code unlock',
      () async {
    SharedPreferences.setMockInitialValues({});
    _mockPlatformChannels();

    final gateway = _FakeProCodeGateway({
      'THUOCVUI-TEST-001': const ProCodeRecord(
        code: 'THUOCVUI-TEST-001',
        active: true,
        usedCount: 0,
        maxUses: 5,
      ),
    });
    final store = ThuocStore(proCodeService: ProCodeService(gateway: gateway))
      ..loaded = true;
    addTearDown(store.dispose);

    expect(ThuocStore.freeMedicineLimit, 1);
    expect(store.isPro, isFalse);
    expect(store.canAddMedicine, isTrue);

    // First medicine succeeds
    expect(await store.addMedicine(_sampleMedicine('m1', 'Viên')), isTrue);
    expect(store.medicines.length, 1);
    expect(store.canAddMedicine, isFalse);

    // Second medicine blocked while Free
    expect(await store.addMedicine(_sampleMedicine('m2', 'Vitamin C')), isFalse);
    expect(store.medicines.length, 1);

    // Redeem valid Pro code -> unlocks immediately
    final res = await store.redeemProCode('thuocvui-test-001');
    expect(res.success, isTrue);
    expect(store.isPro, isTrue);
    expect(store.isProUnlockedByCode, isTrue);
    expect(store.canAddMedicine, isTrue);

    // Second medicine now succeeds immediately without restart
    expect(await store.addMedicine(_sampleMedicine('m2', 'Vitamin C')), isTrue);
    expect(store.medicines.length, 2);

    // Reloading fresh store preserves Pro status from SharedPreferences
    final reloaded = ThuocStore();
    addTearDown(reloaded.dispose);
    await reloaded.reload();
    expect(reloaded.isPro, isTrue);
    expect(reloaded.isProUnlockedByCode, isTrue);
    expect(reloaded.medicines.length, 2);
  });

  testWidgets(
      'Free user tapping + with 1 medicine opens ProPaywallScreen without fake prices and redeems Pro code safely',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    _mockPlatformChannels();

    final gateway = _FakeProCodeGateway({
      'THUOCVUI-SECRET-99': const ProCodeRecord(
        code: 'THUOCVUI-SECRET-99',
        active: true,
        usedCount: 0,
        maxUses: 5,
      ),
    });
    final store = ThuocStore(proCodeService: ProCodeService(gateway: gateway))
      ..loaded = true
      ..medicines = [_sampleMedicine('m1', 'Viên')];
    addTearDown(store.dispose);

    await tester.pumpWidget(ThuocVuiApp(store: store));
    await tester.pumpAndSettle();

    // Tap center "+" button while Free with 1 medicine -> opens ProPaywallScreen
    await tester.tap(find.byTooltip('Thêm thuốc mới'));
    await tester.pumpAndSettle();

    expect(find.byType(ProPaywallScreen), findsOneWidget);
    // Must NOT show hardcoded reference prices
    expect(find.textContaining('29.000'), findsNothing);
    expect(find.textContaining('199.000'), findsNothing);
    expect(find.textContaining('299.000'), findsNothing);
    // Shows 7-day trial & lifetime one-time notes
    expect(find.textContaining('7 ngày'), findsWidgets);
    expect(find.textContaining('Trả 1 lần'), findsWidgets);

    // Scroll to Pro code input and test invalid code first
    final codeInput = find.byKey(const Key('pro_code_input'));
    await tester.scrollUntilVisible(
      codeInput,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(codeInput, 'INVALID-CODE');
    await tester.tap(find.byKey(const Key('pro_code_submit_btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('không tồn tại'), findsWidgets);
    expect(store.isPro, isFalse);

    // Enter valid Pro code -> unlocks Pro, shows generic message, NEVER shows raw code
    await tester.enterText(codeInput, 'thuocvui-secret-99');
    await tester.tap(find.byKey(const Key('pro_code_submit_btn')));
    await tester.pumpAndSettle();

    expect(store.isPro, isTrue);
    expect(find.text('Đã mở Pro bằng mã Pro'), findsWidgets);
    expect(find.textContaining('THUOCVUI-SECRET-99'), findsNothing);
    expect(find.textContaining('thuocvui-secret-99'), findsNothing);
  });

  testWidgets('Settings shows Thuốc Vui Pro status and opens ProPaywallScreen',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    _mockPlatformChannels();

    final store = ThuocStore()..loaded = true;
    addTearDown(store.dispose);

    await tester.pumpWidget(ThuocVuiApp(store: store));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Cài đặt'));
    await tester.pumpAndSettle();

    final proTile = find.byKey(const Key('settings_pro_tile'));
    await tester.scrollUntilVisible(
      proTile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(proTile);
    await tester.pumpAndSettle();
    expect(find.text('Thuốc Vui Pro'), findsOneWidget);
    expect(find.text('Miễn phí · Tối đa 1 thuốc'), findsOneWidget);
    expect(find.byKey(const Key('settings_restore_purchases_button')),
        findsOneWidget);

    await tester.tap(proTile);
    await tester.pumpAndSettle();
    expect(find.byType(ProPaywallScreen), findsOneWidget);

    // Switch language to English and verify bilingual strings via tr()
    await store.updateLanguage(AppLang.en);
    await tester.pumpAndSettle();
    expect(find.text('CHOOSE A PRO PLAN'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Restore purchases'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Restore purchases'), findsOneWidget);

    // Navigate back to Settings and verify English status
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Free · Up to 1 medicine'), findsOneWidget);
    expect(find.text('Restore purchases'), findsOneWidget);
  });
}
