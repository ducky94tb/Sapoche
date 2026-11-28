import 'package:flutter/material.dart';

import '../strings.dart';
import '../ui/widgets/qr_code_view.dart';
import 'tv_backend.dart';
import 'tv_focus.dart';
import 'tv_models.dart';

enum _Phase { starting, waiting, expired, refused, failed }

/// Signing in with a code: the code and the address to enter it at are shown (with the address as a QR code), while the
/// native side waits for the approval. Pops true when signed in, false otherwise.
///
/// Back has one source, the system pop: while waiting it ends the wait (signInCancel) and leaves. A button always has
/// focus: Cancel while waiting, New code when the code expired, Back when sign-in was refused.
class TvSignInScreen extends StatefulWidget {
  const TvSignInScreen({super.key, required this.tv});

  final TvBackend tv;

  @override
  State<TvSignInScreen> createState() => _TvSignInScreenState();
}

class _TvSignInScreenState extends State<TvSignInScreen> {
  var _phase = _Phase.starting;
  TvSignInCode? _code;

  /// Which attempt the answers belong to; a new code makes the older attempt's answer stale.
  var _attempt = 0;
  var _leaving = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  Future<void> _begin() async {
    // Only a code that ended (or never came) is asked for again: a second press on New code does nothing
    if (_attempt > 0 && _phase != _Phase.expired && _phase != _Phase.failed) return;
    final attempt = ++_attempt;
    setState(() => _phase = _Phase.starting);
    try {
      final code = await widget.tv.signInStart();
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _code = code;
        _phase = _Phase.waiting;
      });
      final result = await widget.tv.signInWait();
      if (!mounted || attempt != _attempt) return;
      switch (result) {
        case TvSignInResult.approved:
          _leaving = true;
          Navigator.of(context).pop(true);
        case TvSignInResult.expired:
          setState(() => _phase = _Phase.expired);
        case TvSignInResult.denied:
          setState(() => _phase = _Phase.refused);
        case TvSignInResult.cancelled:
          break;
      }
    } catch (_) {
      if (mounted && attempt == _attempt) setState(() => _phase = _Phase.failed);
    }
  }

  /// Back, or Cancel: ends a wait in progress and returns to where the screen was opened from.
  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    _attempt++;
    final nav = Navigator.of(context);
    try {
      await widget.tv.signInCancel();
    } catch (_) {}
    if (mounted) nav.pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final code = _code;
    final showCode = code != null && _phase == _Phase.waiting;
    final message = switch (_phase) {
      _Phase.expired => S.tvCodeExpired,
      _Phase.refused => S.tvSignInRefused,
      _Phase.failed => S.tvLoadFailed,
      _ => null,
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(S.tvSignIn, style: theme.textTheme.headlineLarge),
                const SizedBox(height: 32),
                if (showCode)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            S.tvSignInGoTo,
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            code.verificationUrl,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            S.tvSignInEnter,
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            code.userCode,
                            style: theme.textTheme.displayMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 10,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 64),
                      QrCodeView(data: code.verificationUrl, size: 240),
                    ],
                  )
                else if (message != null)
                  Text(message, style: theme.textTheme.headlineSmall)
                else
                  const CircularProgressIndicator(),
                const SizedBox(height: 40),
                _buttons(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The way out for each phase; the first button has focus.
  Widget _buttons() => switch (_phase) {
    _Phase.expired || _Phase.failed => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TvDialogButton(
          key: ValueKey('again-$_attempt'),
          autofocus: true,
          onPressed: _begin,
          label: S.tvNewCode,
        ),
        const SizedBox(width: 16),
        TvDialogButton(onPressed: _leave, label: S.tvBack),
      ],
    ),
    _Phase.refused => TvDialogButton(
      key: const ValueKey('back'),
      autofocus: true,
      onPressed: _leave,
      label: S.tvBack,
    ),
    _ => TvDialogButton(
      key: const ValueKey('cancel'),
      autofocus: true,
      onPressed: _leave,
      label: S.cancel,
    ),
  };
}
