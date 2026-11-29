/// What the TV screens show, as the native side's `TvJson` writes it (keys are the Kotlin field names).
/// [page] is a card that opens another browse page (a topic, a section of the library) by its id.
enum TvKind { video, short, live, playlist, channel, page }

TvKind? _kindOf(Object? name) {
  if (name is! String) return null;
  final wanted = name.toLowerCase();
  for (final kind in TvKind.values) {
    if (kind.name == wanted) return kind;
  }
  return null;
}

String? _text(Object? value) => value is String ? value : null;

List<Object?> _list(Object? value) => value is List ? value : const [];

Map<Object?, Object?>? _map(Object? value) => value is Map ? value.cast<Object?, Object?>() : null;

/// One thing to look at in a row: a video, a short, a live stream, a playlist or a channel.
class TvCard {
  final TvKind kind;
  final String id;
  final String title;
  final String? channel;
  final String? channelId;
  final String? thumbUrl;
  final String? duration;
  final String? views;
  final String? age;
  final int? resumePercent;
  final List<String> badges;

  const TvCard({
    required this.kind,
    required this.id,
    required this.title,
    this.channel,
    this.channelId,
    this.thumbUrl,
    this.duration,
    this.views,
    this.age,
    this.resumePercent,
    this.badges = const [],
  });

  /// Throws [FormatException] for a kind or id it does not know; [TvShelf.fromMap] drops such cards instead.
  factory TvCard.fromMap(Map<Object?, Object?> m) {
    final card = tryFromMap(m);
    if (card == null) throw FormatException('Not a TV card: $m');
    return card;
  }

  /// The card, or null when its kind is one this app does not know or it has no id.
  static TvCard? tryFromMap(Map<Object?, Object?> m) {
    final kind = _kindOf(m['kind']);
    final id = _text(m['id']);
    if (kind == null || id == null || id.isEmpty) return null;
    final resume = m['resumePercent'];
    return TvCard(
      kind: kind,
      id: id,
      title: _text(m['title']) ?? '',
      channel: _text(m['channel']),
      channelId: _text(m['channelId']),
      thumbUrl: _text(m['thumbUrl']),
      duration: _text(m['duration']),
      views: _text(m['views']),
      age: _text(m['age']),
      resumePercent: resume is num ? resume.toInt() : null,
      badges: [for (final b in _list(m['badges'])) if (b is String) b],
    );
  }
}

/// The endpoint a continuation token is asked through: the one whose answer it came in. A search's token goes back to
/// `search`, a browse's (home, a channel) to `browse`; YouTube turns a token away at the other one.
enum TvEndpoint { browse, search }

/// A row of cards. [more] is the token that asks for the row's next cards, through [moreFrom].
class TvShelf {
  final String title;
  final List<TvCard> cards;
  final String? more;
  final TvEndpoint moreFrom;

  const TvShelf({
    required this.title,
    required this.cards,
    this.more,
    this.moreFrom = TvEndpoint.browse,
  });

  factory TvShelf.fromMap(Map<Object?, Object?> m) => TvShelf(
        title: _text(m['title']) ?? '',
        cards: [
          for (final c in _list(m['cards']))
            if (_map(c) case final map?) ?TvCard.tryFromMap(map),
        ],
        more: _text(m['more']),
        moreFrom: m['moreFrom'] == 'SEARCH' ? TvEndpoint.search : TvEndpoint.browse,
      );

  static List<TvShelf> listFrom(Object? value) => [
        for (final s in _list(value))
          if (_map(s) case final map?) TvShelf.fromMap(map),
      ];
}

/// The message YouTube shows instead of rows when nobody is signed in.
class TvNudge {
  final String title;
  final String text;

  const TvNudge({required this.title, required this.text});

  factory TvNudge.fromMap(Map<Object?, Object?> m) => TvNudge(title: _text(m['title']) ?? '', text: _text(m['text']) ?? '');
}

/// A browse page: its rows, and on Subscriptions the [channels] the person subscribes to, in YouTube's order (those
/// with videos not seen yet first). A channel's id there stands for its tab; the channel page finds the real one.
class TvPage {
  final List<TvShelf> shelves;
  final TvNudge? nudge;
  final List<TvCard> channels;

  const TvPage({required this.shelves, this.nudge, this.channels = const []});

  factory TvPage.fromMap(Map<Object?, Object?> m) {
    final nudge = _map(m['nudge']);
    return TvPage(
      shelves: TvShelf.listFrom(m['shelves']),
      nudge: nudge == null ? null : TvNudge.fromMap(nudge),
      channels: [
        for (final c in _list(m['channels']))
          if (_map(c) case final map?) ?TvCard.tryFromMap(map),
      ],
    );
  }
}

class TvChannelPage {
  final String id;
  final String title;
  final String? handle;
  final String? avatarUrl;
  final String? bannerUrl;
  final List<TvShelf> shelves;

  const TvChannelPage({
    required this.id,
    required this.title,
    this.handle,
    this.avatarUrl,
    this.bannerUrl,
    this.shelves = const [],
  });

  factory TvChannelPage.fromMap(Map<Object?, Object?> m) => TvChannelPage(
        id: _text(m['id']) ?? '',
        title: _text(m['title']) ?? '',
        handle: _text(m['handle']),
        avatarUrl: _text(m['avatarUrl']),
        bannerUrl: _text(m['bannerUrl']),
        shelves: TvShelf.listFrom(m['shelves']),
      );
}

/// What the watch page shows under a video: its title, channel and date, and the videos YouTube puts beside it.
class TvWatchPage {
  final String videoId;
  final String title;
  final String? channel;
  final String? channelId;
  final String? date;
  final List<TvShelf> related;

  const TvWatchPage({
    required this.videoId,
    required this.title,
    this.channel,
    this.channelId,
    this.date,
    this.related = const [],
  });

  factory TvWatchPage.fromMap(Map<Object?, Object?> m) => TvWatchPage(
        videoId: _text(m['videoId']) ?? '',
        title: _text(m['title']) ?? '',
        channel: _text(m['channel']),
        channelId: _text(m['channelId']),
        date: _text(m['date']),
        related: TvShelf.listFrom(m['related']),
      );
}

/// A playlist's videos, as `playlist({id})` answers. [more] asks for the next ones.
class TvPlaylistPage {
  final String id;
  final String title;
  final List<TvCard> cards;
  final String? more;

  const TvPlaylistPage({required this.id, required this.title, this.cards = const [], this.more});

  factory TvPlaylistPage.fromMap(Map<Object?, Object?> m) => TvPlaylistPage(
        id: _text(m['id']) ?? '',
        title: _text(m['title']) ?? '',
        cards: [
          for (final c in _list(m['cards']))
            if (_map(c) case final map?) ?TvCard.tryFromMap(map),
        ],
        more: _text(m['more']),
      );
}

int? _int(Object? value) => value is num ? value.toInt() : null;

/// What the TV shows the person to sign in with: [userCode] to type at [verificationUrl] on another device. The device
/// code it stands for stays on the native side.
class TvSignInCode {
  final String userCode;
  final String verificationUrl;
  final Duration expiresIn;
  final Duration interval;

  const TvSignInCode({
    required this.userCode,
    this.verificationUrl = defaultVerificationUrl,
    this.expiresIn = const Duration(minutes: 30),
    this.interval = const Duration(seconds: 5),
  });

  static const defaultVerificationUrl = 'https://www.google.com/device';

  factory TvSignInCode.fromMap(Map<Object?, Object?> m) => TvSignInCode(
        userCode: _text(m['userCode']) ?? '',
        verificationUrl: _text(m['verificationUrl']) ?? defaultVerificationUrl,
        expiresIn: Duration(seconds: _int(m['expiresIn']) ?? 1800),
        interval: Duration(seconds: _int(m['interval']) ?? 5),
      );
}

/// How a wait for a sign-in ended: [cancelled] when `signInCancel` (or a new `signInStart`) stopped it.
enum TvSignInResult {
  approved,
  expired,
  denied,
  cancelled;

  /// The native side's answer; anything it does not know is a code that can no longer be used, so [expired].
  static TvSignInResult fromName(Object? name) {
    for (final r in values) {
      if (r.name == name) return r;
    }
    return expired;
  }
}

/// Whether someone is signed in on this TV. Nothing else of the account (no name, email or picture) in phase 2.
class TvAccount {
  final bool signedIn;

  const TvAccount({required this.signedIn});

  factory TvAccount.fromMap(Map<Object?, Object?> m) => TvAccount(signedIn: m['signedIn'] == true);
}
