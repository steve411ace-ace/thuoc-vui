import 'package:flutter/material.dart';

import '../home_style.dart';
import '../pillflow_style.dart';
import '../services/revenuecat_service.dart';
import '../store.dart';
import '../strings.dart';

/// Màn hình Thuốc Vui Pro: mua gói qua RevenueCat, khôi phục giao dịch và nhập mã Pro.
class ProPaywallScreen extends StatefulWidget {
  final ThuocStore store;

  const ProPaywallScreen({super.key, required this.store});

  @override
  State<ProPaywallScreen> createState() => _ProPaywallScreenState();
}

class _ProPaywallScreenState extends State<ProPaywallScreen> {
  final TextEditingController _codeController = TextEditingController();
  String? _codeFeedback;
  bool _codeFeedbackSuccess = false;

  @override
  void initState() {
    super.initState();
    // Nếu RevenueCat chưa kết nối nhưng có key hợp lệ thì thử tải offering ngay.
    final store = widget.store;
    if (store.billing.hasValidApiKey &&
        store.billingStatus == BillingConnectionStatus.error &&
        !store.isBillingBusy) {
      store.retryBillingConnection();
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _handlePurchase() async {
    final store = widget.store;
    final plan = store.selectedPlan;
    final result = await store.purchaseSelectedPlan();
    if (!mounted) return;
    await showBillingResultDialog(
      context,
      plan: plan,
      result: result,
    );
  }

  Future<void> _handleRestore() async {
    final store = widget.store;
    final plan = store.selectedPlan;
    final result = await store.restorePurchases();
    if (!mounted) return;
    await showBillingResultDialog(
      context,
      plan: plan,
      result: result,
      isRestore: true,
    );
  }

  Future<void> _handleRedeemCode() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _codeFeedback = null;
      _codeFeedbackSuccess = false;
    });
    final res = await widget.store.redeemProCode(_codeController.text);
    if (!mounted) return;
    final msg = res.localizedMessage(Lang.code);
    setState(() {
      _codeFeedback = msg;
      _codeFeedbackSuccess = res.success;
      if (res.success) {
        _codeController.clear();
      }
    });
    final scheme = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: res.success ? pillEmerald : scheme.error,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  String _planTitle(PaywallPlanId plan) => switch (plan) {
        PaywallPlanId.monthly => tr('Gói Tháng', 'Monthly'),
        PaywallPlanId.yearly => tr('Gói Năm', 'Yearly'),
        PaywallPlanId.lifetime => tr('Gói Trọn đời', 'Lifetime'),
      };

  String _planSubtitle(PaywallPlanId plan) => switch (plan) {
        PaywallPlanId.monthly => tr('Gia hạn hàng tháng', 'Billed monthly'),
        PaywallPlanId.yearly => tr(
            'Dùng thử miễn phí 7 ngày cho khách mới',
            '7-day free trial for new subscribers',
          ),
        PaywallPlanId.lifetime => tr(
            'Trả 1 lần, dùng mãi mãi',
            'One-time payment, yours forever',
          ),
      };

  String? _planBadge(PaywallPlanId plan) => switch (plan) {
        PaywallPlanId.monthly => null,
        PaywallPlanId.yearly => tr('Dùng thử 7 ngày', '7-day free trial'),
        PaywallPlanId.lifetime => tr('Trả 1 lần', 'One-time'),
      };

  String _ctaLabel(PaywallPlanId plan, String? livePrice) {
    final base = switch (plan) {
      PaywallPlanId.monthly => tr('Đăng ký gói Tháng', 'Subscribe Monthly'),
      PaywallPlanId.yearly =>
        tr('Dùng thử 7 ngày & đăng ký', 'Start 7-day trial & subscribe'),
      PaywallPlanId.lifetime => tr('Mua gói Trọn đời', 'Buy Lifetime'),
    };
    if (livePrice == null) return base;
    return '$base · $livePrice';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final store = widget.store;
        final scheme = Theme.of(context).colorScheme;
        final muted = scheme.onSurfaceVariant;
        final status = store.billingStatus;
        final selectedPlan = store.selectedPlan;
        final selectedLivePrice =
            store.billing.livePriceLabelForPlan(selectedPlan);
        final hasAnyLivePackage = store.billing.packages.isNotEmpty;

        return Scaffold(
          appBar: AppBar(
            title: Text(tr('Thuốc Vui Pro', 'Thuốc Vui Pro')),
            centerTitle: true,
          ),
          body: ListView(
            key: const Key('pro_paywall_scroll'),
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
            children: [
              _buildHeroCard(context, store, scheme),
              const SizedBox(height: 16),

              if (!store.isPro) ...[
                HomeSectionLabel(tr('CHỌN GÓI PRO', 'CHOOSE A PRO PLAN')),
                _buildOfferingBanner(scheme, store, status, hasAnyLivePackage),
                for (final plan in PaywallPlanId.values) ...[
                  _buildPlanCard(
                    scheme: scheme,
                    muted: muted,
                    plan: plan,
                    selected: selectedPlan == plan,
                    livePrice: store.billing.livePriceLabelForPlan(plan),
                    isLoading: status == BillingConnectionStatus.connecting,
                    onTap: () => store.selectPaywallPlan(plan),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 6),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    key: const Key('pro_purchase_cta'),
                    onPressed: store.isBillingBusy ? null : _handlePurchase,
                    child: store.isBillingBusy
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : Text(
                            _ctaLabel(selectedPlan, selectedLivePrice),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  tr(
                    'Gói năm miễn phí 7 ngày dùng thử cho khách mới, tự gia hạn sau khi hết dùng thử và có thể hủy bất cứ lúc nào trên Google Play. Gói trọn đời thanh toán 1 lần duy nhất.',
                    'Yearly includes a 7-day free trial for new subscribers, auto-renews afterward, and can be cancelled anytime on Google Play. Lifetime is a one-time payment.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: muted, height: 1.4),
                ),
                const SizedBox(height: 10),
                Center(
                  child: TextButton.icon(
                    key: const Key('restore_purchases_button'),
                    onPressed: store.isBillingBusy ? null : _handleRestore,
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text(
                      tr('Khôi phục giao dịch', 'Restore purchases'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              _buildProCodeCard(context, store, scheme, muted),

              if (store.isPro && !store.isProUnlockedByCode) ...[
                const SizedBox(height: 12),
                Center(
                  child: TextButton.icon(
                    key: const Key('restore_purchases_button'),
                    onPressed: store.isBillingBusy ? null : _handleRestore,
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text(
                      tr('Khôi phục giao dịch', 'Restore purchases'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeroCard(
    BuildContext context,
    ThuocStore store,
    ColorScheme scheme,
  ) {
    if (store.isPro) {
      final statusText = store.isProUnlockedByCode
          ? tr('Đã mở Pro bằng mã Pro', 'Pro unlocked with Pro code')
          : tr(
              'Đã kích hoạt qua Google Play',
              'Active via Google Play',
            );
      return Container(
        key: const Key('pro_active_banner'),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: pillGradient(scheme),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(46),
                borderRadius: BorderRadius.circular(16),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.verified_rounded,
                color: Colors.white,
                size: 28,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        tr('Thuốc Vui Pro', 'Thuốc Vui Pro'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'PRO',
                          style: TextStyle(
                            color: scheme.primary,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    statusText,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr(
                      'Bạn có thể thêm không giới hạn số thuốc.',
                      'You can add unlimited medicines.',
                    ),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const Key('pro_free_banner'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: pillGradient(scheme),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(46),
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.workspace_premium_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Nâng cấp Thuốc Vui Pro', 'Upgrade to Thuốc Vui Pro'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      tr(
                        'Quản lý không giới hạn số thuốc mỗi ngày',
                        'Track unlimited medicines every day',
                      ),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _HeroBullet(
            text: tr(
              'Bản Miễn phí: tối đa 1 thuốc trong tủ thuốc',
              'Free plan: up to 1 medicine in your cabinet',
            ),
          ),
          const SizedBox(height: 6),
          _HeroBullet(
            text: tr(
              'Bản Pro: thêm và nhắc không giới hạn số thuốc',
              'Pro plan: add and remind unlimited medicines',
            ),
          ),
          const SizedBox(height: 6),
          _HeroBullet(
            text: tr(
              'Mọi tính năng nhắc giờ, widget, lịch sử và thống kê vẫn giữ nguyên',
              'All reminders, widget, history, and stats stay included',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfferingBanner(
    ColorScheme scheme,
    ThuocStore store,
    BillingConnectionStatus status,
    bool hasAnyLivePackage,
  ) {
    if (status == BillingConnectionStatus.connecting) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Card(
          key: const Key('offering_loading_banner'),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    tr(
                      'Đang tải giá các gói từ Google Play...',
                      'Loading plan prices from Google Play...',
                    ),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (status == BillingConnectionStatus.notConfigured) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Card(
          key: const Key('offering_not_configured_banner'),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline,
                    size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr(
                      'Chưa tải được giá từ cửa hàng vì thanh toán Google Play chưa được cấu hình trên bản này.',
                      'Store prices are unavailable because Google Play billing is not configured in this build.',
                    ),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (status == BillingConnectionStatus.error ||
        (status == BillingConnectionStatus.connected && !hasAnyLivePackage)) {
      final errDetail =
          RevenueCatService.formatErrorForDisplay(store.billingLastError);
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Card(
          key: const Key('offering_error_banner'),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline, size: 20, color: scheme.error),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          'Không tải được giá các gói từ Google Play.',
                          'Could not load plan prices from Google Play.',
                        ),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: scheme.error,
                        ),
                      ),
                      if (errDetail != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          errDetail,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const Key('retry_offerings_button'),
                  onPressed: store.isBillingBusy
                      ? null
                      : () => store.retryBillingConnection(),
                  child: Text(tr('Thử lại', 'Retry')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildPlanCard({
    required ColorScheme scheme,
    required Color muted,
    required PaywallPlanId plan,
    required bool selected,
    required String? livePrice,
    required bool isLoading,
    required VoidCallback onTap,
  }) {
    final badge = _planBadge(plan);
    final accent = scheme.surfaceAccent;
    final priceWidget = livePrice != null
        ? Text(
            livePrice,
            key: Key('plan_price_${plan.name}'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          )
        : isLoading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(
                tr('Chưa tải được', 'Unavailable'),
                key: Key('plan_price_unavailable_${plan.name}'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: muted,
                ),
              );

    return Card(
      key: Key('plan_card_${plan.name}'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected ? accent : scheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      color: selected ? scheme.primaryContainer.withAlpha(110) : scheme.surface,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? accent : muted,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          _planTitle(plan),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: plan == PaywallPlanId.yearly
                                  ? pillAmber.withAlpha(65)
                                  : accent.withAlpha(28),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              badge,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: plan == PaywallPlanId.yearly
                                    ? (scheme.brightness == Brightness.dark
                                        ? pillAmber
                                        : const Color(0xFF92400E))
                                    : accent,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _planSubtitle(plan),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              priceWidget,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProCodeCard(
    BuildContext context,
    ThuocStore store,
    ColorScheme scheme,
    Color muted,
  ) {
    if (store.isPro) {
      final message = store.isProUnlockedByCode
          ? tr('Đã mở Pro bằng mã Pro', 'Pro unlocked with Pro code')
          : tr(
              'Thuốc Vui Pro đang hoạt động qua Google Play',
              'Thuốc Vui Pro is active via Google Play',
            );
      return Card(
        key: const Key('pro_code_section'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            key: const Key('pro_code_unlocked_status'),
            children: [
              const HomeTileIcon(Icons.verified_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      store.isProUnlockedByCode
                          ? tr(
                              'Trạng thái Pro được lưu vĩnh viễn trên thiết bị.',
                              'Pro status is permanently saved on this device.',
                            )
                          : tr(
                              'Toàn bộ quyền lợi Pro đã được kích hoạt.',
                              'All Pro benefits are active.',
                            ),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isRedeeming = store.isRedeemingProCode;

    return Card(
      key: const Key('pro_code_section'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.vpn_key_outlined,
                    size: 18, color: scheme.surfaceAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Nhập mã Pro', 'Enter Pro code'),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'Có mã kích hoạt? Nhập bên dưới để mở Pro vĩnh viễn.',
                'Have a Pro code? Enter it below to unlock Pro permanently.',
              ),
              style: TextStyle(fontSize: 12, color: muted),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('pro_code_input'),
                    controller: _codeController,
                    enabled: !isRedeeming,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.done,
                    onSubmitted:
                        isRedeeming ? null : (_) => _handleRedeemCode(),
                    decoration: InputDecoration(
                      hintText: tr('Nhập mã Pro...', 'Enter Pro code...'),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    key: const Key('pro_code_submit_btn'),
                    onPressed: isRedeeming ? null : _handleRedeemCode,
                    child: isRedeeming
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : Text(tr('Xác nhận', 'Redeem')),
                  ),
                ),
              ],
            ),
            if (_codeFeedback != null) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _codeFeedbackSuccess
                      ? pillEmerald.withAlpha(24)
                      : scheme.error.withAlpha(20),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _codeFeedbackSuccess
                        ? pillEmerald.withAlpha(110)
                        : scheme.error.withAlpha(110),
                  ),
                ),
                child: Text(
                  _codeFeedback!,
                  key: const Key('pro_code_feedback'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _codeFeedbackSuccess ? pillEmerald : scheme.error,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HeroBullet extends StatelessWidget {
  final String text;
  const _HeroBullet({required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.check_circle, size: 15, color: Colors.white),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

/// Hiển thị kết quả mua gói / khôi phục giao dịch RevenueCat (song ngữ VI+EN, không bịa giá).
Future<void> showBillingResultDialog(
  BuildContext context, {
  required PaywallPlanId plan,
  required BillingActionResult result,
  bool isRestore = false,
}) async {
  if (result.outcome == BillingActionOutcome.cancelled) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              tr('Bạn đã hủy giao dịch thanh toán.', 'Purchase was cancelled.'),
            ),
          ),
        );
    }
    return;
  }

  final String title;
  final String body;
  switch (result.outcome) {
    case BillingActionOutcome.success:
      title = isRestore
          ? tr('Đã khôi phục Thuốc Vui Pro', 'Thuốc Vui Pro restored')
          : tr('Kích hoạt Thuốc Vui Pro thành công', 'Thuốc Vui Pro activated');
      body = tr(
        'Quyền lợi Thuốc Vui Pro đã được xác nhận qua Google Play. Bạn có thể thêm không giới hạn số thuốc ngay bây giờ.',
        'Your Thuốc Vui Pro entitlement is now active via Google Play. You can add unlimited medicines right away.',
      );
      break;
    case BillingActionOutcome.notConfigured:
      title = isRestore
          ? tr('Chưa thể khôi phục giao dịch', 'Restore unavailable')
          : tr('Thanh toán chưa sẵn sàng', 'Billing not ready');
      body = tr(
        'Thanh toán Google Play chưa được cấu hình trên bản cài đặt này nên chưa thực hiện giao dịch nào.',
        'Google Play billing is not configured in this build, so no transaction was made.',
      );
      break;
    case BillingActionOutcome.productUnavailable:
      title = tr('Chưa tải được gói sản phẩm', 'Plan unavailable');
      body = tr(
        'Chưa tìm thấy gói (${RevenueCatService.productIdForPlan(plan)}) từ cửa hàng. Vui lòng thử lại sau.',
        'Could not find package (${RevenueCatService.productIdForPlan(plan)}) from the store. Please try again later.',
      );
      break;
    case BillingActionOutcome.noActivePurchases:
      title = tr('Không tìm thấy gói Pro', 'No active Pro plan found');
      body = tr(
        'Không tìm thấy giao dịch Thuốc Vui Pro đang hoạt động cho tài khoản Google Play này.',
        'No active Thuốc Vui Pro subscription or lifetime purchase was found for this Google Play account.',
      );
      break;
    case BillingActionOutcome.failed:
    case BillingActionOutcome.cancelled:
      title = isRestore
          ? tr('Khôi phục thất bại', 'Restore failed')
          : tr('Thanh toán không thành công', 'Purchase failed');
      body = result.message ??
          tr(
            'Đã xảy ra lỗi khi kết nối tới Google Play. Vui lòng thử lại sau.',
            'An error occurred while contacting Google Play. Please try again later.',
          );
      break;
  }

  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('billing_result_dialog'),
      title: Text(title),
      content: Text(body),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr('Đã hiểu', 'Got it')),
        ),
      ],
    ),
  );
}
