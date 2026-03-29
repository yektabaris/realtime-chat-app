// Bu model /chats endpoint'inden gelen bir sohbet listesi öğesidir.
class ChatListItem {
  ChatListItem({
    required this.id,
    required this.name,
    required this.type,
    required this.isOnline,
    required this.unreadCount,
    required this.lastMessage,
    required this.lastSenderId,
  });

  final int id;
  final String name;

  // 'friend' veya 'group' olabilir.
  final String type;

  // Bu alan değişebilir çünkü online durumu dinamik güncellenir.
  bool isOnline;

  // Bu alan değişebilir çünkü okunmamış sayısı dinamik güncellenir.
  int unreadCount;

  // Bu alan değişebilir çünkü son mesaj canlı güncellenir.
  String lastMessage;

  // Bu alan değişebilir çünkü son mesaj canlı güncellenir.
  int lastSenderId;

  bool get isFriend => type == 'friend';
  bool get isGroup => type == 'group';

  factory ChatListItem.fromMap(Map<String, dynamic> map) {
    return ChatListItem(
      id: map['id'] as int? ?? 0,
      name: map['name']?.toString() ?? '',
      type: map['type']?.toString() ?? 'friend',
      isOnline: map['is_online'] as bool? ?? false,
      unreadCount: map['unread_count'] as int? ?? 0,
      lastMessage: map['last_message_content']?.toString() ?? '',
      lastSenderId: map['last_message_sender_id'] as int? ?? 0,
    );
  }
}

// Bu model bekleyen grup davetini temsil eder.
class GroupInviteItem {
  const GroupInviteItem({
    required this.groupId,
    required this.groupName,
    required this.inviterUsername,
  });

  final int groupId;
  final String groupName;
  final String inviterUsername;

  factory GroupInviteItem.fromMap(Map<String, dynamic> map) {
    return GroupInviteItem(
      groupId: map['group_id'] as int? ?? 0,
      groupName: map['group_name']?.toString() ?? '',
      inviterUsername: map['inviter_username']?.toString() ?? '',
    );
  }
}
