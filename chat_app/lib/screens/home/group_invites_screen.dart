import 'package:flutter/material.dart';

import '../../models/chat_list_item.dart';
import '../../services/app_api.dart';

class GroupInvitesScreen extends StatefulWidget {
  const GroupInvitesScreen({super.key, required this.token});

  final String token;

  @override
  State<GroupInvitesScreen> createState() => _GroupInvitesScreenState();
}

class _GroupInvitesScreenState extends State<GroupInvitesScreen> {
  final AppApi appApi = AppApi();

  List<GroupInviteItem> inviteList = <GroupInviteItem>[];
  bool isLoading = true;
  String infoText = '';

  @override
  void initState() {
    super.initState();
    loadInvites();
  }

  // Bu metot bekleyen grup davetlerini yükler.
  Future<void> loadInvites() async {
    setState(() {
      isLoading = true;
      infoText = '';
    });
    try {
      final List<GroupInviteItem> newList =
          await appApi.getGroupInvites(widget.token);
      if (!mounted) {
        return;
      }
      setState(() {
        inviteList = newList;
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

  // Bu metot bir grup davetini kabul eder.
  Future<void> acceptInvite(GroupInviteItem invite) async {
    try {
      await appApi.acceptGroupInvite(
        token: widget.token,
        groupId: invite.groupId,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Joined ${invite.groupName}.')),
      );
      loadInvites();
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
        title: const Text('Group invites'),
      ),
      body: RefreshIndicator(
        onRefresh: loadInvites,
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
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: loadInvites,
                    child: const Text('Try again'),
                  ),
                ],
              );
            }

            if (inviteList.isEmpty) {
              return const Center(
                child: Text('No pending group invites.'),
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: inviteList.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, indent: 72),
              itemBuilder: (BuildContext context, int index) {
                final GroupInviteItem invite = inviteList[index];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  leading: CircleAvatar(
                    radius: 26,
                    backgroundColor: Colors.purple.shade100,
                    child: Text(
                      invite.groupName.isNotEmpty
                          ? invite.groupName[0].toUpperCase()
                          : '?',
                      style: TextStyle(
                        color: Colors.purple.shade800,
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  title: Text(
                    invite.groupName,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                  subtitle: Text(
                    'Invited by ${invite.inviterUsername}',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                  trailing: FilledButton(
                    onPressed: () => acceptInvite(invite),
                    child: const Text('Join'),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
