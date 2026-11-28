import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/tv/tv_backend.dart';
import 'package:sapoche/tv/tv_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.sapoche/tv');

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('isTv is false when the native side throws a PlatformException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'boom');
    });
    expect(await ChannelTvBackend().isTv(), isFalse);
  });

  test('isTv is true when the native side says so', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => true);
    expect(await ChannelTvBackend().isTv(), isTrue);
  });

  test('more sends the token and the endpoint it came from', () async {
    MethodCall? sent;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      sent = call;
      return [
        {'title': '', 'cards': <Object?>[], 'more': 'next', 'moreFrom': 'BROWSE'},
      ];
    });
    final shelves = await ChannelTvBackend().more('tok', TvEndpoint.browse);
    expect(sent!.method, 'more');
    expect(sent!.arguments, {'token': 'tok', 'from': 'BROWSE'});
    expect(shelves.single.more, 'next');
    expect(shelves.single.moreFrom, TvEndpoint.browse);
    await ChannelTvBackend().more('tok2', TvEndpoint.search);
    expect(sent!.arguments, {'token': 'tok2', 'from': 'SEARCH'});
  });

  test('the sign-in methods ask the native side and read its answers', () async {
    final sent = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      sent.add(call);
      switch (call.method) {
        case 'signInStart':
          return {'userCode': 'ABC', 'verificationUrl': 'https://www.google.com/device', 'expiresIn': 1800, 'interval': 5};
        case 'signInWait':
          return 'approved';
        case 'account':
          return {'signedIn': true};
        default:
          return null;
      }
    });
    final tv = ChannelTvBackend();
    expect((await tv.signInStart()).userCode, 'ABC');
    expect(await tv.signInWait(), TvSignInResult.approved);
    await tv.signInCancel();
    expect((await tv.account()).signedIn, isTrue);
    await tv.signOut();
    expect(sent.map((c) => c.method), ['signInStart', 'signInWait', 'signInCancel', 'account', 'signOut']);
  });

  test('a cancelled wait answers cancelled', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => 'cancelled');
    expect(await ChannelTvBackend().signInWait(), TvSignInResult.cancelled);
  });

  test('the account pages and a playlist are asked by name', () async {
    final sent = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      sent.add(call);
      if (call.method == 'playlist') {
        return {'id': 'PL1', 'title': 'Mix', 'cards': <Object?>[], 'more': null};
      }
      return {
        'shelves': [
          {'title': call.method, 'cards': <Object?>[]},
        ],
      };
    });
    final tv = ChannelTvBackend();
    expect((await tv.subscriptions()).shelves.single.title, 'subscriptions');
    expect((await tv.history()).shelves.single.title, 'history');
    expect((await tv.library()).shelves.single.title, 'library');
    expect((await tv.watchLater()).shelves.single.title, 'watchLater');
    expect((await tv.liked()).shelves.single.title, 'liked');
    final playlist = await tv.playlist('PL1');
    expect(playlist.title, 'Mix');
    expect(sent.last.arguments, {'id': 'PL1'});
    expect((await tv.page('FEhistory')).shelves.single.title, 'page');
    expect(sent.last.method, 'page');
    expect(sent.last.arguments, {'id': 'FEhistory'});
  });
}
