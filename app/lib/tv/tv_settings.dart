import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_settings.dart';
import '../data/backend.dart';
import '../data/update_controller.dart';
import '../data/update_info.dart';
import '../strings.dart';
import '../theme/accents.dart';
import '../ui/widgets/motion.dart';
import '../ui/widgets/release_notes_text.dart';
import 'tv_focus.dart';

/// The picture heights on offer; 0 is "Auto", which is what the phone starts at (720p) until a person picks another.
const _qualities = [0, 2160, 1440, 1080, 720];
const _autoHeight = 720;

/// The settings of the TV interface, a column of rows the remote moves through with ↑ and ↓; each row's choices
/// are in a line, ← and → move along it. Every row has something to focus, so the remote is never lost.
class TvSettings extends StatefulWidget {
  const TvSettings({
    super.key,
    required this.settings,
    required this.backend,
    required this.update,
  });

  final AppSettings settings;

  /// The phone's backend: the language and the picture quality are kept through it, as on the phone.
  final Backend backend;
  final UpdateController update;

  @override
  State<TvSettings> createState() => _TvSettingsState();
}

class _TvSettingsState extends State<TvSettings> {
  final _first = FocusNode(debugLabel: 'tv-settings-first');
  StreamSubscription<BackendEvent>? _events;

  /// The picture height chosen, 0 for Auto.
  var _quality = 0;

  @override
  void initState() {
    super.initState();
    // What the phone's side says it has stored
    _events = widget.backend.events.listen((event) {
      if (event is! StateEvent || !mounted) return;
      final height = event.snapshot.videoHeight;
      if (height == _autoHeight && _quality != 0 && _quality != height) {
        setState(() => _quality = 0);
      } else if (_qualities.contains(height) && height != _autoHeight) {
        if (_quality != height) setState(() => _quality = height);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _first.context != null) _first.requestFocus();
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    _first.dispose();
    super.dispose();
  }

  void _pickQuality(int height) {
    setState(() => _quality = height);
    widget.backend.setVideoQuality(height == 0 ? _autoHeight : height);
  }

  static String _modeName(InterfaceMode m) => switch (m) {
    InterfaceMode.auto => S.interfaceAuto,
    InterfaceMode.tv => S.interfaceTv,
    InterfaceMode.phone => S.interfacePhone,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = widget.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: FocusTraversalGroup(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(S.tvSettings, style: theme.textTheme.headlineMedium),
                  _Row(
                    title: S.languageLabel,
                    children: [
                      for (final code in [null, ...S.languages])
                        _Choice(
                          focusNode: code == null ? _first : null,
                          label: code == null
                              ? S.languageSystem
                              : S.languageName(code),
                          selected: settings.language == code,
                          onSelect: () => settings.language = code,
                        ),
                    ],
                  ),
                  _Row(
                    title: S.accentColor,
                    children: [
                      for (final (id, color) in accentPresets)
                        _Choice(
                          label: S.accentName(id),
                          swatch: color,
                          selected:
                              accentPresetId(settings.accent) == id,
                          onSelect: () =>
                              settings.accent = id == 'pink' ? null : color,
                        ),
                    ],
                  ),
                  _Row(
                    title: S.interfaceMode,
                    note: S.interfaceHelp,
                    children: [
                      for (final mode in InterfaceMode.values)
                        _Choice(
                          label: _modeName(mode),
                          selected: settings.interfaceMode == mode,
                          onSelect: () => settings.interfaceMode = mode,
                        ),
                    ],
                  ),
                  _Row(
                    title: S.videoQuality,
                    children: [
                      for (final h in _qualities)
                        _Choice(
                          label: h == 0
                              ? S.tvQualityAuto
                              : h == 2160
                              ? '2160p 4K'
                              : '${h}p',
                          selected: _quality == h,
                          onSelect: () => _pickQuality(h),
                        ),
                    ],
                  ),
                  _Updates(update: widget.update),
                  _About(update: widget.update),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A titled line of choices.
class _Row extends StatelessWidget {
  const _Row({required this.title, required this.children, this.note});

  final String title;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Section(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 16, runSpacing: 16, children: children),
          if (note != null) ...[
            const SizedBox(height: 10),
            Text(
              note!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

/// One thing to choose or press: a label (and a colour dot for accents), ticked when it is the current choice.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.onSelect,
    this.selected = false,
    this.swatch,
    this.focusNode,
  });

  final String label;
  final bool selected;
  final Color? swatch;
  final VoidCallback? onSelect;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TvFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      onKeyEvent: tvLeftInGrid,
      builder: (context, focused) => TvFocusFrame(
        focused: focused,
        radius: 12,
        child: ColoredBox(
          color: selected
              ? scheme.primaryContainer
              : scheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (swatch != null) ...[
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: swatch,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                ] else if (selected) ...[
                  Icon(Icons.check_rounded, size: 22, color: scheme.primary),
                  const SizedBox(width: 8),
                ],
                Text(label, style: Theme.of(context).textTheme.titleMedium),
                if (swatch != null && selected) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.check_rounded, size: 22, color: scheme.primary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The version on this device and, when there is a newer one, what it brings and the way to install it.
class _Updates extends StatelessWidget {
  const _Updates({required this.update});

  final UpdateController update;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: update,
    builder: (context, _) {
      final info = update.info;
      final theme = Theme.of(context);
      final muted = theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );
      final busy = switch (info.phase) {
        UpdatePhase.downloading || UpdatePhase.installing => true,
        _ => false,
      };
      return _Section(
        title: S.tvUpdates,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (info.installed.isNotEmpty)
              Text(
                '${S.updateVersion} ${info.installed}',
                style: theme.textTheme.titleMedium,
              ),
            const SizedBox(height: 12),
            if (info.hasUpdate) ...[
              Text(
                info.phase == UpdatePhase.ready
                    ? S.updateReady(info.version!)
                    : S.updateAvailable(info.version!),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              _Choice(
                label: switch (info.phase) {
                  UpdatePhase.downloading => S.updateDownloading,
                  UpdatePhase.installing => S.updateInstalling,
                  _ => S.tvInstall,
                },
                onSelect: busy ? null : () => _install(context, info),
              ),
              if (info.error != null) ...[
                const SizedBox(height: 10),
                Text(S.updateError(info.error), style: muted),
              ],
              if (info.notes != null) ...[
                const SizedBox(height: 16),
                ReleaseNotesText(info.notes!),
              ],
            ] else ...[
              Text(
                switch (info.phase) {
                  UpdatePhase.checking => S.updateChecking,
                  UpdatePhase.upToDate => S.updateUpToDate,
                  UpdatePhase.failed => S.updateError(info.error),
                  _ => '',
                },
                style: muted,
              ),
              const SizedBox(height: 12),
              _Choice(
                label: S.updateCheck,
                onSelect: info.phase == UpdatePhase.checking
                    ? null
                    : update.check,
              ),
            ],
          ],
        ),
      );
    },
  );

  /// Fetches the version, or when it is fetched asks once and installs it. Android's own "install unknown apps" page
  /// opens when it has not been allowed yet; it is the system's and works with the remote.
  Future<void> _install(BuildContext context, UpdateInfo info) async {
    if (info.phase != UpdatePhase.ready) {
      if (await update.download() || !context.mounted) return;
      final agreed = await _ask(
        context,
        S.useMobileData,
        S.useMobileDataBody,
        S.updateDownload,
      );
      if (agreed) await update.download(allowMetered: true);
      return;
    }
    final agreed = await _ask(
      context,
      S.updateRestartTitle,
      S.updateRestartBody,
      S.tvInstall,
    );
    if (!agreed || !context.mounted) return;
    if (await update.install() || !context.mounted) return;
    final open = await _ask(
      context,
      S.updatePermissionTitle,
      S.updatePermissionBody,
      S.updateOpenSettings,
    );
    if (open) await update.allowInstalls();
  }
}

/// A question with two buttons; the yes has focus, so OK answers it and Back is a no.
Future<bool> _ask(
  BuildContext context,
  String title,
  String body,
  String yes,
) async =>
    await showDialog<bool>(
      context: context,
      animationStyle: Motion.dialog(context),
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.cancel),
          ),
        ],
      ),
    ) ??
    false;

class _About extends StatelessWidget {
  const _About({required this.update});

  final UpdateController update;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: update,
    builder: (context, _) {
      final theme = Theme.of(context);
      final version = update.info.installed;
      return _Section(
        title: S.tvAbout,
        // Focusable so that the remote can arrive here, and the page scrolls to show it
        child: TvFocusable(
          builder: (context, focused) => TvFocusFrame(
            focused: focused,
            radius: 12,
            child: ColoredBox(
              color: theme.colorScheme.surfaceContainerHigh,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      version.isEmpty
                          ? S.appName
                          : '${S.appName} $version',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(S.tvAboutLine, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
