import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../tv/tv_backend.dart';
import '../tv/tv_models.dart';

/// What the native player says of itself.
@immutable
class TubeState {
  const TubeState({
    this.videoId,
    this.playing = false,
    this.buffering = false,
    this.ended = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.width = 0,
    this.height = 0,
    this.error,
    this.embed = false,
    this.pip = false,
  });

  final String? videoId;

  /// It plays, or will once it has enough.
  final bool playing;
  final bool buffering;
  final bool ended;
  final Duration position;

  /// Zero while unknown.
  final Duration duration;
  final Duration buffered;

  /// The picture's size, zero before its first frame.
  final int width;
  final int height;

  /// Why the video does not play here, in words for the screen.
  final String? error;

  /// YouTube gives the app no streams for it: YouTube's embedded player is to play it.
  final bool embed;

  /// The app is in the small window over other apps: only the picture shows.
  final bool pip;

  double get aspectRatio => width > 0 && height > 0 ? width / height : 16 / 9;

  factory TubeState.fromMap(Map<Object?, Object?> m) {
    Duration ms(Object? v) => Duration(milliseconds: v is num ? v.toInt() : 0);
    int n(Object? v) => v is num ? v.toInt() : 0;
    return TubeState(
      videoId: m['videoId'] as String?,
      playing: m['playing'] == true,
      buffering: m['buffering'] == true,
      ended: m['ended'] == true,
      position: ms(m['positionMs']),
      duration: ms(m['durationMs']),
      buffered: ms(m['bufferedMs']),
      width: n(m['width']),
      height: n(m['height']),
      error: m['error'] as String?,
      embed: m['embed'] == true,
      pip: m['pip'] == true,
    );
  }
}

/// The YouTube mode's way to its native player and the screen around it.
abstract class TubePort {
  Stream<TubeState> get states;

  /// Plays [videoId] from [start]; answers the texture the picture is drawn into.
  Future<int?> open({
    required String videoId,
    required TvKind kind,
    Duration start = Duration.zero,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration position);
  Future<void> stop();

  /// The media volume, 0 to 1; [setVolume] answers where it landed.
  Future<double> volume();
  Future<double> setVolume(double value);

  /// The window's brightness, 0 to 1; [resetBrightness] gives it back to the system.
  Future<double> brightness();
  Future<double> setBrightness(double value);
  Future<void> resetBrightness();
  Future<void> keepScreenOn(bool on);

  /// Opens YouTube's own embedded player, full screen, for a video the app gets no streams for.
  Future<void> openEmbedded({
    required String videoId,
    required String title,
    Duration start = Duration.zero,
  });

  /// The tallest picture fetched, chosen in Settings; 0 is Auto (the screen's).
  Future<int> videoCeiling();
  Future<void> setVideoCeiling(int height);
}

class ChannelTubePort implements TubePort {
  static const _channel = MethodChannel('app.sapoche/tube');
  static const _events = EventChannel('app.sapoche/tube/events');

  @override
  late final Stream<TubeState> states = _events.receiveBroadcastStream().map(
    (e) => TubeState.fromMap((e as Map).cast<Object?, Object?>()),
  );

  @override
  Future<int?> open({
    required String videoId,
    required TvKind kind,
    Duration start = Duration.zero,
  }) => _channel.invokeMethod<int>('open', {
    'videoId': videoId,
    'kind': kind.name.toUpperCase(),
    'startMs': start.inMilliseconds,
  });

  @override
  Future<void> play() => _channel.invokeMethod<void>('play');

  @override
  Future<void> pause() => _channel.invokeMethod<void>('pause');

  @override
  Future<void> seekTo(Duration position) =>
      _channel.invokeMethod<void>('seekTo', {'ms': position.inMilliseconds});

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');

  @override
  Future<double> volume() async =>
      await _channel.invokeMethod<double>('volume') ?? 0.5;

  @override
  Future<double> setVolume(double value) async =>
      await _channel.invokeMethod<double>('setVolume', {'value': value}) ??
      value;

  @override
  Future<double> brightness() async =>
      await _channel.invokeMethod<double>('brightness') ?? 0.5;

  @override
  Future<double> setBrightness(double value) async =>
      await _channel.invokeMethod<double>('setBrightness', {'value': value}) ??
      value;

  @override
  Future<void> resetBrightness() =>
      _channel.invokeMethod<void>('resetBrightness');

  @override
  Future<void> keepScreenOn(bool on) =>
      _channel.invokeMethod<void>('keepScreenOn', {'on': on});

  @override
  Future<void> openEmbedded({
    required String videoId,
    required String title,
    Duration start = Duration.zero,
  }) => _channel.invokeMethod<void>('openEmbedded', {
    'videoId': videoId,
    'title': title,
    'startMs': start.inMilliseconds,
  });

  @override
  Future<int> videoCeiling() async =>
      await _channel.invokeMethod<int>('videoCeiling') ?? 0;

  @override
  Future<void> setVideoCeiling(int height) =>
      _channel.invokeMethod<void>('setVideoCeiling', {'height': height});
}

/// The video of the YouTube mode: which card plays, the native player's state, its watch page, and whether the sheet is
/// open on the page, shrunk to the mini player, or full screen. One video at a time; [close] ends it.
class TubeController extends ChangeNotifier {
  TubeController({required this.port, required this.tv}) {
    _sub = port.states.listen(_onState);
  }

  final TubePort port;
  final TvBackend tv;
  late final StreamSubscription<TubeState> _sub;

  TvCard? _card;
  TvCard? get card => _card;

  TubeState _state = const TubeState();
  TubeState get state => _state;

  int? _texture;
  int? get texture => _texture;

  TvWatchPage? _watch;

  /// The details and related rows of the video playing; null while they load or when they could not be had.
  TvWatchPage? get watch => _watch;

  bool _expanded = false;

  /// The sheet is open on the watch page (else it is the mini player).
  bool get expanded => _expanded;

  bool _fullScreen = false;
  bool get fullScreen => _fullScreen;

  /// The videos handed to YouTube's embedded player, so that a state saying so again does not open it twice.
  final _embedded = <String>{};

  /// Plays [card] (a video, short or live stream) and opens the watch page on it.
  Future<void> open(TvCard card) async {
    _card = card;
    _watch = null;
    _expanded = true;
    _state = TubeState(videoId: card.id, buffering: true);
    notifyListeners();
    final watch = tv.watch(card.id);
    try {
      _texture = await port.open(videoId: card.id, kind: card.kind);
    } on PlatformException catch (e) {
      _state = TubeState(videoId: card.id, error: e.message);
    }
    notifyListeners();
    try {
      final page = await watch;
      if (_card?.id == card.id) {
        _watch = page;
        notifyListeners();
      }
    } on PlatformException catch (e) {
      debugPrint('Tube: watch(${card.id}) failed: ${e.code} ${e.message}');
    }
  }

  void _onState(TubeState s) {
    final card = _card;
    if (card == null || (s.videoId != null && s.videoId != card.id)) return;
    final wasPlaying = _state.playing;
    _state = s;
    if (s.playing != wasPlaying) unawaited(port.keepScreenOn(s.playing));
    if (s.embed && _embedded.add(card.id)) {
      unawaited(
        port.openEmbedded(
          videoId: card.id,
          title: card.title,
          start: s.position,
        ),
      );
    }
    // At the end the next video plays, once per video
    if (s.ended && _endedHandled != card.id) {
      _endedHandled = card.id;
      final next = upNext;
      if (next != null) unawaited(open(next));
    }
    notifyListeners();
  }

  String? _endedHandled;

  /// The video that plays when this one ends: the first video YouTube puts beside it.
  TvCard? get upNext {
    final id = _card?.id;
    for (final shelf in _watch?.related ?? const <TvShelf>[]) {
      for (final c in shelf.cards) {
        if (c.kind == TvKind.video && c.id != id) return c;
      }
    }
    return null;
  }

  /// Pause or play; a video only YouTube's player plays opens that player again.
  Future<void> toggle() {
    final card = _card;
    if (_state.embed && card != null) {
      return port.openEmbedded(
        videoId: card.id,
        title: card.title,
        start: _state.position,
      );
    }
    return _state.playing ? port.pause() : port.play();
  }

  Future<void> seekTo(Duration position) {
    _state = _copyPosition(position);
    notifyListeners();
    return port.seekTo(position);
  }

  /// Seeks [by] from where the video is, inside it.
  Future<void> seekBy(Duration by) {
    final duration = _state.duration;
    var target = _state.position + by;
    if (target < Duration.zero) target = Duration.zero;
    if (duration > Duration.zero && target > duration) target = duration;
    return seekTo(target);
  }

  TubeState _copyPosition(Duration position) => TubeState(
    videoId: _state.videoId,
    playing: _state.playing,
    buffering: _state.buffering,
    ended: false,
    position: position,
    duration: _state.duration,
    buffered: _state.buffered,
    width: _state.width,
    height: _state.height,
    error: _state.error,
    embed: _state.embed,
    pip: _state.pip,
  );

  void expand() => _setExpanded(true);
  void minimize() {
    if (_fullScreen) setFullScreen(false);
    _setExpanded(false);
  }

  void _setExpanded(bool value) {
    if (_expanded == value) return;
    _expanded = value;
    notifyListeners();
  }

  /// Full screen: the screen turns to landscape and the system bars hide; leaving gives the screen its own way back.
  void setFullScreen(bool value) {
    if (_fullScreen == value) return;
    _fullScreen = value;
    if (value) _expanded = true;
    unawaited(_applyFullScreen(value));
    if (!value) unawaited(port.resetBrightness());
    notifyListeners();
  }

  Future<void> _applyFullScreen(bool value) async {
    try {
      if (value) {
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else {
        await SystemChrome.setPreferredOrientations(const []);
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    } on MissingPluginException {
      // Widget tests: no screen to turn
    }
  }

  /// Ends the video: the player stops and the sheet goes.
  Future<void> close() async {
    if (_fullScreen) setFullScreen(false);
    _card = null;
    _watch = null;
    _expanded = false;
    _state = const TubeState();
    notifyListeners();
    await port.keepScreenOn(false);
    await port.stop();
  }

  @override
  void dispose() {
    unawaited(_sub.cancel());
    super.dispose();
  }
}
