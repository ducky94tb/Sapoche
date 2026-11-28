import 'tv_backend.dart';
import 'tv_models.dart';
import '../strings.dart';

/// The Library's rows: its shortcuts (pages such as History or the list of playlists), then Watch later, Liked and
/// History, each only when it has cards. Null when nobody is signed in, also when the sign-out is found on the way (YouTube
/// refused the refresh and the pages came back empty). A part that cannot be loaded is left out; when none can, the first
/// error is thrown.
Future<List<TvShelf>?> loadLibrary(TvBackend tv) async {
  if (!(await tv.account()).signedIn) return null;
  Object? firstError;
  Future<List<TvCard>> cards(Future<TvPage> Function() ask) async {
    try {
      return [for (final s in (await ask()).shelves) ...s.cards];
    } catch (e) {
      firstError ??= e;
      return const [];
    }
  }

  final parts = await Future.wait([
    cards(tv.library),
    cards(tv.watchLater),
    cards(tv.liked),
    cards(tv.history),
  ]);
  final titles = [S.tvLibrary, S.tvWatchLater, S.tvLiked, S.tvHistory];
  final rows = [
    for (var i = 0; i < parts.length; i++)
      if (parts[i].isNotEmpty) TvShelf(title: titles[i], cards: parts[i]),
  ];
  if (rows.isEmpty && !(await tv.account()).signedIn) return null;
  if (rows.isEmpty && firstError != null) throw firstError!;
  return rows;
}
