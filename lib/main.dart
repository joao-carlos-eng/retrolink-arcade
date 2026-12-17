import 'package:material_ui/material_ui.dart';

import 'core/session/session_controller.dart';
import 'core/theme/arcade_theme.dart';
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
          title: 'Jogos Clássicos',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: _session.darkMode ? ThemeMode.dark : ThemeMode.light,
          home: HomeScreen(session: _session),
        );
      },
    );
  }
}
