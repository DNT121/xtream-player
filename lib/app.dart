import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/state/app_state.dart';
import 'ui/screens/login_screen.dart';
import 'ui/screens/main_shell.dart';
import 'ui/theme/app_theme.dart';

class XtreamPlayerApp extends StatelessWidget {
  const XtreamPlayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return MaterialApp(
      title: 'Xtream Player',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: state.darkMode ? ThemeMode.dark : ThemeMode.light,
      home: !state.initialized
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : (state.isLoggedIn ? const MainShell() : const LoginScreen()),
    );
  }
}
