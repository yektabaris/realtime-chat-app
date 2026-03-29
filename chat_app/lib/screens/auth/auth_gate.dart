import 'package:flutter/material.dart';

import 'login_screen.dart';
import 'register_screen.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.onLoginDone});

  final ValueChanged<String> onLoginDone;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool showLogin = true;

  void openLogin() {
    setState(() {
      showLogin = true;
    });
  }

  void openRegister() {
    setState(() {
      showLogin = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (showLogin) {
      return LoginScreen(
        onLoginDone: widget.onLoginDone,
        onOpenRegister: openRegister,
      );
    }

    return RegisterScreen(
      onOpenLogin: openLogin,
    );
  }
}
