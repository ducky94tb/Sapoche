import 'dart:async';

import 'package:sapoche/tv/tv_backend.dart';
import 'package:sapoche/tv/tv_models.dart';

/// In-memory [TvBackend]: answers are settable, calls are recorded, and [failWith] makes every call throw.
class FakeTvBackend implements TvBackend {
  final calls = <String>[];
  Object? failWith;

  bool tv = true;
  TvPage homeValue = const TvPage(shelves: []);
  TvPage searchValue = const TvPage(shelves: []);
  List<TvShelf> moreValue = const [];

  /// Every token [more] was asked with, and the endpoint it was to go to.
  final moreAsked = <(String, TvEndpoint)>[];
  TvChannelPage channelValue = const TvChannelPage(id: 'UC', title: 'Channel');
  List<String> suggestValue = const [];
  String? voiceValue;
  bool voiceSupportedValue = true;

  /// Runs when [reopenInterface] is called, before it returns.
  Future<void> Function()? onReopen;

  /// What [videoCeiling] answers; [setVideoCeiling] changes it.
  int ceilingValue = 0;

  /// What [play] answers; null means the card's own id.
  String? playedValue;

  /// While set, [play] waits for it: the native player is open until the test completes it.
  Completer<String>? playGate;

  Future<void> _record(String call) async {
    calls.add(call);
    if (failWith != null) throw failWith!;
  }

  @override
  Future<bool> isTv() async {
    await _record('isTv');
    return tv;
  }

  @override
  Future<TvPage> home() async {
    await _record('home');
    return homeValue;
  }

  @override
  Future<TvPage> search(String query) async {
    await _record('search $query');
    return searchValue;
  }

  @override
  Future<List<TvShelf>> more(String token, TvEndpoint from) async {
    moreAsked.add((token, from));
    await _record('more $token');
    return moreValue;
  }

  @override
  Future<TvChannelPage> channel(String id) async {
    await _record('channel $id');
    return channelValue;
  }

  @override
  Future<List<String>> suggest(String query) async {
    await _record('suggest $query');
    return suggestValue;
  }

  @override
  Future<int> videoCeiling() async {
    await _record('videoCeiling');
    return ceilingValue;
  }

  @override
  Future<void> setVideoCeiling(int height) async {
    await _record('setVideoCeiling $height');
    ceilingValue = height;
  }

  @override
  Future<void> reopenInterface() async {
    await _record('reopenInterface');
    await onReopen?.call();
  }

  @override
  Future<bool> voiceSupported() async {
    await _record('voiceSupported');
    return voiceSupportedValue;
  }

  @override
  Future<String?> voiceSearch() async {
    await _record('voiceSearch');
    return voiceValue;
  }

  @override
  Future<String> play(TvCard card) async {
    await _record('play ${card.id}');
    if (playGate != null) return playGate!.future;
    return playedValue ?? card.id;
  }
}
