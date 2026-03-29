import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/chat_list_item.dart';
import '../../models/user_item.dart';
import '../../services/app_api.dart';
import '../../services/socket_service.dart';
import '../../widgets/online_dot.dart';
import '../../widgets/unread_badge.dart';
import '../chat/chat_screen.dart';
import '../chat/group_chat_screen.dart';
import 'group_invites_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.token,
    required this.myId,
    required this.socketService,
    required this.onLogout,
  });

  final String token;
  final int myId;
  final SocketService socketService;
  final VoidCallback onLogout;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final AppApi appApi = AppApi();

  List<ChatListItem> chatList = <ChatListItem>[];
  bool isLoading = true;
  String infoText = '';

  StreamSubscription<Map<String, dynamic>>? _onlineSub;
  StreamSubscription<Map<String, dynamic>>? _chatMsgSub;
  StreamSubscription<Map<String, dynamic>>? _groupMsgSub;
  StreamSubscription<Map<String, dynamic>>? _typingSub;
  int pendingRequestCount = 0;
  int pendingGroupInviteCount = 0;
  final Map<int, bool> _friendTypingMap = <int, bool>{};
  final Map<int, bool> _groupTypingMap = <int, bool>{};

  @override
  void initState() {
    super.initState();
    loadChats();
    _loadInviteMarks();
    _listenToSocket();
  }

  @override
  void dispose() {
    _onlineSub?.cancel();
    _chatMsgSub?.cancel();
    _groupMsgSub?.cancel();
    _typingSub?.cancel();
    super.dispose();
  }

  Future<void> _loadInviteMarks() async {
    try {
      final List<UserItem> pendingList =
          await appApi.getPendingFriendRequests(widget.token);
      final List<GroupInviteItem> groupInviteList =
          await appApi.getGroupInvites(widget.token);
      if (!mounted) {
        return;
      }
      setState(() {
        pendingRequestCount = pendingList.length;
        pendingGroupInviteCount = groupInviteList.length;
      });
    } catch (_) {}
  }

  void _updateFriendPreview({
    required int friendId,
    required String lastMessage,
    required int lastSenderId,
    required bool increaseUnread,
  }) {
    setState(() {
      for (final ChatListItem item in chatList) {
        if (item.isFriend && item.id == friendId) {
          item.lastMessage = lastMessage;
          item.lastSenderId = lastSenderId;
          if (increaseUnread) {
            item.unreadCount += 1;
          }
        }
      }
    });
  }

  void _updateGroupPreview({
    required int groupId,
    required String lastMessage,
    required int lastSenderId,
    required bool increaseUnread,
  }) {
    setState(() {
      for (final ChatListItem item in chatList) {
        if (item.isGroup && item.id == groupId) {
          item.lastMessage = lastMessage;
          item.lastSenderId = lastSenderId;
          if (increaseUnread) {
            item.unreadCount += 1;
          }
        }
      }
    });
  }

  String _readPreviewText(ChatListItem item) {
    if (item.lastMessage.isEmpty) {
      return item.isGroup ? 'Group chat' : (item.isOnline ? 'Online' : 'Offline');
    }
    final String prefix = item.lastSenderId == widget.myId ? 'You: ' : '';
    return '$prefix${item.lastMessage}';
  }

  Widget _buildAppBarIcon({
    required IconData icon,
    required String tipText,
    required VoidCallback onTap,
    required bool showMark,
  }) {
    return IconButton(
      tooltip: tipText,
      onPressed: onTap,
      icon: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Icon(icon),
          if (showMark)
            Positioned(
              right: -1,
              top: -1,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // Bu metot socket olaylarını dinler.
  void _listenToSocket() {
    _onlineSub = widget.socketService.onlineStatuses.listen(
      (Map<String, dynamic> data) {
        final int userId = data['user_id'] as int? ?? 0;
        final bool isOnline = data['is_online'] as bool? ?? false;
        if (!mounted) {
          return;
        }
        setState(() {
          for (final ChatListItem item in chatList) {
            if (item.isFriend && item.id == userId) {
              item.isOnline = isOnline;
            }
          }
        });
      },
    );

    _chatMsgSub = widget.socketService.chatMessages.listen(
      (Map<String, dynamic> data) {
        final int senderId = data['sender_id'] as int? ?? 0;
        final int receiverId = data['receiver_id'] as int? ?? 0;
        final String content = data['content']?.toString() ?? '';
        if (!mounted) {
          return;
        }
        if (senderId == widget.myId) {
          _updateFriendPreview(
            friendId: receiverId,
            lastMessage: content,
            lastSenderId: senderId,
            increaseUnread: false,
          );
          setState(() {
            _friendTypingMap[receiverId] = false;
          });
          return;
        }
        _updateFriendPreview(
          friendId: senderId,
          lastMessage: content,
          lastSenderId: senderId,
          increaseUnread: true,
        );
        setState(() {
          _friendTypingMap[senderId] = false;
        });
      },
    );

    _groupMsgSub = widget.socketService.groupMessages.listen(
      (Map<String, dynamic> data) {
        final int groupId = data['group_id'] as int? ?? 0;
        final int senderId = data['sender_id'] as int? ?? 0;
        final String content = data['content']?.toString() ?? '';
        if (!mounted) {
          return;
        }
        _updateGroupPreview(
          groupId: groupId,
          lastMessage: content,
          lastSenderId: senderId,
          increaseUnread: senderId != widget.myId,
        );
        setState(() {
          _groupTypingMap[groupId] = false;
        });
      },
    );

    _typingSub = widget.socketService.typingStatuses.listen(
      (Map<String, dynamic> data) {
        final int senderId = data['sender_id'] as int? ?? 0;
        final int receiverId = data['receiver_id'] as int? ?? 0;
        final int groupId = data['group_id'] as int? ?? 0;
        final bool isTyping = data['is_typing'] as bool? ?? false;
        if (!mounted || senderId == widget.myId) {
          return;
        }
        if (groupId > 0) {
          setState(() {
            _groupTypingMap[groupId] = isTyping;
          });
          return;
        }
        if (receiverId == widget.myId) {
          setState(() {
            _friendTypingMap[senderId] = isTyping;
          });
        }
      },
    );
  }

  // Bu metot sohbet listesini sunucudan yükler.
  Future<void> loadChats() async {
    setState(() {
      isLoading = true;
      infoText = '';
    });
    try {
      final List<ChatListItem> newList =
          await appApi.getChats(widget.token);
      if (!mounted) {
        return;
      }
      setState(() {
        chatList = newList;
      });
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

  // Bu metot arkadaşla sohbet ekranını açar.
  Future<void> openFriendChat(ChatListItem item) async {
    setState(() {
      item.unreadCount = 0;
    });
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          token: widget.token,
          myId: widget.myId,
          friendId: item.id,
          friendName: item.name,
          socketService: widget.socketService,
        ),
      ),
    );
    // Ekrandan döndükten sonra listeyi yenile.
    loadChats();
  }

  // Bu metot grup sohbet ekranını açar.
  Future<void> openGroupChat(ChatListItem item) async {
    setState(() {
      item.unreadCount = 0;
    });
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GroupChatScreen(
          token: widget.token,
          myId: widget.myId,
          groupId: item.id,
          groupName: item.name,
          socketService: widget.socketService,
        ),
      ),
    );
    loadChats();
  }

  // Bu metot yeni grup oluşturma diyaloğunu gösterir.
  Future<void> showCreateGroupDialog() async {
    final TextEditingController nameBox = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Create group'),
          content: TextField(
            controller: nameBox,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Group name',
              border: OutlineInputBorder(),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create'),
            ),
          ],
        );
      },
    );
    final String groupName = nameBox.text.trim();
    nameBox.dispose();
    if (ok != true || !mounted) {
      return;
    }
    if (groupName.isEmpty) {
      return;
    }
    try {
      await appApi.createGroup(token: widget.token, name: groupName);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group created.')),
      );
      loadChats();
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

  // Bu metot arkadaş ekleme diyaloğunu gösterir.
  Future<void> showAddFriendDialog() async {
    final TextEditingController nameBox = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Add friend'),
          content: TextField(
            controller: nameBox,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Username',
              border: OutlineInputBorder(),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Send'),
            ),
          ],
        );
      },
    );
    final String username = nameBox.text.trim();
    nameBox.dispose();
    if (ok != true || !mounted) {
      return;
    }
    if (username.isEmpty) {
      return;
    }
    try {
      await appApi.sendFriendRequest(token: widget.token, username: username);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Friend request sent to $username.')),
      );
      _loadInviteMarks();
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

  // Bu metot bekleyen arkadaş istekleri diyaloğunu gösterir.
  Future<void> showPendingRequestsDialog() async {
    if (!mounted) {
      return;
    }
    List<UserItem> pendingList = <UserItem>[];
    bool isDialogLoading = true;
    String dialogInfoText = '';
    bool didStartLoad = false;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, void Function(void Function()) setDialogState) {
            Future<void> loadPendingList() async {
              setDialogState(() {
                isDialogLoading = true;
                dialogInfoText = '';
              });
              try {
                final List<UserItem> newList =
                    await appApi.getPendingFriendRequests(widget.token);
                if (!ctx.mounted) {
                  return;
                }
                setDialogState(() {
                  pendingList = newList;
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

            Future<void> acceptRequest(UserItem userItem) async {
              try {
                await appApi.acceptFriendRequest(
                  token: widget.token,
                  username: userItem.username,
                );
                if (!ctx.mounted) {
                  return;
                }
                setDialogState(() {
                  pendingList = pendingList
                      .where((UserItem item) => item.id != userItem.id)
                      .toList();
                });
                await loadChats();
                if (!mounted) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${userItem.username} is now your friend.')),
                );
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

            if (!didStartLoad) {
              didStartLoad = true;
              Future<void>.microtask(loadPendingList);
            }

            return AlertDialog(
              title: const Text('Pending requests'),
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
                                onPressed: loadPendingList,
                                child: const Text('Try again'),
                              ),
                            ],
                          )
                        : pendingList.isEmpty
                            ? const SizedBox(
                                height: 100,
                                child: Center(
                                  child: Text('No pending requests.'),
                                ),
                              )
                            : ConstrainedBox(
                                constraints: const BoxConstraints(maxHeight: 320),
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: pendingList.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (BuildContext context, int index) {
                                    final UserItem userItem = pendingList[index];
                                    return ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(userItem.username),
                                      trailing: FilledButton(
                                        onPressed: () => acceptRequest(userItem),
                                        child: const Text('Accept'),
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
    _loadInviteMarks();
  }

  // Bu metot bir arkadaşı engeller.
  Future<void> blockFriend(ChatListItem item) async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Block user'),
          content: Text('Block ${item.name}? They cannot send you a friend request.'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red,
              ),
              child: const Text('Block'),
            ),
          ],
        );
      },
    );
    if (confirm != true || !mounted) {
      return;
    }
    try {
      await appApi.blockUser(token: widget.token, userId: item.id);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${item.name} blocked.')),
      );
      loadChats();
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

  // Bu metot grup davetleri ekranını açar.
  Future<void> openGroupInvites() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GroupInvitesScreen(token: widget.token),
      ),
    );
    _loadInviteMarks();
    loadChats();
  }

  // Bu metot hesabı siler.
  Future<void> deleteAccount() async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          title: const Text('Delete account'),
          content: const Text('This will delete your account. Are you sure?'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirm != true || !mounted) {
      return;
    }
    try {
      await appApi.deleteUser(widget.token);
      if (!mounted) {
        return;
      }
      widget.onLogout();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.person_add_alt_1),
            tooltip: 'Add friend',
            onPressed: showAddFriendDialog,
          ),
          _buildAppBarIcon(
            icon: Icons.mark_email_unread_outlined,
            tipText: 'Pending requests',
            onTap: showPendingRequestsDialog,
            showMark: pendingRequestCount > 0,
          ),
          _buildAppBarIcon(
            icon: Icons.group_add,
            tipText: 'Group invites',
            onTap: openGroupInvites,
            showMark: pendingGroupInviteCount > 0,
          ),
          PopupMenuButton<String>(
            onSelected: (String value) {
              if (value == 'logout') {
                widget.onLogout();
              } else if (value == 'delete') {
                deleteAccount();
              }
            },
            itemBuilder: (_) => <PopupMenuEntry<String>>[
              const PopupMenuItem<String>(
                value: 'logout',
                child: Text('Logout'),
              ),
              const PopupMenuItem<String>(
                value: 'delete',
                child: Text('Delete account'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: showCreateGroupDialog,
        tooltip: 'Create group',
        child: const Icon(Icons.group_add),
      ),
      body: RefreshIndicator(
        onRefresh: loadChats,
        child: Builder(
          builder: (BuildContext context) {
            if (isLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            if (infoText.isNotEmpty) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: <Widget>[
                  Text(
                    infoText,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: loadChats, child: const Text('Try again')),
                ],
              );
            }

            if (chatList.isEmpty) {
              return const Center(
                child: Text('No chats yet. Add a friend or create a group.'),
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: chatList.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
              itemBuilder: (BuildContext context, int index) {
                final ChatListItem item = chatList[index];
                return _buildChatTile(item);
              },
            );
          },
        ),
      ),
    );
  }

  // Bu metot bir sohbet listesi öğesi oluşturur.
  Widget _buildChatTile(ChatListItem item) {
    final bool isGroup = item.isGroup;
    final bool isTyping = isGroup
        ? (_groupTypingMap[item.id] ?? false)
        : (_friendTypingMap[item.id] ?? false);
    final Color avatarColor =
        isGroup ? Colors.purple.shade100 : Colors.teal.shade100;
    final Color avatarTextColor =
        isGroup ? Colors.purple.shade800 : Colors.teal.shade800;

    final Widget tile = ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          CircleAvatar(
            radius: 26,
            backgroundColor: avatarColor,
            child: Text(
              item.name.isNotEmpty ? item.name[0].toUpperCase() : '?',
              style: TextStyle(
                color: avatarTextColor,
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
          ),
          if (item.isFriend)
            Positioned(
              right: -2,
              bottom: -2,
              child: OnlineDot(isOnline: item.isOnline),
            ),
        ],
      ),
      title: Text(
        item.name,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
      ),
      subtitle: isTyping
          ? const Text(
              'typing...',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.green,
                fontSize: 13,
                fontStyle: FontStyle.italic,
              ),
            )
          : Text(
              _readPreviewText(item),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: item.lastMessage.isEmpty && item.isOnline && item.isFriend
                    ? Colors.green
                    : Colors.grey.shade600,
                fontSize: 13,
              ),
            ),
      trailing: item.unreadCount > 0
          ? UnreadBadge(count: item.unreadCount)
          : isGroup
              ? const Icon(Icons.group, color: Colors.grey, size: 18)
              : const Icon(Icons.chevron_right, color: Colors.grey),
      onTap: () {
        if (isGroup) {
          openGroupChat(item);
        } else {
          openFriendChat(item);
        }
      },
    );

    // Arkadaşa uzun basınca engelleme menüsü.
    if (item.isFriend) {
      return GestureDetector(
        onLongPress: () => blockFriend(item),
        child: tile,
      );
    }
    return tile;
  }
}
