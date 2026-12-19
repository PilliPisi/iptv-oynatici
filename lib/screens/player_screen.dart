import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../ai_subtitle.dart';
import '../play_item.dart';
import '../store.dart';
import '../perf.dart';
import '../theme.dart';
import '../widgets.dart';
import '../xtream.dart';

const _fsChannel = MethodChannel('com.alexmercerind/media_kit_video');

class PlayerScreen extends StatefulWidget {
  final XtreamClient client;
  final Store store;
  final int count;
  final PlayItem Function(int) itemAt;
  final int index;

  const PlayerScreen({
    super.key,
    required this.client,
    required this.store,
    required this.count,
    required this.itemAt,
    required this.index,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  // Büyük ara bellek: hızlı internette yüksek bitrate'li yayınlar takılmadan oynar.
  late final Player _player = Player(
    configuration: PlayerConfiguration(
        bufferSize: (Platform.isAndroid ? 32 : 128) * 1024 * 1024),
  );
  late final VideoController _video = VideoController(_player);
  final FocusNode _root = FocusNode();
  final List<StreamSubscription> _subs = [];

  late int _index;
  late PlayItem _item;
  int _urlIdx = 0;
  bool _controls = false;
  bool _title = true;
  bool _fullscreen = false;
  String? _error;
  int _retries = 0;
  late double _volume;
  double _volumeBeforeMute = 100;
  Timer? _hideControlsTimer;
  Timer? _hideTitleTimer;
  Timer? _saveTimer;

  // AI Altyazı: seçili (İngilizce) altyazı satırı Türkçeye çevrilip gösterilir.
  final AiTranslator _ai = AiTranslator();
  bool _aiOn = false;
  String _aiText = '';
  String _aiNote = '';
  int _aiSeq = 0;
  Tracks _tracks = const Tracks();
  Track _track = const Track();

  bool get _desktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  bool get _mobile => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _index = widget.index;
    _item = widget.itemAt(_index);
    _volume = widget.store.volume;
    kPlayerOpen = true;
    if (_mobile) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    _subs.add(_player.stream.error.listen((_) {
      if (!mounted) return;
      if (_urlIdx + 1 < _item.urls.length) {
        _open(_index, urlIdx: _urlIdx + 1);
      } else {
        setState(() => _error = 'Yayın açılamadı');
      }
    }));
    _subs.add(_player.stream.completed.listen((done) {
      if (!done || !mounted) return;
      if (_item.isLive) {
        // Canlı yayın koptuysa kendiliğinden yeniden bağlan.
        if (_error != null || _retries >= 3) return;
        _retries++;
        Future.delayed(const Duration(seconds: 1), () {
          if (mounted) _open(_index, urlIdx: _urlIdx);
        });
      } else {
        _markDone();
        if (_autoNext && _index + 1 < widget.count) _open(_index + 1);
      }
    }));
    _subs.add(_player.stream.position.listen((p) {
      if (p > const Duration(seconds: 2)) _retries = 0;
      if (_item.isLive && p > const Duration(seconds: 8) && _hitKey != _item.key) {
        _hitKey = _item.key;
        widget.store.bumpLive(_item.key);
      }
    }));
    _tracks = _player.state.tracks;
    _track = _player.state.track;
    _subs.add(_player.stream.tracks.listen((t) {
      if (mounted) setState(() => _tracks = t);
      _recordTrSub(t);
      if (_aiOn && _aiNote.isNotEmpty) _aiPickSource();
    }));
    _subs.add(_player.stream.track.listen((t) {
      if (mounted) setState(() => _track = t);
    }));
    _subs.add(_player.stream.subtitle.listen(_onSubtitleLine));
    _saveTimer =
        Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
    _start();
  }

  String? _hitKey;

  Future<void> _start() async {
    await _player.setVolume(_volume);
    if (mounted) await _open(_index);
  }

  /// En yüksek görüntü kalitesi için ayarlar: sunucunun sunduğu en yüksek
  /// bitrate seçilir, büyük ara bellek kullanılır, hiçbir kalite sınırı konmaz.
  Future<void> _tune(bool live) async {
    try {
      final p = _player.platform as dynamic;
      await p.setProperty('user-agent', 'VLC/3.0.20 LibVLC/3.0.20');
      await p.setProperty('hls-bitrate', 'max');
      await p.setProperty('network-timeout', '15');
      await p.setProperty('cache', 'yes');
      final tv = Platform.isAndroid;
      // TV kutularında bellek azdır; büyük ara bellek takılma ve çökme yapar.
      await p.setProperty(
          'demuxer-max-bytes', tv ? '25165824' : '134217728');
      await p.setProperty(
          'demuxer-max-back-bytes', tv ? '4194304' : '67108864');
      await p.setProperty(
          'demuxer-readahead-secs', live ? (tv ? '6' : '10') : (tv ? '20' : '60'));
      await p.setProperty(
          'cache-secs', live ? (tv ? '6' : '10') : (tv ? '20' : '60'));
      if (tv) {
        // Donanım çözücü önce denenir; olmazsa yazılım çözücüye düşer.
        await p.setProperty('hwdec', 'mediacodec,mediacodec-copy');
        // 5.1 / DTS gibi sesler TV'de çalışmazsa sorun olmasın diye stereoya indirilir.
        await p.setProperty('audio-channels', 'stereo');
        await p.setProperty('framedrop', 'vo');
        await p.setProperty('vd-lavc-skiploopfilter', 'nonref');
        await p.setProperty('vd-lavc-fast', 'yes');
        await p.setProperty('vd-lavc-threads', '4');
        await p.setProperty('video-sync', 'audio');
        await p.setProperty('interpolation', 'no');
      }
      await p.setProperty('demuxer-lavf-analyzeduration', '1');
      await p.setProperty('demuxer-lavf-probesize', '2000000');
    } catch (_) {}
  }

  Future<void> _open(int i, {int urlIdx = 0}) async {
    final n = widget.count;
    if (n == 0) return;
    var idx = i;
    if (idx < 0 || idx >= n) {
      if (!_item.isLive) return;
      idx = ((idx % n) + n) % n;
    }
    final changed = idx != _index;
    if (changed) _saveProgress();
    _index = idx;
    _item = widget.itemAt(idx);
    _urlIdx = urlIdx;
    if (changed) _retries = 0;
    if (mounted) setState(() => _error = null);
    _flashTitle();
    await _tune(_item.isLive);
    await _player.open(Media(_item.urls[urlIdx]));
    if (urlIdx == 0 && !_item.isLive) {
      final p = widget.store.progress[_item.key];
      if (p != null && widget.store.watchOf(_item.key) == Watch.partial) {
        _seekWhenReady(Duration(milliseconds: p.pos));
      }
    }
  }

  Future<void> _seekWhenReady(Duration to) async {
    try {
      await _player.stream.duration
          .firstWhere((d) => d > Duration.zero)
          .timeout(const Duration(seconds: 20));
      await _player.seek(to);
    } catch (_) {}
  }

  void _saveProgress() {
    if (_item.isLive) return;
    final dur = _player.state.duration;
    if (dur <= Duration.zero) return;
    widget.store
        .saveProgress(_item.key, _player.state.position, dur, _item.snap);
  }

  void _markDone() {
    final dur = _player.state.duration;
    if (dur > Duration.zero) {
      widget.store.saveProgress(_item.key, dur, dur, _item.snap);
    }
  }

  void _flashTitle() {
    _hideTitleTimer?.cancel();
    if (mounted) setState(() => _title = true);
    _hideTitleTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _title = false);
    });
  }

  void _showControls() {
    setState(() => _controls = true);
    _scheduleHide();
    if (!_item.isLive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controls && !_desktop && !kTv) _seekFocus.requestFocus();
      });
    }
  }

  void _scheduleHide() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(Duration(seconds: _desktop ? 3 : (kTv ? 5 : 8)), () {
      // Duraklatılmışken menü açık kalır.
      if (mounted && !_player.state.playing) {
        _scheduleHide();
      } else {
        _hideControls();
      }
    });
  }

  void _hideControls() {
    if (!mounted) return;
    setState(() => _controls = false);
    _root.requestFocus();
  }

  /// Türkçe altyazı parçası varsa kaydeder; filtre bunu kullanır.
  void _recordTrSub(Tracks t) {
    if (_item.isLive) return;
    final has = t.subtitle.any((s) {
      final l = (s.language ?? '').toLowerCase();
      final ti = (s.title ?? '').toLowerCase();
      return l == 'tr' || l == 'tur' || ti.contains('türk') || ti.contains('turk');
    });
    if (!has) return;
    final sid = _item.snap['sid'];
    widget.store.markTrSub(sid is num ? 'series:${sid.toInt()}' : _item.key);
  }

  // ---- Ses / altyazı seçimi ----

  List<AudioTrack> get _audioTracks => [
        for (final a in _tracks.audio)
          if (a.id != 'auto' && a.id != 'no') a
      ];
  List<SubtitleTrack> get _subTracks => [
        for (final a in _tracks.subtitle)
          if (a.id != 'auto' && a.id != 'no') a
      ];

  void _onSubtitleLine(List<String> lines) {
    if (!_aiOn) return;
    final text = lines.isEmpty ? '' : lines[0].trim();
    final seq = ++_aiSeq;
    if (text.isEmpty) {
      if (mounted) setState(() => _aiText = '');
      return;
    }
    _ai.translate(text).then((tr) {
      if (!mounted || seq != _aiSeq || !_aiOn) return;
      setState(() => _aiText = tr);
    });
  }

  /// AI Altyazı için kaynak olarak İngilizce, yoksa ilk altyazı parçasını seçer.
  void _aiPickSource() {
    final subs = _subTracks;
    if (subs.isEmpty) {
      setState(() => _aiNote = _tracks.subtitle.isEmpty
          ? 'Altyazı parçaları aranıyor…'
          : 'Bu yayında çevrilecek altyazı yok.');
      return;
    }
    final cur = _track.subtitle;
    final curOk = subs.any((t) => t.id == cur.id);
    if (!curOk) {
      final en = subs.where((t) => isEnglishTrack(t.title, t.language));
      _player.setSubtitleTrack(en.isNotEmpty ? en.first : subs.first);
    }
    setState(() => _aiNote = '');
  }

  void _toggleAi() {
    if (_aiOn) {
      setState(() {
        _aiOn = false;
        _aiText = '';
        _aiNote = '';
      });
      return;
    }
    setState(() {
      _aiOn = true;
      _aiText = '';
      _aiNote = 'AI Altyazı açılıyor…';
    });
    _aiPickSource();
    if (_aiNote == 'AI Altyazı açılıyor…') setState(() => _aiNote = '');
  }

  Future<void> _openPanel([String page = 'main']) async {
    _hideControlsTimer?.cancel();
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Kapat',
      barrierColor: Colors.transparent,
      pageBuilder: (ctx, _, __) => Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 20, 84),
          child: Material(
            color: Colors.transparent,
            child: _SettingsMenu(state: this, start: page),
          ),
        ),
      ),
    );
    if (mounted) {
      _root.requestFocus();
      _scheduleHide();
    }
  }

  Widget _panelTitle(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(t,
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: kLight)),
      );

  Widget _panelRow(String label, bool on, VoidCallback tap) => Pressable(
        radius: BorderRadius.circular(10),
        onTap: tap,
        builder: (_, __) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: on
                    ? const Icon(Icons.check, size: 18, color: kLight)
                    : null,
              ),
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
              ),
            ],
          ),
        ),
      );

  Widget _panel(BuildContext ctx, StateSetter setPanel) {
    final audio = _audioTracks;
    final subs = _subTracks;
    final curA = _track.audio.id;
    final curS = _track.subtitle.id;
    return GlassBox(
      radius: BorderRadius.circular(18),
      blur: 22,
      tint: const Color(0xCC081230),
      child: SizedBox(
        width: 340,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 10),
            children: [
              _panelTitle('Seslendirme'),
              if (audio.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text('Tek ses parçası var.',
                      style: TextStyle(color: Colors.white60, fontSize: 13)),
                )
              else
                for (final a in audio)
                  _panelRow(trackLabel(a.title, a.language, a.id), curA == a.id,
                      () {
                    _player.setAudioTrack(a);
                    setPanel(() {});
                  }),
              _panelTitle('Altyazı'),
              _panelRow('Kapalı', curS == 'no' && !_aiOn, () {
                _player.setSubtitleTrack(SubtitleTrack.no());
                if (_aiOn) {
                  setState(() {
                    _aiOn = false;
                    _aiText = '';
                  });
                }
                setPanel(() {});
              }),
              for (final t in subs)
                _panelRow(trackLabel(t.title, t.language, t.id),
                    curS == t.id && !_aiOn, () {
                  if (_aiOn) {
                    setState(() {
                      _aiOn = false;
                      _aiText = '';
                    });
                  }
                  _player.setSubtitleTrack(t);
                  setPanel(() {});
                }),
              if (subs.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text('Bu yayında altyazı parçası yok.',
                      style: TextStyle(color: Colors.white60, fontSize: 13)),
                ),
              _panelTitle('Yapay zekâ'),
              _panelRow('AI Altyazı: İngilizce → Türkçe çeviri', _aiOn, () {
                _toggleAi();
                setPanel(() {});
              }),
              if (_aiNote.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(38, 0, 16, 6),
                  child: Text(_aiNote,
                      style:
                          const TextStyle(color: Colors.amber, fontSize: 12)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleFullscreen() async {
    if (!_desktop) return;
    try {
      await _fsChannel.invokeMethod(_fullscreen
          ? 'Utils.ExitNativeFullscreen'
          : 'Utils.EnterNativeFullscreen');
      if (mounted) setState(() => _fullscreen = !_fullscreen);
    } catch (_) {}
  }

  void _setVolume(double v, {bool persist = false}) {
    final nv = v.clamp(0.0, 100.0).toDouble();
    setState(() => _volume = nv);
    _player.setVolume(nv);
    if (persist) widget.store.saveVolume(nv);
  }

  void _toggleMute() {
    if (_volume > 0) {
      _volumeBeforeMute = _volume;
      _setVolume(0, persist: true);
    } else {
      _setVolume(_volumeBeforeMute <= 0 ? 100 : _volumeBeforeMute,
          persist: true);
    }
  }

  String _seekHint = '';
  double _rate = 1.0;

  void _togglePlay() {
    final was = _player.state.playing;
    _player.playOrPause();
    _hint(was ? '❚❚' : '▶');
  }

  void _setRate(double r) {
    _rate = r;
    _player.setRate(r);
    _hint('Hız ${r == r.roundToDouble() ? r.toInt() : r}x');
    setState(() {});
  }

  void _stepRate(int dir) {
    const rates = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
    var i = rates.indexWhere((x) => x >= _rate - 0.001);
    if (i < 0) i = rates.length - 1;
    i = (i + dir).clamp(0, rates.length - 1);
    _setRate(rates[i]);
  }

  /// Masaüstü: YouTube kısayolları (boşluk/K, J/L, oklar, M, F, 0-9, Shift+< >).
  KeyEventResult? _desktopKey(KeyEvent e) {
    final k = e.logicalKey;
    final down = e is KeyDownEvent;
    final rep = e is KeyRepeatEvent;
    if (!down && !rep) return null;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    void seek(bool fwd, double sec) {
      if (_item.isLive) return;
      _moveSeek(fwd, sec);
      _hint('${fwd ? '▶▶' : '◀◀'} ${sec.round()} sn');
    }

    if (down && k == LogicalKeyboardKey.keyC) {
      _toggleSubs();
      return KeyEventResult.handled;
    }
    if (down && shift && k == LogicalKeyboardKey.keyN) {
      _open(_index + 1);
      return KeyEventResult.handled;
    }
    if (down && shift && k == LogicalKeyboardKey.keyP) {
      _open(_index - 1);
      return KeyEventResult.handled;
    }
    if (down && k == LogicalKeyboardKey.keyK) {
      _togglePlay();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyJ) {
      seek(false, 10);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyL) {
      seek(true, 10);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft) {
      seek(false, 5);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight) {
      seek(true, 5);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      final v = (_volume + (k == LogicalKeyboardKey.arrowUp ? 5 : -5))
          .clamp(0.0, 100.0)
          .toDouble();
      _setVolume(v, persist: true);
      _hint('Ses %${v.round()}');
      return KeyEventResult.handled;
    }
    if (down && shift && k == LogicalKeyboardKey.period) {
      _stepRate(1);
      return KeyEventResult.handled;
    }
    if (down && shift && k == LogicalKeyboardKey.comma) {
      _stepRate(-1);
      return KeyEventResult.handled;
    }
    if (down && !_item.isLive) {
      final dur = _player.state.duration;
      final digit = {
        LogicalKeyboardKey.digit0: 0, LogicalKeyboardKey.digit1: 1,
        LogicalKeyboardKey.digit2: 2, LogicalKeyboardKey.digit3: 3,
        LogicalKeyboardKey.digit4: 4, LogicalKeyboardKey.digit5: 5,
        LogicalKeyboardKey.digit6: 6, LogicalKeyboardKey.digit7: 7,
        LogicalKeyboardKey.digit8: 8, LogicalKeyboardKey.digit9: 9,
      }[k];
      if (digit != null && dur > Duration.zero) {
        _player.seek(dur * (digit / 10));
        _hint('%${digit * 10}');
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.home) {
        _player.seek(Duration.zero);
        return KeyEventResult.handled;
      }
    }
    return null;
  }

  Timer? _seekHintTimer;

  void _hint(String t) {
    _seekHintTimer?.cancel();
    if (mounted) setState(() => _seekHint = t);
    _seekHintTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _seekHint = '');
    });
  }

  // ---- Sarma (YouTube/Netflix gibi) ----
  final ValueNotifier<Duration?> _scrub = ValueNotifier(null);
  final FocusNode _seekFocus = FocusNode(debugLabel: 'seek');
  Duration _seekTarget = Duration.zero;
  DateTime _lastSeekAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastApply = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _holdStart = DateTime.now();
  DateTime _lastRep = DateTime.now();
  Timer? _commitTimer;

  /// [secs] kadar ileri/geri gider. Arka arkaya basışlar toplanır (3 basış = 30 sn).
  void _moveSeek(bool forward, double secs) {
    final now = DateTime.now();
    final base =
        now.difference(_lastSeekAt) < const Duration(milliseconds: 1500)
            ? _seekTarget
            : _player.state.position;
    final dur = _player.state.duration;
    var t = base +
        Duration(milliseconds: ((forward ? secs : -secs) * 1000).round());
    if (t < Duration.zero) t = Duration.zero;
    if (dur > Duration.zero && t > dur) t = dur;
    _seekTarget = t;
    _lastSeekAt = now;
    _scrub.value = t;
    if (now.difference(_lastApply) > const Duration(milliseconds: 250)) {
      _lastApply = now;
      _player.seek(t);
    }
    _commitTimer?.cancel();
    _commitTimer = Timer(const Duration(milliseconds: 350), () {
      _player.seek(_seekTarget);
      Timer(const Duration(milliseconds: 700), () {
        if (DateTime.now().difference(_lastSeekAt) >
            const Duration(milliseconds: 600)) {
          _scrub.value = null;
        }
      });
    });
  }

  /// Sarma çubuğundayken sol/sağ: bir basış 10 sn; basılı tutunca hız artar
  /// (ilk 5 sn saniyede 10 sn, sonraki 5 sn saniyede 20 sn, ... en çok 60).
  KeyEventResult _seekKeys(FocusNode n, KeyEvent e) {
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowLeft ||
        k == LogicalKeyboardKey.arrowRight) {
      final fwd = k == LogicalKeyboardKey.arrowRight;
      _scheduleHide();
      if (e is KeyDownEvent) {
        _holdStart = DateTime.now();
        _lastRep = _holdStart;
        _moveSeek(fwd, 10);
      } else if (e is KeyRepeatEvent) {
        final now = DateTime.now();
        final dt = now.difference(_lastRep).inMilliseconds / 1000.0;
        _lastRep = now;
        final tier = (now.difference(_holdStart).inSeconds ~/ 5) + 1;
        _moveSeek(fwd, 10.0 * (tier > 6 ? 6 : tier) * dt);
      }
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent &&
        (k == LogicalKeyboardKey.select ||
            k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter ||
            k == LogicalKeyboardKey.gameButtonA)) {
      _player.playOrPause();
      _scheduleHide();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final k = e.logicalKey;
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final isDown = e is KeyDownEvent;
    if (isDown && k == LogicalKeyboardKey.escape) {
      if (_controls) {
        _hideControls();
      } else if (_fullscreen) {
        _toggleFullscreen();
      } else {
        Navigator.of(context).pop();
      }
      return KeyEventResult.handled;
    }
    if (isDown &&
        (k == LogicalKeyboardKey.keyF || k == LogicalKeyboardKey.f11)) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }
    if (isDown && k == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return KeyEventResult.handled;
    }
    // Kumandadaki oynat/duraklat, kanal ve sar tuşları her zaman çalışır.
    if (isDown &&
        (k == LogicalKeyboardKey.space ||
            k == LogicalKeyboardKey.mediaPlayPause ||
            k == LogicalKeyboardKey.mediaPlay ||
            k == LogicalKeyboardKey.mediaPause)) {
      final was = _player.state.playing;
      _player.playOrPause();
      _hint(was ? '❚❚ Duraklatıldı' : '▶ Oynatılıyor');
      return KeyEventResult.handled;
    }
    if (isDown &&
        (k == LogicalKeyboardKey.channelUp ||
            k == LogicalKeyboardKey.mediaTrackNext)) {
      _open(_index + 1);
      return KeyEventResult.handled;
    }
    if (isDown &&
        (k == LogicalKeyboardKey.channelDown ||
            k == LogicalKeyboardKey.mediaTrackPrevious)) {
      _open(_index - 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaFastForward ||
        k == LogicalKeyboardKey.mediaRewind) {
      if (!_item.isLive) {
        _moveSeek(k == LogicalKeyboardKey.mediaFastForward, isDown ? 10 : 0.5);
      }
      return KeyEventResult.handled;
    }
    if (kTv) {
      final r = _tvKey(e);
      if (r != KeyEventResult.ignored) return r;
    }
    if (_desktop) {
      final r = _desktopKey(e);
      if (r != null) return r;
    }
    if (_controls) {
      // Menü açıkken tuşlar düğmeler arasında gezinir.
      _scheduleHide();
      return KeyEventResult.ignored;
    }
    // Menü kapalıyken: yön tuşu ya da Tamam yalnızca menüyü açar.
    if (isDown &&
        (k == LogicalKeyboardKey.arrowUp ||
            k == LogicalKeyboardKey.arrowDown ||
            k == LogicalKeyboardKey.arrowLeft ||
            k == LogicalKeyboardKey.arrowRight ||
            k == LogicalKeyboardKey.select ||
            k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter ||
            k == LogicalKeyboardKey.gameButtonA)) {
      _showControls();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    kPlayerOpen = false;
    _saveProgress();
    _seekHintTimer?.cancel();
    _commitTimer?.cancel();
    _sleepTimer?.cancel();
    _seekFocus.dispose();
    _scrub.dispose();
    _hideControlsTimer?.cancel();
    _hideTitleTimer?.cancel();
    _saveTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _root.dispose();
    _player.dispose();
    if (_fullscreen) {
      _fsChannel.invokeMethod('Utils.ExitNativeFullscreen').catchError((_) {});
    }
    if (_mobile) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_controls,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _hideControls();
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _root,
        autofocus: true,
        onKeyEvent: _onKey,
        child: MouseRegion(
          cursor: (_desktop && !_controls)
              ? SystemMouseCursors.none
              : MouseCursor.defer,
          onHover: (_) {
            if (!_desktop) return;
            if (_controls) {
              _scheduleHide();
            } else {
              _showControls();
            }
          },
          child: Listener(
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) {
              _setVolume(_volume + (e.scrollDelta.dy < 0 ? 5 : -5),
                  persist: true);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_desktop) {
                _togglePlay();
                _showControls();
              } else {
                _controls ? _hideControls() : _showControls();
              }
            },
            onDoubleTap: _desktop ? _toggleFullscreen : null,
            onVerticalDragEnd: (d) {
              if (!_item.isLive) return;
              final v = d.primaryVelocity ?? 0;
              if (v < -300) _open(_index + 1);
              if (v > 300) _open(_index - 1);
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                Video(
                  controller: _video,
                  controls: NoVideoControls,
                  fit: BoxFit.contain,
                  subtitleViewConfiguration: SubtitleViewConfiguration(
                    visible: !_aiOn,
                    style: const TextStyle(
                      height: 1.35,
                      fontSize: 30,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      backgroundColor: Color(0xAA000000),
                    ),
                    padding: EdgeInsets.fromLTRB(
                        24, 16, 24, _controls ? 110 : 40),
                  ),
                ),
                if (_aiOn && _aiText.isNotEmpty) _aiOverlay(),
                StreamBuilder<bool>(
                  stream: _player.stream.buffering,
                  initialData: true,
                  builder: (_, snap) => (snap.data ?? false) && _error == null
                      ? const Center(child: CircularProgressIndicator())
                      : const SizedBox.shrink(),
                ),
                if (_seekHint.isNotEmpty)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 22, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xCC050B1E),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(_seekHint,
                              style: const TextStyle(
                                  fontSize: 26, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  ),
                if (_title && !_controls) _titleBadge(),
                if (_error != null) _errorBox(),
                if (_controls) _controlsLayer(),
              ],
            ),
          ),
        ),
        ),
      ),
      ),
    );
  }

  Widget _aiOverlay() => Positioned(
        left: 24,
        right: 24,
        bottom: _controls ? 110 : 40,
        child: IgnorePointer(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xB3050B1E),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _aiText,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 28,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: Colors.white),
              ),
            ),
          ),
        ),
      );

  String get _titleText =>
      _item.isLive ? '${_index + 1}  ${_item.title}' : _item.title;

  Widget _titleBadge() => Positioned(
        left: 24,
        top: 20,
        child: Text(
          _titleText,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            shadows: [Shadow(blurRadius: 6, color: Colors.black)],
          ),
        ),
      );

  Widget _errorBox() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(fontSize: 18)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () {
                _retries = 0;
                _open(_index);
              },
              child: const Text('Tekrar dene'),
            ),
          ],
        ),
      );

  static const _pillColor = Color(0x99606060);

  Widget _circle(IconData icon, VoidCallback onTap,
      {String? tooltip,
      double size = 22,
      bool autofocus = false,
      bool selected = false,
      bool bare = false,
      String? label,
      bool labelFirst = false,
      String? id,
      int row = 2}) {
    final tvf = kTv && id != null && _tvFocus == id;
    if (kTv && id != null) {
      _tvReg(row == 0 ? _tvTop : _tvBot, _TvBtn(id, () {
        onTap();
        _scheduleHide();
      }));
    }
    final iconW = Icon(icon, size: size, color: Colors.white);
    final txt = label == null
        ? null
        : Text(label,
            style: const TextStyle(
                color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600));
    final w = Padding(
      padding: EdgeInsets.symmetric(horizontal: bare ? 0 : 3),
      child: Pressable(
        autofocus: autofocus,
        radius: BorderRadius.circular(30),
        onTap: () {
          onTap();
          _scheduleHide();
        },
        builder: (_, __) => bare
            ? Padding(
                padding: const EdgeInsets.all(10),
                child: Icon(icon, size: size, color: Colors.white),
              )
            : GlassBox(
                radius: BorderRadius.circular(30),
                blur: 14,
                selected: selected || tvf,
                padding: label == null
                    ? const EdgeInsets.all(10)
                    : const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                child: label == null
                    ? iconW
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        if (!labelFirst) iconW,
                        if (!labelFirst) const SizedBox(width: 8),
                        txt!,
                        if (labelFirst) const SizedBox(width: 8),
                        if (labelFirst) iconW,
                      ]),
              ),
      ),
    );
    final out = tvf
        ? Transform.scale(
            scale: 1.1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: Colors.white, width: 3),
              ),
              child: w,
            ),
          )
        : w;
    return tooltip == null ? out : Tooltip(message: tooltip, child: out);
  }

  Widget _pill(List<Widget> children, {EdgeInsets? pad}) => GlassBox(
        radius: BorderRadius.circular(30),
        blur: 14,
        padding: pad ?? const EdgeInsets.symmetric(horizontal: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      );

  bool _volHover = false;

  // ---- TV kumanda modeli (YouTube TV / Android TV yönergesi) ----
  String _tvFocus = 'play';
  final List<_TvBtn> _tvTop = [];
  final List<_TvBtn> _tvBot = [];

  void _tvReg(List<_TvBtn> l, _TvBtn b) {
    final i = l.indexWhere((x) => x.id == b.id);
    if (i >= 0) {
      l[i] = b;
    } else {
      l.add(b);
    }
  }

  KeyEventResult _tvKey(KeyEvent e) {
    final k = e.logicalKey;
    final left = k == LogicalKeyboardKey.arrowLeft;
    final right = k == LogicalKeyboardKey.arrowRight;
    final up = k == LogicalKeyboardKey.arrowUp;
    final down = k == LogicalKeyboardKey.arrowDown;
    final sel = k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.gameButtonA;
    if (!(left || right || up || down || sel)) return KeyEventResult.ignored;
    final isDown = e is KeyDownEvent;
    final vod = !_item.isLive;
    const handled = KeyEventResult.handled;

    if (!_controls) {
      // Menü kapalı: sol/sağ sarar, yukarı/aşağı menüyü gösterir, Tamam durdurur.
      if ((left || right) && vod) {
        _tvFocus = 'seek';
        if (!_controls) _showControls();
        return _seekKeys(_seekFocus, e);
      }
      if (!isDown) return handled;
      _tvFocus = 'play';
      if (sel) _togglePlay();
      _showControls();
      return handled;
    }

    _scheduleHide();
    if (_tvFocus == 'seek' && vod) {
      if (left || right) return _seekKeys(_seekFocus, e);
      if (!isDown) return handled;
      if (sel) return _seekKeys(_seekFocus, e);
      if (up && _tvTop.isNotEmpty) setState(() => _tvFocus = _tvTop.first.id);
      if (down && _tvBot.isNotEmpty) {
        setState(() => _tvFocus =
            _tvBot.any((b) => b.id == 'play') ? 'play' : _tvBot.first.id);
      }
      return handled;
    }
    if (!isDown) return handled;
    final inTop = _tvTop.any((b) => b.id == _tvFocus);
    final list = inTop ? _tvTop : _tvBot;
    final i = list.indexWhere((b) => b.id == _tvFocus);
    if (i < 0) {
      if (_tvBot.isNotEmpty) {
        setState(() => _tvFocus =
            _tvBot.any((b) => b.id == 'play') ? 'play' : _tvBot.first.id);
      }
      return handled;
    }
    if (left && i > 0) setState(() => _tvFocus = list[i - 1].id);
    if (right && i < list.length - 1) setState(() => _tvFocus = list[i + 1].id);
    if (sel) list[i].act();
    if (up) {
      if (!inTop) {
        if (vod) {
          setState(() => _tvFocus = 'seek');
        } else if (_tvTop.isNotEmpty) {
          setState(() => _tvFocus = _tvTop.first.id);
        }
      }
    }
    if (down) {
      if (inTop) {
        if (vod) {
          setState(() => _tvFocus = 'seek');
        } else if (_tvBot.isNotEmpty) {
          setState(() => _tvFocus =
              _tvBot.any((b) => b.id == 'play') ? 'play' : _tvBot.first.id);
        }
      }
    }
    return handled;
  }
  bool _autoNext = true;
  bool _normalize = false;
  Timer? _sleepTimer;
  String _sleepLabel = 'Kapalı';

  bool get _subsOn => _aiOn || _track.subtitle.id != 'no' && _track.subtitle.id != 'auto';

  void _toggleSubs() {
    if (_subsOn) {
      _player.setSubtitleTrack(SubtitleTrack.no());
      if (_aiOn) {
        setState(() {
          _aiOn = false;
          _aiText = '';
        });
      }
      _hint('Altyazı kapalı');
      return;
    }
    final subs = _subTracks;
    if (subs.isEmpty) {
      _hint('Bu yayında altyazı yok');
      return;
    }
    final tr = subs.where((t) {
      final l = (t.language ?? '').toLowerCase();
      final ti = (t.title ?? '').toLowerCase();
      return l == 'tr' || l == 'tur' || ti.contains('türk') || ti.contains('turk');
    });
    _player.setSubtitleTrack(tr.isNotEmpty ? tr.first : subs.first);
    _hint('Altyazı açık');
  }

  void _setSleep(String label, Duration? d) {
    _sleepTimer?.cancel();
    setState(() => _sleepLabel = label);
    if (d == null) return;
    _sleepTimer = Timer(d, () {
      _player.pause();
      _hint('Uyku modu: duraklatıldı');
      if (mounted) setState(() => _sleepLabel = 'Kapalı');
    });
  }

  Future<void> _setNormalize(bool on) async {
    _normalize = on;
    try {
      await (_player.platform as dynamic).setProperty('af', on ? 'dynaudnorm' : '');
    } catch (_) {}
  }

  Widget _volumeControl() => MouseRegion(
        onEnter: (_) => setState(() => _volHover = true),
        onExit: (_) => setState(() => _volHover = false),
        child: GlassBox(
          radius: BorderRadius.circular(30),
          blur: 14,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _circle(
                _volume <= 0
                    ? Icons.volume_off
                    : _volume < 50
                        ? Icons.volume_down
                        : Icons.volume_up,
                _toggleMute,
                tooltip: 'Sessiz (M)',
                size: 26,
                bare: true,
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: _volHover ? 100 : 0,
                child: _volHover
                    ? SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6),
                          activeTrackColor: Colors.white,
                          inactiveTrackColor: Colors.white30,
                          thumbColor: Colors.white,
                        ),
                        child: Slider(
                          value: _volume,
                          min: 0,
                          max: 100,
                          onChanged: (v) {
                            _setVolume(v);
                            _scheduleHide();
                          },
                          onChangeEnd: (v) => widget.store.saveVolume(v),
                        ),
                      )
                    : null,
              ),
              if (_volHover) const SizedBox(width: 8),
            ],
          ),
        ),
      );

  Widget _bottomBar(bool vod) {
    final multi = widget.count > 1;
    final series = multi && _item.kind == PlayKind.episode;
    final prevNext = multi && (vod ? series : true);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
      child: Row(
        children: [
          if (prevNext)
            _circle(Icons.skip_previous, () => _open(_index - 1),
                id: 'prev',
                size: 24,
                label: _item.isLive ? 'Önceki Kanal' : 'Önceki Bölüm',
                tooltip: _item.isLive ? 'Önceki kanal' : 'Önceki bölüm (Shift+P)'),
          StreamBuilder<bool>(
            stream: _player.stream.playing,
            initialData: _player.state.playing,
            builder: (_, snap) => _circle(
              (snap.data ?? false) ? Icons.pause : Icons.play_arrow,
              _player.playOrPause,
              id: 'play',
              size: 28,
              autofocus: !vod && !_desktop && !kTv,
              tooltip: 'Oynat / Duraklat (K)',
            ),
          ),
          if (prevNext)
            _circle(Icons.skip_next, () => _open(_index + 1),
                id: 'next',
                size: 24,
                label: _item.isLive ? 'Sonraki Kanal' : 'Sonraki Bölüm',
                labelFirst: true,
                tooltip: _item.isLive ? 'Sonraki kanal' : 'Sonraki bölüm (Shift+N)'),
          if (!_mobile) ...[
            const SizedBox(width: 3),
            _volumeControl(),
          ],
          const SizedBox(width: 6),
          if (vod)
            _pill([
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: _TimeText(player: _player),
              ),
            ])
          else
            GlassBox(
              radius: BorderRadius.circular(20),
              selected: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: const Text('● CANLI',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            ),
          const Spacer(),
          if (vod) ...[
            _circle(Icons.subtitles_outlined, () => _openPanel('subs'),
                id: 'subs',
                tooltip: 'Altyazı ve ses (C)', size: 24, selected: _subsOn),
            _circle(Icons.speed, () => _openPanel('speed'),
                id: 'speed',
                tooltip: 'Çalma hızı (Shift + < >)',
                size: 24,
                selected: _rate != 1.0),
          ],
          StreamBuilder<int?>(
            stream: _player.stream.height,
            initialData: _player.state.height,
            builder: (_, snap) {
              final h = snap.data;
              if (kTv) {
                _tvReg(_tvBot, _TvBtn('quality', () {
                  _openPanel('quality');
                  _scheduleHide();
                }));
              }
              return Tooltip(
                message: 'Kalite',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Pressable(
                    radius: BorderRadius.circular(30),
                    onTap: () {
                      _openPanel('quality');
                      _scheduleHide();
                    },
                    builder: (_, __) => GlassBox(
                      radius: BorderRadius.circular(30),
                      blur: 14,
                      selected: kTv && _tvFocus == 'quality',
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.tune, size: 20),
                        const SizedBox(width: 6),
                        Text(h == null ? 'Kalite' : '${h}p',
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
          if (_desktop)
            _circle(
              _fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
              _toggleFullscreen,
              tooltip: 'Tam ekran (F)',
              size: 28,
            ),
        ],
      ),
    );
  }

  Widget _controlsLayer() {
    final fav = widget.store.isFav(_item.key);
    final vod = !_item.isLive;
    _tvTop.clear();
    _tvBot.clear();
    return ExcludeFocus(
      excluding: kTv,
      child: FocusTraversalGroup(
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, 0.22, 0.65, 1],
            colors: [
              Color(0xDD050B1E),
              Colors.transparent,
              Colors.transparent,
              Color(0xEE050B1E),
            ],
          ),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Row(
                children: [
                  _circle(Icons.arrow_back, () => Navigator.of(context).pop(),
                      id: 'back', row: 0, tooltip: 'Geri', size: 26),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _titleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w700),
                        ),
                        if (_item.subtitle.isNotEmpty)
                          Text(
                            _item.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, color: Colors.white70),
                          ),
                      ],
                    ),
                  ),
                  _circle(
                    fav ? Icons.star : Icons.star_border,
                    () async {
                      await widget.store.toggleFav(_item.key, snap: _item.snap);
                      if (mounted) setState(() {});
                    },
                    id: 'fav',
                    row: 0,
                    tooltip: 'Favori',
                    size: 26,
                  ),
                ],
              ),
            ),
            const Spacer(),
            if (vod)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Focus(
                  focusNode: _seekFocus,
                  autofocus: !_desktop && !kTv,
                  onKeyEvent: _seekKeys,
                  child: Builder(builder: (ctx) {
                    final f = kTv
                        ? _tvFocus == 'seek'
                        : Focus.of(ctx).hasFocus;
                    return Container(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: f ? kLight : Colors.transparent, width: 3),
                      ),
                      child: ExcludeFocus(
                        child: _SeekBar(
                            player: _player,
                            scrub: _scrub,
                            onInteract: _scheduleHide),
                      ),
                    );
                  }),
                ),
              ),
            _bottomBar(vod),
          ],
        ),
      ),
    ));
  }
}

class _TvBtn {
  final String id;
  final VoidCallback act;
  _TvBtn(this.id, this.act);
}

class _TimeText extends StatefulWidget {
  final Player player;
  const _TimeText({required this.player});

  @override
  State<_TimeText> createState() => _TimeTextState();
}

class _TimeTextState extends State<_TimeText> {
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  final List<StreamSubscription> _subs = [];

  @override
  void initState() {
    super.initState();
    _pos = widget.player.state.position;
    _dur = widget.player.state.duration;
    _subs.add(widget.player.stream.position.listen((p) {
      if (mounted) setState(() => _pos = p);
    }));
    _subs.add(widget.player.stream.duration.listen((d) {
      if (mounted) setState(() => _dur = d);
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  String _fmt(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Text('${_fmt(_pos)} / ${_fmt(_dur)}',
            style: const TextStyle(fontSize: 13)),
      );
}

/// Film ve bölümler için ilerleme çubuğu.
class _SeekBar extends StatefulWidget {
  final Player player;
  final VoidCallback onInteract;
  final ValueListenable<Duration?> scrub;
  const _SeekBar(
      {required this.player, required this.onInteract, required this.scrub});

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  double? _drag;
  final List<StreamSubscription> _subs = [];

  @override
  void initState() {
    super.initState();
    _pos = widget.player.state.position;
    _dur = widget.player.state.duration;
    _subs.add(widget.player.stream.position.listen((p) {
      if (mounted && _drag == null) setState(() => _pos = p);
    }));
    _subs.add(widget.player.stream.duration.listen((d) {
      if (mounted) setState(() => _dur = d);
    }));
    widget.scrub.addListener(_onScrub);
    _subs.add(widget.player.stream.buffer.listen((b) {
      if (mounted) setState(() => _buf = b);
    }));
  }

  @override
  void dispose() {
    widget.scrub.removeListener(_onScrub);
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Duration _buf = Duration.zero;

  void _onScrub() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final max = _dur.inMilliseconds > 0 ? _dur.inMilliseconds.toDouble() : 1.0;
    final sv = widget.scrub.value;
    final value = (_drag ??
            (sv?.inMilliseconds.toDouble()) ??
            _pos.inMilliseconds.toDouble())
        .clamp(0.0, max)
        .toDouble();
    final buf = _buf.inMilliseconds.toDouble().clamp(0.0, max).toDouble();
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 4,
        activeTrackColor: kAccent,
        inactiveTrackColor: Colors.white24,
        secondaryActiveTrackColor: Colors.white54,
        thumbColor: kLight,
        overlayColor: kLight.withOpacity(0.2),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        trackShape: const RectangularSliderTrackShape(),
      ),
      child: Slider(
        value: value,
        secondaryTrackValue: buf < value ? value : buf,
        min: 0,
        max: max,
        onChanged: (v) => setState(() => _drag = v),
        onChangeEnd: (v) {
          widget.player.seek(Duration(milliseconds: v.round()));
          setState(() {
            _pos = Duration(milliseconds: v.round());
            _drag = null;
          });
          widget.onInteract();
        },
      ),
    );
  }
}


/// YouTube tarzı ayarlar menüsü: ana liste ve alt sayfalar.
class _SettingsMenu extends StatefulWidget {
  final _PlayerScreenState state;
  final String start;
  const _SettingsMenu({required this.state, this.start = 'main'});

  @override
  State<_SettingsMenu> createState() => _SettingsMenuState();
}

class _SettingsMenuState extends State<_SettingsMenu> {
  late String _page = widget.start;
  _PlayerScreenState get p => widget.state;

  void _refresh() {
    if (mounted) setState(() {});
  }

  Widget _row(IconData icon, String label,
      {String? value, bool? toggle, VoidCallback? onTap, bool dim = false}) {
    return Pressable(
      radius: BorderRadius.circular(10),
      onTap: onTap ?? () {},
      builder: (_, __) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 24, color: dim ? Colors.white38 : Colors.white),
            const SizedBox(width: 18),
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15,
                      color: dim ? Colors.white54 : Colors.white)),
            ),
            if (value != null)
              Flexible(
                child: Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, color: Colors.white70)),
              ),
            if (toggle != null)
              Container(
                width: 40,
                height: 22,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: toggle ? Colors.white70 : Colors.white24,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Align(
                  alignment:
                      toggle ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: const BoxDecoration(
                        color: Colors.white, shape: BoxShape.circle),
                  ),
                ),
              ),
            if (onTap != null && value != null && !dim)
              const Icon(Icons.chevron_right, size: 20, color: Colors.white70),
          ],
        ),
      ),
    );
  }

  Widget _head(String title) => Pressable(
        radius: BorderRadius.circular(10),
        autofocus: true,
        onTap: () {
          if (widget.start == 'main') {
            setState(() => _page = 'main');
          } else {
            Navigator.of(context).pop();
          }
        },
        builder: (_, __) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            const Icon(Icons.chevron_left, size: 24),
            const SizedBox(width: 10),
            Text(title,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ]),
        ),
      );

  Widget _opt(String label, bool on, VoidCallback tap) => Pressable(
        radius: BorderRadius.circular(10),
        onTap: tap,
        builder: (_, __) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          child: Row(children: [
            SizedBox(
                width: 30,
                child: on ? const Icon(Icons.check, size: 20) : null),
            Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w400))),
          ]),
        ),
      );

  String _rateLabel(double r) =>
      r == 1.0 ? 'Normal' : '${r == r.roundToDouble() ? r.toInt() : r}x';

  @override
  Widget build(BuildContext context) {
    final vod = !p._item.isLive;
    final audio = p._audioTracks;
    final subs = p._subTracks;
    final curA = p._track.audio.id;
    final curS = p._track.subtitle.id;
    final vids = [
      for (final v in p._tracks.video)
        if (v.id != 'auto' && v.id != 'no') v
    ];
    final h = p._player.state.height;
    final qLabel = 'Otomatik${h != null ? ' (${h}p)' : ''}';

    final List<Widget> kids;
    switch (_page) {
      case 'speed':
        kids = [
          _head('Çalma hızı'),
          for (final r in const [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
            _opt(_rateLabel(r), p._rate == r, () {
              p._setRate(r);
              _refresh();
            }),
        ];
      case 'subs':
        final off = curS == 'no' && !p._aiOn;
        kids = [
          _head('Altyazılar'),
          _opt('Kapalı', off, () {
            p._player.setSubtitleTrack(SubtitleTrack.no());
            if (p._aiOn) {
              p.setState(() {
                p._aiOn = false;
                p._aiText = '';
              });
            }
            _refresh();
          }),
          for (final t in subs)
            _opt(trackLabel(t.title, t.language, t.id),
                curS == t.id && !p._aiOn, () {
              if (p._aiOn) {
                p.setState(() {
                  p._aiOn = false;
                  p._aiText = '';
                });
              }
              p._player.setSubtitleTrack(t);
              _refresh();
            }),
          if (subs.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 6, 18, 10),
              child: Text('Bu yayında altyazı parçası yok.',
                  style: TextStyle(color: Colors.white60, fontSize: 13)),
            ),
          _row(Icons.auto_awesome, 'AI Altyazı (İngilizce → Türkçe)',
              toggle: p._aiOn, onTap: () {
            p._toggleAi();
            _refresh();
          }),
          if (p._aiNote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(60, 0, 18, 8),
              child: Text(p._aiNote,
                  style: const TextStyle(color: Colors.amber, fontSize: 12)),
            ),
          if (audio.length > 1) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(18, 10, 18, 2),
              child: Text('Ses',
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: kLight)),
            ),
            for (final a in audio)
              _opt(trackLabel(a.title, a.language, a.id), curA == a.id, () {
                p._player.setAudioTrack(a);
                _refresh();
              }),
          ],
        ];
      case 'audio':
        kids = [
          _head('Ses'),
          for (final a in audio)
            _opt(trackLabel(a.title, a.language, a.id), curA == a.id, () {
              p._player.setAudioTrack(a);
              _refresh();
            }),
        ];
      case 'quality':
        kids = [
          _head('Kalite'),
          if (vids.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 12),
              child: Text(
                  'Bu yayın tek kalite sunuyor${h != null ? ' (${h}p)' : ''}.',
                  style: const TextStyle(color: Colors.white70, fontSize: 14)),
            ),
          _opt('Otomatik', p._track.video.id == 'auto', () {
            p._player.setVideoTrack(VideoTrack.auto());
            _refresh();
          }),
          for (final v in vids)
            _opt(v.h != null ? '${v.h}p' : trackLabel(v.title, v.language, v.id),
                p._track.video.id == v.id, () {
              p._player.setVideoTrack(v);
              _refresh();
            }),
        ];
      case 'sleep':
        kids = [
          _head('Uyku modu zamanlayıcı'),
          for (final o in const {
            'Kapalı': null,
            '15 dakika': Duration(minutes: 15),
            '30 dakika': Duration(minutes: 30),
            '45 dakika': Duration(minutes: 45),
            '1 saat': Duration(hours: 1),
          }.entries)
            _opt(o.key, p._sleepLabel == o.key, () {
              p._setSleep(o.key, o.value);
              _refresh();
            }),
        ];
      default:
        final curSubLabel = p._aiOn
            ? 'AI Altyazı'
            : curS == 'no'
                ? 'Kapalı'
                : subs
                    .where((t) => t.id == curS)
                    .map((t) => trackLabel(t.title, t.language, t.id))
                    .followedBy(['Açık'])
                    .first;
        kids = [
          _row(Icons.graphic_eq, 'Sabit ses', toggle: p._normalize, onTap: () {
            p._setNormalize(!p._normalize);
            _refresh();
          }),
          _row(Icons.auto_awesome, 'AI Altyazı (İngilizce → Türkçe)',
              toggle: p._aiOn, onTap: () {
            p._toggleAi();
            _refresh();
          }),
          if (p._aiNote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(60, 0, 18, 8),
              child: Text(p._aiNote,
                  style: const TextStyle(color: Colors.amber, fontSize: 12)),
            ),
          _row(Icons.subtitles_outlined, 'Altyazılar',
              value: curSubLabel, onTap: () => setState(() => _page = 'subs')),
          if (audio.length > 1)
            _row(Icons.volume_up_outlined, 'Ses',
                value: audio
                    .where((a) => a.id == curA)
                    .map((a) => trackLabel(a.title, a.language, a.id))
                    .followedBy(['Otomatik'])
                    .first,
                onTap: () => setState(() => _page = 'audio')),
          _row(Icons.bedtime_outlined, 'Uyku modu zamanlayıcı',
              value: p._sleepLabel, onTap: () => setState(() => _page = 'sleep')),
          if (vod)
            _row(Icons.speed, 'Çalma hızı',
                value: _rateLabel(p._rate),
                onTap: () => setState(() => _page = 'speed')),
          _row(Icons.tune, 'Kalite',
              value: qLabel,
              dim: vids.isEmpty,
              onTap: vids.isEmpty ? null : () => setState(() => _page = 'quality')),
        ];
    }
    return Container(
      width: 360,
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xF20E2A66), Color(0xF2081230)],
        ),
        border: Border.all(color: const Color(0x66BFE3FF)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: kids,
        ),
      ),
    );
  }
}
