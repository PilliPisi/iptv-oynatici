import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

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

class App extends StatelessWidget {
  final Store store;
  const App({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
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
