import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network.dart';
import '../../design/brand.dart';
import '../auth/session.dart';
import '../social/social_api.dart';
import 'chat_realtime.dart';
import 'voice_notes.dart';

bool canChat(AccountSession? session) =>
    session != null &&
    !session.restricted &&
    session.capabilities['private_chat'] == true;

final _chatPage = FutureProvider.autoDispose
    .family<Json, (String, String?, bool)>((ref, key) async {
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
            },
            cancel: cancel,
          );
    }, retry: (_, _) => null);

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
  int id,
) async {
  final session = ref.read(sessionProvider);
  if (session.isLoading || session.hasError || !canChat(session.value)) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => _Conversation(id, session.value!)),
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
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffb83552), Brand.plum],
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
  AccountSession? _owner;
  late final Timer _inboxPoll;
  late final AppLifecycleListener _inboxLifecycle;

  @override
  void initState() {
    super.initState();
    _inboxLifecycle = AppLifecycleListener(onResume: _refreshInbox);
    _inboxPoll = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _refreshInbox(),
    );
  }

  void _refreshInbox() {
    if (!mounted ||
        _cursor != null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final session = ref.read(sessionProvider);
    if (!session.isLoading && !session.hasError && canChat(session.value)) {
      ref.invalidate(_chatPage(('me/conversations', null, _archived)));
    }
  }

  @override
  void dispose() {
    _inboxLifecycle.dispose();
    _inboxPoll.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!identical(_owner, session.value)) {
      _owner = session.value;
      _cursor = null;
      _archived = false;
    }
    final provider = _chatPage(('me/conversations', _cursor, _archived));
    final allowed =
        !session.isLoading && !session.hasError && canChat(session.value);
    if (allowed) {
      ref.listen(chatChanges, (_, next) {
        if (next.hasValue &&
            !next.isLoading &&
            next.value?.typingConversation == null &&
            next.value?.notificationOnly != true &&
            _cursor == null) {
          ref.invalidate(provider);
        }
      });
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        actions: [
          if (allowed)
            IconButton(
              tooltip: 'Refresh chats',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                setState(() => _cursor = null);
                ref.invalidate(
                  _chatPage(('me/conversations', null, _archived)),
                );
              },
            ),
        ],
        bottom: allowed
            ? PreferredSize(
                preferredSize: const Size.fromHeight(60),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Inbox')),
                      ButtonSegment(value: true, label: Text('Archived')),
                    ],
                    selected: {_archived},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) => setState(() {
                      _archived = selection.first;
                      _cursor = null;
                    }),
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
                    return ListView(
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
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _InboxTile(
                                chat: chat,
                                onTap: () async {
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
                    );
                  },
                ),
    );
  }
}

class _InboxTile extends StatelessWidget {
  const _InboxTile({required this.chat, required this.onTap});

  final Json chat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = _peerName(chat);
    final unread = recordId(chat['unread_count']) ?? 0;
    final date = _chatDate(chat['updated_at']);
    final time = date == null
        ? null
        : DateUtils.isSameDay(date, DateTime.now())
        ? _chatTimestamp(context, chat['updated_at'])
        : MaterialLocalizations.of(context).formatShortDate(date);
    final theme = Theme.of(context).textTheme;
    return Material(
      color: unread > 0 ? const Color(0xffffece9) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Brand.radius),
        side: const BorderSide(color: Brand.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              _ChatAvatar(name),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      unread > 0
                          ? (unread == 1
                                ? '1 unread message'
                                : '$unread unread messages')
                          : chat['muted'] == true
                          ? 'Muted conversation'
                          : recordId(chat['last_message_id']) == null
                          ? 'Start chatting'
                          : 'Open conversation',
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
                      ExcludeSemantics(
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
  const _Conversation(this.id, this.owner);
  final int id;
  final AccountSession owner;

  @override
  ConsumerState<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends ConsumerState<_Conversation> {
  final _draft = TextEditingController();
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
        _revoked ||
        _cursor != null) {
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
  String? _cursor;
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
    ref.invalidate(_chatPage(('$_path/messages', _cursor, false)));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _poll.cancel();
    _typingExpiry?.cancel();
    _cancel.cancel();
    _voiceRevoked.dispose();
    _draft.dispose();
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
    _draft.clear();
    setState(() {
      _pendingBody = null;
      _pendingId = null;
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
    if (_sending || _revoked || !_currentAccount || _cursor != null) return;
    final body = retry ? _pendingBody ?? '' : _draft.text.trim();
    final voice = _voiceDraft;
    if (voice == null && body.isEmpty) return;
    if (voice == null && body != _pendingBody) {
      _pendingBody = body;
      _pendingId = _uuid();
    }
    if (voice == null && !retry) _draft.clear();
    setState(() {
      _sending = true;
      _error = null;
    });
    _showNewest();
    try {
      final response = await ref
          .read(authRepositoryProvider)
          .accountData(
            voice == null ? '$_path/messages' : '$_path/messages/voice',
            method: 'POST',
            cancel: _cancel,
            body: voice == null
                ? {'client_message_id': _pendingId, 'body': body}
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
      if ([401, 403, 404].contains(error.status)) {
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
      if (_cursor == null) {
        if (_activeVoice.isEmpty) {
          _refresh();
        } else {
          unawaited(_checkVoiceAccess());
        }
      }
    });
    final summary = ref.watch(_chatPage((_path, null, false)));
    final provider = _chatPage(('$_path/messages', _cursor, false));
    final history = ref.watch(provider);
    final ready =
        !summary.isReloading &&
        !summary.hasError &&
        summary.hasValue &&
        !history.isReloading &&
        !history.hasError &&
        history.hasValue;
    final error = summary.error ?? history.error;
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
    final sending =
        ready && _sending && (_pendingBody != null || _voiceDraft != null);
    final unsent =
        ready && _error != null && _pendingBody != null && _voiceDraft == null;
    final displayed = [
      if (ready && _cursor == null)
        ..._recentlySent.entries
            .where((entry) => entry.key > latestId)
            .map((entry) => entry.value)
            .toList()
            .reversed,
      ...messages,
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
    if (ready && _cursor == null) {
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
            : Row(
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
        actions: [
          IconButton(
            tooltip: 'Refresh messages',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
          if (ready)
            PopupMenuButton<String>(
              tooltip: 'Chat options',
              enabled: !_savingPreference,
              onSelected: (field) =>
                  _changePreference(field, data[field] != true),
              itemBuilder: (_) => [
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
                if (_cursor != null)
                  TextButton(
                    onPressed: () => setState(() => _cursor = null),
                    child: const Text('Latest messages'),
                  ),
                Expanded(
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
                        ? const Center(
                            child: SingleChildScrollView(
                              child: BrandState(
                                'No messages yet',
                                'Write a message below and tap Send to start the conversation.',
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
                                  },
                                  own: true,
                                  peerRead: 0,
                                  peerDelivered: 0,
                                  status: sending ? 'Sending...' : 'Not sent',
                                ),
                              for (final message in displayed)
                                _MessageBubble(
                                  message,
                                  key: ValueKey(message['id']),
                                  onVoiceActive: (active) {
                                    final id = recordId(message['id']);
                                    if (id == null) return;
                                    if (active) {
                                      _activeVoice.add(id);
                                    } else {
                                      _activeVoice.remove(id);
                                    }
                                  },
                                  loadAudio: voiceSupported
                                      ? (path, cancel) => ref
                                            .read(authRepositoryProvider)
                                            .accountAudio(path, cancel)
                                      : null,
                                  own: recordId(message['sender_id']) != peer,
                                  peerRead: peerRead,
                                  peerDelivered: peerDelivered,
                                ),
                              if (history.value!['next_cursor']
                                  case final String next)
                                TextButton(
                                  child: const Text('Older messages'),
                                  onPressed: () =>
                                      setState(() => _cursor = next),
                                ),
                            ],
                          ),
                  ),
                ),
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
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              if (voiceSupported &&
                                  voiceSeconds != null &&
                                  voiceBytes != null)
                                IconButton(
                                  tooltip: 'Record voice note',
                                  onPressed:
                                      ready &&
                                          !_sending &&
                                          _voiceDraft == null &&
                                          _cursor == null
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
                                  onChanged: (text) =>
                                      unawaited(_sendTyping(text)),
                                  enabled: _cursor == null,
                                  maxLines: 3,
                                  minLines: 1,
                                  maxLength: recordId(data['text_max']) ?? 2000,
                                  style: const TextStyle(height: 1.4),
                                  keyboardType: TextInputType.multiline,
                                  decoration: InputDecoration(
                                    hintText: _cursor == null
                                        ? 'Write a message'
                                        : 'Go to latest messages to reply',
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
                                        !ready || _sending || _cursor != null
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
                                      !ready || _sending || _cursor != null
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
    this.onVoiceActive,
    required this.own,
    required this.peerRead,
    required this.peerDelivered,
    this.status,
  });
  final Json message;
  final bool own;
  final int peerRead, peerDelivered;
  final String? status;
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
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 310),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: own
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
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
                      alignment: own ? WrapAlignment.end : WrapAlignment.start,
                      spacing: 7,
                      children: [
                        if (time != null) Text(time),
                        if (own && !deleted) Text(status ?? receipt),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
