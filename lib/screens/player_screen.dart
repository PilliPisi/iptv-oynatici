import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../store.dart';
import '../xtream.dart';

class PlayerScreen extends StatefulWidget {
  final XtreamClient client;
  final Store store;
  final List<Channel> list;
  final int index;

  const PlayerScreen({
    super.key,
    required this.client,
    required this.store,
    required this.list,
    required this.index,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Player _player = Player(
    configuration: const PlayerConfiguration(bufferSize: 32 * 1024 * 1024),
  );
  late final VideoController _video = VideoController(_player);
  final FocusNode _root = FocusNode();
  final List<StreamSubscription> _subs = [];

  late int _index;
  bool _controls = false;
  bool _title = true;
  bool _muted = false;
  String? _error;
  int _attempt = 0; // 0: m3u8, 1: ts
  int _retries = 0;
  Timer? _hideControlsTimer;
  Timer? _hideTitleTimer;

  Channel get _channel => widget.list[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.index;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _subs.add(_player.stream.error.listen((_) {
      if (!mounted) return;
      if (_attempt == 0) {
        _open(_index, attempt: 1);
      } else {
        setState(() => _error = 'Yayın açılamadı');
      }
    }));
    _subs.add(_player.stream.completed.listen((done) {
      if (!done || !mounted || _error != null || _retries >= 3) return;
      _retries++;
      Future.delayed(const Duration(seconds: 1), () {
        if (mounted) _open(_index, attempt: _attempt);
      });
    }));
    _subs.add(_player.stream.position.listen((p) {
      if (p > const Duration(seconds: 2)) _retries = 0;
    }));
    _start();
  }

  Future<void> _start() async {
    await _tune();
    if (mounted) await _open(_index);
  }

  /// Açılışı hızlandıran ve kopmalara karşı toparlayan ayarlar.
  Future<void> _tune() async {
    try {
      final p = _player.platform as dynamic;
      await p.setProperty('user-agent', 'VLC/3.0.20 LibVLC/3.0.20');
      await p.setProperty('network-timeout', '10');
      await p.setProperty('cache', 'yes');
      await p.setProperty('cache-secs', '8');
      await p.setProperty('demuxer-readahead-secs', '8');
      await p.setProperty('demuxer-lavf-analyzeduration', '1');
      await p.setProperty('demuxer-lavf-probesize', '1000000');
    } catch (_) {}
  }

  Future<void> _open(int i, {int attempt = 0}) async {
    final n = widget.list.length;
    _index = ((i % n) + n) % n;
    _attempt = attempt;
    final ch = _channel;
    if (attempt == 0) widget.store.addRecent(ch.id);
    if (mounted) setState(() => _error = null);
    _flashTitle();
    final ext = attempt == 0 ? 'm3u8' : 'ts';
    await _player.open(Media(widget.client.streamUrl(ch, ext: ext)));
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

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      if (_controls) {
        _hideControls();
      } else {
        Navigator.of(context).maybePop();
      }
      return KeyEventResult.handled;
    }
    if (_controls) {
      // Kontroller açıkken ok tuşları düğmeler arasında gezinmek içindir.
      _scheduleHide();
      return KeyEventResult.ignored;
    }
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
    _hideControlsTimer?.cancel();
    _hideTitleTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _root.dispose();
    _player.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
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
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _controls ? _hideControls() : _showControls(),
          onVerticalDragEnd: (d) {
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
    );
  }

  Widget _titleBadge() => Positioned(
        left: 24,
        top: 20,
        child: Text(
          '${_index + 1}  ${_channel.name}',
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
    final fav = widget.store.isFav(_channel.id);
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
                    child: Text(
                      '${_index + 1}  ${_channel.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Favori',
                    icon: Icon(fav ? Icons.star : Icons.star_border,
                        color: fav ? Colors.amber : Colors.white),
                    onPressed: () async {
                      await widget.store.toggleFav(_channel.id);
                      if (mounted) setState(() {});
                      _scheduleHide();
                    },
                  ),
                ],
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    iconSize: 40,
                    icon: const Icon(Icons.skip_previous),
                    onPressed: () {
                      _open(_index - 1);
                      _scheduleHide();
                    },
                  ),
                  const SizedBox(width: 16),
                  StreamBuilder<bool>(
                    stream: _player.stream.playing,
                    initialData: _player.state.playing,
                    builder: (_, snap) => IconButton(
                      autofocus: true,
                      iconSize: 52,
                      icon: Icon((snap.data ?? false)
                          ? Icons.pause_circle
                          : Icons.play_circle),
                      onPressed: () {
                        _player.playOrPause();
                        _scheduleHide();
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  IconButton(
                    iconSize: 40,
                    icon: const Icon(Icons.skip_next),
                    onPressed: () {
                      _open(_index + 1);
                      _scheduleHide();
                    },
                  ),
                  const SizedBox(width: 32),
                  IconButton(
                    iconSize: 32,
                    icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                    onPressed: () {
                      setState(() => _muted = !_muted);
                      _player.setVolume(_muted ? 0 : 100);
                      _scheduleHide();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
