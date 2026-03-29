import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/chat_item.dart';
import '../../models/user_item.dart';
import '../../services/app_api.dart';
import '../../services/socket_service.dart';
import '../../widgets/chat_bubble.dart';

class GroupChatScreen extends StatefulWidget {
  const GroupChatScreen({
    super.key,
    required this.token,
    required this.myId,
    required this.groupId,
    required this.groupName,
    required this.socketService,
  });

  final String token;
  final int myId;
  final int groupId;
  final String groupName;
  final SocketService socketService;

  @override
  State<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends State<GroupChatScreen> {
  final AppApi appApi = AppApi();
  final TextEditingController textBox = TextEditingController();
  final ScrollController listControl = ScrollController();
  final List<Color> nameColorList = <Color>[
    const Color(0xFFE53935),
    const Color(0xFF8E24AA),
    const Color(0xFF3949AB),
    const Color(0xFF1E88E5),
    const Color(0xFF00897B),
    const Color(0xFF43A047),
    const Color(0xFFFB8C00),
    const Color(0xFF6D4C41),
  ];

  List<ChatMessage> chatList = <ChatMessage>[];
  bool isLoading = true;
  String infoText = '';
  int _tempId = -1;
  String _typingText = '';
  bool _amTyping = false;
  Timer? _typingTimer;

  StreamSubscription<Map<String, dynamic>>? _groupMsgSub;
  StreamSubscription<Map<String, dynamic>>? _typingSub;

  bool _sameMessage(ChatMessage a, ChatMessage b) {
	if (a.id > 0 && b.id > 0) {
		return a.id == b.id;
	}
	return a.senderId == b.senderId &&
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

  Color _readNameColor(int userId) {
	final int safeId = userId < 0 ? -userId : userId;
	return nameColorList[safeId % nameColorList.length];
  }

  @override
  void initState() {
    super.initState();
    _loadMessages();
    _markGroupRead();
    _listenToSocket();
  }

  @override
  void dispose() {
    textBox.dispose();
    listControl.dispose();
    _groupMsgSub?.cancel();
    _typingSub?.cancel();
    _typingTimer?.cancel();
    _sendTypingStatus(false);
    super.dispose();
  }

  // Bu metot grup mesaj geçmişini yükler.
  Future<void> _loadMessages() async {
    setState(() {
      isLoading = true;
      infoText = '';
    });
    try {
      final List<ChatMessage> newList = await appApi.getGroupMessages(
        token: widget.token,
        groupId: widget.groupId,
        myId: widget.myId,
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

  // Bu metot grup mesajlarını okundu yapar.
  Future<void> _markGroupRead() async {
    try {
      await appApi.markGroupRead(
        token: widget.token,
        groupId: widget.groupId,
      );
    } catch (_) {}
  }

  // Bu metot socket üzerinden gelen grup mesajlarını dinler.
  void _listenToSocket() {
    _groupMsgSub = widget.socketService.groupMessages.listen(
      (Map<String, dynamic> data) {
        final int groupId = data['group_id'] as int? ?? 0;
        if (groupId != widget.groupId || !mounted) {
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
        if (msg.senderId != widget.myId) {
          _markGroupRead();
        }
      },
    );

    _typingSub = widget.socketService.typingStatuses.listen(
      (Map<String, dynamic> data) {
        final int groupId = data['group_id'] as int? ?? 0;
        final int senderId = data['sender_id'] as int? ?? 0;
        final bool isTyping = data['is_typing'] as bool? ?? false;
        final String senderName = data['sender_username']?.toString() ?? 'Someone';
        if (!mounted || groupId != widget.groupId || senderId == widget.myId) {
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
      receiverId: 0,
      groupId: widget.groupId,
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

  // Bu metot grup mesajı gönderir.
  void sendMessage() {
    final String content = textBox.text.trim();
    if (content.isEmpty) {
      return;
    }

    final int tempId = _tempId;
    _tempId -= 1;

    final ChatMessage localMsg = ChatMessage.localPending(
      tempId: tempId,
      senderId: widget.myId,
      receiverId: 0,
      groupId: widget.groupId,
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

    widget.socketService.sendGroup(widget.groupId, content);
    setState(() {
      localMsg.status = MessageStatus.sent;
    });
  }

  // Bu metot arkadaş listesinden kullanıcı davet diyaloğunu gösterir.
  Future<void> showInviteDialog() async {
    if (!mounted) {
      return;
    }
    List<UserItem> friendList = <UserItem>[];
    bool isDialogLoading = true;
    String dialogInfoText = '';
    bool didStartLoad = false;
    final Set<int> invitedIdSet = <int>{};

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, void Function(void Function()) setDialogState) {
            Future<void> loadFriendList() async {
              setDialogState(() {
                isDialogLoading = true;
                dialogInfoText = '';
              });
              try {
                final List<UserItem> newList =
                    await appApi.getFriends(widget.token);
                if (!ctx.mounted) {
                  return;
                }
                setDialogState(() {
                  friendList = newList;
                });
              } catch (error) {
                if (!ctx.mounted) {
                  return;
                }
                setDialogState(() {
                  dialogInfoText = error.toString().replaceFirst('Exception: ', '');
                });
              } finally {
                if (ctx.mounted) {
                  setDialogState(() {
                    isDialogLoading = false;
                  });
                }
              }
            }

            Future<void> inviteFriend(UserItem userItem) async {
              setDialogState(() {
                invitedIdSet.add(userItem.id);
              });
              try {
                await appApi.inviteToGroup(
                  token: widget.token,
                  groupId: widget.groupId,
                  username: userItem.username,
                );
                if (!mounted) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Invite sent to ${userItem.username}.')),
                );
              } catch (error) {
                if (!ctx.mounted) {
                  return;
                }
                setDialogState(() {
                  invitedIdSet.remove(userItem.id);
                });
                if (!mounted) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(error.toString().replaceFirst('Exception: ', '')),
                  ),
                );
              }
            }

            if (!didStartLoad) {
              didStartLoad = true;
              Future<void>.microtask(loadFriendList);
            }

            return AlertDialog(
              title: const Text('Invite user'),
              content: SizedBox(
                width: 360,
                child: isDialogLoading
                    ? const SizedBox(
                        height: 140,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : dialogInfoText.isNotEmpty
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                dialogInfoText,
                                style: TextStyle(
                                  color: Theme.of(ctx).colorScheme.error,
                                ),
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: loadFriendList,
                                child: const Text('Try again'),
                              ),
                            ],
                          )
                        : friendList.isEmpty
                            ? const SizedBox(
                                height: 100,
                                child: Center(
                                  child: Text('No friends to invite.'),
                                ),
                              )
                            : ConstrainedBox(
                                constraints: const BoxConstraints(maxHeight: 340),
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: friendList.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (BuildContext context, int index) {
                                    final UserItem userItem = friendList[index];
                                    final bool isInvited = invitedIdSet.contains(userItem.id);
                                    return ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: CircleAvatar(
                                        radius: 20,
                                        backgroundColor: Colors.teal.shade100,
                                        child: Text(
                                          userItem.username.isNotEmpty
                                              ? userItem.username[0].toUpperCase()
                                              : '?',
                                          style: TextStyle(
                                            color: Colors.teal.shade800,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      title: Text(userItem.username),
                                      trailing: isInvited
                                          ? const Text('Sent')
                                          : FilledButton(
                                              onPressed: () => inviteFriend(userItem),
                                              child: const Text('Invite'),
                                            ),
                                    );
                                  },
                                ),
                              ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // Bu metot gruptan ayrılmayı onaylar.
  Future<void> leaveGroup() async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Leave group'),
          content: const Text('Are you sure you want to leave this group?'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Leave'),
            ),
          ],
        );
      },
    );
    if (confirm != true || !mounted) {
      return;
    }
    try {
      await appApi.leaveGroup(
        token: widget.token,
        groupId: widget.groupId,
      );
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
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
        title: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 16,
              backgroundColor: Colors.purple.shade200,
              child: const Icon(Icons.group, size: 16, color: Colors.white),
            ),
            const SizedBox(width: 10),
            Text(widget.groupName),
          ],
        ),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.person_add),
            tooltip: 'Invite user',
            onPressed: showInviteDialog,
          ),
          IconButton(
            icon: const Icon(Icons.exit_to_app),
            tooltip: 'Leave group',
            onPressed: leaveGroup,
          ),
        ],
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
                                nameText: isMine ? '' : msg.senderName,
                                nameColor: isMine ? null : _readNameColor(msg.senderId),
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
              backgroundColor: Colors.purple.shade600,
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
