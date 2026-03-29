import 'package:flutter/material.dart';

import '../models/chat_item.dart';

class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.message,
    required this.isMine,
    required this.nameText,
    this.nameColor,
  });

  final ChatMessage message;
  final bool isMine;
  final String nameText;
  final Color? nameColor;

  bool get showReadIcon => isMine && !message.isGroupMessage;

  // Bu metot gönderim durumuna göre ikon döner.
  Widget _buildStatusIcon() {
    if (!showReadIcon) {
      return const SizedBox.shrink();
    }
    switch (message.status) {
      case MessageStatus.sending:
        return const Icon(Icons.access_time, size: 14, color: Colors.white70);
      case MessageStatus.sent:
        return const Icon(Icons.done, size: 14, color: Colors.white70);
      case MessageStatus.read:
        return const Icon(Icons.done_all, size: 14, color: Color(0xFF4FC3F7));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 320),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isMine ? const Color(0xFF005C4B) : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMine ? 18 : 4),
            bottomRight: Radius.circular(isMine ? 4 : 18),
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (nameText.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  nameText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isMine ? Colors.white70 : (nameColor ?? Colors.blue.shade700),
                  ),
                ),
              ),
            Text(
              message.content,
              style: TextStyle(
                fontSize: 15,
                color: isMine ? Colors.white : Colors.black87,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (message.timeText.isNotEmpty)
                  Text(
                    _formatTime(message.timeText),
                    style: TextStyle(
                      fontSize: 10,
                      color: isMine ? Colors.white60 : Colors.black38,
                    ),
                  ),
                if (showReadIcon) ...<Widget>[
                  const SizedBox(width: 4),
                  _buildStatusIcon(),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Bu metot ISO zaman metnini kısa formata çevirir.
  String _formatTime(String timeText) {
    try {
      final DateTime dt = DateTime.parse(timeText).toLocal();
      final String h = dt.hour.toString().padLeft(2, '0');
      final String m = dt.minute.toString().padLeft(2, '0');
      return '$h:$m';
    } catch (_) {
      return timeText;
    }
  }
}
