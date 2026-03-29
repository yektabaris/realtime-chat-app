// Bu enum mesajın gönderim durumunu tutar.
enum MessageStatus { sending, sent, read }

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.receiverId,
    required this.groupId,
    required this.content,
    required this.timeText,
    required this.status,
  });

  final int id;
  final int senderId;
  final String senderName;
  final int receiverId;
  final int groupId;
  final String content;
  final String timeText;

  // Bu alan değişebilir çünkü mesaj okunduğunda güncellenir.
  MessageStatus status;

  bool get isGroupMessage => groupId > 0;

  // Bu sunucudan gelen bir mesajı dönüştürür.
  factory ChatMessage.fromMap(Map<String, dynamic> map, {int myId = 0}) {
    final int senderId = map['sender_id'] as int? ?? 0;
    final bool isRead = map['is_read'] as bool? ?? false;
    MessageStatus status = MessageStatus.sent;
    if (senderId == myId && isRead) {
      status = MessageStatus.read;
    }
    return ChatMessage(
      id: map['id'] as int? ?? 0,
      senderId: senderId,
      senderName: map['sender_username']?.toString() ?? '',
      receiverId: map['receiver_id'] as int? ?? 0,
      groupId: map['group_id'] as int? ?? 0,
      content: map['content']?.toString() ?? '',
      timeText: map['timestamp']?.toString() ?? '',
      status: status,
    );
  }

  // Bu yerel bir bekleyen mesaj oluşturur (henüz sunucuya gitmedi).
  factory ChatMessage.localPending({
    required int tempId,
    required int senderId,
    required int receiverId,
    required int groupId,
    required String content,
  }) {
    return ChatMessage(
      id: tempId,
      senderId: senderId,
      senderName: '',
      receiverId: receiverId,
      groupId: groupId,
      content: content,
      timeText: '',
      status: MessageStatus.sending,
    );
  }
}
