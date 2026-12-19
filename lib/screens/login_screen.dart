import 'package:flutter/material.dart';

import '../store.dart';
import '../widgets.dart';
import '../xtream.dart';

class LoginScreen extends StatefulWidget {
  final Store store;
  const LoginScreen({super.key, required this.store});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _server = TextEditingController();
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_server.text.trim().isEmpty ||
        _user.text.trim().isEmpty ||
        _pass.text.isEmpty) {
      setState(() => _error = 'Üç alanı da doldur.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final acc = Account(
      server: Account.normalizeServer(_server.text),
      username: _user.text.trim(),
      password: _pass.text,
    );
    try {
      await XtreamClient(acc).login();
      await widget.store.setAccount(acc);
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      if (mounted) {
        setState(() => _error = msg.contains('SocketException') ||
                msg.contains('TimeoutException') ||
                msg.contains('ClientException')
            ? 'Sunucuya ulaşılamadı. Adresi ve internetini kontrol et.'
            : msg);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: AybkMark()),
                const SizedBox(height: 28),
                TvField(child: TextField(
                  controller: _server,
                  autofocus: true,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                      hintText: 'Sunucu adresi (örn. http://sunucu.com:8080)'),
                )),
                const SizedBox(height: 12),
                TvField(child: TextField(
                  controller: _user,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(hintText: 'Kullanıcı adı'),
                )),
                const SizedBox(height: 12),
                TvField(child: TextField(
                  controller: _pass,
                  obscureText: true,
                  onSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(hintText: 'Şifre'),
                )),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.redAccent)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16))
                      .copyWith(
                    side: WidgetStateProperty.resolveWith((s) =>
                        s.contains(WidgetState.focused)
                            ? const BorderSide(color: Colors.white, width: 3)
                            : null),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Giriş yap'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
