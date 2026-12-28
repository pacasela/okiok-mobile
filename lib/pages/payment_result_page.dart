import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';

/// Результат оплаты (`/payment-success`, `/payment-error`) — перенос
/// `PaymentSuccessPage.tsx` / `PaymentErrorPage.tsx`: статус, обновление
/// кошелька и переход в него (автоматически через 5 секунд или по кнопке).
class PaymentResultPage extends StatefulWidget {
  const PaymentResultPage({super.key, required this.success});

  final bool success;

  @override
  State<PaymentResultPage> createState() => _PaymentResultPageState();
}

class _PaymentResultPageState extends State<PaymentResultPage> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 5), () {
      if (mounted) Navigator.of(context).pushReplacementNamed('/wallet');
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.read<AppState>().refreshWallet());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final success = widget.success;
    return AppShell(
      activePath: '/wallet',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 26),
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.outline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: success ? c.successBg : c.errorBg,
                  ),
                  child: Icon(
                    success ? Icons.check_circle_outline_rounded : Icons.cancel_outlined,
                    size: 36,
                    color: success ? c.success : c.error,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  success ? 'Оплата прошла успешно' : 'Ошибка оплаты',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.text),
                ),
                const SizedBox(height: 10),
                Text(
                  success
                      ? 'Средства зачислены на ваш баланс. Через несколько секунд вы будете перенаправлены в кошелёк.'
                      : 'Платёж не был проведён. Попробуйте ещё раз или выберите другой способ оплаты.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, height: 1.55, color: c.muted),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => Navigator.of(context).pushReplacementNamed('/wallet'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: Text(success ? 'Перейти в кошелёк' : 'Попробовать снова'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
