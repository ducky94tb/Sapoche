import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';

import 'tv_models.dart';

/// The TV's way to the native side. Errors arrive as [PlatformException] with code `network` or `youtube`.
///
/// Signing in: [signInStart] asks for a code to show; [signInWait] then waits (the native side polls) until the person
/// approves or denies it on another device or it expires. [signInCancel], or a new [signInStart], ends a wait in
/// progress, which then answers [TvSignInResult.cancelled] (an answer, not an error). One sign-in at a time. No token
/// ever crosses the channel: the native side keeps them, encrypted, and [account] says only whether someone is signed in.
abstract class TvBackend {
  Future<bool> isTv();
  Future<TvPage> home();
  Future<TvPage> search(String query);
  /// The rows that follow [token], asked through [from], the endpoint whose answer the token came in.
  Future<List<TvShelf>> more(String token, TvEndpoint from);
  Future<TvChannelPage> channel(String id);

  /// The watch page of a video: its details and the related rows.
  Future<TvWatchPage> watch(String videoId);
  Future<List<String>> suggest(String query);

  /// Whether the TV has a speech recognizer to listen with.
  Future<bool> voiceSupported();

  /// Starts the app's screen again from the beginning, so that it opens in the interface now chosen.
  Future<void> reopenInterface();

  /// What the person said to the system's speech recognizer; null when nothing was heard or it was cancelled (see voiceSupported for "no recognizer").
  Future<String?> voiceSearch();

  /// Plays [card] full screen; answers the id of the last video played when the player closes.
  Future<String> play(TvCard card);

  /// The tallest picture the TV player fetches, set in Settings; 0 is Auto (the display's height). It is the TV's own:
  /// the phone's ceiling is not touched.
  Future<int> videoCeiling();
  Future<void> setVideoCeiling(int height);

  /// A new sign-in code to show; any wait in progress ends as [TvSignInResult.cancelled].
  Future<TvSignInCode> signInStart();

  /// Waits for the code of the last [signInStart]; [TvSignInResult.expired] when there is none.
  Future<TvSignInResult> signInWait();

  /// Ends a wait in progress, which answers [TvSignInResult.cancelled]; nothing when there is none.
  Future<void> signInCancel();

  Future<TvAccount> account();

  /// Forgets the sign-in on this TV (and tells Google, best effort).
  Future<void> signOut();

  /// The signed-in person's pages; empty when nobody is signed in.
  Future<TvPage> subscriptions();
  Future<TvPage> history();
  Future<TvPage> library();
  Future<TvPage> watchLater();
  Future<TvPage> liked();

  Future<TvPlaylistPage> playlist(String id);

  /// A YouTube page by its browse id (the Library's shortcuts: history, the list of playlists...).
  Future<TvPage> page(String id);
}

class ChannelTvBackend implements TvBackend {
  static const _channel = MethodChannel('app.sapoche/tv');

  @override
  Future<bool> isTv() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('isTv') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      // Whatever goes wrong on the native side, the app starts as it always has
      return false;
    }
  }

  Map<Object?, Object?> _asMap(Object? v) => (v as Map).cast<Object?, Object?>();

  @override
  Future<TvPage> home() async => TvPage.fromMap(_asMap(await _channel.invokeMethod<Object?>('home')));

  @override
  Future<TvPage> search(String query) async =>
      TvPage.fromMap(_asMap(await _channel.invokeMethod<Object?>('search', {'query': query})));

  @override
  Future<List<TvShelf>> more(String token, TvEndpoint from) async => TvShelf.listFrom(
      await _channel.invokeMethod<Object?>('more', {'token': token, 'from': from.name.toUpperCase()}));

  @override
  Future<TvChannelPage> channel(String id) async =>
      TvChannelPage.fromMap(_asMap(await _channel.invokeMethod<Object?>('channel', {'id': id})));

  @override
  Future<TvWatchPage> watch(String videoId) async =>
      TvWatchPage.fromMap(_asMap(await _channel.invokeMethod<Object?>('watch', {'videoId': videoId})));

  @override
  Future<List<String>> suggest(String query) async {
    final list = await _channel.invokeMethod<List<Object?>>('suggest', {'query': query});
    return [for (final s in list ?? const []) if (s is String) s];
  }

  @override
  Future<void> reopenInterface() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('reopenInterface');
    } on MissingPluginException {
      // Nothing to reopen: the choice applies the next time the app opens
    } on PlatformException {
      // Same: the choice is stored and applies the next time the app opens
    }
  }

  @override
  Future<bool> voiceSupported() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('voiceSupported') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<String?> voiceSearch() => _channel.invokeMethod<String>('voiceSearch');

  @override
  Future<String> play(TvCard card) async =>
      await _channel.invokeMethod<String>('play', {
        'videoId': card.id,
        'kind': card.kind.name.toUpperCase(),
        'title': card.title,
        'channel': card.channel,
      }) ??
      card.id;

  @override
  Future<int> videoCeiling() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return 0;
    try {
      return await _channel.invokeMethod<int>('videoCeiling') ?? 0;
    } on MissingPluginException {
      return 0;
    } on PlatformException {
      return 0;
    }
  }

  @override
  Future<void> setVideoCeiling(int height) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('setVideoCeiling', {'height': height});
    } on MissingPluginException {
      // nothing to store it in
    } on PlatformException {
      // the choice shows, and is asked for again the next time
    }
  }

  @override
  Future<TvSignInCode> signInStart() async =>
      TvSignInCode.fromMap(_asMap(await _channel.invokeMethod<Object?>('signInStart')));

  @override
  Future<TvSignInResult> signInWait() async =>
      TvSignInResult.fromName(await _channel.invokeMethod<String>('signInWait'));

  @override
  Future<void> signInCancel() => _channel.invokeMethod<void>('signInCancel');

  @override
  Future<TvAccount> account() async => TvAccount.fromMap(_asMap(await _channel.invokeMethod<Object?>('account')));

  @override
  Future<void> signOut() => _channel.invokeMethod<void>('signOut');

  Future<TvPage> _page(String method) async => TvPage.fromMap(_asMap(await _channel.invokeMethod<Object?>(method)));

  @override
  Future<TvPage> subscriptions() => _page('subscriptions');

  @override
  Future<TvPage> history() => _page('history');

  @override
  Future<TvPage> library() => _page('library');

  @override
  Future<TvPage> watchLater() => _page('watchLater');

  @override
  Future<TvPage> liked() => _page('liked');

  @override
  Future<TvPlaylistPage> playlist(String id) async =>
      TvPlaylistPage.fromMap(_asMap(await _channel.invokeMethod<Object?>('playlist', {'id': id})));

  @override
  Future<TvPage> page(String id) async =>
      TvPage.fromMap(_asMap(await _channel.invokeMethod<Object?>('page', {'id': id})));
}
