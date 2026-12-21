import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/formatters.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Кошелёк — перенос `WalletPage.tsx` (мобильная вёрстка):
/// карточка баланса, промокод, пополнение, история операций и экспорт.
class WalletPage extends StatefulWidget {
  const WalletPage({super.key});

  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  final _promoCtrl = TextEditingController();
  final _amountCtrl = TextEditingController(text: '1000');
  String _provider = '';
  List<Map<String, dynamic>> _providers = [];
  bool _providersLoaded = false;
  bool _busy = false;
  bool _promoBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      if (!state.isLoggedIn) {
        Navigator.of(context).pushReplacementNamed('/signin', arguments: {'next': '/wallet'});
        return;
      }
      state.ensureWallet();
      _loadProviders();
    });
  }

  /// Платёжные системы из API (`GET /payments/providers`).
  Future<void> _loadProviders() async {
    if (_providersLoaded) return;
    _providersLoaded = true;
    try {
      final rows = await context.read<AppState>().api.fetchPaymentProviders();
      if (!mounted) return;
      final enabled = rows.where((r) => r['enabled'] != false).toList();
      setState(() {
        _providers = enabled;
        if (_provider.isEmpty && enabled.isNotEmpty) {
          _provider = '${enabled.first['code'] ?? ''}';
        }
      });
    } catch (_) {
      if (!mounted) return;
      // Сбрасываем флаг, чтобы список можно было повторить, а не ждать
      // перезапуска страницы.
      setState(() {
        _providers = [];
        _providersLoaded = false;
      });
    }
  }

  @override
  void dispose() {
    _promoCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyPromo() async {
    final code = _promoCtrl.text.trim();
    if (code.isEmpty || _promoBusy) return;
    setState(() => _promoBusy = true);
    FocusScope.of(context).unfocus();
    final msg = await context.read<AppState>().applyPromo(code);
    if (!mounted) return;
    setState(() {
      _promoBusy = false;
      if (msg.contains('применён')) _promoCtrl.clear();
    });
    showOkiToast(context, msg, error: !msg.contains('применён'));
  }

  Future<void> _topUp() async {
    final amount = double.tryParse(_amountCtrl.text.trim().replaceAll(',', '.').replaceAll(' ', ''));
    if (amount == null || amount <= 0) {
      showOkiToast(context, 'Введите корректную сумму', error: true);
      return;
    }
    if (_busy) return;
    if (_provider.isEmpty) {
      showOkiToast(context, 'Выберите платёжную систему', error: true);
      return;
    }
    setState(() => _busy = true);
    FocusScope.of(context).unfocus();
    final state = context.read<AppState>();
    if (state.isAuthed) {
      try {
        final r = await state.api.topUpWallet(amount, provider: _provider);
        final url = nonEmpty(r['payment_url']);
        if (url != null) {
          final uri = Uri.tryParse(url);
          if (uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication)) {
            if (!mounted) return;
            setState(() => _busy = false);
            showOkiToast(context, 'Открыли страницу оплаты — после оплаты баланс обновится');
            return;
          }
          if (!mounted) return;
          setState(() => _busy = false);
          showOkiToast(context, 'Не удалось открыть страницу оплаты', error: true);
          return;
        }
        if (r['test_mode'] == true) {
          await state.ensureWallet();
          if (!mounted) return;
          setState(() => _busy = false);
          showOkiToast(context, 'Баланс пополнен (тестовый режим)');
          return;
        }
        if (!mounted) return;
        setState(() => _busy = false);
        showOkiToast(context, 'Платёж не создан — попробуйте позже', error: true);
      } catch (e) {
        if (!mounted) return;
        setState(() => _busy = false);
        showOkiToast(context, errorMessage(e), error: true);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    showOkiToast(context, 'Войдите, чтобы пополнить кошелёк', error: true);
  }

  Future<void> _export(String type) async {
    final state = context.read<AppState>();
    if (!state.isAuthed) {
      showOkiToast(context, 'Войдите, чтобы выгрузить данные', error: true);
      return;
    }
    try {
      final csv = await state.api.downloadExport(type);
      await Clipboard.setData(ClipboardData(text: csv));
      if (!mounted) return;
      showOkiToast(context, 'CSV скопирован в буфер обмена — вставьте его в файл или таблицу');
    } catch (e) {
      if (!mounted) return;
      showOkiToast(context, errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final state = context.watch<AppState>();
    if (!state.isLoggedIn) return const SizedBox.shrink();
    final balance = state.walletLoaded ? state.walletBalance : 0.0;
    final txs = state.transactions;

    return AppShell(
      activePath: '/wallet',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Баланс', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
                    const SizedBox(height: 4),
                    Text('Кошелёк', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.12, color: c.text)),
                    const SizedBox(height: 5),
                    Text('Пополнение и история платежей', style: TextStyle(fontSize: 13, color: c.muted)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pushReplacementNamed('/dashboard'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: c.low,
                  side: BorderSide(color: c.outline.withValues(alpha: 0.6)),
                  textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('В кабинет'),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // ── Карточка баланса ──
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: c.isDark
                    ? [c.primaryContainer, const Color(0xFF243447)]
                    : [c.primary, const Color(0xFF2D4A78)],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined, size: 18, color: c.onPrimary.withValues(alpha: 0.9)),
                    const SizedBox(width: 8),
                    Text('Доступный баланс', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.onPrimary.withValues(alpha: 0.9))),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  formatPrice(balance, 'RUB'),
                  style: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -1.2, height: 1.05, color: c.onPrimary),
                ),
                const SizedBox(height: 9),
                Text(
                  'Используется для оплаты платных услуг (продвижения)',
                  style: TextStyle(fontSize: 12.5, height: 1.4, color: c.onPrimary.withValues(alpha: 0.78)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ── Промокод ──
          OkiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.local_offer_outlined, size: 17, color: c.primary),
                    const SizedBox(width: 8),
                    Text('Промокод', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: TextField(
                          controller: _promoCtrl,
                          textCapitalization: TextCapitalization.characters,
                          onSubmitted: (_) => _applyPromo(),
                          style: TextStyle(fontSize: 13.5, color: c.text),
                          decoration: const InputDecoration(
                            hintText: 'Введите промокод',
                            contentPadding: EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        onPressed: _promoBusy ? null : _applyPromo,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: c.primaryContainer,
                          foregroundColor: c.onContainer,
                          side: BorderSide.none,
                          padding: const EdgeInsets.symmetric(horizontal: 15),
                          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        child: _promoBusy
                            ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: c.onContainer))
                            : const Text('Применить'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ── Пополнение ──
          OkiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.credit_card_rounded, size: 18, color: c.primary),
                    const SizedBox(width: 8),
                    Text('Пополнение баланса', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
                  ],
                ),
                const SizedBox(height: 13),
                Text('Платёжная система', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_providers.isEmpty)
                      Text('Платёжные системы недоступны', style: TextStyle(fontSize: 12.5, color: c.muted))
                    else
                      for (final p in _providers)
                        OkiChip(
                          label: '${p['name'] ?? p['code'] ?? 'Оплата'}',
                          selected: _provider == '${p['code'] ?? ''}',
                          onTap: () => setState(() => _provider = '${p['code'] ?? ''}'),
                        ),
                  ],
                ),
                const SizedBox(height: 13),
                OkiLabeledField(
                  label: 'Сумма (RUB) *',
                  child: TextField(
                    controller: _amountCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(hintText: '1000', prefixIcon: Icon(Icons.payments_outlined, size: 19)),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final v in const ['500', '1000', '2000', '5000'])
                      OkiChip(label: '$v ₽', onTap: () => setState(() => _amountCtrl.text = v)),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _busy ? null : _topUp,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                  icon: _busy
                      ? SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
                      : const Icon(Icons.add_rounded, size: 19),
                  label: Text(_busy ? 'Обработка…' : 'Пополнить'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.shield_outlined, size: 14, color: c.muted),
                    const SizedBox(width: 6),
                    Text('Безопасная оплата через Т-Банк', style: TextStyle(fontSize: 11.5, color: c.muted)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ── История операций ──
          OkiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('История операций', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
                const SizedBox(height: 10),
                if (!state.walletLoaded)
                  for (var i = 0; i < 3; i++) const Padding(padding: EdgeInsets.only(bottom: 8), child: Skeleton(height: 46, radius: 12))
                else if (txs.isEmpty)
                  Text('Пока нет операций.', style: TextStyle(fontSize: 13, color: c.muted))
                else
                  for (var i = 0; i < txs.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: c.outline.withValues(alpha: 0.35)),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(color: txs[i].amount >= 0 ? c.successBg : c.container, shape: BoxShape.circle),
                            alignment: Alignment.center,
                            child: Icon(
                              txs[i].amount >= 0 ? Icons.south_west_rounded : Icons.north_east_rounded,
                              size: 16,
                              color: txs[i].amount >= 0 ? c.success : c.muted,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(txs[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.text)),
                                const SizedBox(height: 2),
                                Text(formatDateTime(txs[i].createdAt), style: TextStyle(fontSize: 11.5, color: c.muted)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${txs[i].amount >= 0 ? '+' : '−'}${formatPrice(txs[i].amount.abs(), 'RUB')}',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: txs[i].amount >= 0 ? c.success : c.text),
                              ),
                              const SizedBox(height: 2),
                              Text(_statusLabel(txs[i].status), style: TextStyle(fontSize: 11, color: c.muted)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ── Экспорт ──
          OkiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Экспорт данных', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: c.text)),
                const SizedBox(height: 11),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _export('listings'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('Мои объявления (CSV)', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _export('orders'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('Мои сделки (CSV)', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'paid':
        return 'Оплачено';
      case 'pending':
        return 'Ожидает';
      case 'failed':
        return 'Ошибка';
      case 'canceled':
        return 'Отменено';
      case 'completed':
        return 'Выполнено';
      default:
        return s;
    }
  }
}
