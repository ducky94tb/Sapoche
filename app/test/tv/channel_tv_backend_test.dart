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
}
