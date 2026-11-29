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

  TvWatchPage? watchValue;

  @override
  Future<TvWatchPage> watch(String videoId) async {
    await _record('watch $videoId');
    return watchValue ?? TvWatchPage(videoId: videoId, title: 'Title $videoId');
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

  /// What [signInStart] answers.
  TvSignInCode signInCodeValue = const TvSignInCode(userCode: 'ABC-DEF-GHI');

  /// What [signInWait] answers, unless [signInGate] is set.
  TvSignInResult signInValue = TvSignInResult.approved;

  /// While set, [signInWait] waits for it; [signInCancel] completes it with [TvSignInResult.cancelled].
  Completer<TvSignInResult>? signInGate;

  /// What [account] answers; an approved [signInWait] sets it, [signOut] clears it.
  bool signedInValue = false;

  /// When set, [signInStart] / [signOut] throw it (after being recorded); a [signOut] that throws signs nobody out.
  Object? signInStartFailure;
  Object? signOutFailure;

  /// When set, an account page (Subscriptions, Library, History, Watch later, Liked) signs the person out as it answers,
  /// as the TV does when YouTube refuses the refresh: the page comes back empty and [account] then says signed out.
  bool signsOutOnAccountPage = false;

  Future<void> _accountPage(String call) async {
    await _record(call);
    if (signsOutOnAccountPage) signedInValue = false;
  }

  TvPage subscriptionsValue = const TvPage(shelves: []);
  TvPage historyValue = const TvPage(shelves: []);
  TvPage libraryValue = const TvPage(shelves: []);
  TvPage watchLaterValue = const TvPage(shelves: []);
  TvPage likedValue = const TvPage(shelves: []);
  /// What [page] answers per browse id; an empty page for the others.
  final pageValues = <String, TvPage>{};
  TvPlaylistPage playlistValue = const TvPlaylistPage(id: 'PL', title: 'Playlist');

  @override
  Future<TvSignInCode> signInStart() async {
    await _record('signInStart');
    if (signInStartFailure != null) throw signInStartFailure!;
    return signInCodeValue;
  }

  @override
  Future<TvSignInResult> signInWait() async {
    await _record('signInWait');
    final result = signInGate != null ? await signInGate!.future : signInValue;
    if (result == TvSignInResult.approved) signedInValue = true;
    return result;
  }

  @override
  Future<void> signInCancel() async {
    await _record('signInCancel');
    final gate = signInGate;
    if (gate != null && !gate.isCompleted) gate.complete(TvSignInResult.cancelled);
  }

  @override
  Future<TvAccount> account() async {
    await _record('account');
    return TvAccount(signedIn: signedInValue);
  }

  @override
  Future<void> signOut() async {
    await _record('signOut');
    if (signOutFailure != null) throw signOutFailure!;
    signedInValue = false;
  }

  @override
  Future<TvPage> subscriptions() async {
    await _accountPage('subscriptions');
    return subscriptionsValue;
  }

  @override
  Future<TvPage> history() async {
    await _accountPage('history');
    return historyValue;
  }

  @override
  Future<TvPage> library() async {
    await _accountPage('library');
    return libraryValue;
  }

  @override
  Future<TvPage> watchLater() async {
    await _accountPage('watchLater');
    return watchLaterValue;
  }

  @override
  Future<TvPage> liked() async {
    await _accountPage('liked');
    return likedValue;
  }

  @override
  Future<TvPlaylistPage> playlist(String id) async {
    await _record('playlist $id');
    return playlistValue;
  }

  @override
  Future<TvPage> page(String id) async {
    await _record('page $id');
    return pageValues[id] ?? const TvPage(shelves: []);
  }
}
