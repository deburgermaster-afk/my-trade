import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'state/app_state.dart';
import 'ui/home_page.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  runApp(DrewTraderApp(state: state));
  state.init();
}

/// Touch + mouse + trackpad + stylus can all drag-scroll (Flutter web
/// ignores mouse/touch drags in some cases by default).
class AnyPointerScrollBehavior extends MaterialScrollBehavior {
  const AnyPointerScrollBehavior();
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      };

  // No glow / stretch fighting with gestures on touch screens.
  @override
  Widget buildOverscrollIndicator(
          BuildContext context, Widget child, ScrollableDetails details) =>
      child;
}

class DrewTraderApp extends StatelessWidget {
  final AppState state;
  const DrewTraderApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
    return MaterialApp(
      title: 'Drew Trader',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const AnyPointerScrollBehavior(),
      theme: buildTheme(),
      home: HomePage(state: state),
    );
  }
}
