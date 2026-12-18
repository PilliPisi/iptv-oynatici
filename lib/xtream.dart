import 'dart:convert';

import 'package:http/http.dart' as http;

/// Küçük harfe çevirir ve Türkçe karakterleri sadeleştirir (arama için).
String normalizeText(String s) {
  const map = {
    'İ': 'i', 'I': 'i', 'ı': 'i', 'Ş': 's', 'ş': 's', 'Ğ': 'g', 'ğ': 'g',
    'Ü': 'u', 'ü': 'u', 'Ö': 'o', 'ö': 'o', 'Ç': 'c', 'ç': 'c',
  };
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    b.write(map[ch] ?? ch.toLowerCase());
  }
  return b.toString();
}

String _s(dynamic v) => v == null ? '' : v.toString().trim();

class Account {
  final String server;
  final String username;
  final String password;

  const Account({
    required this.server,
    required this.username,
    required this.password,
  });

  static String normalizeServer(String s) {
    var v = s.trim();
    if (!v.startsWith('http://') && !v.startsWith('https://')) {
      v = 'http://$v';
    }
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  String get cacheKey =>
      '$server|$username'.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_');

  Map<String, dynamic> toJson() =>
      {'server': server, 'username': username, 'password': password};

  factory Account.fromJson(Map<String, dynamic> j) => Account(
        server: _s(j['server']),
        username: _s(j['username']),
        password: _s(j['password']),
      );
}

class ChannelCategory {
  final String id;
  final String name;
  const ChannelCategory(this.id, this.name);
}

class Channel {
  final int id;
  final String name;
  final String logo;
  final String categoryId;
  final String search;

  Channel({
    required this.id,
    required this.name,
    required this.logo,
    required this.categoryId,
  }) : search = normalizeText(name);
}

List<Channel> parseChannels(String body) {
  final data = jsonDecode(body);
  if (data is! List) return [];
  final out = <Channel>[];
  for (final e in data) {
    if (e is! Map) continue;
    final id = int.tryParse(_s(e['stream_id']));
    if (id == null) continue;
    out.add(Channel(
      id: id,
      name: _s(e['name']),
      logo: _s(e['stream_icon']),
      categoryId: _s(e['category_id']),
    ));
  }
  return out;
}

List<ChannelCategory> parseCategories(String body) {
  final data = jsonDecode(body);
  if (data is! List) return [];
  final out = <ChannelCategory>[];
  for (final e in data) {
    if (e is! Map) continue;
    final id = _s(e['category_id']);
    if (id.isEmpty) continue;
    out.add(ChannelCategory(id, _s(e['category_name'])));
  }
  return out;
}

class XtreamClient {
  final Account account;
  XtreamClient(this.account);

  Uri _api(String action) {
    final base = Uri.parse('${account.server}/player_api.php');
    return base.replace(queryParameters: {
      'username': account.username,
      'password': account.password,
      if (action.isNotEmpty) 'action': action,
    });
  }

  Future<String> fetch(String action) async {
    final res = await http.get(_api(action)).timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) {
      throw Exception('Sunucu ${res.statusCode} cevabı verdi');
    }
    return utf8.decode(res.bodyBytes);
  }

  /// Giriş bilgilerini sunucuda dener. Hata olursa Exception fırlatır.
  Future<void> login() async {
    final body = await fetch('');
    dynamic data;
    try {
      data = jsonDecode(body);
    } catch (_) {
      throw Exception('Sunucudan beklenen cevap gelmedi. Adresi kontrol et.');
    }
    final info = (data is Map) ? data['user_info'] : null;
    final auth = (info is Map) ? _s(info['auth']) : '';
    if (auth != '1') {
      throw Exception('Kullanıcı adı veya şifre hatalı.');
    }
  }

  String streamUrl(Channel c, {String ext = 'm3u8'}) {
    final u = Uri.encodeComponent(account.username);
    final p = Uri.encodeComponent(account.password);
    return '${account.server}/live/$u/$p/${c.id}.$ext';
  }
}
