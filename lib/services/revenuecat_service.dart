import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// Paywall pricing tiers — ordered Monthly -> Yearly -> Lifetime.
enum PaywallPlanId { monthly, yearly, lifetime }

/// Thin adapter around the static [Purchases] SDK methods so [RevenueCatService]
/// can be unit-tested thoroughly (retry, idempotent configure, restore-reconnect)
/// without hitting live RevenueCat or Google Play endpoints.
abstract class RevenueCatSdkAdapter {
  Future<void> setLogLevel(LogLevel level);
  Future<bool> isConfigured();
  Future<void> configure(PurchasesConfiguration configuration);
  void addCustomerInfoUpdateListener(CustomerInfoUpdateListener listener);
  Future<CustomerInfo> getCustomerInfo();
  Future<Offerings> getOfferings();
  Future<PurchaseResult> purchasePackage(Package package);
  Future<CustomerInfo> restorePurchases();
}

class _DefaultRevenueCatSdkAdapter implements RevenueCatSdkAdapter {
  const _DefaultRevenueCatSdkAdapter();

  @override
  Future<void> setLogLevel(LogLevel level) => Purchases.setLogLevel(level);

  @override
  Future<bool> isConfigured() => Purchases.isConfigured;

  @override
  Future<void> configure(PurchasesConfiguration configuration) =>
      Purchases.configure(configuration);

  @override
  void addCustomerInfoUpdateListener(CustomerInfoUpdateListener listener) =>
      Purchases.addCustomerInfoUpdateListener(listener);

  @override
  Future<CustomerInfo> getCustomerInfo() => Purchases.getCustomerInfo();

  @override
  Future<Offerings> getOfferings() => Purchases.getOfferings();

  @override
  Future<PurchaseResult> purchasePackage(Package package) =>
      Purchases.purchase(PurchaseParams.package(package));

  @override
  Future<CustomerInfo> restorePurchases() => Purchases.restorePurchases();
}

/// Connection state of the RevenueCat billing SDK.
enum BillingConnectionStatus {
  /// API key placeholder is still in use (`REVENUECAT_API_KEY`) or platform unsupported.
  notConfigured,

  /// SDK initialization / offerings fetch in progress.
  connecting,

  /// RevenueCat SDK initialized and synced with Google Play / RevenueCat servers.
  connected,

  /// RevenueCat SDK configured with an API key, but fetching offerings or customer info failed.
  error,
}

/// Outcome of a purchase or restore action.
enum BillingActionOutcome {
  success,
  notConfigured,
  productUnavailable,
  cancelled,
  noActivePurchases,
  failed,
}

/// Result returned to the UI after a purchase or restore attempt.
class BillingActionResult {
  final BillingActionOutcome outcome;
  final String? message;
  final bool isPro;

  const BillingActionResult({
    required this.outcome,
    this.message,
    this.isPro = false,
  });

  bool get succeeded => outcome == BillingActionOutcome.success;
}

/// Real RevenueCat billing service for Thuốc Vui built on `purchases_flutter`.
///
/// Before uploading to Google Play Internal Testing:
/// 1. Pass your Android Public SDK Key via `--dart-define=REVENUECAT_API_KEY=goog_...`.
/// 2. Create 3 products in Google Play Console and link them in RevenueCat:
///    - Monthly:  `thuocvui_pro_monthly`
///    - Yearly:   `thuocvui_pro_yearly` (with 7-day free trial for new subscribers)
///    - Lifetime: `thuocvui_pro_lifetime` (one-time purchase)
/// 3. Configure Entitlement `pro` and Default Offering (`default`) with
///    `$rc_monthly`, `$rc_annual`, and `$rc_lifetime` packages in RevenueCat Dashboard.
class RevenueCatService extends ChangeNotifier {
  /// Public Android RevenueCat API key placeholder.
  /// Provide a real key via `--dart-define=REVENUECAT_API_KEY=goog_...` when building release.
  static const String revenueCatApiKey = String.fromEnvironment(
    'REVENUECAT_API_KEY',
    defaultValue: 'REVENUECAT_API_KEY',
  );

  /// Entitlement identifier configured in RevenueCat Dashboard.
  static const String entitlementPro = 'pro';

  /// Default offering identifier in RevenueCat Dashboard.
  static const String defaultOfferingId = 'default';

  /// Play Console / RevenueCat product identifiers matching the 3 paywall plans.
  static const String productMonthlyId = 'thuocvui_pro_monthly';
  static const String productYearlyId = 'thuocvui_pro_yearly';
  static const String productLifetimeId = 'thuocvui_pro_lifetime';

  /// Maximum initialization attempts on retryable network/timeout errors.
  static const int defaultMaxInitAttempts = 3;

  /// Delay between consecutive initialization retry attempts.
  static const Duration defaultRetryDelay = Duration(seconds: 2);

  final String apiKey;
  final RevenueCatSdkAdapter _sdk;
  final bool? _isSupportedPlatformOverride;
  final int _maxInitAttempts;
  final Duration _retryDelay;
  final Future<void> Function(Duration) _delayFn;

  BillingConnectionStatus _status = BillingConnectionStatus.notConfigured;
  bool _isConfigured = false;
  bool _listenerRegistered = false;
  bool _isBusy = false;
  bool _isPro = false;
  String? _lastError;
  Offerings? _offerings;
  CustomerInfo? _customerInfo;
  Future<void>? _inFlightInit;
  final Map<PaywallPlanId, Package> _packages = {};

  RevenueCatService({
    String? apiKey,
    RevenueCatSdkAdapter? sdk,
    bool? isSupportedPlatformOverride,
    int maxInitAttempts = defaultMaxInitAttempts,
    Duration retryDelay = defaultRetryDelay,
    Future<void> Function(Duration)? delayFn,
  })  : apiKey = apiKey ?? revenueCatApiKey,
        _sdk = sdk ?? const _DefaultRevenueCatSdkAdapter(),
        _isSupportedPlatformOverride = isSupportedPlatformOverride,
        _maxInitAttempts = maxInitAttempts < 1 ? 1 : maxInitAttempts,
        _retryDelay = retryDelay,
        _delayFn = delayFn ?? Future<void>.delayed;

  BillingConnectionStatus get status => _status;
  bool get isConfigured => _isConfigured;
  bool get isBusy => _isBusy;
  bool get isPro => _isPro;
  String? get lastError => _lastError;
  Offerings? get offerings => _offerings;
  CustomerInfo? get customerInfo => _customerInfo;
  Map<PaywallPlanId, Package> get packages => Map.unmodifiable(_packages);

  bool get hasValidApiKey => isValidApiKey(apiKey);

  bool get _isSupportedPlatform =>
      _isSupportedPlatformOverride ??
      (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  static String? _nonEmptyString(Object? value) {
    if (value == null) return null;
    final trimmed = value.toString().trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Extracts a concise, human-readable diagnostic message from RevenueCat /
  /// network exceptions (including `readable_error_code` and `underlyingErrorMessage`
  /// from [PlatformException.details]).
  static String formatError(Object error) {
    if (error is PlatformException) {
      final details = error.details;
      String? readableCode;
      String? underlying;
      String? detailMessage;
      if (details is Map) {
        readableCode = _nonEmptyString(details['readable_error_code']) ??
            _nonEmptyString(details['readableErrorCode']);
        underlying = _nonEmptyString(details['underlyingErrorMessage']) ??
            _nonEmptyString(details['underlying_error_message']);
        detailMessage = _nonEmptyString(details['message']);
      }
      final fallbackCode = PurchasesErrorHelper.getErrorCode(error).name;
      final codeTag = readableCode ??
          (error.code.trim().isNotEmpty
              ? '$fallbackCode (${error.code})'
              : fallbackCode);
      final primaryMsg = _nonEmptyString(error.message) ?? detailMessage;

      final parts = <String>[];
      if (primaryMsg != null) {
        parts.add(primaryMsg);
      }
      if (underlying != null &&
          (primaryMsg == null || !primaryMsg.contains(underlying))) {
        parts.add(underlying);
      }
      if (parts.isEmpty) {
        return '[$codeTag]';
      }
      return '[$codeTag] ${parts.join(' — ')}';
    }
    if (error is TimeoutException) {
      final msg = _nonEmptyString(error.message);
      return msg != null ? 'Timeout: $msg' : 'Timeout: Connection timed out';
    }
    if (error is SocketException) {
      final msg = _nonEmptyString(error.message);
      final osMsg = _nonEmptyString(error.osError?.message);
      if (msg != null && osMsg != null && !msg.contains(osMsg)) {
        return 'Network: $msg ($osMsg)';
      }
      return 'Network: ${msg ?? osMsg ?? error.toString()}';
    }
    return error.toString().trim();
  }

  /// Collapses whitespace and truncates [raw] to [maxChars] for compact UI display.
  static String? formatErrorForDisplay(String? raw, {int maxChars = 160}) {
    if (raw == null) return null;
    final collapsed = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.isEmpty) return null;
    if (collapsed.length <= maxChars) return collapsed;
    return '${collapsed.substring(0, maxChars - 1).trimRight()}…';
  }

  /// Returns whether [error] represents a transient network, timeout, or store
  /// connectivity issue that is safe to retry.
  static bool isRetryableError(Object error) {
    if (error is TimeoutException ||
        error is SocketException ||
        error is HandshakeException ||
        error is HttpException) {
      return true;
    }
    if (error is PlatformException) {
      final code = PurchasesErrorHelper.getErrorCode(error);
      switch (code) {
        case PurchasesErrorCode.networkError:
        case PurchasesErrorCode.offlineConnectionError:
        case PurchasesErrorCode.storeProblemError:
        case PurchasesErrorCode.productRequestTimeout:
        case PurchasesErrorCode.unknownBackendError:
        case PurchasesErrorCode.unexpectedBackendResponseError:
        case PurchasesErrorCode.operationAlreadyInProgressError:
        case PurchasesErrorCode.apiEndpointBlocked:
        case PurchasesErrorCode.customerInfoError:
        case PurchasesErrorCode.systemInfoError:
          return true;
        case PurchasesErrorCode.invalidCredentialsError:
        case PurchasesErrorCode.configurationError:
        case PurchasesErrorCode.purchaseCancelledError:
        case PurchasesErrorCode.invalidAppUserIdError:
        case PurchasesErrorCode.unsupportedError:
        case PurchasesErrorCode.insufficientPermissionsError:
          return false;
        default:
          break;
      }
    }
    final text = formatError(error).toLowerCase();
    return text.contains('timeout') ||
        text.contains('timed out') ||
        text.contains('socket') ||
        text.contains('network') ||
        text.contains('connection') ||
        text.contains('offline') ||
        text.contains('unavailable') ||
        text.contains('host lookup') ||
        text.contains('dns') ||
        text.contains('502') ||
        text.contains('503') ||
        text.contains('504') ||
        text.contains('handshake') ||
        text.contains('service_disconnected');
  }

  static bool isValidApiKey(String key) {
    final trimmed = key.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed == 'REVENUECAT_API_KEY') return false;
    if (trimmed.startsWith('YOUR_') || trimmed.contains('PLACEHOLDER')) {
      return false;
    }
    return true;
  }

  /// Checks whether [info] grants an active `pro` entitlement.
  static bool hasActiveProEntitlement(CustomerInfo info) {
    final active = info.entitlements.active[entitlementPro];
    if (active != null && active.isActive) return true;
    return info.entitlements.all[entitlementPro]?.isActive ?? false;
  }

  /// Expected store product identifier for a [PaywallPlanId].
  static String productIdForPlan(PaywallPlanId planId) {
    switch (planId) {
      case PaywallPlanId.monthly:
        return productMonthlyId;
      case PaywallPlanId.yearly:
        return productYearlyId;
      case PaywallPlanId.lifetime:
        return productLifetimeId;
    }
  }

  /// Returns the resolved RevenueCat [Package] for [planId], if offerings are loaded.
  Package? packageForPlan(PaywallPlanId planId) => _packages[planId];

  /// Returns the live localized store price string from Google Play / RevenueCat,
  /// or `null` when offerings have not been fetched yet (UI must show loading/error,
  /// never a hardcoded fake price).
  String? livePriceLabelForPlan(PaywallPlanId planId) =>
      _packages[planId]?.storeProduct.priceString;

  Future<bool> _safeIsConfigured() async {
    try {
      return await _sdk.isConfigured();
    } catch (_) {
      return _isConfigured;
    }
  }

  /// Initializes RevenueCat SDK, listens for entitlement updates, and loads offerings.
  Future<void> init() async {
    final existing = _inFlightInit;
    if (existing != null) {
      return existing;
    }
    final future = _performInit();
    _inFlightInit = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightInit, future)) {
        _inFlightInit = null;
      }
    }
  }

  Future<void> _performInit() async {
    if (!hasValidApiKey) {
      _isConfigured = false;
      _isPro = false;
      _packages.clear();
      _status = BillingConnectionStatus.notConfigured;
      _lastError = null;
      notifyListeners();
      return;
    }

    if (!_isSupportedPlatform) {
      _isConfigured = false;
      _status = BillingConnectionStatus.notConfigured;
      notifyListeners();
      return;
    }

    _status = BillingConnectionStatus.connecting;
    _lastError = null;
    notifyListeners();

    for (var attempt = 1; attempt <= _maxInitAttempts; attempt++) {
      if (attempt > 1) {
        _status = BillingConnectionStatus.connecting;
        notifyListeners();
      }
      try {
        final alreadyConfigured = _isConfigured || await _safeIsConfigured();
        if (!alreadyConfigured) {
          await _sdk.setLogLevel(kDebugMode ? LogLevel.debug : LogLevel.info);
          final config = PurchasesConfiguration(apiKey);
          await _sdk.configure(config);
        }
        _isConfigured = true;

        if (!_listenerRegistered) {
          _sdk.addCustomerInfoUpdateListener(_applyCustomerInfo);
          _listenerRegistered = true;
        }

        await Future.wait([
          refreshCustomerInfo(),
          refreshOfferings(),
        ]);

        _lastError = null;
        _status = BillingConnectionStatus.connected;
        notifyListeners();
        return;
      } catch (e) {
        _lastError = formatError(e);
        _status = BillingConnectionStatus.error;
        notifyListeners();

        final canRetry = attempt < _maxInitAttempts && isRetryableError(e);
        if (!canRetry) {
          return;
        }
        await _delayFn(_retryDelay);
      }
    }
  }

  /// Refreshes active entitlements from RevenueCat (`pro` entitlement).
  Future<void> refreshCustomerInfo() async {
    if (!_isConfigured) return;
    final info = await _sdk.getCustomerInfo();
    _applyCustomerInfo(info);
  }

  /// Fetches offerings from RevenueCat and maps Monthly, Yearly, and Lifetime packages.
  Future<void> refreshOfferings() async {
    if (!_isConfigured) return;
    final fetched = await _sdk.getOfferings();
    _offerings = fetched;
    _packages.clear();

    final offering = fetched.current ?? fetched.all[defaultOfferingId];
    if (offering != null) {
      final monthly = offering.monthly ??
          _findPackage(offering, PackageType.monthly, productMonthlyId);
      final yearly = offering.annual ??
          _findPackage(offering, PackageType.annual, productYearlyId);
      final lifetime = offering.lifetime ??
          _findPackage(offering, PackageType.lifetime, productLifetimeId);

      if (monthly != null) _packages[PaywallPlanId.monthly] = monthly;
      if (yearly != null) _packages[PaywallPlanId.yearly] = yearly;
      if (lifetime != null) _packages[PaywallPlanId.lifetime] = lifetime;
    }
    notifyListeners();
  }

  Package? _findPackage(
    Offering offering,
    PackageType type,
    String expectedProductId,
  ) {
    for (final pkg in offering.availablePackages) {
      if (pkg.packageType == type ||
          pkg.storeProduct.identifier == expectedProductId ||
          pkg.storeProduct.identifier.startsWith('$expectedProductId:')) {
        return pkg;
      }
    }
    return null;
  }

  void _applyCustomerInfo(CustomerInfo info) {
    _customerInfo = info;
    _isPro = hasActiveProEntitlement(info);
    notifyListeners();
  }

  /// Starts a real Google Play / RevenueCat package purchase for [planId].
  /// Automatically attempts to reconnect via [init] first if currently disconnected/error.
  Future<BillingActionResult> purchasePackage(PaywallPlanId planId) async {
    if (!hasValidApiKey || !_isSupportedPlatform) {
      return const BillingActionResult(
        outcome: BillingActionOutcome.notConfigured,
        isPro: false,
      );
    }

    _isBusy = true;
    notifyListeners();
    try {
      if (!_isConfigured || _status != BillingConnectionStatus.connected) {
        await init();
      }
      if (!_isConfigured || _status != BillingConnectionStatus.connected) {
        return BillingActionResult(
          outcome: BillingActionOutcome.failed,
          message: _lastError ?? 'Store connection failed.',
          isPro: _isPro,
        );
      }

      var pkg = _packages[planId];
      if (pkg == null) {
        await refreshOfferings();
        pkg = _packages[planId];
      }
      if (pkg == null) {
        return BillingActionResult(
          outcome: BillingActionOutcome.productUnavailable,
          message: 'Package not found for ${productIdForPlan(planId)}',
          isPro: _isPro,
        );
      }

      final result = await _sdk.purchasePackage(pkg);
      _applyCustomerInfo(result.customerInfo);
      if (_isPro) {
        return const BillingActionResult(
          outcome: BillingActionOutcome.success,
          isPro: true,
        );
      }
      return BillingActionResult(
        outcome: BillingActionOutcome.failed,
        message: 'Entitlement "$entitlementPro" is not active after purchase.',
        isPro: _isPro,
      );
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        return BillingActionResult(
          outcome: BillingActionOutcome.cancelled,
          isPro: _isPro,
        );
      }
      final formatted = formatError(e);
      _lastError = formatted;
      return BillingActionResult(
        outcome: BillingActionOutcome.failed,
        message: formatted,
        isPro: _isPro,
      );
    } catch (e) {
      final formatted = formatError(e);
      _lastError = formatted;
      return BillingActionResult(
        outcome: BillingActionOutcome.failed,
        message: formatted,
        isPro: _isPro,
      );
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Re-runs the full RevenueCat connection sequence ([init]: safe configure +
  /// offerings + customer info) first, then restores Google Play / App Store
  /// purchases via `Purchases.restorePurchases()`.
  Future<BillingActionResult> restorePurchases() async {
    if (!hasValidApiKey || !_isSupportedPlatform) {
      return const BillingActionResult(
        outcome: BillingActionOutcome.notConfigured,
        isPro: false,
      );
    }

    _isBusy = true;
    notifyListeners();
    try {
      await init();
      if (!_isConfigured || _status != BillingConnectionStatus.connected) {
        return BillingActionResult(
          outcome: BillingActionOutcome.failed,
          message: _lastError ?? 'Store connection failed.',
          isPro: _isPro,
        );
      }

      final info = await _sdk.restorePurchases();
      _applyCustomerInfo(info);
      _lastError = null;
      _status = BillingConnectionStatus.connected;
      notifyListeners();
      if (_isPro) {
        return const BillingActionResult(
          outcome: BillingActionOutcome.success,
          isPro: true,
        );
      }
      return const BillingActionResult(
        outcome: BillingActionOutcome.noActivePurchases,
        isPro: false,
      );
    } on PlatformException catch (e) {
      final formatted = formatError(e);
      _lastError = formatted;
      return BillingActionResult(
        outcome: BillingActionOutcome.failed,
        message: formatted,
        isPro: _isPro,
      );
    } catch (e) {
      final formatted = formatError(e);
      _lastError = formatted;
      return BillingActionResult(
        outcome: BillingActionOutcome.failed,
        message: formatted,
        isPro: _isPro,
      );
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }
}
