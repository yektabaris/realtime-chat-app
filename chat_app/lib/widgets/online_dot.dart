import 'package:flutter/material.dart';

// Bu widget çevrimiçi durumunu gösteren küçük bir nokta.
class OnlineDot extends StatelessWidget {
  const OnlineDot({super.key, required this.isOnline});

  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: isOnline ? Colors.green : Colors.grey.shade400,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
    );
  }
}
