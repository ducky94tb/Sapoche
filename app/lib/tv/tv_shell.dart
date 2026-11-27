import 'package:flutter/material.dart';

import '../strings.dart';

/// The TV interface's screen. For now an empty dark screen with the app's name; the real one replaces it.
class TvShell extends StatelessWidget {
  const TvShell({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Text(S.appName, style: Theme.of(context).textTheme.displayMedium),
    ),
  );
}
