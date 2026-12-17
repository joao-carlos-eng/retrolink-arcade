import 'package:material_ui/material_ui.dart';

import 'core/session/session_controller.dart';
import 'core/theme/arcade_theme.dart';
import 'core/widgets/crt_overlay.dart';
import 'features/home/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RetroLinkApp());
}

class RetroLinkApp extends StatefulWidget {
  final SessionController? session;

  const RetroLinkApp({super.key, this.session});

  @override
  State<RetroLinkApp> createState() => _RetroLinkAppState();
}

class _RetroLinkAppState extends State<RetroLinkApp> {
  late final SessionController _session;
  late final bool _ownsSession;

  @override
  void initState() {
    super.initState();
    _ownsSession = widget.session == null;
    _session = widget.session ?? SessionController();
  }

  @override
  void dispose() {
    if (_ownsSession) {
      _session.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _session,
      builder: (context, _) {
        return MaterialApp(
          title: 'RetroLink Arcade',
          debugShowCheckedModeBanner: false,
          theme: ArcadeTheme.darkTheme,
          home: HomeScreen(session: _session),
          builder: (context, child) {
            return Stack(
              fit: StackFit.expand,
              children: [
                ?child,
                CrtOverlay(enabled: _session.crtEnabled),
              ],
            );
          },
        );
      },
    );
  }
}
