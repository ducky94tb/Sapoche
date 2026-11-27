import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/tv/tv_card_view.dart';
import 'package:sapoche/ui/widgets/cached_cover.dart';
import 'package:sapoche/tv/tv_channel.dart';
import 'package:sapoche/tv/tv_models.dart';

import 'fake_tv_backend.dart';

TvCard card(String id, {TvKind kind = TvKind.video}) => TvCard(
  kind: kind,
  id: id,
  title: 'Title $id',
  channel: 'Chan',
  views: '1K views',
  age: '1 day ago',
);

String? focusedCard() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<TvCardView>()
    ?.card
    .id;

/// A page with one card (a channel) that opens the channel page, like a row of search results does.
class _Opener extends StatelessWidget {
  const _Opener({required this.tv, required this.node});

  final FakeTvBackend tv;
  final FocusNode node;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TvCardView(
      key: const ValueKey('opener'),
      card: card('UC1', kind: TvKind.channel),
      focusNode: node,
      onSelect: () => openCard(context, tv, card('UC1', kind: TvKind.channel)),
    ),
  );
}

Future<void> openPage(WidgetTester tester, FakeTvBackend tv) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final node = FocusNode();
  addTearDown(node.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: _Opener(tv: tv, node: node),
      onGenerateRoute: (route) => route.name == TvRoutes.channel
          ? MaterialPageRoute<void>(
              settings: route,
              builder: (_) =>
                  TvChannelScreen(tv: tv, channelId: route.arguments as String),
            )
          : null,
    ),
  );
  await tester.pumpAndSettle();
  node.requestFocus();
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await tester.pumpAndSettle();
}

/// Back as Android delivers it to the app: the system back, which pops the top route.
Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// The platform calls made; a Back that reached past the opener would call SystemNavigator.pop.
List<MethodCall> recordSystem(WidgetTester tester) {
  final calls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      calls.add(call);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return calls;
}

/// The physical key sent with a simulated KEYCODE_BACK. The key simulator knows no Android scan code for Back (a real
/// remote's is synthesized), so any known one stands in; the TV code looks only at the logical key, goBack.
const backScanKey = PhysicalKeyboardKey.escape;

void main() {
  setUp(() => S.current = 'en');

  testWidgets('a channel shows its banner, name, handle and rows', (
    tester,
  ) async {
    final tv = FakeTvBackend()
      ..channelValue = TvChannelPage(
        id: 'UC1',
        title: 'Some Channel',
        handle: '@some',
        bannerUrl: 'https://img.test/banner.jpg',
        avatarUrl: 'https://img.test/avatar.jpg',
        shelves: [
          TvShelf(title: 'Uploads', cards: [card('a'), card('b')]),
        ],
      );
    await openPage(tester, tv);
    expect(tv.calls, contains('channel UC1'));
    expect(find.text('Some Channel'), findsOneWidget);
    expect(find.text('@some'), findsOneWidget);
    // The pictures are CachedCover for the given addresses (not waited for: no network in tests)
    final urls = [
      for (final image in tester.widgetList<Image>(find.byType(Image)))
        if (image.image is ResizeImage &&
            (image.image as ResizeImage).imageProvider is CachedCover)
          ((image.image as ResizeImage).imageProvider as CachedCover).url,
    ];
    expect(
      urls,
      containsAll([
        'https://img.test/banner.jpg',
        'https://img.test/avatar.jpg',
      ]),
    );
    expect(find.byKey(const ValueKey('tv-channel-banner')), findsOneWidget);
    expect(find.text('Uploads'), findsOneWidget);
    expect(find.text('Title a'), findsOneWidget);
    expect(focusedCard(), 'a');
  });

  testWidgets('back leaves the channel to the card that opened it', (
    tester,
  ) async {
    final tv = FakeTvBackend()
      ..channelValue = TvChannelPage(
        id: 'UC1',
        title: 'Some Channel',
        shelves: [
          TvShelf(title: 'Uploads', cards: [card('a')]),
        ],
      );
    final calls = recordSystem(tester);
    await openPage(tester, tv);
    expect(find.byType(TvChannelScreen), findsOneWidget);
    // The Back key itself is not the page's: Android turns it into the system back
    expect(
      await tester.sendKeyDownEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: backScanKey,
      ),
      isFalse,
    );
    expect(
      await tester.sendKeyUpEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: backScanKey,
      ),
      isFalse,
    );
    await tester.pumpAndSettle();
    expect(find.byType(TvChannelScreen), findsOneWidget);
    await systemBack(tester);
    expect(find.byType(TvChannelScreen), findsNothing);
    expect(find.byKey(const ValueKey('opener')), findsOneWidget);
    expect(focusedCard(), 'UC1');
    // Exactly one route went: the opener's is still there, and nothing asked to leave the app
    expect(
      Navigator.of(tester.element(find.byKey(const ValueKey('opener'))))
          .canPop(),
      isFalse,
    );
    expect(calls.where((c) => c.method == 'SystemNavigator.pop'), isEmpty);
  });

  testWidgets('a channel that fails to load says so and Back still leaves', (
    tester,
  ) async {
    final tv = FakeTvBackend()..failWith = PlatformException(code: 'network');
    await openPage(tester, tv);
    // The opener's own call is not a backend call, the channel's is the one that failed
    expect(find.text(S.tvNoConnection), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<FilledButton>(),
      isNotNull,
    );
    // Retry works once the connection is back
    tv
      ..failWith = null
      ..channelValue = TvChannelPage(
        id: 'UC1',
        title: 'Some Channel',
        shelves: [
          TvShelf(title: 'Uploads', cards: [card('a')]),
        ],
      );
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Some Channel'), findsOneWidget);
    expect(focusedCard(), 'a');

    tv.failWith = PlatformException(code: 'youtube');
    await systemBack(tester);
    expect(find.byType(TvChannelScreen), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text(S.tvLoadFailed), findsOneWidget);
    await systemBack(tester);
    expect(find.byType(TvChannelScreen), findsNothing);
    expect(focusedCard(), 'UC1');
  });

  testWidgets('a channel with nothing to show says so, and Select leaves', (
    tester,
  ) async {
    final tv = FakeTvBackend()
      ..channelValue = TvChannelPage(
        id: 'UC1',
        title: 'Empty Channel',
        handle: '@empty',
        shelves: [
          TvShelf(
            title: 'Lists',
            cards: [card('p', kind: TvKind.playlist)],
          ),
        ],
      );
    await openPage(tester, tv);
    expect(find.text('Empty Channel'), findsOneWidget);
    expect(find.text('@empty'), findsOneWidget);
    expect(find.text(S.tvNoResults), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<FilledButton>(),
      isNotNull,
    );
    expect(find.widgetWithText(FilledButton, S.tvBack), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(TvChannelScreen), findsNothing);
    expect(focusedCard(), 'UC1');
  });
}
