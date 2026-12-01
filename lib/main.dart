import 'package:flutter/material.dart';

import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ParivarikChutkuleApp());
}

class ParivarikChutkuleApp extends StatelessWidget {
  const ParivarikChutkuleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '500 Family Chutkule',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFF57C00)),
        scaffoldBackgroundColor: const Color(0xFFFBF3E4),
      ),
      home: const HomeScreen(),
    );
  }
}
