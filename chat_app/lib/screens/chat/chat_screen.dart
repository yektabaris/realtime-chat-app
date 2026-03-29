import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/chat_item.dart';
import '../../services/app_api.dart';
import '../../services/socket_service.dart';
import '../../widgets/chat_bubble.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.token,
    required this.myId,
    required this.friendId,
    required this.friendName,
    required this.socketService,
  });

  final String token;
  final int myId;
  final int friendId;
  final String friendName;
  final SocketService socketService;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final AppApi appApi = AppApi();
  final TextEditingController textBox = TextEditingController();
  final ScrollController listControl = ScrollController();

  List<ChatMessage> chatList = <ChatMessage>[];
  bool isLoading = true;
  String infoText = '';
  int _tempId = -1;
  String _typingText = '';
  bool _amTyping = false;
  Timer? _typingTimer;

  StreamSubscription<Map<String, dynamic>>? _chatMsgSub;
  StreamSubscription<Map<String, dynamic>>? _readSub;
  StreamSubscription<Map<String, dynamic>>? _typingSub;

  bool _sameMessage(ChatMessage a, ChatMessage b) {
    if (a.id > 0 && b.id > 0) {
      return a.id == b.id;
    }
    return a.senderId == b.senderId &&
        a.receiverId == b.receiverId &&
        a.groupId == b.groupId &&
        a.content == b.content &&
        a.timeText == b.timeText;
  }

  List<ChatMessage> _mergeMessages(List<ChatMessage> baseList, List<ChatMessage> addList) {
    final List<ChatMessage> merged = <ChatMessage>[...baseList];
    for (final ChatMessage msg in addList) {
      final bool exists = merged.any((ChatMessage item) => _sameMessage(item, msg));
      if (!exists) {
        merged.add(msg);
      }
    }
    merged.sort((ChatMessage a, ChatMessage b) {
      if (a.id > 0 && b.id > 0) {
        return a.id.compareTo(b.id);
      }
      return a.timeText.compareTo(b.timeText);
    });
    return merged;
  }

  void _addLiveMessage(ChatMessage msg) {
    setState(() {
      chatList = _mergeMessages(chatList, <ChatMessage>[msg]);
    });
    _scrollToBottom();
  }

  @override
  void initState() {
    super.initState();
    _loadAndMarkRead();
    _listenToSocket();
  }

  @override
  void dispose() {
    textBox.dispose();
    listControl.dispose();
    _chatMsgSub?.cancel();
    _readSub?.cancel();
    _typingSub?.cancel();
    _typingTimer?.cancel();
    _sendTypingStatus(false);
    super.dispose();
  }

  // Bu metot mesaj geçmişini yükler ve okundu isteği gönderir.
  Future<void> _loadAndMarkRead() async {
    setState(() {
      isLoading = true;
      infoText = '';
    });
    try {
      final List<ChatMessage> newList = await appApi.getMessages(
        token: widget.token,
        friendId: widget.friendId,
        myId: widget.myId,
      );
      // Arkadaşın bana gönderdiği mesajları okundu olarak işaretle.
      await appApi.markMessagesRead(
        token: widget.token,
        senderId: widget.friendId,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        chatList = _mergeMessages(newList, chatList);
      });
      _scrollToBottom();
    } catch (error) {
      if (!mounted) {
        return;
      }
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

  // Bu metot socket olaylarını dinler.
  void _listenToSocket() {
    // Arkadaştan gelen yeni mesajları dinle.
    _chatMsgSub = widget.socketService.chatMessages.listen(
      (Map<String, dynamic> data) {
        final int senderId = data['sender_id'] as int? ?? 0;
        final int receiverId = data['receiver_id'] as int? ?? 0;
        // Bu sohbete ait olmayan mesajları görmezden gel.
        final bool isFromFriend = senderId == widget.friendId;
        final bool isToFriend = receiverId == widget.friendId &&
            senderId == widget.myId;
        if (!isFromFriend && !isToFriend) {
          return;
        }
        if (!mounted) {
          return;
        }
        final ChatMessage msg =
            ChatMessage.fromMap(data, myId: widget.myId);
        _addLiveMessage(msg);
        if (_typingText.isNotEmpty) {
          setState(() {
            _typingText = '';
          });
        }
        // Arkadaştan gelen mesajı hemen okundu olarak işaretle.
        if (isFromFriend) {
          appApi.markMessagesRead(
            token: widget.token,
            senderId: widget.friendId,
          );
        }
      },
    );

    // Arkadaşın benim mesajlarımı okuduğu olayını dinle.
    _readSub = widget.socketService.messageReads.listen(
      (Map<String, dynamic> data) {
        final int readerId = data['reader_id'] as int? ?? 0;
        final int senderId = data['sender_id'] as int? ?? 0;
        // Arkadaşım benim mesajlarımı okudu.
        if (readerId != widget.friendId || senderId != widget.myId) {
          return;
        }
        if (!mounted) {
          return;
        }
        setState(() {
          for (final ChatMessage msg in chatList) {
            if (msg.senderId == widget.myId &&
                msg.status != MessageStatus.read) {
              msg.status = MessageStatus.read;
            }
          }
        });
      },
    );

    _typingSub = widget.socketService.typingStatuses.listen(
      (Map<String, dynamic> data) {
        final int senderId = data['sender_id'] as int? ?? 0;
        final int receiverId = data['receiver_id'] as int? ?? 0;
        final int groupId = data['group_id'] as int? ?? 0;
        final bool isTyping = data['is_typing'] as bool? ?? false;
        final String senderName = data['sender_username']?.toString() ?? widget.friendName;
        if (!mounted) {
          return;
        }
        if (groupId != 0 || senderId != widget.friendId || receiverId != widget.myId) {
          return;
        }
        setState(() {
          _typingText = isTyping ? '$senderName is typing...' : '';
        });
      },
    );
  }

  void _sendTypingStatus(bool isTyping) {
    if (_amTyping == isTyping) {
      return;
    }
    _amTyping = isTyping;
    widget.socketService.sendTypingStatus(
      receiverId: widget.friendId,
      groupId: 0,
      isTyping: isTyping,
    );
  }

  void _onTextChanged(String text) {
    final bool hasText = text.trim().isNotEmpty;
    if (!hasText) {
      _typingTimer?.cancel();
      _sendTypingStatus(false);
      return;
    }
    _sendTypingStatus(true);
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 2), () {
      _sendTypingStatus(false);
    });
  }

  // Bu metot mesaj gönderir.
  void sendMessage() {
    final String content = textBox.text.trim();
    if (content.isEmpty) {
      return;
    }

    final int tempId = _tempId;
    _tempId -= 1;

    // Önce yerel olarak ekle (sending durumunda).
    final ChatMessage localMsg = ChatMessage.localPending(
      tempId: tempId,
      senderId: widget.myId,
      receiverId: widget.friendId,
      groupId: 0,
      content: content,
    );

    setState(() {
      chatList = <ChatMessage>[...chatList, localMsg];
      infoText = '';
      _typingText = '';
    });
    textBox.clear();
    _typingTimer?.cancel();
    _sendTypingStatus(false);
    _scrollToBottom();

    // Socket ile gönder ve durumu sent olarak güncelle.
    widget.socketService.send1on1(widget.friendId, content);
    setState(() {
      localMsg.status = MessageStatus.sent;
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!listControl.hasClients) {
        return;
      }
      listControl.animateTo(
        listControl.position.maxScrollExtent + 80,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.friendName),
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: isLoading
                ? const Center(child: CircularProgressIndicator())
                : infoText.isNotEmpty && chatList.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            infoText,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      )
                    : chatList.isEmpty
                        ? const Center(child: Text('No messages yet.'))
                        : ListView.builder(
                            controller: listControl,
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                            itemCount: chatList.length,
                            itemBuilder: (BuildContext context, int index) {
                              final ChatMessage msg = chatList[index];
                              final bool isMine =
                                  msg.senderId == widget.myId;
                              return ChatBubble(
                                message: msg,
                                isMine: isMine,
                                nameText: '',
                              );
                            },
                          ),
          ),
          if (infoText.isNotEmpty && chatList.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                infoText,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 13,
                ),
              ),
            ),
          if (_typingText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _typingText,
                  style: TextStyle(
                    color: Colors.green.shade700,
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ),
          _buildInputBar(),
        ],
      ),
    );
  }

  // Bu metot mesaj yazma çubuğunu oluşturur.
  Widget _buildInputBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: textBox,
                onChanged: _onTextChanged,
                onSubmitted: (_) => sendMessage(),
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: 'Write a message',
                  filled: true,
                  fillColor: const Color(0xFFF0F2F5),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            CircleAvatar(
              radius: 24,
              backgroundColor: const Color(0xFF075E54),
              child: IconButton(
                icon: const Icon(Icons.send, color: Colors.white, size: 20),
                onPressed: sendMessage,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
