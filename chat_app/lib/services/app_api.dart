import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/chat_item.dart';
import '../models/chat_list_item.dart';
import '../models/user_item.dart';

class AppApi {
  static const String serverIp = '192.168.1.107';
  static const String baseHttpUrl = 'http://$serverIp:8080';
  static const String baseSocketUrl = 'ws://$serverIp:8080/ws';

  // Bu metot kullanıcıyı giriş yaptırır ve token döner.
  Future<String> login({
    required String username,
    required String password,
  }) async {
    final http.Response answer = await http.post(
      Uri.parse('$baseHttpUrl/login'),
      headers: <String, String>{'Content-Type': 'application/json'},
      body: jsonEncode(<String, String>{
        'username': username,
        'password': password,
      }),
    );
    final Map<String, dynamic> data = readMap(answer.body);
    if (answer.statusCode != 200) {
      throw Exception(readError(data, 'Login was not good.'));
    }
    final String token = data['token']?.toString() ?? '';
    if (token.isEmpty) {
      throw Exception('Token is empty.');
    }
    return token;
  }

  // Bu metot yeni hesap oluşturur.
  Future<void> register({
    required String username,
    required String password,
  }) async {
    final http.Response answer = await http.post(
      Uri.parse('$baseHttpUrl/register'),
      headers: <String, String>{'Content-Type': 'application/json'},
      body: jsonEncode(<String, String>{
        'username': username,
        'password': password,
      }),
    );
    if (answer.statusCode != 201) {
      throw Exception(readError(readMap(answer.body), 'Register was not good.'));
    }
  }

  // Bu metot sohbet listesini döner (arkadaşlar + gruplar).
  Future<List<ChatListItem>> getChats(String token) async {
    final http.Response answer = await http.get(
      Uri.parse('$baseHttpUrl/chats'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not get chats.'));
    }
    final List<dynamic> list = jsonDecode(answer.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(ChatListItem.fromMap)
        .toList();
  }

  // Bu metot tüm kullanıcıları döner.
  Future<List<UserItem>> getUsers(String token) async {
    final http.Response answer = await http.get(
      Uri.parse('$baseHttpUrl/users'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not get users.'));
    }
    final List<dynamic> list = jsonDecode(answer.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(UserItem.fromMap)
        .toList();
  }

  // Bu metot iki kullanıcı arasındaki mesaj geçmişini döner.
  Future<List<ChatMessage>> getMessages({
    required String token,
    required int friendId,
    required int myId,
  }) async {
    final http.Response answer = await http.get(
      Uri.parse('$baseHttpUrl/messages/$friendId'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not get messages.'));
    }
    final List<dynamic> list = jsonDecode(answer.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> m) => ChatMessage.fromMap(m, myId: myId))
        .toList();
  }

  // Bu metot bir gruptaki mesajları döner.
  Future<List<ChatMessage>> getGroupMessages({
    required String token,
    required int groupId,
    required int myId,
  }) async {
    final http.Response answer = await http.get(
      Uri.parse('$baseHttpUrl/groups/$groupId/messages'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not get group messages.'));
    }
    final List<dynamic> list = jsonDecode(answer.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map((Map<String, dynamic> m) => ChatMessage.fromMap(m, myId: myId))
        .toList();
  }

  // Bu metot bir arkadaştan gelen mesajları okundu olarak işaretler.
  Future<void> markMessagesRead({
    required String token,
    required int senderId,
  }) async {
    await http.post(
      Uri.parse('$baseHttpUrl/messages/read/$senderId'),
      headers: makeAuthHeader(token),
    );
  }

  // Bu metot bir grubu okundu olarak işaretler.
  Future<void> markGroupRead({
    required String token,
    required int groupId,
  }) async {
    await http.post(
      Uri.parse('$baseHttpUrl/groups/$groupId/read'),
      headers: makeAuthHeader(token),
    );
  }

  // Bu metot arkadaşlık isteği gönderir.
  Future<void> sendFriendRequest({
    required String token,
    required String username,
  }) async {
    final http.Response answer = await http.post(
      Uri.parse('$baseHttpUrl/friends/request'),
      headers: makeAuthHeader(token),
      body: jsonEncode(<String, String>{'username': username}),
    );
    if (answer.statusCode != 201) {
      throw Exception(readError(readMap(answer.body), 'Could not send friend request.'));
    }
  }

  // Bu metot arkadaşlık isteğini kabul eder.
  Future<void> acceptFriendRequest({
    required String token,
    required String username,
  }) async {
    final http.Response answer = await http.post(
      Uri.parse('$baseHttpUrl/friends/accept'),
      headers: makeAuthHeader(token),
      body: jsonEncode(<String, String>{'username': username}),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not accept friend request.'));
    }
  }

  // Bu metot kabul edilmiş arkadaş listesini döner.
  Future<List<UserItem>> getFriends(String token) async {
    final http.Response answer = await http.get(
      Uri.parse('$baseHttpUrl/friends'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not get friends.'));
    }
    final List<dynamic> list = jsonDecode(answer.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(UserItem.fromMap)
        .toList();
  }

  // Bu metot bekleyen arkadaş isteklerini döner.
  Future<List<UserItem>> getPendingFriendRequests(String token) async {
    final http.Response answer = await http.get(
      Uri.parse('$baseHttpUrl/friends/pending'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not get pending requests.'));
    }
	  final Map<String, dynamic> data = readMap(answer.body);
	  final List<dynamic> list = data['incoming_requests'] as List<dynamic>? ?? <dynamic>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(UserItem.fromMap)
        .toList();
  }

  // Bu metot bir arkadaşı listeden siler.
  Future<void> deleteFriend({
    required String token,
    required int friendId,
  }) async {
    final http.Response answer = await http.delete(
      Uri.parse('$baseHttpUrl/friends/$friendId'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not remove friend.'));
    }
  }

  // Bu metot bir kullanıcıyı engeller.
  Future<void> blockUser({
    required String token,
    required int userId,
  }) async {
    final http.Response answer = await http.post(
      Uri.parse('$baseHttpUrl/blocks/$userId'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 201) {
      throw Exception(readError(readMap(answer.body), 'Could not block user.'));
    }
  }

  // Bu metot yeni bir grup oluşturur ve grup bilgisini döner.
  Future<Map<String, dynamic>> createGroup({
    required String token,
    required String name,
  }) async {
    final http.Response answer = await http.post(
      Uri.parse('$baseHttpUrl/groups'),
      headers: makeAuthHeader(token),
      body: jsonEncode(<String, String>{'name': name}),
    );
    if (answer.statusCode != 201) {
      throw Exception(readError(readMap(answer.body), 'Could not create group.'));
    }
    return readMap(answer.body);
  }

  // Bu metot bir gruba kullanıcı davet eder.
  Future<void> inviteToGroup({
    required String token,
    required int groupId,
    required String username,
  }) async {
    final http.Response answer = await http.post(
      Uri.parse('$baseHttpUrl/groups/invite'),
      headers: makeAuthHeader(token),
      body: jsonEncode(<String, dynamic>{
        'group_id': groupId,
        'username': username,
      }),
    );
    if (answer.statusCode != 201) {
      throw Exception(readError(readMap(answer.body), 'Could not send group invite.'));
    }
  }

  // Bu metot bekleyen grup davetlerini döner.
  Future<List<GroupInviteItem>> getGroupInvites(String token) async {
    final http.Response answer = await http.get(
      Uri.parse('$baseHttpUrl/groups/invites'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not get group invites.'));
    }
    final List<dynamic> list = jsonDecode(answer.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(GroupInviteItem.fromMap)
        .toList();
  }

  // Bu metot bir grup davetini kabul eder.
  Future<void> acceptGroupInvite({
    required String token,
    required int groupId,
  }) async {
    final http.Response answer = await http.post(
      Uri.parse('$baseHttpUrl/groups/accept'),
      headers: makeAuthHeader(token),
      body: jsonEncode(<String, dynamic>{'group_id': groupId}),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not accept group invite.'));
    }
  }

  // Bu metot gruptan ayrılır.
  Future<void> leaveGroup({
    required String token,
    required int groupId,
  }) async {
    await http.delete(
      Uri.parse('$baseHttpUrl/groups/$groupId/leave'),
      headers: makeAuthHeader(token),
    );
  }

  // Bu metot hesabı siler.
  Future<void> deleteUser(String token) async {
    final http.Response answer = await http.delete(
      Uri.parse('$baseHttpUrl/user'),
      headers: makeAuthHeader(token),
    );
    if (answer.statusCode != 200) {
      throw Exception(readError(readMap(answer.body), 'Could not delete user.'));
    }
  }

  // Bu metot JWT token içinden kullanıcı ID'sini okur.
  static int readUserIdFromToken(String token) {
    final List<String> parts = token.split('.');
    if (parts.length < 2) {
      return 0;
    }
    String value = parts[1]
        .replaceAll('-', '+')
        .replaceAll('_', '/');
    while (value.length % 4 != 0) {
      value = '$value=';
    }
    try {
      final String jsonText = utf8.decode(base64Decode(value));
      final Map<String, dynamic> data =
          jsonDecode(jsonText) as Map<String, dynamic>;
      final dynamic userIdValue = data['user_id'];
      if (userIdValue is int) {
        return userIdValue;
      }
      if (userIdValue is double) {
        return userIdValue.toInt();
      }
    } catch (_) {}
    return 0;
  }

  Map<String, String> makeAuthHeader(String token) {
    return <String, String>{
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
    };
  }

  Map<String, dynamic> readMap(String text) {
    try {
      final dynamic data = jsonDecode(text);
      if (data is Map<String, dynamic>) {
        return data;
      }
    } catch (_) {}
    return <String, dynamic>{};
  }

  String readError(Map<String, dynamic> data, String defaultText) {
    final String errorText = data['error']?.toString() ?? '';
    if (errorText.isNotEmpty) {
      return errorText;
    }
    return defaultText;
  }
}
