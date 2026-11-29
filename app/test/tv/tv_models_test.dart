import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/tv/tv_models.dart';
import 'package:sapoche/tv/tv_row.dart';

void main() {
  test('a card map from Kotlin becomes a TvCard', () {
    final card = TvCard.fromMap({
      'kind': 'LIVE',
      'id': 'abc123',
      'title': 'Late show',
      'channel': 'Some Channel',
      'channelId': 'UC1',
      'thumbUrl': 'https://img.example/t.jpg',
      'duration': '1:02:03',
      'views': '1.2M views',
      'age': '2 days ago',
      'resumePercent': 40,
      'badges': ['LIVE', '4K'],
    });
    expect(card.kind, TvKind.live);
    expect(card.id, 'abc123');
    expect(card.title, 'Late show');
    expect(card.channel, 'Some Channel');
    expect(card.channelId, 'UC1');
    expect(card.thumbUrl, 'https://img.example/t.jpg');
    expect(card.duration, '1:02:03');
    expect(card.views, '1.2M views');
    expect(card.age, '2 days ago');
    expect(card.resumePercent, 40);
    expect(card.badges, ['LIVE', '4K']);
  });

  test('an unknown kind is dropped from a shelf', () {
    final shelf = TvShelf.fromMap({
      'title': 'Row',
      'more': 'tok',
      'cards': [
        {'kind': 'VIDEO', 'id': 'a', 'title': 'A'},
        {'kind': 'HOLOGRAM', 'id': 'b', 'title': 'B'},
        {'kind': 'SHORT', 'id': 'c', 'title': 'C'},
      ],
    });
    expect(shelf.cards.map((c) => c.id), ['a', 'c']);
    expect(shelf.more, 'tok');
  });

  test('a shelf says which endpoint its token goes back to', () {
    TvShelf from(Object? name) => TvShelf.fromMap({
      'title': '',
      'cards': <Object?>[],
      'more': 'tok',
      'moreFrom': ?name,
    });
    expect(from('SEARCH').moreFrom, TvEndpoint.search);
    expect(from('BROWSE').moreFrom, TvEndpoint.browse);
    expect(from(null).moreFrom, TvEndpoint.browse);
  });

  test('a page carries its subscribed channels, none when it has no such list', () {
    final page = TvPage.fromMap({
      'shelves': [],
      'channels': [
        {'kind': 'CHANNEL', 'id': 'subscribed:p1', 'title': 'Nastya', 'thumbUrl': 'https://x/a.jpg', 'badges': ['NEW_CONTENT']},
        {'kind': 'NOPE', 'id': 'x', 'title': 'dropped'},
      ],
    });
    expect(page.channels.single.id, 'subscribed:p1');
    expect(page.channels.single.kind, TvKind.channel);
    expect(page.channels.single.badges, ['NEW_CONTENT']);
    expect(TvPage.fromMap({'shelves': []}).channels, isEmpty);
  });

  test('a page without nudge has null nudge', () {
    final page = TvPage.fromMap({
      'shelves': [
        {'title': 'Row', 'cards': <Object?>[]},
      ],
    });
    expect(page.nudge, isNull);
    expect(page.shelves, hasLength(1));
    final withNudge = TvPage.fromMap({
      'shelves': <Object?>[],
      'nudge': {'title': 'Hi', 'text': 'Sign in'},
    });
    expect(withNudge.nudge!.title, 'Hi');
    expect(withNudge.nudge!.text, 'Sign in');
  });

  test('a page card is kept, and shown with the rest', () {
    final shelf = TvShelf.fromMap({
      'title': 'Row',
      'cards': [
        {'kind': 'PAGE', 'id': 'FEmusic', 'title': 'Music'},
        {'kind': 'VIDEO', 'id': 'v', 'title': 'V'},
      ],
    });
    expect(shelf.cards.map((c) => c.kind), [TvKind.page, TvKind.video]);
    expect(tvPlayable(shelf.cards).map((c) => c.id), ['FEmusic', 'v']);
  });

  test('a sign-in code map becomes TvSignInCode', () {
    final code = TvSignInCode.fromMap({
      'userCode': 'ABC-DEF-GHI',
      'verificationUrl': 'https://www.google.com/device',
      'expiresIn': 1800,
      'interval': 5,
    });
    expect(code.userCode, 'ABC-DEF-GHI');
    expect(code.verificationUrl, 'https://www.google.com/device');
    expect(code.expiresIn, const Duration(seconds: 1800));
    expect(code.interval, const Duration(seconds: 5));
    final bare = TvSignInCode.fromMap({'userCode': 'X'});
    expect(bare.verificationUrl, 'https://www.google.com/device');
    expect(bare.expiresIn, const Duration(minutes: 30));
    expect(bare.interval, const Duration(seconds: 5));
  });

  test('a sign-in answer becomes TvSignInResult', () {
    expect(TvSignInResult.fromName('approved'), TvSignInResult.approved);
    expect(TvSignInResult.fromName('expired'), TvSignInResult.expired);
    expect(TvSignInResult.fromName('denied'), TvSignInResult.denied);
    expect(TvSignInResult.fromName('cancelled'), TvSignInResult.cancelled);
    // Anything else is a code that can no longer be used
    expect(TvSignInResult.fromName('teleported'), TvSignInResult.expired);
    expect(TvSignInResult.fromName(null), TvSignInResult.expired);
  });

  test('an account map says whether someone is signed in, and nothing more', () {
    expect(TvAccount.fromMap({'signedIn': true}).signedIn, isTrue);
    expect(TvAccount.fromMap({'signedIn': false}).signedIn, isFalse);
    expect(TvAccount.fromMap({}).signedIn, isFalse);
  });

  test('a playlist map becomes TvPlaylistPage', () {
    final playlist = TvPlaylistPage.fromMap({
      'id': 'PL1',
      'title': 'Road trip',
      'cards': [
        {'kind': 'VIDEO', 'id': 'a', 'title': 'A'},
        {'kind': 'HOLOGRAM', 'id': 'b', 'title': 'B'},
        {'kind': 'VIDEO', 'id': 'c', 'title': 'C'},
      ],
      'more': 'tok',
    });
    expect(playlist.id, 'PL1');
    expect(playlist.title, 'Road trip');
    expect(playlist.cards.map((c) => c.id), ['a', 'c']);
    expect(playlist.more, 'tok');
    final empty = TvPlaylistPage.fromMap({'id': 'WL'});
    expect(empty.title, '');
    expect(empty.cards, isEmpty);
    expect(empty.more, isNull);
  });
}
