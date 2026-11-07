import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'screens/home_screen.dart';
import 'theme.dart';

void main() {
  runApp(const ClearScanApp());
}

class ClearScanApp extends StatefulWidget {
  const ClearScanApp({super.key});

  @override
  State<ClearScanApp> createState() => _ClearScanAppState();
}

class _ClearScanAppState extends State<ClearScanApp> {
  final _appState = AppState();

  @override
  void initState() {
    super.initState();
    _appState.load();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _appState,
      child: Consumer<AppState>(
        builder: (context, appState, _) {
          return MaterialApp(
            title: 'ClearScan',
            debugShowCheckedModeBanner: false,
            themeMode: appState.themeMode,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            home: const HomeScreen(),
          );
        },
      ),
    );
  }
}
