import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Установка нового пароля по ссылке из письма (`/reset-password?token=...`).
/// Перенос `ResetPasswordPage.tsx`: два поля, проверка совпадения и длины,
/// экран успеха и переход ко входу.
class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({super.key, required this.token});

  final String token;

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  bool _done = false;
  String? _error;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final password = _passwordCtrl.text;
    final confirm = _confirmCtrl.text;
    if (password != confirm) {
      setState(() => _error = 'Пароли не совпадают');
      return;
    }
    if (password.length < 8) {
      setState(() => _error = 'Пароль должен быть не короче 8 символов');
      return;
    }
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      await context.read<AppState>().resetPassword(widget.token, password);
      if (!mounted) return;
      setState(() {
        _done = true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Не удалось сохранить пароль. Попробуйте ещё раз.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final token = widget.token.trim();
    return AppShell(
      activePath: '/signin',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: c.outline),
            ),
            child: token.isEmpty ? _invalid(c) : (_done ? _success(c) : _form(c)),
          ),
        ],
      ),
    );
  }

  Widget _header(OkiColors c, IconData icon, String title, String subtitle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(15)),
          alignment: Alignment.center,
          child: Icon(icon, size: 24, color: c.onContainer),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.text)),
              const SizedBox(height: 4),
              Text(subtitle, style: TextStyle(fontSize: 13, height: 1.45, color: c.muted)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _errorBox(OkiColors c, String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: c.errorBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.error.withValues(alpha: 0.25))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline_rounded, size: 16, color: c.error),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: TextStyle(fontSize: 12.5, height: 1.4, color: c.error, fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }

  Widget _invalid(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(c, Icons.link_off_rounded, 'Новый пароль', 'Ссылка для восстановления неполная'),
        const SizedBox(height: 18),
        _errorBox(c, 'Неверная ссылка для восстановления. Запросите новую на странице входа.'),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.of(context).pushReplacementNamed('/forgot'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: const Text('Запросить новую ссылку'),
        ),
        const SizedBox(height: 10),
        Center(
          child: InkWell(
            onTap: () => Navigator.of(context).pushReplacementNamed('/signin'),
            child: Text('← Вернуться ко входу', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primary)),
          ),
        ),
      ],
    );
  }

  Widget _success(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(c, Icons.check_circle_outline_rounded, 'Пароль изменён', 'Теперь войдите с новым паролем.'),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: c.successBg, borderRadius: BorderRadius.circular(12)),
          child: Text(
            'Пароль успешно изменён! Теперь войдите с новым паролем.',
            style: TextStyle(fontSize: 13.5, height: 1.5, color: c.success, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: () => Navigator.of(context).pushReplacementNamed('/signin'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [Text('Войти'), SizedBox(width: 7), Icon(Icons.arrow_forward_rounded, size: 17)],
          ),
        ),
      ],
    );
  }

  Widget _form(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(c, Icons.lock_outline_rounded, 'Новый пароль', 'Придумайте пароль для входа в аккаунт'),
        const SizedBox(height: 18),
        OkiLabeledField(
          label: 'Новый пароль *',
          child: TextField(
            controller: _passwordCtrl,
            obscureText: _obscure,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              hintText: 'Минимум 8 символов',
              prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 19),
                tooltip: _obscure ? 'Показать пароль' : 'Скрыть пароль',
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        OkiLabeledField(
          label: 'Повторите пароль *',
          child: TextField(
            controller: _confirmCtrl,
            obscureText: _obscure,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              hintText: 'Ещё раз',
              prefixIcon: Icon(Icons.lock_outline_rounded, size: 19),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _errorBox(c, _error!),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _loading ? null : _submit,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: _loading
              ? SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
              : const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [Text('Сохранить'), SizedBox(width: 7), Icon(Icons.arrow_forward_rounded, size: 17)],
                ),
        ),
        const SizedBox(height: 14),
        Center(
          child: InkWell(
            onTap: () => Navigator.of(context).pushReplacementNamed('/signin'),
            child: Text('← Вернуться ко входу', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primary)),
          ),
        ),
      ],
    );
  }
}
