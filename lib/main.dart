import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'intro.dart';
import 'perf.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  if (Platform.isAndroid) {
    kLite = true;
    try {
      kTv = await const MethodChannel('aybk/device').invokeMethod<bool>('isTv') ??
          false;
    } catch (_) {}
    // Sınırlı belleği olan TV kutuları için resim önbelleği küçük tutulur.
    PaintingBinding.instance.imageCache
      ..maximumSize = 150
      ..maximumSizeBytes = 60 << 20;
  }
  final store = await Store.load();
  runApp(App(store: store));
}

class App extends StatefulWidget {
  final Store store;
  const App({super.key, required this.store});

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  bool _intro = true;
  Store get store => widget.store;

  /// TV'de (geniş Android ekran) arayüz 1280 birimlik sanal genişliğe göre
  /// çizilir; böylece butonlar ve yazılar küçülür, üst üste binmez.
  Widget _tvScale(BuildContext context, Widget child) {
    if (!kTv) return child;
    final mq = MediaQuery.of(context);
    final w = mq.size.width;
    const vw = 1280.0;
    final vh = mq.size.height * vw / w;
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox(
        width: vw,
        height: vh,
        child: MediaQuery(
          data: mq.copyWith(
            size: Size(vw, vh),
            padding: EdgeInsets.zero,
            viewPadding: EdgeInsets.zero,
            viewInsets: EdgeInsets.zero,
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // TV kumandası: Tamam / A tuşu = seç, yön tuşları = gezin.
      shortcuts: {
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.gameButtonA):
            const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.numpadEnter):
            const ActivateIntent(),
      },
      builder: (context, child) => Stack(
        fit: StackFit.expand,
        children: [
          _tvScale(context, child ?? const SizedBox.shrink()),
          if (_intro)
            IntroOverlay(onDone: () {
              if (mounted) setState(() => _intro = false);
            }),
        ],
      ),
      title: 'IPTV Oynatıcı',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final a = store.account;
          if (a == null) return LoginScreen(store: store);
          return HomeScreen(key: ValueKey('${a.server}|${a.username}'), store: store);
        },
      ),
    );
  }
}
