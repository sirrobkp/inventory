import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'data/app_state.dart';
import 'data/platform_init.dart';
import 'ui/theme.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: K.bg,
  ));
  runApp(const Bootstrap()); // draw something at once; loading happens behind it
}

/// Shows a branded loading screen while the database opens, and the error (not a blank screen) if it cannot.
class Bootstrap extends StatefulWidget {
  const Bootstrap({super.key});
  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> {
  AppState? state;
  Object? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => error = null);
    try {
      await initPlatform();
      final s = AppState();
      await s.init();
      if (mounted) setState(() => state = s);
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    if (s != null) return ChangeNotifierProvider.value(value: s, child: const KiboApp());
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: K.bg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: error == null
                ? const CircularProgressIndicator(color: K.lime)
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Kibo Trade could not start\n\n$error', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                    const SizedBox(height: 18),
                    TextButton(onPressed: _load, child: const Text('Try again', style: TextStyle(color: K.lime))),
                  ]),
          ),
        ),
      ),
    );
  }
}

class KiboApp extends StatelessWidget {
  const KiboApp({super.key});
  @override
  Widget build(BuildContext context) {
    // A new key when the lock changes rebuilds the navigator, so open pages, sheets and the scanner close at once.
    final locked = context.select<AppState, bool>((s) => s.license.locked);
    return MaterialApp(
      key: ValueKey(locked),
      title: 'Kibo Trade',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const Shell(),
    );
  }
}
