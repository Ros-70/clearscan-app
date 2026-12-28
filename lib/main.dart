import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'screens/home_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final appState = AppState();
  await appState.load();
  runApp(ClearScanApp(appState: appState));
}

class ClearScanApp extends StatelessWidget {
  final AppState appState;
  const ClearScanApp({super.key, required this.appState});

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider.value(
        value: appState,
        child: Consumer<AppState>(
          builder: (context, state, _) => MaterialApp(
            title: 'ClearScan',
            debugShowCheckedModeBanner: false,
            themeMode: state.themeMode,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: const HomeScreen(),
          ),
        ),
      );
}
