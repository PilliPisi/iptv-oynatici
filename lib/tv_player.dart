import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'perf.dart';
import 'play_item.dart';
import 'screens/player_screen.dart';
import 'store.dart';
import 'xtream.dart';

const _ch = MethodChannel('aybk/player');

/// TV'de de uygulamanın kendi oynatıcısı (Windows ile aynı arayüz) kullanılır.
/// Eski Android yerel oynatıcıya dönmek için true yapın.
const bool kTvNativePlayer = false;

/// Oynatmayı başlatır: TV'de Android'in kendi oynatıcısı, diğerlerinde uygulamanın oynatıcısı.
Future<void> startPlayback(
  BuildContext context, {
  required XtreamClient client,
  required Store store,
  required int count,
  required PlayItem Function(int) itemAt,
  required int index,
}) async {
  if (kTvNativePlayer && kTv && Platform.isAndroid) {
    try {
      await _playOnTv(store, count, itemAt, index);
      return;
    } catch (_) {
      // Yerel oynatıcı açılamazsa uygulamanın kendi oynatıcısına düşer.
    }
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => PlayerScreen(
      client: client,
      store: store,
      count: count,
      itemAt: itemAt,
      index: index,
    ),
  ));
}

Future<void> _playOnTv(
    Store store, int count, PlayItem Function(int) itemAt, int index) async {
  final items = <Map<String, dynamic>>[];
  final built = <PlayItem>[];
  for (var i = 0; i < count; i++) {
    final it = itemAt(i);
    built.add(it);
    var start = 0;
    if (!it.isLive && store.watchOf(it.key) == Watch.partial) {
      start = store.progress[it.key]?.pos ?? 0;
    }
    items.add({
      'urls': it.urls,
      'title': it.title,
      'sub': it.subtitle,
      'live': it.isLive,
      'start': start,
    });
  }
  final res = await _ch.invokeMethod<String>(
      'play', jsonEncode({'items': items, 'index': index}));
  if (res == null || res.isEmpty) return;
  final j = jsonDecode(res) as Map<String, dynamic>;
  final prog = (j['prog'] as Map?) ?? const {};
  for (final e in prog.entries) {
    final i = int.tryParse(e.key.toString());
    final v = e.value as List;
    if (i == null || i < 0 || i >= built.length) continue;
    await store.saveProgress(built[i].key, Duration(milliseconds: (v[0] as num).toInt()),
        Duration(milliseconds: (v[1] as num).toInt()), built[i].snap);
  }
  for (final x in (j['live'] as List? ?? const [])) {
    final i = (x as num).toInt();
    if (i >= 0 && i < built.length) await store.bumpLive(built[i].key);
  }
  for (final x in (j['tr'] as List? ?? const [])) {
    final i = (x as num).toInt();
    if (i < 0 || i >= built.length) continue;
    final sid = built[i].snap['sid'];
    await store.markTrSub(sid is num ? 'series:${sid.toInt()}' : built[i].key);
  }
}
