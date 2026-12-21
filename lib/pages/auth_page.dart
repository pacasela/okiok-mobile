import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/api_client.dart';
import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

/// Вход, регистрация и восстановление пароля — перенос `AuthPage.tsx` /
/// `ForgotPasswordPage.tsx`.
class AuthPage extends StatefulWidget {
  const AuthPage({super.key, this.mode = 'signin', this.nextRoute});

  /// `signin` | `signup` | `forgot`.
  final String mode;
  final String? nextRoute;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _companyNameCtrl = TextEditingController();
  final _companyInnCtrl = TextEditingController();
  final _companySiteCtrl = TextEditingController();
  final _companyDescCtrl = TextEditingController();

  bool _loading = false;
  bool _obscure = true;
  String? _error;
  String _accountType = 'individual';
  String? _verifyEmail;
  int _cooldown = 0;
  Timer? _timer;
  String? _forgotSent;
  bool _maxBusy = false;
  bool _maxWaiting = false;
  String? _maxError;

  bool get _isSignUp => widget.mode == 'signup';
  bool get _isForgot => widget.mode == 'forgot';

  @override
  void dispose() {
    _timer?.cancel();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    _codeCtrl.dispose();
    _companyNameCtrl.dispose();
    _companyInnCtrl.dispose();
    _companySiteCtrl.dispose();
    _companyDescCtrl.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _cooldown = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _cooldown = _cooldown > 0 ? _cooldown - 1 : 0);
      if (_cooldown <= 0) t.cancel();
    });
  }

  void _goAfterAuth() {
    final next = widget.nextRoute;
    final nav = Navigator.of(context);
    if (next != null && next.isNotEmpty) {
      nav.pushReplacementNamed(next);
    } else {
      nav.pushReplacementNamed('/dashboard');
    }
  }

  bool _isNetworkError(Object e) => e is! ApiException || e.statusCode == null;

  // ─────────────────────────── Вход через MAX ───────────────────────────

  Future<void> _startMaxAuth() async {
    setState(() {
      _maxBusy = true;
      _maxError = null;
    });
    final state = context.read<AppState>();
    try {
      final s = await state.api.maxAuthInit();
      final id = '${s['id'] ?? ''}';
      final token = '${s['token'] ?? ''}';
      final link = '${s['link'] ?? ''}';
      if (id.isEmpty || token.isEmpty || link.isEmpty) {
        throw ApiException('Сервер не вернул ссылку для входа через MAX');
      }
      final uri = Uri.tryParse(link);
      if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw ApiException('Не удалось открыть MAX');
      }
      if (!mounted) return;
      setState(() {
        _maxBusy = false;
        _maxWaiting = true;
      });
      unawaited(_pollMaxAuth(id, token));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _maxBusy = false;
        _maxError = errorMessage(e);
      });
    }
  }

  Future<void> _pollMaxAuth(String id, String token) async {
    final state = context.read<AppState>();
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    while (mounted && _maxWaiting && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted || !_maxWaiting) return;
      try {
        final st = await state.api.maxAuthStatus(id);
        final status = '${st['status'] ?? ''}';
        if (status == 'confirmed') {
          await state.completeMaxAuth(id, token);
          if (!mounted) return;
          setState(() => _maxWaiting = false);
          showOkiToast(context, 'Вход через MAX выполнен');
          _goAfterAuth();
          return;
        }
        if (status == 'expired') {
          if (!mounted) return;
          setState(() {
            _maxWaiting = false;
            _maxError = 'Ссылка истекла. Попробуйте ещё раз.';
          });
          return;
        }
      } catch (_) {
        // Сетевые ошибки не прерывают опрос.
      }
    }
    if (mounted && _maxWaiting) {
      setState(() {
        _maxWaiting = false;
        _maxError = 'Время ожидания истекло. Попробуйте ещё раз.';
      });
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _loading = true;
    });
    final state = context.read<AppState>();

    try {
      if (_isForgot) {
        final email = _emailCtrl.text.trim();
        if (!_validEmail(email)) {
          setState(() {
            _error = 'Введите корректный email';
            _loading = false;
          });
          return;
        }
        try {
          await state.forgotPassword(email);
        } catch (e) {
          if (!_isNetworkError(e)) rethrow;
        }
        if (!mounted) return;
        setState(() {
          _forgotSent = email;
          _loading = false;
        });
        return;
      }

      if (_isSignUp) {
        final name = _nameCtrl.text.trim();
        final email = _emailCtrl.text.trim();
        final password = _passwordCtrl.text;
        if (name.length < 2) {
          setState(() {
            _error = 'Введите имя (минимум 2 символа)';
            _loading = false;
          });
          return;
        }
        if (!_validEmail(email)) {
          setState(() {
            _error = 'Введите корректный email';
            _loading = false;
          });
          return;
        }
        if (password.length < 8) {
          setState(() {
            _error = 'Пароль должен быть не менее 8 символов';
            _loading = false;
          });
          return;
        }
        if (_accountType == 'company' && _companyNameCtrl.text.trim().length < 2) {
          setState(() {
            _error = 'Введите название компании';
            _loading = false;
          });
          return;
        }
        try {
          final needsVerify = await state.signUp(
            name: name,
            email: email,
            password: password,
            phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
            accountType: _accountType,
            company: _accountType == 'company'
                ? {
                    'name': _companyNameCtrl.text.trim(),
                    if (_companyInnCtrl.text.trim().isNotEmpty) 'inn': _companyInnCtrl.text.trim(),
                    if (_companySiteCtrl.text.trim().isNotEmpty) 'website': _companySiteCtrl.text.trim(),
                    if (_companyDescCtrl.text.trim().isNotEmpty) 'description': _companyDescCtrl.text.trim(),
                  }
                : null,
          );
          if (!mounted) return;
          if (needsVerify) {
            setState(() {
              _verifyEmail = email;
              _loading = false;
            });
            _startCooldown();
          } else {
            showOkiToast(context, _accountType == 'company' ? 'Аккаунт создан! Компания отправлена на модерацию.' : 'Аккаунт создан! Добро пожаловать.');
            _goAfterAuth();
          }
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _error = _isNetworkError(e) ? 'Нет подключения к серверу. Проверьте интернет и попробуйте ещё раз.' : errorMessage(e);
            _loading = false;
          });
          return;
        }
        return;
      }

      // Вход
      final email = _emailCtrl.text.trim();
      final password = _passwordCtrl.text;
      if (!_validEmail(email)) {
        setState(() {
          _error = 'Введите корректный email';
          _loading = false;
        });
        return;
      }
      if (password.isEmpty) {
        setState(() {
          _error = 'Введите пароль';
          _loading = false;
        });
        return;
      }
      try {
        await state.signIn(email, password);
        if (!mounted) return;
        showOkiToast(context, 'Вы вошли в систему');
        _goAfterAuth();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _error = _isNetworkError(e) ? 'Нет подключения к серверу. Проверьте интернет и попробуйте ещё раз.' : errorMessage(e);
          _loading = false;
        });
        return;
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _verify() async {
    final email = _verifyEmail;
    if (email == null) return;
    final code = _codeCtrl.text.trim();
    if (code.length < 4) {
      setState(() => _error = 'Введите код из письма');
      return;
    }
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      await context.read<AppState>().verifyEmail(email, code);
      if (!mounted) return;
      showOkiToast(context, 'Email подтверждён! Добро пожаловать.');
      _goAfterAuth();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _resend() async {
    final email = _verifyEmail;
    if (email == null || _cooldown > 0) return;
    setState(() => _error = null);
    try {
      await context.read<AppState>().resendCode(email);
      if (!mounted) return;
      showOkiToast(context, 'Новый код отправлен на ваш email');
      _startCooldown();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = errorMessage(e));
    }
  }

  bool _validEmail(String value) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);

  @override
  Widget build(BuildContext context) {
    final c = context.oki;
    final title = _verifyEmail != null
        ? 'Подтверждение email'
        : _isSignUp
            ? 'Регистрация'
            : _isForgot
                ? 'Восстановление пароля'
                : 'Вход';
    return AppShell(
      activePath: _isSignUp ? '/signup' : _isForgot ? '/forgot' : '/signin',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(OkiMetrics.pagePadding, 0, OkiMetrics.pagePadding, 28),
        children: [
          const SizedBox(height: 22),
          _card(c, title),
        ],
      ),
    );
  }

  Widget _card(OkiColors c, String title) {
    return Container(
      padding: EdgeInsets.all(_isSignUp && _accountType == 'company' ? 16 : 20),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.outline),
      ),
      child: _verifyEmail != null ? _verifyView(c) : _isForgot ? _forgotView(c) : _formView(c),
    );
  }

  // ─────────────────────────── Форма входа/регистрации ───────────────────────────

  Widget _formView(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _isSignUp ? 'Создать аккаунт' : 'Вход в систему',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.7, height: 1.2, color: c.text),
        ),
        const SizedBox(height: 6),
        Text(
          _isSignUp ? 'Зарегистрируйтесь, чтобы размещать объявления' : 'Войдите в личный кабинет',
          style: TextStyle(fontSize: 13.5, height: 1.45, color: c.muted),
        ),
        const SizedBox(height: 18),
        if (_isSignUp) ...[
          Text('Тип аккаунта', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
          const SizedBox(height: 7),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.outline.withValues(alpha: 0.6))),
            child: Row(
              children: [
                Expanded(child: _segmentedOption(c, id: 'individual', icon: Icons.person_outline_rounded, label: 'Физ. лицо')),
                Expanded(child: _segmentedOption(c, id: 'company', icon: Icons.apartment_rounded, label: 'Компания')),
              ],
            ),
          ),
          const SizedBox(height: 14),
          OkiLabeledField(
            label: 'Имя *',
            child: TextField(
              controller: _nameCtrl,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(hintText: 'Как вас зовут', prefixIcon: Icon(Icons.person_outline_rounded, size: 19)),
            ),
          ),
          const SizedBox(height: 13),
        ],
        OkiLabeledField(
          label: 'Email *',
          child: TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            decoration: const InputDecoration(hintText: 'email@example.com', prefixIcon: Icon(Icons.mail_outline_rounded, size: 19)),
          ),
        ),
        if (_isSignUp) ...[
          const SizedBox(height: 13),
          OkiLabeledField(
            label: 'Телефон',
            optional: true,
            child: TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(hintText: '+7 900 000-00-00', prefixIcon: Icon(Icons.phone_outlined, size: 19)),
            ),
          ),
          if (_accountType == 'company') ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(color: c.low, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.outline.withValues(alpha: 0.7))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Данные компании', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text)),
                  const SizedBox(height: 12),
                  OkiLabeledField(
                    label: 'Название компании *',
                    child: TextField(
                      controller: _companyNameCtrl,
                      decoration: const InputDecoration(hintText: 'ООО «Пример»'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OkiLabeledField(
                    label: 'ИНН / ОГРН',
                    optional: true,
                    child: TextField(
                      controller: _companyInnCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(hintText: 'ИНН или ОГРН'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OkiLabeledField(
                    label: 'Сайт',
                    optional: true,
                    child: TextField(
                      controller: _companySiteCtrl,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(hintText: 'https://example.com'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OkiLabeledField(
                    label: 'Описание',
                    optional: true,
                    child: TextField(
                      controller: _companyDescCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(hintText: 'Кратко о вашей компании'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
        const SizedBox(height: 13),
        OkiLabeledField(
          label: 'Пароль *',
          child: TextField(
            controller: _passwordCtrl,
            obscureText: _obscure,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: _isSignUp ? 'Минимум 8 символов' : 'Ваш пароль',
              prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 19, color: c.muted),
                tooltip: _obscure ? 'Показать пароль' : 'Скрыть пароль',
              ),
            ),
          ),
        ),
        if (!_isSignUp) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: InkWell(
              onTap: () => Navigator.of(context).pushReplacementNamed('/forgot'),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                child: Text('Забыли пароль?', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.primary)),
              ),
            ),
          ),
        ],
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
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_isSignUp ? 'Зарегистрироваться' : 'Войти'),
                    const SizedBox(width: 7),
                    const Icon(Icons.arrow_forward_rounded, size: 17),
                  ],
                ),
        ),
        const SizedBox(height: 14),
        if (!_isSignUp && !_isForgot) ...[
          Row(
            children: [
              Expanded(child: Divider(color: c.outline.withValues(alpha: 0.6))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text('или', style: TextStyle(fontSize: 11.5, color: c.muted)),
              ),
              Expanded(child: Divider(color: c.outline.withValues(alpha: 0.6))),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _maxBusy || _maxWaiting ? null : _startMaxAuth,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            icon: _maxBusy
                ? SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: c.primary))
                : const Icon(Icons.chat_bubble_outline_rounded, size: 18),
            label: Text(
              _maxBusy
                  ? 'Открываем MAX…'
                  : (_maxWaiting ? 'Ожидаем подтверждение в MAX…' : 'Войти через MAX'),
            ),
          ),
          if (_maxWaiting) ...[
            const SizedBox(height: 4),
            Center(
              child: TextButton(
                onPressed: () => setState(() => _maxWaiting = false),
                child: const Text('Отмена'),
              ),
            ),
          ],
          if (_maxError != null) ...[
            const SizedBox(height: 8),
            Text(_maxError!, style: TextStyle(fontSize: 12.5, height: 1.4, color: c.error)),
          ],
        ],
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: _isSignUp
              ? [
                  Text('Уже есть аккаунт? ', style: TextStyle(fontSize: 13, color: c.muted)),
                  InkWell(
                    onTap: () => Navigator.of(context).pushReplacementNamed('/signin'),
                    child: Text('Войти', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primary)),
                  ),
                ]
              : [
                  Text('Нет аккаунта? ', style: TextStyle(fontSize: 13, color: c.muted)),
                  InkWell(
                    onTap: () => Navigator.of(context).pushReplacementNamed('/signup'),
                    child: Text('Регистрация', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primary)),
                  ),
                ],
        ),
      ],
    );
  }

  Widget _segmentedOption(OkiColors c, {required String id, required IconData icon, required String label}) {
    final selected = _accountType == id;
    return Material(
      color: selected ? c.card : Colors.transparent,
      borderRadius: BorderRadius.circular(11),
      elevation: selected && !c.isDark ? 1 : 0,
      shadowColor: Colors.black.withValues(alpha: 0.12),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: () => setState(() => _accountType = id),
        child: Container(
          height: 40,
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: selected ? c.primary : c.muted),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? c.text : c.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────── Восстановление пароля ───────────────────────────

  Widget _forgotView(OkiColors c) {
    if (_forgotSent != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: c.primaryContainer, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Icon(Icons.mark_email_read_outlined, size: 26, color: c.onContainer),
          ),
          const SizedBox(height: 14),
          Text('Проверьте почту', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: c.text)),
          const SizedBox(height: 8),
          Text(
            'Если аккаунт с адресом $_forgotSent существует, мы отправили на него ссылку для восстановления пароля. Ссылка действует 15 минут.',
            style: TextStyle(fontSize: 13.5, height: 1.5, color: c.muted),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () => Navigator.of(context).pushReplacementNamed('/signin'),
            child: const Text('Вернуться ко входу'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Забыли пароль?', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.7, height: 1.2, color: c.text)),
        const SizedBox(height: 6),
        Text(
          'Укажите email, на который зарегистрирован аккаунт. Мы отправим ссылку для сброса пароля.',
          style: TextStyle(fontSize: 13.5, height: 1.45, color: c.muted),
        ),
        const SizedBox(height: 18),
        OkiLabeledField(
          label: 'Email *',
          child: TextField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(hintText: 'email@example.com', prefixIcon: Icon(Icons.mail_outline_rounded, size: 19)),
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
              : const Text('Отправить ссылку'),
        ),
        const SizedBox(height: 14),
        Center(
          child: InkWell(
            onTap: () => Navigator.of(context).pushReplacementNamed('/signin'),
            child: Text('Вспомнили пароль? Войти', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primary)),
          ),
        ),
      ],
    );
  }

  // ─────────────────────────── Подтверждение e-mail ───────────────────────────

  Widget _verifyView(OkiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(15)),
              alignment: Alignment.center,
              child: Icon(Icons.verified_user_outlined, size: 24, color: c.onContainer),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Подтвердите email', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.text)),
                  const SizedBox(height: 4),
                  Text.rich(
                    TextSpan(
                      text: 'Мы отправили код на ',
                      style: TextStyle(fontSize: 13, height: 1.45, color: c.muted),
                      children: [
                        TextSpan(text: _verifyEmail, style: TextStyle(color: c.text, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        OkiLabeledField(
          label: 'Код из письма',
          hint: 'Код действителен 15 минут',
          child: TextField(
            controller: _codeCtrl,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 6,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: 8, color: c.text),
            decoration: const InputDecoration(hintText: '000000', counterText: ''),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _errorBox(c, _error!),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _loading ? null : _verify,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: _loading
              ? SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: c.onPrimary))
              : const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [Text('Подтвердить email'), SizedBox(width: 7), Icon(Icons.arrow_forward_rounded, size: 17)],
                ),
        ),
        const SizedBox(height: 14),
        Center(
          child: _cooldown > 0
              ? Text('Отправить повторно через $_cooldown сек', style: TextStyle(fontSize: 13, color: c.muted))
              : InkWell(
                  onTap: _resend,
                  child: Text('Отправить повторно', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.primary)),
                ),
        ),
        const SizedBox(height: 10),
        Center(
          child: TextButton.icon(
            onPressed: () {
              setState(() {
                _verifyEmail = null;
                _error = null;
                _codeCtrl.clear();
              });
            },
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: const Text('Изменить данные'),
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
}
