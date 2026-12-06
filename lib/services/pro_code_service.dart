import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

/// Structured document model for `thuocvui_pro_codes/<CODE>` on Firestore.
class ProCodeRecord {
  const ProCodeRecord({
    required this.code,
    required this.active,
    required this.usedCount,
    required this.maxUses,
  });

  final String code;
  final bool active;
  final int usedCount;
  final int maxUses;

  bool get hasRemainingUses => usedCount < maxUses;

  factory ProCodeRecord.fromMap(String code, Map<String, dynamic> data) {
    return ProCodeRecord(
      code: code,
      active: data['active'] == true,
      usedCount: (data['usedCount'] as num?)?.toInt() ?? 0,
      maxUses: (data['maxUses'] as num?)?.toInt() ?? 0,
    );
  }

  /// Parses a Firestore REST API v1 document JSON payload into [ProCodeRecord].
  factory ProCodeRecord.fromRestDocument(
    String code,
    Map<String, dynamic> document,
  ) {
    final rawFields = document['fields'];
    final fields = rawFields is Map ? rawFields : const <String, dynamic>{};
    return ProCodeRecord(
      code: code,
      active: _parseRestBool(fields['active']),
      usedCount: _parseRestInt(fields['usedCount']),
      maxUses: _parseRestInt(fields['maxUses']),
    );
  }

  static bool _parseRestBool(Object? field) {
    if (field is! Map) return false;
    return field['booleanValue'] == true;
  }

  static int _parseRestInt(Object? field) {
    if (field is! Map) return 0;
    final intVal = field['integerValue'];
    if (intVal is int) return intVal;
    if (intVal is num) return intVal.toInt();
    if (intVal is String) return int.tryParse(intVal) ?? 0;
    final doubleVal = field['doubleValue'];
    if (doubleVal is num) return doubleVal.toInt();
    if (doubleVal is String) return double.tryParse(doubleVal)?.toInt() ?? 0;
    return 0;
  }
}

/// Outcome of the atomic transaction step on `thuocvui_pro_codes/<CODE>`.
enum ProCodeTransactionOutcome {
  incremented,
  notFound,
  inactive,
  exhausted,
}

/// High-level redemption status returned to UI / callers.
enum ProCodeRedeemStatus {
  success,
  emptyCode,
  notFound,
  inactive,
  exhausted,
  networkError,
  firestoreError,
}

/// Result returned by [ProCodeService.redeemCode].
class ProCodeRedeemResult {
  const ProCodeRedeemResult({
    required this.success,
    required this.status,
    required this.message,
    required this.messageEn,
    this.unlockedAt,
  });

  final bool success;
  final ProCodeRedeemStatus status;

  /// Clear Vietnamese status message (never echoes the raw Pro code).
  final String message;

  /// Clear English status message (never echoes the raw Pro code).
  final String messageEn;

  final DateTime? unlockedAt;

  /// Returns the localized status message for [locale] (`'vi'` or `'en'`).
  String localizedMessage(String locale) =>
      locale == 'en' ? messageEn : message;
}

/// Network-specific error that gateways/tests can throw to signal offline or
/// connectivity failures without requiring a live Firestore socket.
class ProCodeNetworkException implements Exception {
  const ProCodeNetworkException([this.message = 'Không có kết nối mạng']);

  final String message;

  @override
  String toString() => 'ProCodeNetworkException: $message';
}

/// Gateway abstraction over Firestore document lookup and atomic transaction so
/// [ProCodeService] can be unit-tested cleanly without touching real Firestore.
abstract class ProCodeGateway {
  /// Fetches a single document `thuocvui_pro_codes/<normalizedCode>` by exact ID.
  /// Must NEVER list or query the collection.
  Future<ProCodeRecord?> getCodeDocument(String normalizedCode);

  /// Runs a transaction that re-reads `thuocvui_pro_codes/<normalizedCode>`,
  /// verifies `active == true` and `usedCount < maxUses`, and increments
  /// `usedCount` by exactly 1 while leaving all other fields untouched.
  Future<ProCodeTransactionOutcome> incrementUsedCountInTransaction(
    String normalizedCode,
  );
}

/// Real Cloud Firestore gateway for collection `thuocvui_pro_codes`.
///
/// Uses the Cloud Firestore SDK (gRPC) as the primary path and automatically
/// falls back to Firestore REST over HTTPS when the SDK throws a network or
/// timeout error (`unavailable`, `deadline-exceeded`, `network-request-failed`,
/// [SocketException], or [TimeoutException]).
class FirestoreProCodeGateway implements ProCodeGateway {
  FirestoreProCodeGateway({
    FirebaseFirestore? firestore,
    http.Client? httpClient,
    FirebaseOptions Function()? firebaseOptionsProvider,
    Duration sdkTimeout = const Duration(seconds: 10),
    Duration restTimeout = const Duration(seconds: 15),
  })  : _firestoreOverride = firestore,
        _httpClientOverride = httpClient,
        _firebaseOptionsProvider = firebaseOptionsProvider,
        _sdkTimeout = sdkTimeout,
        _restTimeout = restTimeout;

  static const String _restBaseUrl = 'https://firestore.googleapis.com/v1';

  final FirebaseFirestore? _firestoreOverride;
  final http.Client? _httpClientOverride;
  final FirebaseOptions Function()? _firebaseOptionsProvider;
  final Duration _sdkTimeout;
  final Duration _restTimeout;

  FirebaseFirestore _resolveFirestore() {
    if (_firestoreOverride != null) return _firestoreOverride;
    if (Firebase.apps.isEmpty) {
      throw FirebaseException(
        plugin: 'firebase_core',
        code: 'no-app',
        message: 'Firebase chưa được khởi tạo.',
      );
    }
    return FirebaseFirestore.instance;
  }

  FirebaseOptions _resolveFirebaseOptions() {
    if (_firebaseOptionsProvider != null) {
      return _firebaseOptionsProvider();
    }
    if (Firebase.apps.isEmpty) {
      throw FirebaseException(
        plugin: 'firebase_core',
        code: 'no-app',
        message: 'Firebase chưa được khởi tạo.',
      );
    }
    return Firebase.app().options;
  }

  static bool _shouldFallbackToRest(Object error) {
    if (error is SocketException || error is TimeoutException) {
      return true;
    }
    if (error is FirebaseException) {
      final code = error.code.toLowerCase();
      return code == 'unavailable' ||
          code == 'deadline-exceeded' ||
          code == 'network-request-failed';
    }
    return false;
  }

  Future<T> _withHttpClient<T>(
    Future<T> Function(http.Client client) action,
  ) async {
    final override = _httpClientOverride;
    if (override != null) {
      return action(override);
    }
    final client = http.Client();
    try {
      return await action(client);
    } finally {
      client.close();
    }
  }

  Uri _buildDocumentUri(
    String projectId,
    String apiKey,
    String normalizedCode,
  ) {
    final encodedProject = Uri.encodeComponent(projectId);
    final encodedCollection =
        Uri.encodeComponent(ProCodeService.collectionName);
    final encodedDoc = Uri.encodeComponent(normalizedCode);
    final encodedKey = Uri.encodeQueryComponent(apiKey);
    return Uri.parse(
      '$_restBaseUrl/projects/$encodedProject'
      '/databases/(default)/documents/$encodedCollection/$encodedDoc'
      '?key=$encodedKey',
    );
  }

  Uri _buildCommitUri(String projectId, String apiKey) {
    final encodedProject = Uri.encodeComponent(projectId);
    final encodedKey = Uri.encodeQueryComponent(apiKey);
    return Uri.parse(
      '$_restBaseUrl/projects/$encodedProject'
      '/databases/(default)/documents:commit'
      '?key=$encodedKey',
    );
  }

  Future<ProCodeRecord?> _getCodeDocumentViaRest(String normalizedCode) async {
    final options = _resolveFirebaseOptions();
    final projectId = options.projectId.trim();
    final apiKey = options.apiKey.trim();
    if (projectId.isEmpty || apiKey.isEmpty) {
      throw const ProCodeNetworkException(
        'Thiếu thông tin projectId/apiKey để gọi Firestore REST.',
      );
    }

    final uri = _buildDocumentUri(projectId, apiKey, normalizedCode);
    final http.Response response;
    try {
      response = await _withHttpClient(
        (client) => client.get(uri).timeout(_restTimeout),
      );
    } on http.ClientException catch (e) {
      throw ProCodeNetworkException('Lỗi kết nối HTTP: ${e.message}');
    }

    if (response.statusCode == HttpStatus.notFound) {
      return null;
    }
    if (response.statusCode != HttpStatus.ok) {
      throw ProCodeNetworkException(
        'Firestore REST GET lỗi HTTP ${response.statusCode}.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const ProCodeNetworkException(
        'Phản hồi Firestore REST không đúng định dạng JSON.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const ProCodeNetworkException(
        'Phản hồi Firestore REST không hợp lệ.',
      );
    }
    return ProCodeRecord.fromRestDocument(normalizedCode, decoded);
  }

  Future<ProCodeTransactionOutcome> _incrementUsedCountViaRest(
    String normalizedCode,
  ) async {
    final record = await _getCodeDocumentViaRest(normalizedCode);
    if (record == null) {
      return ProCodeTransactionOutcome.notFound;
    }
    if (!record.active) {
      return ProCodeTransactionOutcome.inactive;
    }
    if (!record.hasRemainingUses) {
      return ProCodeTransactionOutcome.exhausted;
    }

    final options = _resolveFirebaseOptions();
    final projectId = options.projectId.trim();
    final apiKey = options.apiKey.trim();
    if (projectId.isEmpty || apiKey.isEmpty) {
      throw const ProCodeNetworkException(
        'Thiếu thông tin projectId/apiKey để gọi Firestore REST.',
      );
    }

    final commitUri = _buildCommitUri(projectId, apiKey);
    final documentPath =
        'projects/$projectId/databases/(default)/documents/'
        '${ProCodeService.collectionName}/$normalizedCode';
    final payload = jsonEncode({
      'writes': [
        {
          'transform': {
            'document': documentPath,
            'fieldTransforms': [
              {
                'fieldPath': 'usedCount',
                'increment': {'integerValue': '1'},
              },
            ],
          },
          'currentDocument': {'exists': true},
        },
      ],
    });

    final http.Response response;
    try {
      response = await _withHttpClient(
        (client) => client
            .post(
              commitUri,
              headers: const {'Content-Type': 'application/json'},
              body: payload,
            )
            .timeout(_restTimeout),
      );
    } on http.ClientException catch (e) {
      throw ProCodeNetworkException('Lỗi kết nối HTTP: ${e.message}');
    }

    if (response.statusCode == HttpStatus.ok) {
      return ProCodeTransactionOutcome.incremented;
    }
    if (response.statusCode == HttpStatus.notFound) {
      return ProCodeTransactionOutcome.notFound;
    }
    throw ProCodeNetworkException(
      'Firestore REST commit lỗi HTTP ${response.statusCode}.',
    );
  }

  @override
  Future<ProCodeRecord?> getCodeDocument(String normalizedCode) async {
    final firestore = _resolveFirestore();
    try {
      final snap = await firestore
          .collection(ProCodeService.collectionName)
          .doc(normalizedCode)
          .get()
          .timeout(_sdkTimeout);
      if (!snap.exists || snap.data() == null) {
        return null;
      }
      return ProCodeRecord.fromMap(normalizedCode, snap.data()!);
    } catch (e) {
      if (_shouldFallbackToRest(e)) {
        return _getCodeDocumentViaRest(normalizedCode);
      }
      rethrow;
    }
  }

  @override
  Future<ProCodeTransactionOutcome> incrementUsedCountInTransaction(
    String normalizedCode,
  ) async {
    final firestore = _resolveFirestore();
    final docRef = firestore
        .collection(ProCodeService.collectionName)
        .doc(normalizedCode);

    try {
      return await firestore
          .runTransaction<ProCodeTransactionOutcome>((tx) async {
        final snap = await tx.get(docRef);
        if (!snap.exists || snap.data() == null) {
          return ProCodeTransactionOutcome.notFound;
        }
        final record = ProCodeRecord.fromMap(normalizedCode, snap.data()!);
        if (!record.active) {
          return ProCodeTransactionOutcome.inactive;
        }
        if (!record.hasRemainingUses) {
          return ProCodeTransactionOutcome.exhausted;
        }
        tx.update(docRef, {'usedCount': record.usedCount + 1});
        return ProCodeTransactionOutcome.incremented;
      }).timeout(_sdkTimeout);
    } catch (e) {
      if (_shouldFallbackToRest(e)) {
        return _incrementUsedCountViaRest(normalizedCode);
      }
      rethrow;
    }
  }
}

/// Validates and redeems Thuốc Vui Pro unlock codes stored in Firestore
/// collection `thuocvui_pro_codes`.
///
/// Flow:
/// 1. Normalize input (trim + strip inner whitespace + uppercase).
/// 2. Get single document `thuocvui_pro_codes/<CODE>` (no list/query).
/// 3. Verify `active == true` and `usedCount < maxUses`.
/// 4. Run transaction that re-reads the document and increments `usedCount`
///    by exactly 1 without modifying any other fields.
/// 5. Return structured result with clear Vietnamese & English messaging
///    (never echoing the raw Pro code).
class ProCodeService {
  ProCodeService({
    ProCodeGateway? gateway,
    DateTime Function()? nowProvider,
  })  : _gateway = gateway ?? FirestoreProCodeGateway(),
        _nowProvider = nowProvider ?? DateTime.now;

  /// Dedicated Firestore collection for Thuốc Vui Pro unlock codes.
  static const String collectionName = 'thuocvui_pro_codes';

  final ProCodeGateway _gateway;
  final DateTime Function() _nowProvider;

  /// Normalizes user input: trims ends, strips all inner whitespace, and uppercases.
  static String normalizeCode(String raw) {
    return raw.trim().replaceAll(RegExp(r'\s+'), '').toUpperCase();
  }

  Future<ProCodeRedeemResult> redeemCode(String rawCode) async {
    final normalized = normalizeCode(rawCode);
    if (normalized.isEmpty) {
      return const ProCodeRedeemResult(
        success: false,
        status: ProCodeRedeemStatus.emptyCode,
        message: 'Vui lòng nhập mã Pro trước khi xác nhận.',
        messageEn: 'Please enter a Pro code before redeeming.',
      );
    }

    // Firestore document IDs cannot contain '/'.
    if (normalized.contains('/')) {
      return const ProCodeRedeemResult(
        success: false,
        status: ProCodeRedeemStatus.notFound,
        message: 'Mã không hợp lệ hoặc không tồn tại. Vui lòng kiểm tra lại.',
        messageEn: 'Invalid or unknown Pro code. Please check and try again.',
      );
    }

    try {
      final record = await _gateway.getCodeDocument(normalized);
      if (record == null) {
        return const ProCodeRedeemResult(
          success: false,
          status: ProCodeRedeemStatus.notFound,
          message: 'Mã không tồn tại. Vui lòng kiểm tra lại mã Pro.',
          messageEn: 'Pro code not found. Please check your code and try again.',
        );
      }
      if (!record.active) {
        return const ProCodeRedeemResult(
          success: false,
          status: ProCodeRedeemStatus.inactive,
          message: 'Mã này đã bị tắt hoặc không còn hiệu lực.',
          messageEn: 'This Pro code has been disabled or is no longer active.',
        );
      }
      if (!record.hasRemainingUses) {
        return const ProCodeRedeemResult(
          success: false,
          status: ProCodeRedeemStatus.exhausted,
          message: 'Mã này đã hết lượt sử dụng.',
          messageEn: 'This Pro code has reached its maximum number of uses.',
        );
      }

      final outcome = await _gateway.incrementUsedCountInTransaction(normalized);
      switch (outcome) {
        case ProCodeTransactionOutcome.incremented:
          return ProCodeRedeemResult(
            success: true,
            status: ProCodeRedeemStatus.success,
            unlockedAt: _nowProvider(),
            message: 'Đã mở Pro bằng mã Pro',
            messageEn: 'Pro unlocked with Pro code',
          );
        case ProCodeTransactionOutcome.notFound:
          return const ProCodeRedeemResult(
            success: false,
            status: ProCodeRedeemStatus.notFound,
            message: 'Mã không tồn tại. Vui lòng kiểm tra lại mã Pro.',
            messageEn:
                'Pro code not found. Please check your code and try again.',
          );
        case ProCodeTransactionOutcome.inactive:
          return const ProCodeRedeemResult(
            success: false,
            status: ProCodeRedeemStatus.inactive,
            message: 'Mã này đã bị tắt hoặc không còn hiệu lực.',
            messageEn:
                'This Pro code has been disabled or is no longer active.',
          );
        case ProCodeTransactionOutcome.exhausted:
          return const ProCodeRedeemResult(
            success: false,
            status: ProCodeRedeemStatus.exhausted,
            message: 'Mã này đã hết lượt sử dụng.',
            messageEn: 'This Pro code has reached its maximum number of uses.',
          );
      }
    } on SocketException {
      return const ProCodeRedeemResult(
        success: false,
        status: ProCodeRedeemStatus.networkError,
        message:
            'Không có kết nối mạng. Vui lòng kiểm tra Wi-Fi/4G và thử lại.',
        messageEn:
            'No internet connection. Please check your Wi-Fi or mobile data and try again.',
      );
    } on TimeoutException {
      return const ProCodeRedeemResult(
        success: false,
        status: ProCodeRedeemStatus.networkError,
        message:
            'Kết nối tới máy chủ quá thời gian chờ. Vui lòng kiểm tra mạng và thử lại.',
        messageEn:
            'Server connection timed out. Please check your network and try again.',
      );
    } on ProCodeNetworkException {
      return const ProCodeRedeemResult(
        success: false,
        status: ProCodeRedeemStatus.networkError,
        message:
            'Không có kết nối mạng. Vui lòng kiểm tra Wi-Fi/4G và thử lại.',
        messageEn:
            'No internet connection. Please check your Wi-Fi or mobile data and try again.',
      );
    } on FirebaseException catch (e) {
      final code = e.code.toLowerCase();
      if (code == 'unavailable' ||
          code == 'deadline-exceeded' ||
          code == 'network-request-failed') {
        return const ProCodeRedeemResult(
          success: false,
          status: ProCodeRedeemStatus.networkError,
          message:
              'Mất kết nối máy chủ hoặc hết thời gian chờ. Vui lòng kiểm tra mạng và thử lại.',
          messageEn:
              'Lost connection to the server or timed out. Please check your network and try again.',
        );
      }
      if (code == 'no-app') {
        return const ProCodeRedeemResult(
          success: false,
          status: ProCodeRedeemStatus.firestoreError,
          message:
              'Dịch vụ xác thực mã chưa sẵn sàng (Firebase chưa được khởi tạo).',
          messageEn:
              'Code verification service is not ready (Firebase is not initialized).',
        );
      }
      if (code == 'permission-denied') {
        return const ProCodeRedeemResult(
          success: false,
          status: ProCodeRedeemStatus.firestoreError,
          message:
              'Không thể xác thực mã lúc này (từ chối quyền truy cập máy chủ).',
          messageEn:
              'Unable to verify this code right now (server access denied).',
        );
      }
      return ProCodeRedeemResult(
        success: false,
        status: ProCodeRedeemStatus.firestoreError,
        message: 'Lỗi kết nối Firestore (${e.code}). Vui lòng thử lại sau.',
        messageEn:
            'Firestore connection error (${e.code}). Please try again later.',
      );
    } catch (_) {
      return const ProCodeRedeemResult(
        success: false,
        status: ProCodeRedeemStatus.firestoreError,
        message: 'Không thể kiểm tra mã Pro lúc này. Vui lòng thử lại sau.',
        messageEn:
            'Unable to verify the Pro code right now. Please try again later.',
      );
    }
  }
}
