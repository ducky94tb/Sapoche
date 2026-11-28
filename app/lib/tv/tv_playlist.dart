import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../strings.dart';
import 'tv_backend.dart';
import 'tv_card_view.dart';
import 'tv_home.dart';
import 'tv_models.dart';
import 'tv_row.dart';

/// A playlist's page: its title above its videos in one row; OK on a card plays it. Only the first answer is shown
/// (a playlist's continuation is not supported yet).
class TvPlaylistScreen extends StatelessWidget {
  const TvPlaylistScreen({super.key, required this.tv, required this.args});

  final TvBackend tv;
  final TvPageArgs args;

  @override
  Widget build(BuildContext context) => TvShelvesScreen(
    tv: tv,
    title: args.title,
    load: () async {
      final page = await tv.playlist(args.id);
      return [TvShelf(title: '', cards: page.cards)];
    },
  );
}

/// A generic YouTube page (a shortcut of the Library): its title above the rows of `tv.page(id)`.
class TvPageScreen extends StatelessWidget {
  const TvPageScreen({super.key, required this.tv, required this.args});

  final TvBackend tv;
  final TvPageArgs args;

  @override
  Widget build(BuildContext context) => TvShelvesScreen(
    tv: tv,
    title: args.title,
    load: () async => (await tv.page(args.id)).shelves,
  );
}

/// A pushed route showing a title above the rows [load] answers. The system back pops it (the Back key is left to
/// Android). Focus is always somewhere: the first card, or the button of the message (loading holds it too).
class TvShelvesScreen extends StatefulWidget {
  const TvShelvesScreen({
    super.key,
    required this.tv,
    required this.title,
    required this.load,
  });

  final TvBackend tv;
  final String title;
  final Future<List<TvShelf>> Function() load;

  @override
  State<TvShelvesScreen> createState() => _TvShelvesScreenState();
}

class _TvShelvesScreenState extends State<TvShelvesScreen> {
  late Future<List<TvShelf>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.load();
  }

  void _retry() {
    final future = widget.load();
    setState(() {
      _future = future;
    });
  }

  void _leave() => Navigator.of(context).maybePop();

  Widget get _header => Padding(
    padding: const EdgeInsets.fromLTRB(32, 24, 32, 8),
    child: Text(
      widget.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.headlineMedium,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: FutureBuilder<List<TvShelf>>(
      future: _future,
      builder: (context, snapshot) {
        final error = snapshot.error;
        if (error != null) {
          return TvMessage(
            text: error is PlatformException && error.code == 'network'
                ? S.tvNoConnection
                : S.tvLoadFailed,
            action: S.tryAgain,
            onAction: _retry,
            autofocus: true,
          );
        }
        final shelves = snapshot.data;
        if (shelves == null) {
          // Holds focus while the page loads, so that the remote is never lost
          return const Focus(
            autofocus: true,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (!tvHasCards(shelves)) {
          return Column(
            children: [
              _header,
              Expanded(
                child: TvMessage(
                  text: S.tvNoResults,
                  action: S.tvBack,
                  onAction: _leave,
                  autofocus: true,
                ),
              ),
            ],
          );
        }
        return TvRows(
          shelves: shelves,
          tv: widget.tv,
          onOpen: (card) => openCard(context, widget.tv, card),
          header: _header,
        );
      },
    ),
  );
}
