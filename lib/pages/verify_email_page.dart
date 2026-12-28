import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Подтверждение e-mail (`/verify-email?token=...` из письма или
/// `/verify-email?email=...&code=...` старого формата, а также ручной ввод
/// кода и повторная отправка). Перенос `VerifyEmailPage.tsx`.
class VerifyEmailPage extends StatefulWidget {
  const VerifyEmailPage({super.key, this.token = '', this.email = '', this.code = ''});

  final String token;
  final String email;
  final String code;

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  String _status = 'loading'; // loading | success | error
  String _message = '';
  bool _submitting = false;
  int _cooldown = 0;
  Timer? _cooldownTimer;
  Timer? _redirectTimer;

  @override
  void initState() {
    super.initState();
    final email = widget.email.trim();
    final code = widget.code.trim();
    _emailCtrl.text = email;
    _codeCtrl.text = code;
    final token = widget.token.trim();
    if (token.isNotEmpty) {
      _verifyByToken(token);
    } else if (email.isNotEmpty && code.isNotEmpty) {
      _verifyByCode(email, code, fromLink: true);
    } else {
      _status = 'error';
      _message = 'Ссылка не содержит токена подтверждения. Попробуйте ввести код или запросить письмо повторно.';
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _redirectTimer?.cancel();
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _scheduleRedirect() {
    _redirectTimer?.cancel();
    _redirectTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) Navigator.of(context).pushReplacementNamed('/signin');
    });
  }

  Future<void> _verifyByToken(String token) async {
    final api = context.read<AppState>().api;
    try {
      final res = await api.verifyEmailToken(token);
      if (!mounted) return;
      final email = (res['email'] ?? '').toString();
      if (email.isNotEmpty) _emailCtrl.text = email;
      setState(() {
        _status = 'success';
        _message = (res['message'] ?? 'Email подтверждён').toString();
      });
      _scheduleRedirect();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = 'error';
        _message = e is ApiException ? e.message : 'Не удалось подтвердить email';
      });
    }
  }

  Future<void> _verifyByCode(String email, String code, {bool fromLink = false}) async {
    if (email.isEmpty || code.length < 4) {
      setState(() {
        _status = 'error';
        _message = 'Введите email и код из письма';
      });
      return;
    }
    setState(() => _submitting = true);
    try {
      final api = context.read<AppState>().api;
      await api.verifyEmail(email, code);
      if (!mounted) return;
      setState(() {
        _status = 'success';
        _submitting = false;
        _message = fromLink
            ? 'Email подтверждён! Теперь войдите в аккаунт.'
            : 'Email подтверждён! Вы будете перенаправлены ко входу.';
      });
      _scheduleRedirect();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = 'error';
        _submitting = false;
        _message = e is ApiException ? e.message : 'Неверный код подтверждения';
      });
    }
  }

  Future<void> _resend() async {
    if (_cooldown > 0) return;
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      setState(() => _message = 'Введите email, на который отправить новое письмо');
      return;
    }
    try {
      await context.read<AppState>().resendCode(email);
      if (!mounted) return;
      showOkiToast(context, 'Новое письмо отправлено');
      setState(() {
        _status = 'error';
        _message = 'Новое письмо отправлено. Проверьте почту и нажмите ссылку или введите код.';
        _cooldown = 60;
      });
      _cooldownTimer?.cancel();
      _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        setState(() => _cooldown = _cooldown > 1 ? _cooldown - 1 : 0);
        if (_cooldown <= 0) t.cancel();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = 'error';
        _message = e is ApiException ? e.message : 'Не удалось отправить письмо';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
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
            child: _status == 'loading'
                ? _loading(c)
                : _status == 'success'
                    ? _success(c)
                    : _error(c),
          ),
        ],
      ),
    );
  }

  Widget _loading(OkiColors c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3, color: c.primary)),
          const SizedBox(height: 14),
          Text('Подтверждаем ваш email…', style: TextStyle(fontSize: 13.5, color: c.muted)),
        ],
      ),
    );
  }

  Widget _success(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(color: c.successBg, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Icon(Icons.check_circle_outline_rounded, size: 34, color: c.success),
        ),
        const SizedBox(height: 14),
        Text('Email подтверждён!', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.text)),
        const SizedBox(height: 8),
        Text(_message, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.5, color: c.muted)),
        const SizedBox(height: 10),
        Text('Через 3 секунды вы будете перенаправлены на страницу входа…', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.muted)),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: () => Navigator.of(context).pushReplacementNamed('/signin'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [Text('Перейти ко входу'), SizedBox(width: 7), Icon(Icons.arrow_forward_rounded, size: 17)],
          ),
        ),
      ],
    );
  }

  Widget _error(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(color: c.errorBg, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Icon(Icons.cancel_outlined, size: 34, color: c.error),
        ),
        const SizedBox(height: 14),
        Text('Не удалось подтвердить email', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.text)),
        if (_message.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_message, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.5, color: c.muted)),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Icon(Icons.verified_user_outlined, size: 16, color: c.primary),
            const SizedBox(width: 7),
            Text('Ввести код из письма', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text)),
          ],
        ),
        const SizedBox(height: 12),
        OkiLabeledField(
          label: 'Email',
          child: TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(hintText: 'email@example.com', prefixIcon: Icon(Icons.mail_outline_rounded, size: 19)),
          ),
        ),
        const SizedBox(height: 12),
        OkiLabeledField(
          label: 'Код подтверждения',
          child: TextField(
            controller: _codeCtrl,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 6,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: 7, color: c.text),
            decoration: const InputDecoration(hintText: '000000', counterText: ''),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _submitting ? null : () => _verifyByCode(_emailCtrl.text.trim(), _codeCtrl.text.trim()),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          child: _submitting
              ? SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
              : const Text('Подтвердить'),
        ),
        const SizedBox(height: 14),
        Center(
          child: _cooldown > 0
              ? Text('Отправить повторно через $_cooldown сек', style: TextStyle(fontSize: 13, color: c.muted))
              : InkWell(
                  onTap: _resend,
                  child: Text('Отправить письмо повторно', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primary)),
                ),
        ),
        const SizedBox(height: 10),
        Center(
          child: InkWell(
            onTap: () => Navigator.of(context).pushReplacementNamed('/signin'),
            child: Text('Перейти ко входу', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primary)),
          ),
        ),
      ],
    );
  }
}
