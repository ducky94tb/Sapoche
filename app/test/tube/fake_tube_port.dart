import 'dart:async';

import 'package:sapoche/tube/tube_player.dart';
import 'package:sapoche/tv/tv_models.dart';

/// In-memory [TubePort]: calls are recorded, [emit] plays the native player's part.
class FakeTubePort implements TubePort {
  final calls = <String>[];
  final _states = StreamController<TubeState>.broadcast(sync: true);
  double volumeValue = 0.5;
  double brightnessValue = 0.5;
  int ceilingValue = 0;

  void emit(TubeState state) => _states.add(state);

  @override
  Stream<TubeState> get states => _states.stream;

  @override
  Future<int?> open({
    required String videoId,
    required TvKind kind,
    Duration start = Duration.zero,
  }) async {
    calls.add('open $videoId');
    return 7;
  }

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> seekTo(Duration position) async =>
      calls.add('seekTo ${position.inSeconds}');

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<double> volume() async => volumeValue;

  @override
  Future<double> setVolume(double value) async {
    calls.add('setVolume');
    return volumeValue = value;
  }

  @override
  Future<double> brightness() async => brightnessValue;

  @override
  Future<double> setBrightness(double value) async {
    calls.add('setBrightness');
    return brightnessValue = value;
  }

  @override
  Future<void> resetBrightness() async => calls.add('resetBrightness');

  @override
  Future<void> keepScreenOn(bool on) async {}

  @override
  Future<void> openEmbedded({
    required String videoId,
    required String title,
    Duration start = Duration.zero,
  }) async => calls.add('openEmbedded $videoId');

  @override
  Future<int> videoCeiling() async => ceilingValue;

  @override
  Future<void> setVideoCeiling(int height) async => ceilingValue = height;
}
