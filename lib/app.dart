import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'ui/screens/app_shell.dart';
import 'ui/screens/splash_screen.dart';

class LifeCacheApp extends StatelessWidget {
  const LifeCacheApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LifeCache',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: const _Root(),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    return SplashScreen(
      onDone: () {
        Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 650),
          pageBuilder: (_, __, ___) => const AppShell(),
          transitionsBuilder: (_, anim, __, child) => FadeTransition(
            opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
            child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1.0).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)), child: child),
          ),
        ));
      },
    );
  }
}
