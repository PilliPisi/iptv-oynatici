import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'xtream.dart';

/// Giriş bilgisi, favoriler ve son izlenenleri saklar.
class Store extends ChangeNotifier {
  final SharedPreferences _p;
  Account? account;
  final Set<int> favorites = {};
  final List<int> recents = [];

  Store._(this._p);

  static Future<Store> load() async {
    final s = Store._(await SharedPreferences.getInstance());
    final raw = s._p.getString('account');
    if (raw != null) {
      try {
        s.account = Account.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    s.favorites.addAll(
        (s._p.getStringList('favorites') ?? []).map(int.tryParse).whereType<int>());
    s.recents.addAll(
        (s._p.getStringList('recents') ?? []).map(int.tryParse).whereType<int>());
    return s;
  }

  Future<void> setAccount(Account? a) async {
    account = a;
    if (a == null) {
      await _p.remove('account');
    } else {
      await _p.setString('account', jsonEncode(a.toJson()));
    }
    notifyListeners();
  }

  bool isFav(int id) => favorites.contains(id);

  Future<void> toggleFav(int id) async {
    if (!favorites.remove(id)) favorites.add(id);
    await _p.setStringList('favorites', favorites.map((e) => '$e').toList());
  }

  Future<void> addRecent(int id) async {
    recents.remove(id);
    recents.insert(0, id);
    if (recents.length > 30) recents.removeRange(30, recents.length);
    await _p.setStringList('recents', recents.map((e) => '$e').toList());
  }
}

/// Kanal listesini cihaza kaydeder; uygulama ikinci açılışta listeyi anında gösterir.
class DiskCache {
  static Future<File> _file(String name) async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}${Platform.pathSeparator}$name.json');
  }

  static Future<String?> read(String name) async {
    try {
      final f = await _file(name);
      if (await f.exists()) return await f.readAsString();
    } catch (_) {}
    return null;
  }

  static Future<void> write(String name, String body) async {
    try {
      await (await _file(name)).writeAsString(body);
    } catch (_) {}
  }
}
