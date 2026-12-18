import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../play_item.dart';
import '../store.dart';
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
    configuration: const PlayerConfiguration(bufferSize: 128 * 1024 * 1024),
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

  bool get _desktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  bool get _mobile => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _index = widget.index;
    _item = widget.itemAt(_index);
    _volume = widget.store.volume;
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
        if (_index + 1 < widget.count) _open(_index + 1);
      }
    }));
    _subs.add(_player.stream.position.listen((p) {
      if (p > const Duration(seconds: 2)) _retries = 0;
    }));
    _saveTimer =
        Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
    _start();
  }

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
      await p.setProperty('demuxer-max-bytes', '134217728');
      await p.setProperty('demuxer-max-back-bytes', '67108864');
      await p.setProperty('demuxer-readahead-secs', live ? '10' : '60');
      await p.setProperty('cache-secs', live ? '10' : '60');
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
  }

  void _scheduleHide() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 5), _hideControls);
  }

  void _hideControls() {
    if (!mounted) return;
    setState(() => _controls = false);
    _root.requestFocus();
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

  void _seekBy(Duration d) {
    final t = _player.state.position + d;
    _player.seek(t < Duration.zero ? Duration.zero : t);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      if (_fullscreen) {
        _toggleFullscreen();
      } else if (_controls) {
        _hideControls();
      } else {
        Navigator.of(context).maybePop();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyF || k == LogicalKeyboardKey.f11) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return KeyEventResult.handled;
    }
    if (_controls) {
      // Kontroller açıkken ok tuşları düğmeler arasında gezinmek içindir.
      _scheduleHide();
      return KeyEventResult.ignored;
    }
    if (_item.isLive) {
      if (k == LogicalKeyboardKey.arrowUp ||
          k == LogicalKeyboardKey.channelDown ||
          k == LogicalKeyboardKey.mediaTrackPrevious) {
        _open(_index - 1);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowDown ||
          k == LogicalKeyboardKey.channelUp ||
          k == LogicalKeyboardKey.mediaTrackNext) {
        _open(_index + 1);
        return KeyEventResult.handled;
      }
    } else {
      if (k == LogicalKeyboardKey.arrowLeft) {
        _seekBy(const Duration(seconds: -10));
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowRight) {
        _seekBy(const Duration(seconds: 10));
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowUp) {
        _setVolume(_volume + 5, persist: true);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowDown) {
        _setVolume(_volume - 5, persist: true);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.mediaTrackNext) {
        _open(_index + 1);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.mediaTrackPrevious) {
        _open(_index - 1);
        return KeyEventResult.handled;
      }
    }
    if (k == LogicalKeyboardKey.space ||
        k == LogicalKeyboardKey.mediaPlayPause) {
      _player.playOrPause();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter) {
      _showControls();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _saveProgress();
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
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _root,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Listener(
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) {
              _setVolume(_volume + (e.scrollDelta.dy < 0 ? 5 : -5),
                  persist: true);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _controls ? _hideControls() : _showControls(),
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
                ),
                StreamBuilder<bool>(
                  stream: _player.stream.buffering,
                  initialData: true,
                  builder: (_, snap) => (snap.data ?? false) && _error == null
                      ? const Center(child: CircularProgressIndicator())
                      : const SizedBox.shrink(),
                ),
                if (_title && !_controls) _titleBadge(),
                if (_error != null) _errorBox(),
                if (_controls) _controlsLayer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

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

  Widget _controlsLayer() {
    final fav = widget.store.isFav(_item.key);
    final vod = !_item.isLive;
    return FocusTraversalGroup(
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black87, Colors.transparent, Colors.black87],
          ),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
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
                  IconButton(
                    tooltip: 'Favori',
                    icon: Icon(fav ? Icons.star : Icons.star_border,
                        color: fav ? Colors.amber : Colors.white),
                    onPressed: () async {
                      await widget.store
                          .toggleFav(_item.key, snap: _item.snap);
                      if (mounted) setState(() {});
                      _scheduleHide();
                    },
                  ),
                ],
              ),
            ),
            const Spacer(),
            if (vod)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: _SeekBar(player: _player, onInteract: _scheduleHide),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  IconButton(
                    iconSize: 36,
                    icon: const Icon(Icons.skip_previous),
                    onPressed: () {
                      _open(_index - 1);
                      _scheduleHide();
                    },
                  ),
                  StreamBuilder<bool>(
                    stream: _player.stream.playing,
                    initialData: _player.state.playing,
                    builder: (_, snap) => IconButton(
                      autofocus: true,
                      iconSize: 48,
                      icon: Icon((snap.data ?? false)
                          ? Icons.pause_circle
                          : Icons.play_circle),
                      onPressed: () {
                        _player.playOrPause();
                        _scheduleHide();
                      },
                    ),
                  ),
                  IconButton(
                    iconSize: 36,
                    icon: const Icon(Icons.skip_next),
                    onPressed: () {
                      _open(_index + 1);
                      _scheduleHide();
                    },
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    iconSize: 28,
                    tooltip: 'Sesi kapat/aç',
                    icon: Icon(_volume <= 0
                        ? Icons.volume_off
                        : _volume < 50
                            ? Icons.volume_down
                            : Icons.volume_up),
                    onPressed: () {
                      _toggleMute();
                      _scheduleHide();
                    },
                  ),
                  SizedBox(
                    width: 140,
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
                  ),
                  const Spacer(),
                  StreamBuilder<int?>(
                    stream: _player.stream.height,
                    initialData: _player.state.height,
                    builder: (_, snap) {
                      final h = snap.data;
                      final w = _player.state.width;
                      return Text(
                        (h == null || w == null) ? '' : '$w×$h',
                        style: const TextStyle(
                            fontSize: 13, color: Colors.white70),
                      );
                    },
                  ),
                  if (_desktop)
                    IconButton(
                      iconSize: 30,
                      tooltip: 'Tam ekran (F)',
                      icon: Icon(_fullscreen
                          ? Icons.fullscreen_exit
                          : Icons.fullscreen),
                      onPressed: () {
                        _toggleFullscreen();
                        _scheduleHide();
                      },
                    ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Film ve bölümler için ilerleme çubuğu.
class _SeekBar extends StatefulWidget {
  final Player player;
  final VoidCallback onInteract;
  const _SeekBar({required this.player, required this.onInteract});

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
  Widget build(BuildContext context) {
    final max = _dur.inMilliseconds > 0 ? _dur.inMilliseconds.toDouble() : 1.0;
    final value =
        (_drag ?? _pos.inMilliseconds.toDouble()).clamp(0.0, max).toDouble();
    return Row(
      children: [
        Text(_fmt(Duration(milliseconds: value.round())),
            style: const TextStyle(fontSize: 13)),
        Expanded(
          child: Slider(
            value: value,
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
        ),
        Text(_fmt(_dur), style: const TextStyle(fontSize: 13)),
      ],
    );
  }
}
