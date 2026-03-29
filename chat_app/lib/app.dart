import 'package:flutter/material.dart';

import 'screens/auth/auth_gate.dart';
import 'screens/home/home_screen.dart';
import 'services/app_api.dart';
import 'services/socket_service.dart';

class ChatApp extends StatefulWidget {
  const ChatApp({super.key});

  @override
  State<ChatApp> createState() => _ChatAppState();
}

class _ChatAppState extends State<ChatApp> {
  String? token;
  int myId = 0;
  SocketService? socketService;

  // Bu metot giriş tamamlandığında çalışır.
  void saveToken(String newToken) {
    final SocketService service = SocketService(token: newToken);
    service.connect();
    setState(() {
      token = newToken;
      myId = AppApi.readUserIdFromToken(newToken);
      socketService = service;
    });
  }

  // Bu metot çıkış yapıldığında çalışır.
  void clearToken() {
    socketService?.disconnect();
    setState(() {
      token = null;
      myId = 0;
      socketService = null;
    });
  }

  @override
  void dispose() {
    socketService?.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Chat App',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF075E54)),
        scaffoldBackgroundColor: const Color(0xFFF0F2F5),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF075E54),
          foregroundColor: Colors.white,
          elevation: 0,
        ),
      ),
      home: token == null
          ? AuthGate(onLoginDone: saveToken)
          : HomeScreen(
              token: token!,
              myId: myId,
              socketService: socketService!,
              onLogout: clearToken,
            ),
    );
  }
}
