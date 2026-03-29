class UserItem {
  const UserItem({
    required this.id,
    required this.username,
  });

  final int id;
  final String username;

  factory UserItem.fromMap(Map<String, dynamic> map) {
    return UserItem(
      id: map['id'] as int? ?? 0,
      username: map['username']?.toString() ?? '',
    );
  }
}
