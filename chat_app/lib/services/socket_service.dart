import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'app_api.dart';

// Bu servis WebSocket bağlantısını yönetir ve olayları dağıtır.
class SocketService {
  SocketService({required this.token});

  final String token;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;

  // Her olay türü için ayrı broadcast stream controller.
  final StreamController<Map<String, dynamic>> _chatMsgCtrl =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _groupMsgCtrl =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _onlineCtrl =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _readCtrl =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _typingCtrl =
      StreamController<Map<String, dynamic>>.broadcast();

  // Ekranlar bu stream'leri dinler.
  Stream<Map<String, dynamic>> get chatMessages => _chatMsgCtrl.stream;
  Stream<Map<String, dynamic>> get groupMessages => _groupMsgCtrl.stream;
  Stream<Map<String, dynamic>> get onlineStatuses => _onlineCtrl.stream;
  Stream<Map<String, dynamic>> get messageReads => _readCtrl.stream;
  Stream<Map<String, dynamic>> get typingStatuses => _typingCtrl.stream;

  // Bu metot WebSocket bağlantısını açar.
  void connect() {
    try {
      _channel = WebSocketChannel.connect(
        Uri.parse('${AppApi.baseSocketUrl}?token=$token'),
      );
      _sub = _channel!.stream.listen(
        _handleData,
        onError: (_) {},
        onDone: () {},
        cancelOnError: false,
      );
    } catch (_) {}
  }

  // Bu metot WebSocket bağlantısını kapatır.
  void disconnect() {
    _sub?.cancel();
    _channel?.sink.close();
    _chatMsgCtrl.close();
    _groupMsgCtrl.close();
    _onlineCtrl.close();
    _readCtrl.close();
    _typingCtrl.close();
  }

  // Bu metot gelen WebSocket verisini işler.
  void _handleData(dynamic rawData) {
    try {
      final Map<String, dynamic> event =
          jsonDecode(rawData.toString()) as Map<String, dynamic>;
      final String type = event['type']?.toString() ?? '';
      final dynamic data = event['data'];
      if (data is! Map<String, dynamic>) {
        return;
      }
      switch (type) {
        case 'chat_message':
          _chatMsgCtrl.add(data);
        case 'group_message':
          _groupMsgCtrl.add(data);
        case 'online_status':
          _onlineCtrl.add(data);
        case 'message_read':
          _readCtrl.add(data);
        case 'typing_status':
          _typingCtrl.add(data);
        default:
          break;
      }
    } catch (_) {}
  }

  // Bu metot bir 1-on-1 mesaj gönderir.
  void send1on1(int receiverId, String content) {
    _channel?.sink.add(jsonEncode(<String, dynamic>{
      'type': 'chat_message',
      'data': <String, dynamic>{
        'receiver_id': receiverId,
        'content': content,
      },
    }));
  }

  // Bu metot bir grup mesajı gönderir.
  void sendGroup(int groupId, String content) {
    _channel?.sink.add(jsonEncode(<String, dynamic>{
      'type': 'group_message',
      'data': <String, dynamic>{
        'group_id': groupId,
        'content': content,
      },
    }));
  }

  // Bu metot yazma durumunu gönderir.
  void sendTypingStatus({
    required int receiverId,
    required int groupId,
    required bool isTyping,
  }) {
    _channel?.sink.add(jsonEncode(<String, dynamic>{
      'type': 'typing_status',
      'data': <String, dynamic>{
        'receiver_id': receiverId,
        'group_id': groupId,
        'is_typing': isTyping,
      },
    }));
  }
}
