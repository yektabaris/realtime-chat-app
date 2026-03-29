import 'package:flutter/material.dart';

import '../../services/app_api.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.onLoginDone,
    required this.onOpenRegister,
  });

  final ValueChanged<String> onLoginDone;
  final VoidCallback onOpenRegister;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController nameBox = TextEditingController();
  final TextEditingController passBox = TextEditingController();
  final AppApi appApi = AppApi();

  bool isLoading = false;
  String infoText = '';

  @override
  void dispose() {
    nameBox.dispose();
    passBox.dispose();
    super.dispose();
  }

  Future<void> login() async {
    final String username = nameBox.text.trim();
    final String password = passBox.text.trim();

    if (username.isEmpty || password.isEmpty) {
      setState(() {
        infoText = 'Write username and password.';
      });
      return;
    }

    setState(() {
      isLoading = true;
      infoText = '';
    });

    try {
      final String token = await appApi.login(
        username: username,
        password: password,
      );
      widget.onLoginDone(token);
    } catch (error) {
      setState(() {
        infoText = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: Colors.blue.shade50,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.chat_bubble_outline,
                          color: Colors.blue.shade700,
                          size: 36,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Welcome back',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Login to open your chat.',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        controller: nameBox,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: passBox,
                        obscureText: true,
                        onSubmitted: (_) => login(),
                        decoration: const InputDecoration(
                          labelText: 'Password',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      if (infoText.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 14),
                        Text(
                          infoText,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: FilledButton(
                          onPressed: isLoading ? null : login,
                          child: Text(isLoading ? 'Loading...' : 'Login'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: widget.onOpenRegister,
                        child: const Text('Make new account'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
