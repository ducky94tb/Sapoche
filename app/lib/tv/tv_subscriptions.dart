import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../strings.dart';
import 'tv_backend.dart';
import 'tv_card_view.dart';
import 'tv_home.dart';
import 'tv_models.dart';
import 'tv_row.dart';

/// What a signed-in section loads: its rows, or null when nobody is signed in.
typedef TvSectionRows = Future<List<TvShelf>?>;

/// A section of the signed-in person's own pages (Subscriptions, Library). Signed out it says so with a Sign in button;
/// signed in it shows [future]'s rows, or a message with Try again when they cannot be loaded or there are none.
class TvAccountSection extends StatelessWidget {
  const TvAccountSection({
    super.key,
    required this.future,
    required this.tv,
    required this.autofocus,
    required this.signedOutText,
    required this.onRetry,
    required this.onSignIn,
  });

  final TvSectionRows future;
  final TvBackend tv;
  final bool autofocus;
  final String signedOutText;
  final VoidCallback onRetry;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<TvShelf>?>(
    future: future,
    builder: (context, snapshot) {
      final error = snapshot.error;
      if (error != null) {
        return TvMessage(
          text: error is PlatformException && error.code == 'network'
              ? S.tvNoConnection
              : S.tvLoadFailed,
          action: S.tryAgain,
          onAction: onRetry,
          autofocus: autofocus,
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final shelves = snapshot.data;
      if (shelves == null) {
        return TvMessage(
          text: signedOutText,
          action: S.tvSignIn,
          onAction: onSignIn,
          autofocus: autofocus,
        );
      }
      if (!tvHasCards(shelves)) {
        return TvMessage(
          text: S.tvNoResults,
          action: S.tryAgain,
          onAction: onRetry,
          autofocus: autofocus,
        );
      }
      return TvRows(
        shelves: shelves,
        tv: tv,
        autofocus: autofocus,
        onOpen: (card) => openCard(context, tv, card),
      );
    },
  );
}

/// Subscriptions: a row of the channels the person follows (OK opens one's page), above the feed of their videos as
/// YouTube lays it out in rows. An empty feed may be a sign-out found on the way (YouTube refused the refresh): then it
/// is null, so Sign in shows at once.
Future<List<TvShelf>?> loadSubscriptions(TvBackend tv) async {
  if (!(await tv.account()).signedIn) return null;
  final page = await tv.subscriptions();
  final shelves = [
    if (page.channels.isNotEmpty)
      TvShelf(title: S.tvSubscribedChannels, cards: page.channels),
    ...page.shelves,
  ];
  if (!tvHasCards(shelves) && !(await tv.account()).signedIn) return null;
  return shelves;
}
