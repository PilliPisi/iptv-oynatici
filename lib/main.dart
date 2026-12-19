import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'intro.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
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
          child ?? const SizedBox.shrink(),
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
