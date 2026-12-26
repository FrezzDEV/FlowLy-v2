import '../../core/theme/flowly_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/firebase/flowly_firebase.dart';
import '../../core/data/api/flowly_api_service.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _obscurePassword = true;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String _authError(FirebaseAuthException error) {
    switch (error.code) {
      case 'email-already-in-use':
        return 'Аккаунт с этой почтой уже существует.';
      case 'invalid-email':
        return 'Некорректный адрес электронной почты.';
      case 'weak-password':
        return 'Пароль слишком простой. Используйте не менее 8 символов.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Неверная почта или пароль.';
      case 'too-many-requests':
        return 'Слишком много попыток. Попробуйте позже.';
      case 'network-request-failed':
        return 'Нет соединения. Проверьте интернет.';
      case 'operation-not-allowed':
        return 'В Firebase Console не включён вход по Email/Password.';
      default:
        return error.message ?? 'Не удалось выполнить запрос Firebase.';
    }
  }

  String _apiUsername(String email) {
    final raw = email.split('@').first.toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_.-]'), '_');
    final base = raw.length >= 2 ? raw : 'flowly_user';
    final suffix = DateTime.now().microsecondsSinceEpoch.toString();
    final suffixPart = suffix.substring(suffix.length - 6);
    final prefixLength = 32 - suffixPart.length - 1;
    final prefix = base.substring(0, base.length < prefixLength ? base.length : prefixLength);
    return '${prefix}_${suffixPart}';
  }

  Future<void> _submit(FirebaseAuth auth) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    final email = _email.text.trim();
    final password = _password.text;
    try {
      if (_register) {
        final credential = await auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        final displayName = _name.text.trim();
        if (displayName.isNotEmpty) {
          await credential.user?.updateDisplayName(displayName);
        }
        var notice = 'Аккаунт создан.';
        try {
          await credential.user?.sendEmailVerification();
          notice = 'Аккаунт создан. Ссылка для подтверждения отправлена на почту.';
        } catch (_) {
          notice = 'Аккаунт создан. Подтверждение почты можно отправить позже.';
        }
        if (FlowLyApiService.instance.isConfigured) {
          try {
            await FlowLyApiService.instance.upgradeAnonymous(
              email: email,
              username: _apiUsername(email),
              password: password,
            );
            notice = '$notice История прослушивания привязана к аккаунту FlowLy.';
          } catch (error) {
            notice = '$notice Не удалось привязать историю рекомендаций: $error';
          }
        }
        _notice = notice;
      } else {
        await auth.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
        if (FlowLyApiService.instance.isConfigured) {
          try {
            await FlowLyApiService.instance.login(email: email, password: password);
            _notice = 'История рекомендаций синхронизирована с аккаунтом.';
          } catch (_) {
            // Older Firebase accounts may not yet exist in FlowLy API.
            try {
              await FlowLyApiService.instance.upgradeAnonymous(
                email: email,
                username: _apiUsername(email),
                password: password,
              );
              _notice = 'Гостевая история привязана к аккаунту FlowLy.';
            } catch (error) {
              _notice = 'Вход выполнен, но синхронизация рекомендаций не подключилась: $error';
            }
          }
        }
      }
    } on FirebaseAuthException catch (error) {
      _error = _authError(error);
    } catch (_) {
      _error = 'Не удалось связаться с Firebase. Попробуйте ещё раз.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut(FirebaseAuth auth) async {
    setState(() => _busy = true);
    try {
      await FlowLyApiService.instance.resetToAnonymous();
    } catch (_) {
      // Firebase sign-out must remain possible if the recommendation API is down.
    }
    try {
      await auth.signOut();
    } finally {
      if (mounted) setState(() {
        _busy = false;
        _notice = null;
        _error = null;
      });
    }
  }

  Future<void> _resetPassword(FirebaseAuth auth) async {
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _error = 'Сначала укажите корректную почту.';
        _notice = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await auth.sendPasswordResetEmail(email: email);
      _notice = 'Письмо для сброса пароля отправлено.';
    } on FirebaseAuthException catch (error) {
      _error = _authError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = FlowLyFirebase.auth;
    return Scaffold(
      backgroundColor: FlowLyUi.background,
      appBar: AppBar(
        title: const Text('Аккаунт FlowLy'),
        backgroundColor: FlowLyUi.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
              child: auth == null
                  ? _buildFirebaseSetupNotice()
                  : StreamBuilder<User?>(
                      stream: auth.authStateChanges(),
                      builder: (context, snapshot) {
                        final user = snapshot.data;
                        if (user != null) return _buildSignedIn(user, auth);
                        return _buildForm(auth);
                      },
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFirebaseSetupNotice() => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 42, color: Colors.white70),
          const SizedBox(height: 18),
          const Text(
            'Firebase ещё не подключён',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          const Text(
            'Добавьте параметры Android-приложения Firebase в GitHub Actions Secrets. После этого регистрация и вход будут доступны.',
            style: TextStyle(color: Color(0xFFB8BBC2), height: 1.5),
          ),
          const SizedBox(height: 18),
          ...const [
            'FLOWLY_FIREBASE_API_KEY',
            'FLOWLY_FIREBASE_APP_ID',
            'FLOWLY_FIREBASE_MESSAGING_SENDER_ID',
            'FLOWLY_FIREBASE_PROJECT_ID',
          ].map(
            (key) => Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: SelectableText(
                key,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
        ],
      );

  Widget _buildSignedIn(User user, FirebaseAuth auth) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircleAvatar(
            radius: 34,
            backgroundColor: Color(0xFF24262B),
            child: Icon(Icons.person_rounded, size: 34, color: Colors.white),
          ),
          const SizedBox(height: 16),
          const Text(
            'Вы вошли в FlowLy',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            user.displayName?.isNotEmpty == true
                ? user.displayName!
                : user.email ?? 'Пользователь',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFB8BBC2)),
          ),
          if (_notice != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(_notice!, textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFB8BBC2), fontSize: 12)),
            ),
          ],
          if (user.email != null) ...[
            const SizedBox(height: 5),
            Text(
              user.emailVerified ? 'Почта подтверждена' : 'Почта не подтверждена',
              style: TextStyle(
                color: user.emailVerified ? Colors.white : const Color(0xFFB8BBC2),
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 26),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _busy ? null : () => _signOut(auth),
              child: const Text('Выйти из аккаунта'),
            ),
          ),
        ],
      );

  Widget _buildForm(FirebaseAuth auth) => Form(
        key: _formKey,
        child: ListView(
          children: [
            const SizedBox(height: 12),
            Text(
              _register ? 'Создать аккаунт' : 'Войти в аккаунт',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'Рекомендации работают без регистрации. Аккаунт нужен для синхронизации истории между устройствами.',
              style: TextStyle(color: Color(0xFFB8BBC2)),
            ),
            const SizedBox(height: 28),
            if (_register) ...[
              _field(
                controller: _name,
                label: 'Имя',
                icon: Icons.person_outline_rounded,
                validator: (_) => null,
              ),
              const SizedBox(height: 14),
            ],
            _field(
              controller: _email,
              label: 'Электронная почта',
              icon: Icons.mail_outline_rounded,
              keyboardType: TextInputType.emailAddress,
              validator: (value) {
                final email = value?.trim() ?? '';
                if (!email.contains('@') || email.startsWith('@')) {
                  return 'Введите корректную почту';
                }
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              obscureText: _obscurePassword,
              validator: (value) {
                final minimumLength = _register ? 8 : 6;
                if ((value ?? '').length < minimumLength) {
                  return 'Минимум $minimumLength символов';
                }
                return null;
              },
              decoration: InputDecoration(
                labelText: 'Пароль',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  onPressed: () => setState(
                    () => _obscurePassword = !_obscurePassword,
                  ),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            if (!_register)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : () => _resetPassword(auth),
                  child: const Text('Забыли пароль?'),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: Color(0xFFFF7777), fontSize: 13),
              ),
            ],
            if (_notice != null) ...[
              const SizedBox(height: 8),
              Text(
                _notice!,
                style: const TextStyle(color: Color(0xFFB8BBC2), fontSize: 13),
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _busy ? null : () => _submit(auth),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                ),
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : Text(_register ? 'Зарегистрироваться' : 'Войти'),
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _register = !_register;
                        _error = null;
                        _notice = null;
                      }),
              child: Text(
                _register
                    ? 'Уже есть аккаунт? Войти'
                    : 'Нет аккаунта? Зарегистрироваться',
              ),
            ),
          ],
        ),
      );

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required String? Function(String?) validator,
    TextInputType? keyboardType,
  }) =>
      TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        validator: validator,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon),
        ),
      );
}
