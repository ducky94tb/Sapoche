import 'package:flutter/material.dart';

import '../strings.dart';
import 'tv_backend.dart';
import 'tv_card_view.dart';
import 'tv_focus.dart';
import 'tv_models.dart';
import 'tv_row.dart';

/// Home: YouTube's rows when there are any, else what YouTube says about it (signed out) with a way to Search.
class TvHome extends StatelessWidget {
  const TvHome({
    super.key,
    required this.future,
    required this.tv,
    required this.autofocus,
    required this.onRetry,
    required this.onSearch,
    required this.onSignIn,
  });

  final Future<TvPage> future;
  final TvBackend tv;
  final bool autofocus;
  final VoidCallback onRetry;
  final VoidCallback onSearch;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => FutureBuilder<TvPage>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TvMessage(
          text: S.tvLoadFailed,
          action: S.tryAgain,
          onAction: onRetry,
          autofocus: autofocus,
        );
      }
      final page = snapshot.data;
      if (page == null) return const Center(child: CircularProgressIndicator());
      if (tvHasCards(page.shelves)) {
        return TvRows(
          shelves: page.shelves,
          tv: tv,
          autofocus: autofocus,
          onOpen: (card) => openCard(context, tv, card),
        );
      }
      final nudge = page.nudge;
      return TvMessage(
        title: nudge?.title,
        text: nudge?.text ?? '',
        action: S.tvSignIn,
        onAction: onSignIn,
        secondaryAction: S.tvSearch,
        onSecondary: onSearch,
        autofocus: autofocus,
      );
    },
  );
}

/// A title and a text in the middle of the page, and one button under them.
class TvMessage extends StatelessWidget {
  const TvMessage({
    super.key,
    this.title,
    required this.text,
    required this.action,
    required this.onAction,
    required this.autofocus,
    this.secondaryAction,
    this.onSecondary,
  });

  final String? title;
  final String text;
  final String action;
  final VoidCallback onAction;
  final bool autofocus;

  /// A second button beside the first (the first has focus); ← on it moves to the first.
  final String? secondaryAction;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null && title!.isNotEmpty)
              Text(
                title!,
                style: theme.textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
            if (text.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                text,
                style: theme.textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 24),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(
                  autofocus: autofocus,
                  onPressed: onAction,
                  child: Text(action),
                ),
                if (secondaryAction != null) ...[
                  const SizedBox(width: 16),
                  Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: tvLeftInGrid,
                    child: FilledButton.tonal(
                      onPressed: onSecondary,
                      child: Text(secondaryAction!),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
