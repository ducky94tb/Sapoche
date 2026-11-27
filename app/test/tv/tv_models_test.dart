import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/tv/tv_models.dart';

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
}
