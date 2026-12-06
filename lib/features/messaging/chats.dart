import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network.dart';
import '../../design/brand.dart';
import '../auth/session.dart';
import '../notifications/android_push.dart' show androidPushNotices;
import '../social/profiles.dart' show openConnectionProfile;
import '../social/social_api.dart';
import 'chat_activities.dart';
import 'chat_gists.dart';
import 'chat_games.dart';
import 'chat_realtime.dart';
import 'voice_notes.dart';

bool canChat(AccountSession? session) =>
    session != null &&
    !session.restricted &&
    session.capabilities['private_chat'] == true;

String _chatDraftKey(int account, int conversation) {
  const origin = String.fromEnvironment('API_BASE_URL', defaultValue: 'local');
  final scope = base64Url.encode(utf8.encode(origin));
  return 'gistkora_chat_${scope}_${account}_$conversation';
}

Future<bool> _confirmDeleteChat(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete chat for me?'),
        content: const Text(
          'Your current history will be removed from your account. The other person keeps their copy, and new messages can still arrive.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete for me'),
          ),
        ],
      ),
    ) ??
    false;

final _chatPages = FutureProvider.autoDispose
    .family<Json, (String, String?, bool, String)>((ref, key) async {
      final session = ref.watch(sessionProvider);
      if (session.isLoading || session.hasError || !canChat(session.value)) {
        throw const ApiFailure(
          'Private chats are currently unavailable.',
          status: 403,
        );
      }
      ref.watch(relationshipRevision);
      ref.watch(networkRevision);
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return ref
          .watch(authRepositoryProvider)
          .accountData(
            key.$1,
            query: {
              if (key.$2 != null) 'cursor': key.$2,
              if (key.$3) 'archived': 1,
              if (key.$4.isNotEmpty) 'search': key.$4,
            },
            cancel: cancel,
          );
    }, retry: (_, _) => null);

FutureProvider<Json> _chatPage((String, String?, bool) key) =>
    _chatPages((key.$1, key.$2, key.$3, ''));

DateTime? _chatDate(Object? value) {
  if (value is! String) return null;
  final date = value.replaceFirst(' ', 'T');
  return DateTime.tryParse(
    RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(date) ? date : '${date}Z',
  )?.toLocal();
}

String? _chatTimestamp(BuildContext context, Object? value) {
  final date = _chatDate(value);
  if (date == null) return null;
  final labels = MaterialLocalizations.of(context);
  final time = labels.formatTimeOfDay(
    TimeOfDay.fromDateTime(date),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return DateUtils.isSameDay(date, DateTime.now())
      ? time
      : '${labels.formatShortDate(date)} $time';
}

String _peerName(Json chat) =>
    (chat['peer_display_name'] as String?)?.trim().isNotEmpty == true
    ? chat['peer_display_name'] as String
    : 'Connection';

Future<void> openExistingChat(
  BuildContext context,
  WidgetRef ref,
  int id, {
  int? invitation,
}) async {
  final session = ref.read(sessionProvider);
  if (session.isLoading || session.hasError || !canChat(session.value)) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _Conversation(id, session.value!, invitation: invitation),
    ),
  );
}

Future<void> openChatWithPeer(
  BuildContext context,
  WidgetRef ref,
  int peer,
) async {
  final session = ref.read(sessionProvider).value;
  if (!canChat(session)) return;
  try {
    final summary = await ref
        .read(authRepositoryProvider)
        .accountData('conversations', method: 'POST', body: {'peer_id': peer});
    final id = recordId(summary['id']);
    if (id == null ||
        !context.mounted ||
        !identical(ref.read(sessionProvider).value, session)) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _Conversation(id, session!)),
    );
  } catch (error) {
    if (context.mounted &&
        identical(ref.read(sessionProvider).value, session)) {
      socialMessage(context, socialError(error));
    }
  }
}

class OpenChatButton extends ConsumerStatefulWidget {
  const OpenChatButton(this.peer, {super.key, this.enabled = true});
  final int peer;
  final bool enabled;

  @override
  ConsumerState<OpenChatButton> createState() => _OpenChatButtonState();
}

class _OpenChatButtonState extends ConsumerState<OpenChatButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    return TextButton(
      onPressed:
          !widget.enabled ||
              _busy ||
              session.isLoading ||
              session.hasError ||
              !canChat(session.value)
          ? null
          : () async {
              setState(() => _busy = true);
              try {
                await openChatWithPeer(context, ref, widget.peer);
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            },
      child: const Text('Open chat'),
    );
  }
}

const _chatBorder = Color(0xfff0dfe7);
const _chatMuted = Color(0xff70576c);
const _chatAccent = Color(0xffb83552);

class _ChatAvatar extends StatelessWidget {
  const _ChatAvatar(this.name, {this.size = 46});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            switch (name.toLowerCase().codeUnits.fold(
                  0,
                  (sum, unit) => sum + unit,
                ) %
                3) {
              0 => Brand.actionInk,
              1 => Brand.purple,
              _ => const Color(0xff71518d),
            },
            Brand.plum,
          ],
        ),
      ),
      child: Text(
        name.characters.first.toUpperCase(),
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}

class ChatsPage extends ConsumerStatefulWidget {
  const ChatsPage({super.key, this.onOpenConnections});
  final VoidCallback? onOpenConnections;

  @override
  ConsumerState<ChatsPage> createState() => _ChatsPageState();
}

class _ChatsPageState extends ConsumerState<ChatsPage> {
  String? _cursor;
  bool _archived = false;
  String _search = '';
  final _searchController = TextEditingController();
  Timer? _searchDebounce;

  FutureProvider<Json> _inboxPage(String? cursor, bool archived) =>
      _chatPages(('me/conversations', cursor, archived, _search));

  void _searchChanged(String value) {
    _searchDebounce?.cancel();
    void apply() {
      if (!mounted || value.trim() == _search) return;
      setState(() {
        _search = value.trim();
        _cursor = null;
        _selected = null;
      });
    }

    if (value.trim().isEmpty) {
      apply();
    } else {
      _searchDebounce = Timer(const Duration(milliseconds: 300), apply);
    }
  }

  ({int id, bool muted, int lastMessageId})? _selected;
  CancelToken? _selectionAction;
  AccountSession? _owner;
  late final Timer _inboxPoll;
  bool _inboxRefreshQueued = false;
  late final AppLifecycleListener _inboxLifecycle;

  @override
  void initState() {
    super.initState();
    _inboxLifecycle = AppLifecycleListener(onResume: _refreshInbox);
    _inboxPoll = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _refreshInbox(),
    );
  }

  void _refreshInbox() {
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final session = ref.read(sessionProvider);
    if (!session.isLoading && !session.hasError && canChat(session.value)) {
      final page = _inboxPage(_cursor, _archived);
      if (ref.read(page).isLoading) {
        _inboxRefreshQueued = true;
        return;
      }
      _inboxRefreshQueued = false;
      ref.invalidate(page);
    }
  }

  @override
  void dispose() {
    _selectionAction?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _inboxLifecycle.dispose();
    _inboxPoll.cancel();
    super.dispose();
  }

  Future<void> _changeSelectedChat({
    bool archive = false,
    bool remove = false,
  }) async {
    final selected = _selected;
    if (selected == null || _selectionAction != null) return;
    if (remove && !await _confirmDeleteChat(context)) return;
    if (!mounted || _selected != selected || _selectionAction != null) return;
    final token = CancelToken();
    final archived = _archived;
    final cursor = _cursor;
    final value = archive ? !archived : !selected.muted;
    final verb = archive ? 'archive' : 'mute';
    final field = archive ? 'archived' : 'muted';
    setState(() => _selectionAction = token);
    try {
      final repo = ref.read(authRepositoryProvider);
      await repo.accountData(
        remove
            ? 'conversations/${selected.id}'
            : 'conversations/${selected.id}/$verb',
        method: remove ? 'DELETE' : 'PUT',
        body: remove
            ? {'through_message_id': selected.lastMessageId}
            : {field: value},
        cancel: token,
      );
      if (!mounted || token.isCancelled) return;
      if (remove) {
        try {
          final account = await repo.accountData('me', cancel: token);
          if ((token.isCancelled ? null : recordId(account['id']))
              case final int id) {
            final key = _chatDraftKey(id, selected.id);
            await _ConversationState._draftWrites[key];
            await repo.storage.delete(key: key);
          }
        } catch (_) {
          // A local draft cleanup failure does not undo server-side removal.
        }
      }
      if (!mounted || token.isCancelled) return;
      setState(() => _selected = null);
      ref.invalidate(_inboxPage(cursor, archived));
      ref.invalidate(_inboxPage(null, !archived));
      ref.invalidate(_chatPage(('conversations/${selected.id}', null, false)));
      socialMessage(
        context,
        remove
            ? 'Chat deleted for you'
            : archive
            ? (value ? 'Chat archived' : 'Chat moved to inbox')
            : (value ? 'Chat muted' : 'Chat unmuted'),
      );
    } catch (error) {
      if (mounted && !token.isCancelled) {
        socialMessage(context, socialError(error));
      }
    } finally {
      if (mounted && identical(_selectionAction, token)) {
        setState(() => _selectionAction = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!identical(_owner, session.value)) {
      _owner = session.value;
      _inboxRefreshQueued = false;
      _searchDebounce?.cancel();
      _search = '';
      _searchController.clear();
      _cursor = null;
      _archived = false;
      _selected = null;
      _selectionAction?.cancel();
      _selectionAction = null;
    }
    final provider = _inboxPage(_cursor, _archived);
    final allowed =
        !session.isLoading && !session.hasError && canChat(session.value);
    if (allowed) {
      ref.listen(provider, (_, next) {
        if (_inboxRefreshQueued && !next.isLoading) {
          scheduleMicrotask(_refreshInbox);
        }
      });
      ref.listen(chatChanges, (_, next) {
        if (next.asData?.value case final signal?
            when signal.typingConversation == null) {
          _refreshInbox();
        }
      });
      ref.listen(androidPushNotices, (_, next) {
        if (next.asData?.value.foreground == true) _refreshInbox();
      });
    }
    return Scaffold(
      backgroundColor: Brand.cream,
      appBar: AppBar(
        leading: _selected == null
            ? null
            : IconButton(
                tooltip: 'Clear selection',
                onPressed: _selectionAction == null
                    ? () => setState(() => _selected = null)
                    : null,
                icon: const Icon(Icons.close),
              ),
        title: Text(_selected == null ? 'Chats' : '1 selected'),
        actions: [
          if ((allowed ? _selected : null) case final selected?) ...[
            IconButton(
              tooltip: 'Delete chat',
              onPressed: _selectionAction == null
                  ? () => _changeSelectedChat(remove: true)
                  : null,
              icon: const Icon(Icons.delete_outline),
            ),
            IconButton(
              tooltip: selected.muted ? 'Unmute chat' : 'Mute chat',
              onPressed: _selectionAction == null
                  ? () => _changeSelectedChat(archive: false)
                  : null,
              icon: Icon(
                selected.muted
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
              ),
            ),
            IconButton(
              tooltip: _archived ? 'Move to inbox' : 'Archive chat',
              onPressed: _selectionAction == null
                  ? () => _changeSelectedChat(archive: true)
                  : null,
              icon: Icon(
                _archived ? Icons.unarchive_outlined : Icons.archive_outlined,
              ),
            ),
          ],
          if (allowed && _selected == null && widget.onOpenConnections != null)
            IconButton(
              tooltip: 'Start a chat',
              icon: const Icon(Icons.edit_outlined),
              onPressed: widget.onOpenConnections,
            ),
          if (allowed && _selected == null)
            IconButton(
              tooltip: 'Refresh chats',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                setState(() => _cursor = null);
                ref.invalidate(_inboxPage(null, _archived));
              },
            ),
        ],
        bottom: allowed
            ? PreferredSize(
                preferredSize: Size.fromHeight(
                  112 +
                      (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
                        0,
                        35,
                      ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Column(
                    children: [
                      TextField(
                        controller: _searchController,
                        onChanged: _searchChanged,
                        textInputAction: TextInputAction.search,
                        maxLength: 80,
                        decoration: InputDecoration(
                          hintText: 'Search chats',
                          counterText: '',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _searchController.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear chat search',
                                  onPressed: () {
                                    _searchController.clear();
                                    _searchChanged('');
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.forum_outlined),
                            label: Text('Inbox'),
                          ),
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.archive_outlined),
                            label: Text('Archived'),
                          ),
                        ],
                        style: SegmentedButton.styleFrom(
                          selectedBackgroundColor: Brand.blush,
                          selectedForegroundColor: Brand.plum,
                          foregroundColor: Brand.plum,
                          side: const BorderSide(color: Brand.border),
                        ),
                        selected: {_archived},
                        showSelectedIcon: false,
                        onSelectionChanged: (selection) => setState(() {
                          if (_selectionAction != null) return;
                          _archived = selection.first;
                          _cursor = null;
                          _selected = null;
                        }),
                      ),
                    ],
                  ),
                ),
              )
            : null,
      ),
      body: !allowed
          ? const BrandState(
              'Private chats are unavailable',
              'Chat is available to eligible accounts with an accepted connection.',
            )
          : ref
                .watch(provider)
                .when(
                  skipLoadingOnReload: false,
                  skipLoadingOnRefresh: true,
                  loading: () => const BrandSkeleton(),
                  error: (error, _) => BrandState(
                    'Could not load chats',
                    socialError(error),
                    action: BrandButton(
                      'Retry',
                      onPressed: () => ref.invalidate(provider),
                    ),
                  ),
                  data: (data) {
                    final rows = items(data['items']);
                    if (rows.isEmpty && _search.isNotEmpty && _cursor == null) {
                      return const BrandState(
                        'No matching chats',
                        'Try a different name or check the Archived tab.',
                        icon: Icons.search_off_rounded,
                      );
                    }
                    if (rows.isEmpty && _cursor == null) {
                      if (_archived) {
                        return const BrandState(
                          'No archived chats',
                          'Chats you archive appear here.',
                        );
                      }
                      return BrandState(
                        'No chats yet',
                        'Choose one of your accepted connections to start a chat.',
                        action: widget.onOpenConnections == null
                            ? null
                            : BrandButton(
                                'View connections',
                                onPressed: widget.onOpenConnections,
                              ),
                      );
                    }
                    return RefreshIndicator(
                      onRefresh: () async {
                        ref.invalidate(provider);
                        try {
                          await ref.read(provider.future);
                        } catch (_) {
                          // The inbox provider displays the refresh error.
                        }
                      },
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (_cursor != null)
                            TextButton(
                              onPressed: () => setState(() => _cursor = null),
                              child: const Text('Latest chats'),
                            ),
                          for (final chat in rows)
                            if (recordId(chat['id']) case final int id)
                              Padding(
                                padding: EdgeInsets.zero,
                                child: _InboxTile(
                                  chat: chat,
                                  selected: _selected?.id == id,
                                  onLongPress: () {
                                    if (_selectionAction != null) return;
                                    setState(
                                      () => _selected = (
                                        id: id,
                                        muted: chat['muted'] == true,
                                        lastMessageId:
                                            recordId(chat['last_message_id']) ??
                                            0,
                                      ),
                                    );
                                  },
                                  onTap: () async {
                                    if (_selectionAction != null) return;
                                    if (_selected != null) {
                                      setState(
                                        () => _selected = _selected?.id == id
                                            ? null
                                            : (
                                                id: id,
                                                muted: chat['muted'] == true,
                                                lastMessageId:
                                                    recordId(
                                                      chat['last_message_id'],
                                                    ) ??
                                                    0,
                                              ),
                                      );
                                      return;
                                    }
                                    await Navigator.of(context).push<void>(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            _Conversation(id, session.value!),
                                      ),
                                    );
                                    if (mounted) ref.invalidate(provider);
                                  },
                                ),
                              ),
                          if (data['next_cursor'] case final String next)
                            BrandButton(
                              'Older chats',
                              secondary: true,
                              onPressed: () => setState(() => _cursor = next),
                            ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}

class _InboxAvatar extends ConsumerWidget {
  const _InboxAvatar(this.name, this.path);

  final String name;
  final String? path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = path;
    final fallback = _ChatAvatar(name, size: 40);
    if (url == null) return fallback;
    final bytes = ref.watch(protectedMedia(url)).asData?.value;
    if (bytes == null || bytes.isEmpty) return fallback;
    return ClipOval(
      child: Image.memory(
        bytes,
        width: 40,
        height: 40,
        cacheWidth: 160,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

class _InboxTile extends StatelessWidget {
  const _InboxTile({
    required this.chat,
    required this.onTap,
    required this.onLongPress,
    required this.selected,
  });

  final Json chat;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final name = _peerName(chat);
    final unread = recordId(chat['unread_count']) ?? 0;
    final date = _chatDate(chat['updated_at']);
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final time = date == null
        ? null
        : DateUtils.isSameDay(date, now)
        ? _chatTimestamp(context, chat['updated_at'])
        : DateUtils.isSameDay(date, yesterday)
        ? 'Yesterday'
        : MaterialLocalizations.of(context).formatShortDate(date);
    final theme = Theme.of(context).textTheme;
    final preview = chat['preview'] as Json?;
    final previewText = preview?['text'] as String?;
    final subtitle = switch (previewText) {
      final String message when message.isNotEmpty =>
        preview?['outgoing'] == true ? 'You: $message' : message,
      _ when unread == 1 => '1 unread message',
      _ when unread > 1 => '$unread unread messages',
      _ when recordId(chat['last_message_id']) == null => 'Start chatting',
      _ => 'View messages',
    };
    return Material(
      color: selected ? Brand.lavender : Colors.transparent,
      shape: const Border(bottom: BorderSide(color: Brand.border)),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              if (selected)
                const CircleAvatar(
                  backgroundColor: Brand.plum,
                  foregroundColor: Colors.white,
                  child: Icon(Icons.check),
                )
              else
                _InboxAvatar(name, chat['peer_photo_path'] as String?),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodySmall?.copyWith(
                        color: unread > 0 ? Brand.actionInk : Brand.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 90),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (time != null)
                      Text(
                        time,
                        style: theme.bodySmall?.copyWith(color: Brand.muted),
                      ),
                    const SizedBox(height: 4),
                    if (unread > 0)
                      Semantics(
                        label: unread == 1
                            ? '1 unread message'
                            : '$unread unread messages',
                        excludeSemantics: true,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Brand.actionInk,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            unread > 99 ? '99+' : '$unread',
                            style: theme.labelSmall?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ),
                      )
                    else if (chat['muted'] == true)
                      const Icon(
                        Icons.notifications_off_outlined,
                        size: 16,
                        color: Brand.muted,
                      )
                    else
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: Brand.muted,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Conversation extends ConsumerStatefulWidget {
  const _Conversation(this.id, this.owner, {this.invitation});
  final int? invitation;
  final int id;
  final AccountSession owner;

  @override
  ConsumerState<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends ConsumerState<_Conversation> {
  bool _openedInvitation = false;
  bool _gamesOpen = false;
  int? _gameInvitation;

  void _showGames({int? invitation}) {
    if (!_currentAccount || _revoked) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _gamesOpen = true;
      _gameInvitation = invitation;
    });
  }

  void _closeGames() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _gamesOpen = false);
    _refresh();
  }

  final _draft = TextEditingController();
  final _composerFocus = FocusNode();
  Json? _reply, _pendingReply;
  late final AuthRepository _repository;
  static final _draftWrites = <String, Future<void>>{};
  String? _draftKey;
  bool _restoringDraft = true;

  Future<void> _restoreDraft() async {
    try {
      final account = await _repository.accountData('me', cancel: _cancel);
      final id = recordId(account['id']);
      if (id == null || !mounted || !_currentAccount || _revoked) return;
      final key = _chatDraftKey(id, widget.id);
      await _draftWrites[key];
      final raw = await _repository.storage.read(key: key);
      if (!mounted || !_currentAccount || _revoked) return;
      _draftKey = key;
      if (raw == null) return;
      final saved = jsonDecode(raw);
      if (saved is! Json) return;
      Json? quote(Object? value) =>
          value is int ? {'id': value, 'type': 'unavailable'} : null;
      _draft.text = saved['draft'] as String? ?? '';
      _reply = quote(saved['reply']);
      if (saved['message'] case final String message
          when saved['message_id'] is String) {
        _pendingBody = message;
        _pendingId = saved['message_id'] as String;
        _pendingReply = quote(saved['pending_reply']);
        _error = 'Check the message and retry.';
      }
    } catch (_) {
      // A secure storage or identity lookup failure should not prevent chat.
    } finally {
      if (mounted) setState(() => _restoringDraft = false);
    }
  }

  Future<void> _persistDraft({bool clear = false, bool strict = false}) async {
    final key = _draftKey;
    if (key == null || (_restoringDraft && !clear)) return;
    final data =
        clear || (_draft.text.isEmpty && _pendingBody == null && _reply == null)
        ? null
        : jsonEncode({
            'draft': _draft.text,
            'reply': recordId(_reply?['id']),
            'message': _pendingBody,
            'message_id': _pendingId,
            'pending_reply': recordId(_pendingReply?['id']),
          });
    final previous = _draftWrites[key];
    final write = (previous ?? Future<void>.value()).then((_) {
      return data == null
          ? _repository.storage.delete(key: key)
          : _repository.storage.write(key: key, value: data);
    });
    final settled = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _draftWrites[key] = settled;
    await settled;
    if (identical(_draftWrites[key], settled)) _draftWrites.remove(key);
    if (strict) await write;
  }

  void _saveDraft() => unawaited(_persistDraft());

  void _selectReply(Json message) {
    if (!_currentAccount || _revoked || message['deleted'] == true) {
      return;
    }
    final id = recordId(message['id']);
    if (id == null) return;
    setState(() {
      _reply = {
        'id': id,
        'sender_id': message['sender_id'],
        'type': message['type'] ?? 'text',
        'preview': message['body'],
      };
    });
    _composerFocus.requestFocus();
    _saveDraft();
  }

  final _recentlySent = <int, Json>{};
  final _scroll = ScrollController();
  final _cancel = CancelToken();
  Timer? _typingExpiry;
  DateTime? _lastTyping;
  bool _peerTyping = false;
  bool _typingRequest = false;

  Future<void> _sendTyping(String text) async {
    if (text.trim().isEmpty ||
        widget.owner.messagingChannel == null ||
        _typingRequest ||
        !_currentAccount ||
        _revoked) {
      return;
    }
    final now = DateTime.now();
    if (_lastTyping case final last?
        when now.difference(last) < const Duration(seconds: 3)) {
      return;
    }
    _lastTyping = now;
    _typingRequest = true;
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData('$_path/typing', method: 'POST', cancel: _cancel);
    } catch (_) {
      // Typing is optional and does not affect sending a message.
    } finally {
      _typingRequest = false;
    }
  }

  void _showTyping() {
    _typingExpiry?.cancel();
    if (!_peerTyping) setState(() => _peerTyping = true);
    _typingExpiry = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _peerTyping = false);
    });
  }

  late final Timer _poll;
  late final AppLifecycleListener _lifecycle;
  bool _sending = false;
  bool _refreshAfterSend = false;
  Uint8List? _voiceDraft;
  String? _voiceId;
  bool _recordingVoice = false;
  bool _checkingVoiceAccess = false;
  final _activeVoice = <int>{};
  final _voiceRevoked = ValueNotifier(false);
  bool _savingPreference = false;
  int _read = 0;
  bool _acknowledging = false;
  final _olderCursors = <String>[];
  String? _pendingBody, _pendingId, _error;
  bool _revoked = false;

  String get _path => 'conversations/${widget.id}';
  bool get _currentAccount {
    final session = ref.read(sessionProvider);
    return !session.isLoading &&
        !session.hasError &&
        identical(session.value, widget.owner) &&
        canChat(session.value);
  }

  @override
  void initState() {
    super.initState();
    _repository = ref.read(authRepositoryProvider);
    _draft.addListener(_saveDraft);
    unawaited(_restoreDraft());
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _poll = Timer.periodic(const Duration(seconds: 20), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        if (_activeVoice.isEmpty) {
          _refresh();
        } else {
          unawaited(_checkVoiceAccess());
        }
      }
    });
  }

  Future<void> _checkVoiceAccess() async {
    if (_checkingVoiceAccess || !_currentAccount || _revoked) return;
    _checkingVoiceAccess = true;
    try {
      final summary = await ref
          .read(authRepositoryProvider)
          .accountData(_path, cancel: _cancel);
      if (mounted && _currentAccount && summary['voice'] == null) _refresh();
    } on ApiFailure catch (error) {
      if (!mounted || !_currentAccount || _revoked) return;
      if ([401, 403, 404].contains(error.status)) {
        _revoke();
      } else {
        _refresh();
      }
    } finally {
      _checkingVoiceAccess = false;
    }
  }

  void _refresh() {
    if (!mounted ||
        !_currentAccount ||
        _revoked ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (_sending) {
      _refreshAfterSend = true;
      return;
    }
    ref.invalidate(_chatPage((_path, null, false)));
    ref.invalidate(_chatPage(('$_path/messages', null, false)));
    for (final cursor in _olderCursors) {
      ref.invalidate(_chatPage(('$_path/messages', cursor, false)));
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _poll.cancel();
    _typingExpiry?.cancel();
    _cancel.cancel();
    _voiceRevoked.dispose();
    _draft.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String _uuid() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  void _revoke() {
    _typingExpiry?.cancel();
    _cancel.cancel();
    _voiceRevoked.value = true;
    _draft.removeListener(_saveDraft);
    _draft.clear();
    unawaited(_persistDraft(clear: true));
    setState(() {
      _pendingBody = null;
      _pendingId = null;
      _reply = null;
      _pendingReply = null;
      _recentlySent.clear();
      _voiceDraft = null;
      _voiceId = null;
      _revoked = true;
      _peerTyping = false;
    });
    ref.invalidate(_chatPage(('me/conversations', null, false)));
  }

  Future<void> _recordVoice(int seconds, int maxBytes) async {
    if (_recordingVoice || !_currentAccount || _revoked) return;
    setState(() => _recordingVoice = true);
    final bytes = await showModalBottomSheet<Uint8List>(
      context: context,
      isScrollControlled: true,
      builder: (_) => VoiceDraftSheet(
        limit: Duration(seconds: seconds),
        maxBytes: maxBytes,
        revocation: _voiceRevoked,
      ),
    );
    if (!mounted) return;
    setState(() => _recordingVoice = false);
    if (bytes == null || !_currentAccount || _revoked) return;
    _voiceDraft = bytes;
    _voiceId = _uuid();
    await _send();
  }

  Future<void> _send({bool retry = false}) async {
    if (_sending ||
        _savingPreference ||
        _revoked ||
        !_currentAccount ||
        _restoringDraft) {
      return;
    }
    final body = retry ? _pendingBody ?? '' : _draft.text.trim();
    final voice = _voiceDraft;
    final reply = retry ? _pendingReply : _reply;
    final replyId = recordId(reply?['id']);
    if (voice == null && body.isEmpty) return;
    if (voice == null && !retry) {
      if (body != _pendingBody || replyId != recordId(_pendingReply?['id'])) {
        _pendingId = _uuid();
      }
      _pendingBody = body;
      _pendingReply = reply;
      _reply = null;
    }
    if (voice == null && !retry) _draft.clear();
    setState(() {
      _sending = true;
      _error = null;
    });
    _showNewest();
    try {
      if (voice == null) await _persistDraft(strict: true);
      if (!mounted || !_currentAccount || _revoked) return;
      final response = await ref
          .read(authRepositoryProvider)
          .accountData(
            voice == null ? '$_path/messages' : '$_path/messages/voice',
            method: 'POST',
            cancel: _cancel,
            body: voice == null
                ? {
                    'client_message_id': _pendingId,
                    'body': body,
                    'reply_to_message_id': ?replyId,
                  }
                : FormData.fromMap({
                    'client_message_id': _voiceId,
                    'audio': MultipartFile.fromBytes(
                      voice,
                      filename: 'voice.m4a',
                    ),
                  }),
          );
      if (!mounted || !_currentAccount || _revoked) return;
      final message = response['message'];
      final id = message is Json ? recordId(message['id']) : null;
      if (message is! Json || id == null) {
        throw const ApiFailure('Could not confirm delivery.');
      }
      if (voice == null) {
        _pendingBody = null;
        _pendingId = null;
        _pendingReply = null;
        _saveDraft();
      } else {
        _voiceDraft = null;
        _voiceId = null;
      }
      setState(() {
        _recentlySent[id] = message;
        if (_recentlySent.length > 30) {
          _recentlySent.remove(_recentlySent.keys.first);
        }
      });
      _showNewest();
      ref.invalidate(_chatPage(('me/conversations', null, false)));
    } on ApiFailure catch (error) {
      if (!mounted || !_currentAccount) return;
      if (error.status == 404 && replyId != null) {
        setState(() => _error = 'The original message is unavailable.');
        _refreshAfterSend = true;
      } else if ([401, 403, 404].contains(error.status)) {
        _revoke();
      } else {
        setState(() => _error = socialError(error));
      }
    } catch (error) {
      if (mounted && _currentAccount) {
        setState(() => _error = socialError(error));
      }
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        if (_refreshAfterSend) {
          _refreshAfterSend = false;
          _refresh();
        }
      }
    }
  }

  void _showNewest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  Future<void> _markRead(int id) async {
    if (!mounted ||
        !_currentAccount ||
        _revoked ||
        _acknowledging ||
        id <= _read ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _acknowledging = true;
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData(
            '$_path/read',
            method: 'PUT',
            body: {'message_id': id},
            cancel: _cancel,
          );
      if (!mounted || !_currentAccount) return;
      _read = id;
      ref.read(notificationRevision.notifier).changed();
      ref.invalidate(_chatPage(('me/conversations', null, false)));
    } on ApiFailure catch (error) {
      if (mounted &&
          _currentAccount &&
          [401, 403, 404].contains(error.status)) {
        _revoke();
      }
    } catch (_) {
      // The next successful history refresh can retry the receipt.
    } finally {
      _acknowledging = false;
    }
  }

  Future<void> _changePreference(String field, bool value) async {
    if (_savingPreference || !_currentAccount || _revoked) return;
    setState(() => _savingPreference = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData(
            '$_path/${field == 'archived' ? 'archive' : 'mute'}',
            method: 'PUT',
            body: {field: value},
            cancel: _cancel,
          );
      if (!mounted || !_currentAccount || _revoked) return;
      ref.invalidate(_chatPage(('me/conversations', null, false)));
      ref.invalidate(_chatPage(('me/conversations', null, true)));
      if (field == 'archived') {
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      } else {
        ref.invalidate(_chatPage((_path, null, false)));
        socialMessage(context, value ? 'Chat muted' : 'Chat unmuted');
      }
    } catch (error) {
      if (!mounted || !_currentAccount || _revoked) return;
      if (error is ApiFailure && [401, 403, 404].contains(error.status)) {
        _revoke();
      } else {
        socialMessage(context, socialError(error));
      }
    } finally {
      if (mounted) setState(() => _savingPreference = false);
    }
  }

  Future<void> _openChatTools() async {
    final tool = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Brand.cream,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Chat tools',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                const tools = [
                  (
                    'topics',
                    Icons.lightbulb_outline,
                    'Give Us a Topic',
                    'Pick a question to talk about',
                  ),
                  (
                    'share',
                    Icons.ios_share_outlined,
                    'Share a Gist',
                    'Send a post into this chat',
                  ),
                  (
                    'games',
                    Icons.sports_esports_outlined,
                    'Games',
                    'Invite your connection to play',
                  ),
                  (
                    'collection',
                    Icons.bookmark_border,
                    'Shared Collection',
                    'Open gists you saved together',
                  ),
                ];
                const gap = 10.0;
                final twoColumns =
                    constraints.maxWidth >= 300 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 18;
                final width = twoColumns
                    ? (constraints.maxWidth - gap) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final tool in tools)
                      SizedBox(
                        width: width,
                        child: BrandCard(
                          padding: EdgeInsets.zero,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(Brand.radius),
                            onTap: () => Navigator.pop(context, tool.$1),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  CircleAvatar(
                                    radius: 17,
                                    backgroundColor: Brand.lavender,
                                    foregroundColor: Brand.plum,
                                    child: Icon(tool.$2, size: 19),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    tool.$3,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    tool.$4,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
    if (!mounted || !_currentAccount || _revoked) return;
    switch (tool) {
      case 'topics':
        final message = await openConversationTopics(
          context,
          conversation: widget.id,
          owner: widget.owner,
        );
        if (!mounted || message == null || !_currentAccount || _revoked) return;
        final id = recordId(message['id']);
        if (id != null) setState(() => _recentlySent[id] = message);
        _showNewest();
      case 'share':
        await openShareGist(context, widget.owner, conversation: widget.id);
      case 'games':
        _showGames();
      case 'collection':
        await openSharedCollection(context, widget.owner, widget.id);
      default:
        return;
    }
    if (mounted) _refresh();
  }

  Future<void> _reportMessage(int id) async {
    final reason = await reportReason(context);
    if (!mounted || !_currentAccount || _revoked || reason == null) return;
    try {
      await _repository.accountData(
        '$_path/messages/$id/report',
        method: 'POST',
        body: {'reason': reason},
        cancel: _cancel,
      );
      if (mounted && _currentAccount) {
        socialMessage(context, 'Report submitted');
      }
    } catch (error) {
      if (mounted && _currentAccount) {
        socialMessage(context, socialError(error));
      }
    }
  }

  bool _sendingGameAction = false;
  (int, String, int)? _lastGameCommand;
  String? _gameRequestId;
  final _resolvedInvitations = <int>{};

  Widget? _invitationActions(Json message, bool ready) {
    final invitation = message['game_invitation'];
    if (!ready ||
        invitation is! Json ||
        _resolvedInvitations.contains(recordId(invitation['id']))) {
      return null;
    }
    return Wrap(
      spacing: 8,
      children: [
        if (invitation['invited_by_you'] == true)
          TextButton(
            onPressed: _sendingGameAction
                ? null
                : () => _answerInvitation(invitation, 'cancel'),
            child: const Text('Cancel invitation'),
          )
        else ...[
          FilledButton(
            onPressed: _sendingGameAction
                ? null
                : () => _answerInvitation(invitation, 'accept'),
            child: const Text('Accept'),
          ),
          TextButton(
            onPressed: _sendingGameAction
                ? null
                : () => _answerInvitation(invitation, 'decline'),
            child: const Text('Decline'),
          ),
        ],
      ],
    );
  }

  Future<void> _answerInvitation(Json game, String action) async {
    final id = recordId(game['id']);
    final revision = recordId(game['revision']);
    final round = recordId(game['round']);
    if (!_currentAccount ||
        _revoked ||
        _sendingGameAction ||
        id == null ||
        revision == null ||
        round == null ||
        _resolvedInvitations.contains(id)) {
      return;
    }
    final command = (id, action, revision);
    if (command != _lastGameCommand) {
      _lastGameCommand = command;
      _gameRequestId = _uuid();
    }
    setState(() => _sendingGameAction = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData(
            '$_path/games/$id/actions',
            method: 'POST',
            body: {
              'action': action,
              'revision': revision,
              'round': round,
              'request_id': _gameRequestId,
            },
            cancel: _cancel,
          );
      if (!mounted || !_currentAccount) return;
      setState(() => _resolvedInvitations.add(id));
      _lastGameCommand = null;
      ref.invalidate(socialData('$_path/games'));
      _refresh();
      if (action == 'accept') {
        _showGames(invitation: id);
      }
    } catch (error) {
      if (!mounted || !_currentAccount) return;
      socialMessage(context, socialError(error));
      if (error is ApiFailure && [401, 403, 404, 409].contains(error.status)) {
        _refresh();
      }
    } finally {
      if (mounted) setState(() => _sendingGameAction = false);
    }
  }

  Future<void> _saveSharedGist(int message) async {
    if (!_currentAccount || _revoked) return;
    try {
      await _repository.accountData(
        '$_path/saved-gists/messages/$message',
        method: 'PUT',
        cancel: _cancel,
      );
      if (mounted && _currentAccount) {
        socialMessage(context, 'Saved to Shared Collection');
      }
    } catch (error) {
      if (mounted && _currentAccount) {
        socialMessage(context, socialError(error));
      }
    }
  }

  Future<void> _deleteConversation(int through) async {
    if (_sending || _savingPreference || !await _confirmDeleteChat(context)) {
      return;
    }
    if (!mounted || !_currentAccount || _sending || _savingPreference) return;
    setState(() => _savingPreference = true);
    try {
      await _repository.accountData(
        _path,
        method: 'DELETE',
        body: {'through_message_id': through},
        cancel: _cancel,
      );
      if (!mounted || !_currentAccount) return;
      await _persistDraft(clear: true);
      if (!mounted || !_currentAccount) return;
      ref.invalidate(_chatPage(('me/conversations', null, false)));
      ref.invalidate(_chatPage(('me/conversations', null, true)));
      _refresh();
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted && _currentAccount) {
        socialMessage(context, socialError(error));
      }
    } finally {
      if (mounted) setState(() => _savingPreference = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (_, next) {
      if (!_revoked &&
          !next.isLoading &&
          !identical(next.value, widget.owner)) {
        _revoke();
      }
    });
    ref.watch(sessionProvider);
    if (!_currentAccount || _revoked) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chat')),
        body: Center(
          child: SingleChildScrollView(
            child: BrandState(
              'Chat unavailable',
              'To continue this conversation, both people need an accepted connection and current account access.',
              action: BrandButton(
                'Go back',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      );
    }
    ref.listen(chatChanges, (_, next) {
      if (next.isLoading || next.value == null || !_currentAccount) return;
      if (next.value!.notificationOnly) return;
      final target = next.value!.typingConversation;
      if (target != null) {
        if (target == widget.id && ModalRoute.of(context)?.isCurrent == true) {
          _showTyping();
        }
        return;
      }
      if (_activeVoice.isEmpty) {
        _refresh();
      } else {
        unawaited(_checkVoiceAccess());
      }
    });
    final summary = ref.watch(_chatPage((_path, null, false)));
    final provider = _chatPage(('$_path/messages', null, false));
    final history = ref.watch(provider);
    final oldest = [
      for (final cursor in _olderCursors)
        ref.watch(_chatPage(('$_path/messages', cursor, false))),
    ];
    final nextCursor = (oldest.lastOrNull ?? history).value?['next_cursor'];
    final olderErrorIndex = oldest.indexWhere((page) => page.hasError);
    final loadingOlder = oldest.any((page) => page.isLoading);
    final ready =
        !summary.isReloading &&
        !summary.hasError &&
        summary.hasValue &&
        !history.isReloading &&
        !history.hasError &&
        history.hasValue;
    final olderRevocation = oldest
        .map((page) => page.error)
        .whereType<ApiFailure>()
        .where((error) => [401, 403, 404].contains(error.status))
        .firstOrNull;
    final error = summary.error ?? history.error ?? olderRevocation;
    if (ready && !_openedInvitation && widget.invitation != null) {
      _openedInvitation = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _currentAccount &&
            !_revoked &&
            ModalRoute.of(context)?.isCurrent == true) {
          _showGames(invitation: widget.invitation);
        }
      });
    }
    final revoked =
        error is ApiFailure && [401, 403, 404].contains(error.status);
    if (revoked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_revoked) _revoke();
      });
    }
    // Retain the current page during background refresh. Dependency changes
    // and authorization failures still clear visible history.
    final data = summary.value ?? <String, dynamic>{};
    final messages = ready ? items(history.value!['items']) : <Json>[];
    final latestId = messages.isEmpty ? 0 : recordId(messages.first['id']) ?? 0;
    final cleared = recordId(data['cleared_through_message_id']) ?? 0;
    final sending =
        ready && _sending && (_pendingBody != null || _voiceDraft != null);
    final unsent =
        ready && _error != null && _pendingBody != null && _voiceDraft == null;
    final displayed = [
      if (ready)
        ..._recentlySent.entries
            .where((entry) => entry.key > max(latestId, cleared))
            .map((entry) => entry.value)
            .toList()
            .reversed,
      ...messages.where((message) => (recordId(message['id']) ?? 0) > cleared),
      if (ready && olderRevocation == null)
        ...{
          for (final page in oldest.reversed)
            for (final message in items(page.value?['items']).reversed)
              if (recordId(message['id']) case final int id
                  when id > cleared &&
                      id < (recordId(messages.lastOrNull?['id']) ?? 0))
                id: message,
        }.values.toList().reversed,
    ];
    final voice = data['voice'];
    final voiceSeconds = voice is Map ? recordId(voice['max_seconds']) : null;
    final voiceBytes = voice is Map ? recordId(voice['max_bytes']) : null;
    final voiceSupported =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final peer = recordId(data['peer_id']);
    final receipts = data['receipts'];
    final peerRead = receipts is Map
        ? recordId(receipts['peer_read_id']) ?? 0
        : 0;
    final peerDelivered = receipts is Map
        ? recordId(receipts['peer_delivered_id']) ?? 0
        : 0;
    if (ready) {
      final incoming = messages.where(
        (message) =>
            recordId(message['sender_id']) == peer &&
            message['deleted'] != true,
      );
      final id = incoming.isEmpty ? null : recordId(incoming.first['id']);
      if (id != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => unawaited(_markRead(id)),
        );
      }
    }
    return Scaffold(
      appBar: AppBar(
        title: data.isEmpty || error != null
            ? const Text('Chat')
            : InkWell(
                onTap: peer == null
                    ? null
                    : () => openConnectionProfile(context, peer),
                child: Row(
                  children: [
                    _ChatAvatar(_peerName(data), size: 38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _peerName(data),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          if (ready && _peerTyping)
                            Text(
                              'Typing...',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        actions: [
          if (ready)
            IconButton(
              tooltip: 'Chat tools',
              icon: const Icon(
                Icons.auto_awesome_outlined,
                color: Brand.actionInk,
              ),
              onPressed: _openChatTools,
            ),
          if (ready)
            PopupMenuButton<String>(
              tooltip: 'Chat options',
              enabled: !_savingPreference,
              onSelected: (field) async {
                if (field == 'refresh') {
                  _refresh();
                } else if (field == 'profile' && peer != null) {
                  await openConnectionProfile(context, peer);
                } else if (field == 'delete') {
                  await _deleteConversation(
                    recordId(data['last_message_id']) ?? 0,
                  );
                } else {
                  await _changePreference(field, data[field] != true);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'refresh',
                  child: Text('Refresh messages'),
                ),
                if (peer != null)
                  const PopupMenuItem(
                    value: 'profile',
                    child: Text('View profile'),
                  ),
                PopupMenuItem(
                  value: 'archived',
                  child: Text(
                    data['archived'] == true ? 'Move to inbox' : 'Archive chat',
                  ),
                ),
                PopupMenuItem(
                  value: 'muted',
                  child: Text(
                    data['muted'] == true ? 'Unmute chat' : 'Mute chat',
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Delete chat'),
                ),
              ],
            ),
        ],
      ),
      body: error != null
          ? Center(
              child: SingleChildScrollView(
                child: BrandState(
                  'Chat unavailable',
                  revoked
                      ? 'Current connection and account access are required.'
                      : socialError(error),
                  action: revoked
                      ? null
                      : BrandButton('Retry', onPressed: _refresh),
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  flex: _gamesOpen && ready ? 2 : 1,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xfffffaf8), Color(0xfff8ecfb)],
                      ),
                    ),
                    child: !ready
                        ? const Center(
                            child: SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                semanticsLabel: 'Loading messages',
                              ),
                            ),
                          )
                        : displayed.isEmpty && !sending && !unsent
                        ? Center(
                            child: SingleChildScrollView(
                              child: BrandState(
                                'No messages yet',
                                'Send a message or pick a topic to get talking.',
                                icon: Icons.forum_outlined,
                                action: BrandButton(
                                  'Explore chat tools',
                                  icon: Icons.auto_awesome_outlined,
                                  onPressed: _openChatTools,
                                ),
                              ),
                            ),
                          )
                        : ListView(
                            controller: _scroll,
                            reverse: true,
                            padding: const EdgeInsets.all(16),
                            children: [
                              if (sending || unsent)
                                _MessageBubble(
                                  {
                                    'body': _voiceDraft == null
                                        ? _pendingBody
                                        : 'Voice note',
                                    if (_pendingReply != null &&
                                        _voiceDraft == null)
                                      'reply_to': _pendingReply,
                                  },
                                  own: true,
                                  peerRead: 0,
                                  peerDelivered: 0,
                                  status: sending ? 'Sending...' : 'Not sent',
                                ),
                              for (final (index, message)
                                  in displayed.indexed) ...[
                                _MessageBubble(
                                  message,
                                  key: ValueKey(message['id']),
                                  onSaveGist: message['gist'] is Json
                                      ? () => _saveSharedGist(
                                          recordId(message['id'])!,
                                        )
                                      : null,
                                  invitationActions: _invitationActions(
                                    message,
                                    ready,
                                  ),
                                  onOpenGame:
                                      ready && message['activity'] == 'game'
                                      ? _showGames
                                      : null,
                                  onReport:
                                      message['activity'] != null &&
                                          recordId(message['sender_id']) ==
                                              peer &&
                                          peer != null &&
                                          message['deleted'] != true
                                      ? () => _reportMessage(
                                          recordId(message['id'])!,
                                        )
                                      : null,
                                  onVoiceActive: (active) {
                                    final id = recordId(message['id']);
                                    if (id == null) return;
                                    if (active) {
                                      _activeVoice.add(id);
                                    } else {
                                      _activeVoice.remove(id);
                                    }
                                  },
                                  onReply: !ready || message['deleted'] == true
                                      ? null
                                      : () => _selectReply(message),
                                  peerId: peer,
                                  peerName: _peerName(data),
                                  loadAudio: voiceSupported
                                      ? (path, cancel) => ref
                                            .read(authRepositoryProvider)
                                            .accountAudio(path, cancel)
                                      : null,
                                  own: recordId(message['sender_id']) != peer,
                                  peerRead: peerRead,
                                  peerDelivered: peerDelivered,
                                ),
                                if (_chatDate(message['created_at'])
                                    case final date?
                                    when index + 1 == displayed.length ||
                                        !DateUtils.isSameDay(
                                          date,
                                          _chatDate(
                                            displayed[index + 1]['created_at'],
                                          ),
                                        ))
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      bottom: 16,
                                      top: 6,
                                    ),
                                    child: Center(
                                      child: BrandChip(
                                        DateUtils.isSameDay(
                                              date,
                                              DateTime.now(),
                                            )
                                            ? 'Today'
                                            : MaterialLocalizations.of(context)
                                                  .formatMediumDate(date),
                                      ),
                                    ),
                                  ),
                              ],
                              if (loadingOlder)
                                const LinearProgressIndicator(
                                  semanticsLabel: 'Loading older messages',
                                )
                              else if (olderErrorIndex >= 0)
                                TextButton(
                                  onPressed: () => ref.invalidate(
                                    _chatPage((
                                      '$_path/messages',
                                      _olderCursors[olderErrorIndex],
                                      false,
                                    )),
                                  ),
                                  child: const Text('Retry older messages'),
                                )
                              else if (nextCursor case final String next
                                  when !_olderCursors.contains(next))
                                TextButton(
                                  child: const Text('Older messages'),
                                  onPressed: () =>
                                      setState(() => _olderCursors.add(next)),
                                ),
                            ],
                          ),
                  ),
                ),
                if (ready && _gamesOpen && !_revoked)
                  Expanded(
                    flex: 4,
                    child: ChatGamesPanel(
                      key: ValueKey(_gameInvitation),
                      owner: widget.owner,
                      conversation: widget.id,
                      invitation: _gameInvitation,
                      onClose: _closeGames,
                    ),
                  ),
                if (!_gamesOpen || MediaQuery.viewInsetsOf(context).bottom == 0)
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Color(0xfffffaf8),
                      border: Border(top: BorderSide(color: _chatBorder)),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            AnimatedSize(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.bottomCenter,
                              child: switch (_reply) {
                                final reply? => Row(
                                  children: [
                                    Expanded(
                                      child: _ReplyQuote(
                                        reply: reply,
                                        peerId: peer,
                                        peerName: _peerName(data),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Cancel reply',
                                      onPressed: () {
                                        setState(() => _reply = null);
                                        _saveDraft();
                                      },
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                                  ],
                                ),
                                null => const SizedBox.shrink(),
                              },
                            ),
                            if (_voiceDraft != null && !_sending)
                              TextButton(
                                onPressed: () => setState(() {
                                  _voiceDraft = null;
                                  _voiceId = null;
                                  _error = null;
                                }),
                                child: const Text('Discard voice note'),
                              ),
                            if (_error != null)
                              Text(
                                'Message not confirmed. ${_error!} Tap Retry to try again.',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Brand.actionInk),
                              ),
                            if (unsent)
                              TextButton(
                                onPressed: () {
                                  setState(() {
                                    _pendingId = null;
                                    _pendingBody = null;
                                    _pendingReply = null;
                                    _error = null;
                                  });
                                  _saveDraft();
                                },
                                child: const Text('Discard failed send'),
                              ),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                if (_reply == null &&
                                    voiceSupported &&
                                    voiceSeconds != null &&
                                    voiceBytes != null)
                                  IconButton(
                                    tooltip: 'Record voice note',
                                    onPressed:
                                        ready &&
                                            !_sending &&
                                            !_savingPreference &&
                                            _voiceDraft == null &&
                                            _pendingBody == null &&
                                            !_restoringDraft
                                        ? () => _recordVoice(
                                            voiceSeconds,
                                            voiceBytes,
                                          )
                                        : null,
                                    icon: const Icon(Icons.mic_none_rounded),
                                  ),
                                Expanded(
                                  child: TextField(
                                    controller: _draft,
                                    focusNode: _composerFocus,
                                    readOnly:
                                        _restoringDraft || _savingPreference,
                                    onChanged: (text) =>
                                        unawaited(_sendTyping(text)),
                                    maxLines: 3,
                                    minLines: 1,
                                    maxLength:
                                        recordId(data['text_max']) ?? 2000,
                                    style: const TextStyle(height: 1.4),
                                    keyboardType: TextInputType.multiline,
                                    decoration: InputDecoration(
                                      hintText: 'Write a message',
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: const BorderSide(
                                          color: _chatBorder,
                                        ),
                                      ),
                                      counterText: '',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (_error != null)
                                  Tooltip(
                                    message: 'Retry message',
                                    child: TextButton(
                                      onPressed:
                                          !ready ||
                                              _sending ||
                                              _restoringDraft ||
                                              _savingPreference
                                          ? null
                                          : () => _send(retry: true),
                                      child: const Text('Retry'),
                                    ),
                                  )
                                else
                                  IconButton.filled(
                                    tooltip: 'Send message',
                                    style: IconButton.styleFrom(
                                      backgroundColor: _chatAccent,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size.square(48),
                                    ),
                                    onPressed:
                                        !ready ||
                                            _sending ||
                                            _restoringDraft ||
                                            _savingPreference
                                        ? null
                                        : _send,
                                    icon: const Icon(Icons.send_rounded),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble(
    this.message, {
    super.key,
    this.loadAudio,
    this.onReply,
    this.peerId,
    this.peerName,
    this.onVoiceActive,
    required this.own,
    required this.peerRead,
    required this.peerDelivered,
    this.status,
    this.onSaveGist,
    this.onOpenGame,
    this.invitationActions,
    this.onReport,
  });
  final Json message;
  final bool own;
  final int peerRead, peerDelivered;
  final String? status, peerName;
  final int? peerId;
  final VoidCallback? onReply;
  final VoidCallback? onSaveGist;
  final VoidCallback? onOpenGame;
  final Widget? invitationActions;
  final VoidCallback? onReport;
  final ValueChanged<bool>? onVoiceActive;
  final Future<Uint8List> Function(String, CancelToken)? loadAudio;

  @override
  Widget build(BuildContext context) {
    final id = recordId(message['id']) ?? 0;
    final deleted = message['deleted'] == true;
    final time = _chatTimestamp(context, message['created_at']);
    final audio = message['audio'];
    final path = audio is Map ? audio['path'] : null;
    final duration = audio is Map ? recordId(audio['duration_ms']) : null;
    final receipt = id <= peerRead
        ? 'Read'
        : id <= peerDelivered
        ? 'Delivered'
        : 'Sent';
    return Align(
      alignment: own ? Alignment.centerRight : Alignment.centerLeft,
      child: _SwipeReply(
        onReply: onReply,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 310),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: own
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (message['reply_to'] case final Json reply when !deleted)
                  _ReplyQuote(reply: reply, peerId: peerId, peerName: peerName),
                if (!deleted && message['activity'] == 'gist')
                  SharedGistCard(message['gist'] as Json?, onSave: onSaveGist),
                if (!deleted && message['activity'] == 'topic')
                  _ActivityBubble(
                    icon: Icons.lightbulb_outline,
                    label: 'Conversation starter',
                    title: message['body'] as String? ?? '',
                    action: onReply,
                    actionLabel: 'Reply',
                  ),
                if (!deleted && message['activity'] == 'game')
                  _ActivityBubble(
                    icon: Icons.sports_esports_outlined,
                    label: 'Game invitation',
                    title: (message['body'] as String? ?? '').replaceFirst(
                      'Game invitation: ',
                      '',
                    ),
                    action: invitationActions == null ? onOpenGame : null,
                    actionLabel: 'Open games',
                    extra: invitationActions,
                  ),
                if (deleted ||
                    (!['topic', 'game'].contains(message['activity']) &&
                        (message['activity'] != 'gist' ||
                            (message['body'] as String? ?? '').isNotEmpty)))
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: own
                          ? const LinearGradient(
                              colors: [Color(0xffbd3a4c), Color(0xffa62e52)],
                            )
                          : null,
                      color: own ? null : Colors.white,
                      border: own ? null : Border.all(color: _chatBorder),
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(17),
                        topRight: const Radius.circular(17),
                        bottomLeft: Radius.circular(own ? 17 : 5),
                        bottomRight: Radius.circular(own ? 5 : 17),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child:
                          !deleted &&
                              path is String &&
                              duration != null &&
                              loadAudio != null
                          ? VoicePlayback(
                              duration: Duration(milliseconds: duration),
                              color: own ? Colors.white : Brand.plum,
                              load: (cancel) => loadAudio!(path, cancel),
                              onActive: onVoiceActive,
                            )
                          : Text(
                              deleted
                                  ? 'Message removed'
                                  : (message['body'] as String? ??
                                        (message['type'] == 'voice'
                                            ? 'Voice note unavailable'
                                            : 'Media message')),
                              style: TextStyle(
                                color: own ? Colors.white : Brand.plum,
                                height: 1.5,
                              ),
                            ),
                    ),
                  ),
                if (time != null || (own && !deleted))
                  Padding(
                    padding: const EdgeInsets.only(top: 4, left: 3, right: 3),
                    child: DefaultTextStyle(
                      style: const TextStyle(fontSize: 12, color: _chatMuted),
                      child: Wrap(
                        alignment: own
                            ? WrapAlignment.end
                            : WrapAlignment.start,
                        spacing: 7,
                        children: [
                          if (time != null) Text(time),
                          if (own && !deleted) Text(status ?? receipt),
                        ],
                      ),
                    ),
                  ),
                if (onReport != null)
                  TextButton(onPressed: onReport, child: const Text('Report')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActivityBubble extends StatelessWidget {
  const _ActivityBubble({
    required this.icon,
    required this.label,
    required this.title,
    required this.action,
    required this.actionLabel,
    this.extra,
  });
  final IconData icon;
  final String label, title, actionLabel;
  final VoidCallback? action;
  final Widget? extra;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Brand.blush, Brand.lavender]),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Brand.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: Brand.actionInk),
            const SizedBox(width: 8),
            Flexible(
              child: Text(label, style: Theme.of(context).textTheme.labelLarge),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        if (action != null)
          TextButton(onPressed: action, child: Text(actionLabel)),
        ?extra,
      ],
    ),
  );
}

class _SwipeReply extends StatefulWidget {
  const _SwipeReply({required this.onReply, required this.child});

  final VoidCallback? onReply;
  final Widget child;

  @override
  State<_SwipeReply> createState() => _SwipeReplyState();
}

class _SwipeReplyState extends State<_SwipeReply> {
  static const _replyThreshold = 54.0;
  double _distance = 0;
  bool _dragging = false;

  void _finish({bool commit = false}) {
    final reply = commit && _distance >= _replyThreshold;
    setState(() {
      _distance = 0;
      _dragging = false;
    });
    if (reply) widget.onReply?.call();
  }

  @override
  Widget build(BuildContext context) {
    final reply = widget.onReply;
    if (reply == null) return widget.child;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Reply'): reply,
      },
      child: GestureDetector(
        onLongPress: reply,
        onHorizontalDragUpdate: (details) => setState(() {
          _dragging = true;
          _distance = (_distance + details.delta.dx).clamp(0.0, 72.0);
        }),
        onHorizontalDragEnd: (_) => _finish(commit: true),
        onHorizontalDragCancel: _finish,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.centerLeft,
          children: [
            if (_distance > 0)
              Positioned(
                left: 4,
                child: Opacity(
                  opacity: (_distance / _replyThreshold).clamp(0.0, 1.0),
                  child: const CircleAvatar(
                    radius: 16,
                    backgroundColor: Brand.blush,
                    foregroundColor: Brand.actionInk,
                    child: Icon(Icons.reply_rounded, size: 19),
                  ),
                ),
              ),
            AnimatedContainer(
              duration: _dragging || reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(
                reduceMotion ? 0 : _distance,
                0,
                0,
              ),
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReplyQuote extends StatelessWidget {
  const _ReplyQuote({required this.reply, this.peerId, this.peerName});

  final Json reply;
  final int? peerId;
  final String? peerName;

  @override
  Widget build(BuildContext context) {
    final sender = recordId(reply['sender_id']);
    final label = sender == null || peerId == null
        ? 'Reply'
        : sender == peerId
        ? peerName ?? 'Connection'
        : 'You';
    final preview = switch (reply['type']) {
      'voice' => 'Voice note',
      'unavailable' => 'Original message unavailable',
      _ => reply['preview'] as String? ?? 'Message',
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Brand.lavender,
        borderRadius: BorderRadius.circular(10),
        border: const Border(left: BorderSide(color: Brand.purple, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Brand.plum,
            ),
          ),
          Text(
            preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
