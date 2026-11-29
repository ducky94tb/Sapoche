import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_settings.dart';
import '../data/update_controller.dart';
import '../strings.dart';
import '../tv/interface_switch.dart';
import '../tv/tv_library.dart';
import '../tv/tv_models.dart';
import '../ui/update_sheet.dart';
import '../ui/widgets/motion.dart';
import 'tube_widgets.dart';

/// Home: YouTube's recommendations as a feed.
class TubeHome extends StatefulWidget {
  const TubeHome({super.key});

  @override
  State<TubeHome> createState() => _TubeHomeState();
}

class _TubeHomeState extends State<TubeHome> {
  var _key = UniqueKey();

  @override
  Widget build(BuildContext context) {
    final tv = TubeScope.of(context).tv;
    return TubeLoader<TvPage>(
      key: _key,
      load: tv.home,
      builder: (context, page, reload) {
        if (page.shelves.any((s) => s.cards.isNotEmpty)) {
          return TubeFeed(shelves: page.shelves, onRefresh: reload);
        }
        // Signed out, YouTube's TV home has nothing but its invitation to sign in
        final nudge = page.nudge;
        return TubeMessage(
          title: nudge?.title,
          text: nudge?.text ?? S.tubeSignInHint,
          action: S.tvSignIn,
          onAction: () async {
            if (await tubeSignIn(context)) setState(() => _key = UniqueKey());
          },
          secondaryAction: S.tvSearch,
          onSecondary: () => Navigator.of(context).pushNamed(TubeRoutes.search),
        );
      },
    );
  }
}

/// Asks for a sign-in: the screen that shows the code; true once someone signed in.
Future<bool> tubeSignIn(BuildContext context) async =>
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push<bool>(MaterialPageRoute(builder: (_) => const TubeSignInScreen())) ??
    false;

/// The page of a signed-out person on an account section: why to sign in, and the button.
class _SignedOut extends StatelessWidget {
  const _SignedOut({required this.onSignedIn});

  final VoidCallback onSignedIn;

  @override
  Widget build(BuildContext context) => TubeMessage(
    icon: Icons.account_circle_outlined,
    text: S.tubeSignInHint,
    action: S.tvSignIn,
    onAction: () async {
      if (await tubeSignIn(context)) onSignedIn();
    },
  );
}

/// Subscriptions: the channels as a strip of round avatars, the feed of their videos under it.
class TubeSubscriptions extends StatefulWidget {
  const TubeSubscriptions({super.key});

  @override
  State<TubeSubscriptions> createState() => _TubeSubscriptionsState();
}

class _TubeSubscriptionsState extends State<TubeSubscriptions> {
  var _key = UniqueKey();

  @override
  Widget build(BuildContext context) {
    final tv = TubeScope.of(context).tv;
    return TubeLoader<TvPage?>(
      key: _key,
      load: () async =>
          (await tv.account()).signedIn ? await tv.subscriptions() : null,
      builder: (context, page, reload) {
        if (page == null) {
          return _SignedOut(
            onSignedIn: () => setState(() => _key = UniqueKey()),
          );
        }
        if (page.channels.isEmpty &&
            page.shelves.every((s) => s.cards.isEmpty)) {
          return TubeMessage(
            text: S.tvNoResults,
            action: S.tryAgain,
            onAction: reload,
          );
        }
        return TubeFeed(
          shelves: page.shelves,
          onRefresh: reload,
          header: [
            if (page.channels.isNotEmpty)
              SliverToBoxAdapter(
                child: TubeRow(title: '', cards: page.channels),
              ),
            const SliverToBoxAdapter(child: Divider(height: 1)),
          ],
        );
      },
    );
  }
}

/// You: the account, the Library's rows (history, watch later, liked videos, playlists) and the mode's settings.
class TubeYou extends StatefulWidget {
  const TubeYou({super.key, required this.update});

  final UpdateController update;

  @override
  State<TubeYou> createState() => _TubeYouState();
}

class _TubeYouState extends State<TubeYou> {
  var _key = UniqueKey();

  void _again() => setState(() => _key = UniqueKey());

  @override
  Widget build(BuildContext context) {
    final tv = TubeScope.of(context).tv;
    return TubeLoader<List<TvShelf>?>(
      key: _key,
      load: () => loadLibrary(tv),
      builder: (context, rows, reload) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: rows == null
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(S.tubeSignInHint),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () async {
                                if (await tubeSignIn(context)) _again();
                              },
                              child: Text(S.tvSignIn),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          for (final row in rows ?? const <TvShelf>[])
            SliverToBoxAdapter(
              child: TubeRow(title: row.title, cards: row.cards),
            ),
          SliverToBoxAdapter(
            child: _Settings(
              update: widget.update,
              signedIn: rows != null,
              onSignedOut: _again,
            ),
          ),
          SliverToBoxAdapter(child: SizedBox(height: tubeBottomRoom(context))),
        ],
      ),
    );
  }
}

/// The YouTube mode's settings: which interface the app opens in, the picture's ceiling, updates, signing out.
class _Settings extends StatefulWidget {
  const _Settings({
    required this.update,
    required this.signedIn,
    required this.onSignedOut,
  });

  final UpdateController update;
  final bool signedIn;
  final VoidCallback onSignedOut;

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  static const _heights = [0, 2160, 1440, 1080, 720, 480, 360];
  int? _ceiling;

  @override
  void initState() {
    super.initState();
    unawaited(_readCeiling());
  }

  Future<void> _readCeiling() async {
    final port = TubeScope.read(context).player.port;
    try {
      final value = await port.videoCeiling();
      if (mounted) setState(() => _ceiling = value);
    } on Object {
      if (mounted) setState(() => _ceiling = 0);
    }
  }

  String _heightName(int h) => h == 0 ? S.tvQualityAuto : '${h}p';

  String _modeName(InterfaceMode mode) => switch (mode) {
    InterfaceMode.auto => S.interfaceAuto,
    InterfaceMode.tv => S.interfaceTv,
    InterfaceMode.phone => S.interfacePhone,
    InterfaceMode.youtube => S.interfaceYoutube,
  };

  Future<T?> _choose<T>(
    String title,
    List<T> options,
    T current,
    String Function(T) name,
  ) => showModalBottomSheet<T>(
    context: context,
    sheetAnimationStyle: Motion.sheet(context),
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          for (final o in options)
            ListTile(
              title: Text(name(o)),
              trailing: o == current ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.of(context).pop(o),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scope = TubeScope.of(context);
    final settings = scope.settings;
    final ceiling = _ceiling;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(
            S.tvSettings,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        ListTile(
          key: const ValueKey('tube-interface'),
          leading: const Icon(Icons.devices_rounded),
          title: Text(S.interfaceMode),
          subtitle: Text(_modeName(settings.interfaceMode)),
          onTap: () async {
            final mode = await _choose(
              S.interfaceMode,
              InterfaceMode.values,
              settings.interfaceMode,
              _modeName,
            );
            if (mode == null) return;
            await switchInterface(
              settings: settings,
              mode: mode,
              showing: AppInterface.youtube,
              tv: scope.tv,
            );
          },
        ),
        ListTile(
          leading: const Icon(Icons.high_quality_rounded),
          title: Text(S.tubeVideoQuality),
          subtitle: Text(ceiling == null ? '' : _heightName(ceiling)),
          onTap: ceiling == null
              ? null
              : () async {
                  final height = await _choose(
                    S.tubeVideoQuality,
                    _heights,
                    ceiling,
                    _heightName,
                  );
                  if (height == null) return;
                  await scope.player.port.setVideoCeiling(height);
                  if (mounted) setState(() => _ceiling = height);
                },
        ),
        ListTile(
          leading: const Icon(Icons.system_update_rounded),
          title: Text(S.tvUpdates),
          onTap: () => showUpdateSheet(context, widget.update),
        ),
        if (widget.signedIn)
          ListTile(
            leading: const Icon(Icons.logout_rounded),
            title: Text(S.tvSignOut),
            onTap: () async {
              final sure = await showDialog<bool>(
                context: context,
                animationStyle: Motion.dialog(context),
                builder: (context) => AlertDialog(
                  title: Text(S.tvSignOutTitle),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: Text(S.tvStay),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      child: Text(S.tvSignOut),
                    ),
                  ],
                ),
              );
              if (sure != true) return;
              try {
                await scope.tv.signOut();
              } on PlatformException {
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(S.tvSignOutFailed)));
                }
                return;
              }
              widget.onSignedOut();
            },
          ),
      ],
    );
  }
}

/// Signing in with a code: the phone shows it with buttons to copy it and to open Google's sign-in page, where the
/// person picks their account and types it; the screen closes with true once Google says yes.
class TubeSignInScreen extends StatefulWidget {
  const TubeSignInScreen({super.key});

  @override
  State<TubeSignInScreen> createState() => _TubeSignInScreenState();
}

class _TubeSignInScreenState extends State<TubeSignInScreen> {
  TvSignInCode? _code;
  String? _problem;
  var _waiting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    if (_waiting) unawaited(_tv.signInCancel().catchError((Object _) {}));
    super.dispose();
  }

  late final _tv = TubeScope.read(context).tv;

  Future<void> _start() async {
    final tv = _tv;
    setState(() {
      _code = null;
      _problem = null;
    });
    final TvSignInCode code;
    try {
      code = await tv.signInStart();
    } on PlatformException catch (e) {
      if (mounted) setState(() => _problem = TubeMessage.errorText(e));
      return;
    }
    if (!mounted) return;
    setState(() {
      _code = code;
      _waiting = true;
    });
    final result = await tv.signInWait().catchError(
      (Object _) => TvSignInResult.expired,
    );
    if (!mounted) return;
    _waiting = false;
    switch (result) {
      case TvSignInResult.approved:
        Navigator.of(context).pop(true);
      case TvSignInResult.denied:
        setState(() => _problem = S.tvSignInRefused);
      case TvSignInResult.expired:
        setState(() => _problem = S.tvCodeExpired);
      case TvSignInResult.cancelled:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = _code;
    final problem = _problem;
    return Scaffold(
      appBar: AppBar(title: Text(S.tubeSignInTitle)),
      body: problem != null
          ? TubeMessage(
              text: problem,
              action: S.tvNewCode,
              onAction: _start,
              icon: Icons.error_outline_rounded,
            )
          : code == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(S.tubeSignInSteps, style: theme.textTheme.bodyLarge),
                const SizedBox(height: 24),
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    // One line whatever the phone's width: a code split in two is misread
                    child: SelectableText(
                      code.userCode,
                      key: const ValueKey('tube-sign-in-code'),
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 6,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  icon: const Icon(Icons.copy_rounded),
                  label: Text(S.tubeCopyCode),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code.userCode));
                    if (context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(S.tubeCodeCopied)));
                    }
                  },
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: Text(S.tubeOpenSignIn),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code.userCode));
                    await launchUrl(
                      Uri.parse(code.verificationUrl),
                      mode: LaunchMode.externalApplication,
                    );
                  },
                ),
                const SizedBox(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Text(S.tubeWaiting, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ],
            ),
    );
  }
}

/// Search: a field with YouTube's suggestions and the recent searches; the results as a feed.
class TubeSearch extends StatefulWidget {
  const TubeSearch({super.key});

  @override
  State<TubeSearch> createState() => _TubeSearchState();
}

class _TubeSearchState extends State<TubeSearch> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  List<String> _suggestions = const [];
  String? _query;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _field.addListener(_typed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed() {
    _debounce?.cancel();
    final text = _field.text;
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      final tv = TubeScope.read(context).tv;
      final found = text.trim().isEmpty
          ? const <String>[]
          : await tv.suggest(text).catchError((Object _) => const <String>[]);
      if (mounted && _field.text == text) setState(() => _suggestions = found);
    });
  }

  void _search(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    TubeScope.read(context).recents?.add(q);
    _field.text = q;
    _focus.unfocus();
    setState(() => _query = q);
  }

  @override
  Widget build(BuildContext context) {
    final scope = TubeScope.of(context);
    final query = _query;
    final typing = query == null || _focus.hasFocus;
    final recents = scope.recents?.terms ?? const <String>[];
    final shown = _field.text.trim().isEmpty ? recents : _suggestions;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          key: const ValueKey('tube-search-field'),
          controller: _field,
          focusNode: _focus,
          textInputAction: TextInputAction.search,
          onSubmitted: _search,
          onTap: () => setState(() {}),
          decoration: InputDecoration(
            hintText: S.tvSearchHint,
            border: InputBorder.none,
            suffixIcon: _field.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _field.clear();
                      _focus.requestFocus();
                      setState(() {});
                    },
                  ),
          ),
        ),
      ),
      body: typing
          ? ListView(
              children: [
                for (final s in shown)
                  ListTile(
                    leading: Icon(
                      _field.text.trim().isEmpty
                          ? Icons.history_rounded
                          : Icons.search_rounded,
                    ),
                    title: Text(s),
                    onTap: () => _search(s),
                  ),
              ],
            )
          : TubeLoader<TvPage>(
              key: ValueKey(query),
              load: () => scope.tv.search(query),
              builder: (context, page, reload) =>
                  page.shelves.every((s) => s.cards.isEmpty)
                  ? TubeMessage(text: S.tvNoResults)
                  : TubeFeed(shelves: page.shelves),
            ),
    );
  }
}

/// A channel's page: its banner, avatar, name and handle above its rows.
class TubeChannelScreen extends StatelessWidget {
  const TubeChannelScreen({super.key, required this.channelId});

  final String channelId;

  @override
  Widget build(BuildContext context) {
    final tv = TubeScope.of(context).tv;
    return Scaffold(
      appBar: AppBar(),
      body: TubeLoader<TvChannelPage>(
        load: () => tv.channel(channelId),
        builder: (context, page, reload) {
          final theme = Theme.of(context);
          return TubeFeed(
            shelves: page.shelves,
            header: [
              if (page.bannerUrl != null)
                SliverToBoxAdapter(
                  child: AspectRatio(
                    aspectRatio: 16 / 4,
                    child: TubeThumb(url: page.bannerUrl),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      ClipOval(
                        child: SizedBox.square(
                          dimension: 72,
                          child: TubeThumb(url: page.avatarUrl, width: 72),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              page.title,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (page.handle != null)
                              Text(
                                page.handle!,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A playlist's videos, one under the other, with more as the list ends.
class TubePlaylistScreen extends StatefulWidget {
  const TubePlaylistScreen({super.key, required this.args});

  final TubePageArgs args;

  @override
  State<TubePlaylistScreen> createState() => _TubePlaylistScreenState();
}

class _TubePlaylistScreenState extends State<TubePlaylistScreen> {
  final _cards = <TvCard>[];
  String? _more;
  var _loading = false;
  String? _title;

  @override
  Widget build(BuildContext context) {
    final tv = TubeScope.of(context).tv;
    return Scaffold(
      appBar: AppBar(title: Text(_title ?? widget.args.title)),
      body: TubeLoader<TvPlaylistPage>(
        load: () => tv.playlist(widget.args.id),
        builder: (context, page, reload) {
          if (_cards.isEmpty) {
            _cards.addAll(page.cards);
            _more = page.more;
            if (page.title.isNotEmpty && _title != page.title) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => mounted ? setState(() => _title = page.title) : null,
              );
            }
          }
          if (_cards.isEmpty) return TubeMessage(text: S.tvNoResults);
          return ListView.builder(
            padding: EdgeInsets.only(bottom: tubeBottomRoom(context)),
            itemCount: _cards.length,
            itemBuilder: (context, i) {
              if (i >= _cards.length - 4) _loadMore();
              final card = _cards[i];
              return TubeCompactCard(
                card: card,
                onTap: () => tubeOpen(context, card),
                leading: SizedBox(
                  width: 28,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 36),
                    child: Text(
                      '${i + 1}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  void _loadMore() {
    final token = _more;
    if (_loading || token == null) return;
    _loading = true;
    final tv = TubeScope.read(context).tv;
    unawaited(() async {
      try {
        final shelves = await tv.more(token, TvEndpoint.browse);
        if (!mounted) return;
        setState(() {
          for (final s in shelves) {
            _cards.addAll(s.cards);
          }
          _more = shelves.isEmpty ? null : shelves.last.more;
        });
      } on PlatformException {
        // The end of the list as far as can be had now
      } finally {
        _loading = false;
      }
    }());
  }
}

/// Any other YouTube page (the Library's shortcuts: all the playlists...) as a feed.
class TubePageScreen extends StatelessWidget {
  const TubePageScreen({super.key, required this.args});

  final TubePageArgs args;

  @override
  Widget build(BuildContext context) {
    final tv = TubeScope.of(context).tv;
    return Scaffold(
      appBar: AppBar(title: Text(args.title)),
      body: TubeLoader<TvPage>(
        load: () => tv.page(args.id),
        builder: (context, page, reload) =>
            page.shelves.every((s) => s.cards.isEmpty)
            ? TubeMessage(text: S.tvNoResults)
            : TubeFeed(shelves: page.shelves),
      ),
    );
  }
}
