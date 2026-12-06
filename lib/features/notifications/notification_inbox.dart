import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network.dart';
import '../../design/brand.dart';
import '../auth/session.dart';
import '../messaging/chat_realtime.dart';
import '../messaging/chats.dart';
import '../social/profiles.dart';
import '../social/social_api.dart';
import '../social/social_feed.dart' show GistDetails;
import 'android_push.dart';

bool _available(AsyncValue<AccountSession?> session) =>
    !session.isLoading &&
    !session.hasError &&
    session.value?.restricted == false &&
    session.value?.capabilities['in_app_notifications'] == true;

final _notices = FutureProvider.autoDispose.family<Json, (String, String?)>((
  ref,
  request,
) {
  if (!_available(ref.watch(sessionProvider))) {
    throw const ApiFailure('Notifications are unavailable.');
  }
  ref.watch(relationshipRevision);
  ref.watch(notificationRevision);
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return ref
      .watch(authRepositoryProvider)
      .accountData(
        'me/notifications${request.$1}',
        query: request.$2 == null
            ? null
            : {'view': 'activity', 'filter': request.$2},
        cancel: cancel,
      );
}, retry: (_, _) => null);

final _unread = _notices(('/unread-count', null));

Future<void> _openNoticeDestination(
  BuildContext context,
  WidgetRef ref,
  Json notice,
) async {
  final path = notice['path'];
  if (path is! String) return;
  switch (notice['category']) {
    case 'private_message' || 'voice_note':
      final id = RegExp(r'^/api/v1/conversations/([1-9][0-9]{0,17})/messages$')
          .firstMatch(path)
          ?.group(1);
      if (id != null) {
        await openExistingChat(
          context,
          ref,
          int.parse(id),
          invitation: recordId(notice['game_id']),
        );
      }
    case 'post_published':
      final match = RegExp(r'^/api/v1/posts/([1-9][0-9]{0,17})$')
          .firstMatch(path);
      if (match != null) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => GistDetails(
              {'id': int.parse(match.group(1)!)},
              const {},
              (_) {},
            ),
          ),
        );
      }
    case 'connection_request'
        when path == '/api/v1/me/connections?status=pending':
    case 'connection_accepted' when path == '/api/v1/me/connections':
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => NetworkLists(
            initialTab: notice['category'] == 'connection_request' ? 0 : 1,
          ),
        ),
      );
    default:
      final owner = ref.read(sessionProvider).value;
      if (owner != null) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => NotificationInbox(owner)),
        );
      }
  }
}

class NotificationBell extends ConsumerStatefulWidget {
  const NotificationBell({super.key});

  @override
  ConsumerState<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends ConsumerState<NotificationBell> {
  CancelToken? _opening;
  late final Timer _poll;
  late final AppLifecycleListener _lifecycle;
  AccountSession? _owner;
  int? _lastUnread;
  bool _queuedRefresh = false;

  OverlayEntry? _foregroundBanner;
  Timer? _bannerTimer;

  void _dismissBanner() {
    _bannerTimer?.cancel();
    _foregroundBanner?.remove();
    _foregroundBanner?.dispose();
    _foregroundBanner = null;
  }

  void _showForegroundBanner(int id, AccountSession owner) {
    _dismissBanner();
    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(
      builder: (context) => Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Material(
                  color: Brand.cream,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(Brand.radius),
                  child: Semantics(
                    liveRegion: true,
                    child: ListTile(
                      leading: const Icon(
                        Icons.notifications_outlined,
                        color: Brand.actionInk,
                      ),
                      title: const Text('You have a new notification.'),
                      subtitle: TextButton(
                        onPressed: () {
                          _dismissBanner();
                          unawaited(_openPush(id, owner));
                        },
                        style: TextButton.styleFrom(
                          alignment: Alignment.centerLeft,
                        ),
                        child: const Text('Open'),
                      ),
                      trailing: IconButton(
                        tooltip: 'Dismiss notification',
                        onPressed: _dismissBanner,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _foregroundBanner = entry;
    overlay.insert(entry);
    _bannerTimer = Timer(const Duration(seconds: 5), _dismissBanner);
  }

  Future<void> _playSound() async {
    try {
      await const MethodChannel('gistkora/notifications')
          .invokeMethod<void>('play');
    } on PlatformException {
      // The system may have no notification tone available.
    } on MissingPluginException {
      // Android provides the tone channel.
    }
  }

  void _countChanged(AsyncValue<Json> next) {
    if (!mounted ||
        next.isLoading ||
        next.hasError ||
        !_available(ref.read(sessionProvider))) {
      return;
    }
    final value = recordId(next.value?['count']);
    if (value == null) return;
    final old = _lastUnread;
    _lastUnread = value;
    if (old != null &&
        value > old &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(_playSound());
    }
    if (_queuedRefresh) {
      _queuedRefresh = false;
      scheduleMicrotask(_refresh);
    }
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _poll = Timer.periodic(const Duration(seconds: 45), (_) => _refresh());
  }

  void _refresh() {
    if (!mounted ||
        !_available(ref.read(sessionProvider)) ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    if (ref.read(_unread).isLoading) {
      _queuedRefresh = true;
      return;
    }
    ref.invalidate(_unread);
  }

  @override
  void dispose() {
    _dismissBanner();
    _opening?.cancel();
    _poll.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!identical(_owner, session.value)) {
      _dismissBanner();
      _opening?.cancel();
      _opening = null;
      _owner = session.value;
      _lastUnread = null;
      _queuedRefresh = false;
    }
    if (!_available(session)) return const SizedBox.shrink();
    ref.listen(androidPushNotices, (_, next) {
      final notice = next.asData?.value;
      final owner = session.value;
      if (notice == null || owner == null) return;
      if (notice.foreground) {
        _showForegroundBanner(notice.id, owner);
        _refresh();
      } else {
        unawaited(_openPush(notice.id, owner));
      }
    });
    ref.listen(_unread, (_, next) => _countChanged(next));
    ref.listen(chatChanges, (_, next) {
      if (next.hasValue &&
          !next.isLoading &&
          next.value?.typingConversation == null) {
        _refresh();
      }
    });
    final unread = ref.watch(_unread);
    final count = unread.isReloading || unread.hasError
        ? 0
        : recordId(unread.value?['count']) ?? 0;
    return IconButton(
      tooltip: count > 0 ? 'Notifications, $count unread' : 'Notifications',
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text(count > 99 ? '99+' : '$count'),
        child: const Icon(Icons.notifications_none_rounded),
      ),
      onPressed: () async {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => NotificationInbox(ref.read(sessionProvider).value!),
          ),
        );
        if (mounted) _refresh();
      },
    );
  }

  Future<void> _openPush(int id, AccountSession owner) async {
    bool current() =>
        mounted &&
        identical(ref.read(sessionProvider).value, owner) &&
        _available(ref.read(sessionProvider));
    if (!current()) return;
    _opening?.cancel();
    final cancel = _opening = CancelToken();
    try {
      final notice = await ref
          .read(authRepositoryProvider)
          .accountData(
            'me/notifications/$id/read',
            method: 'PUT',
            cancel: cancel,
          );
      if (!mounted || !current() || cancel.isCancelled) return;
      ref.invalidate(_unread);
      await _openNoticeDestination(context, ref, notice);
    } catch (_) {
      if (mounted && current() && !cancel.isCancelled) {
        socialMessage(context, 'This notification is no longer available.');
      }
    } finally {
      if (identical(_opening, cancel)) _opening = null;
    }
  }
}

class NotificationInbox extends ConsumerStatefulWidget {
  const NotificationInbox(this.owner, {super.key});
  final AccountSession owner;

  @override
  ConsumerState<NotificationInbox> createState() => _NotificationInboxState();
}

class _NotificationInboxState extends ConsumerState<NotificationInbox> {
  final _cancel = CancelToken();
  final _older = <Json>[];
  final _read = <int>{};
  bool _paging = false;
  late final Timer _activityPoll;
  late final AppLifecycleListener _activityLifecycle;
  bool _refreshQueued = false;

  @override
  void initState() {
    super.initState();
    _activityLifecycle = AppLifecycleListener(onResume: _refreshLive);
    _activityPoll = Timer.periodic(
      const Duration(seconds: 12),
      (_) => _refreshLive(),
    );
  }

  void _refreshLive() {
    if (!mounted ||
        !_current ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (_busy || ref.read(_firstPage).isLoading) {
      _refreshQueued = true;
      return;
    }
    _refreshQueued = false;
    ref.invalidate(_firstPage);
    ref.invalidate(_unread);
  }

  bool _busy = false;
  String? _next;
  String _filter = 'all';

  static const _filters = {
    'all': 'All',
    'connections': 'Connections',
    'dating': 'Dating',
    'games': 'Games',
  };

  FutureProvider<Json> get _firstPage => _notices(('', _filter));

  bool get _current {
    final state = ref.read(sessionProvider);
    return _available(state) && identical(widget.owner, state.value);
  }

  @override
  void dispose() {
    _activityPoll.cancel();
    _activityLifecycle.dispose();
    _cancel.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy || !_current) return;
    setState(() {
      _older.clear();
      _read.clear();
      _paging = false;
      _next = null;
    });
    ref.invalidate(_unread);
    ref.invalidate(socialData('me/network-summary'));
    try {
      ref.invalidate(_firstPage);
      await ref.read(_firstPage.future);
    } catch (_) {
      // The page renders the failure and retry action.
    }
  }

  Future<void> _loadMore(String cursor) async {
    if (_busy || !_current) return;
    final revision = ref.read(relationshipRevision);
    final activityRevision = ref.read(notificationRevision);
    final filter = _filter;
    setState(() => _busy = true);
    try {
      final page = await ref
          .read(authRepositoryProvider)
          .accountData(
            'me/notifications',
            query: {'view': 'activity', 'filter': filter, 'cursor': cursor},
            cancel: _cancel,
          );
      if (!mounted ||
          !_current ||
          filter != _filter ||
          activityRevision != ref.read(notificationRevision) ||
          revision != ref.read(relationshipRevision)) {
        return;
      }
      setState(() {
        _older.addAll(items(page['items']));
        _paging = true;
        final next = page['next_cursor'];
        _next = next is String && next != cursor ? next : null;
      });
    } catch (error) {
      if (mounted && _current) socialMessage(context, socialError(error));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_refreshQueued) _refreshLive();
      }
    }
  }

  Future<void> _open(int? id) async {
    if (_busy || !_current) return;
    final prior = id == null
        ? [...items(ref.read(_firstPage).value?['items']), ..._older]
        : const <Json>[];
    setState(() => _busy = true);
    try {
      final notice = await ref
          .read(authRepositoryProvider)
          .accountData(
            id == null
                ? 'me/notifications/read-all'
                : 'me/notifications/$id/read',
            method: 'PUT',
            cancel: _cancel,
          );
      if (!mounted || !_current) return;
      setState(() {
        if (id == null) {
          _read.addAll(
            prior.map((notice) => recordId(notice['id'])).whereType<int>(),
          );
        } else {
          _read.add(id);
        }
      });
      ref.invalidate(_unread);
      if (id != null) await _openNoticeDestination(context, ref, notice);
      if (mounted && _current) {
        setState(() {
          _older.clear();
          _paging = false;
          _next = null;
        });
        ref.invalidate(_firstPage);
        ref.invalidate(_unread);
      }
    } catch (error) {
      if (!mounted || !_current) return;
      if (error is ApiFailure && error.status == 404) {
        setState(() {
          _older.clear();
          _paging = false;
          _next = null;
        });
        ref.invalidate(_firstPage);
        ref.invalidate(_unread);
      }
      socialMessage(context, socialError(error));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_refreshQueued) _refreshLive();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionProvider);
    final available = _current;
    ref.listen(relationshipRevision, (_, _) {
      _older.clear();
      _paging = false;
      _next = null;
    });
    ref.listen(notificationRevision, (_, _) {
      _older.clear();
      _read.clear();
      _paging = false;
      _next = null;
    });
    if (available) {
      ref.listen(_firstPage, (_, next) {
        if (_refreshQueued && !next.isLoading) scheduleMicrotask(_refreshLive);
      });
      ref.listen(chatChanges, (_, next) {
        if (next.asData?.value case final signal?
            when signal.typingConversation == null) {
          _refreshLive();
        }
      });
      ref.listen(androidPushNotices, (_, next) {
        if (next.asData?.value.foreground == true) _refreshLive();
      });
    }
    final state = available ? ref.watch(_firstPage) : null;
    final page = state?.value;
    final rows = <Object, Json>{};
    for (final notice in [...items(page?['items']), ..._older]) {
      if (recordId(notice['id']) case final int id) {
        final path = notice['path'];
        final isConversation =
            notice['activity_count'] != null &&
            notice['activity_kind'] != 'game_invitation' &&
            path is String &&
            path.startsWith('/api/v1/conversations/');
        rows.putIfAbsent(isConversation ? path : id, () => notice);
      }
    }
    final now = DateTime.now();
    final sections = <String, List<Json>>{};
    for (final notice in rows.values) {
      final section = _noticeDay(_noticeDate(notice['created_at']), now);
      (sections[section] ??= []).add(notice);
    }
    final next = _paging ? _next : page?['next_cursor'];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity'),
        actions: [
          if (available) const PushSettingsButton(),
          if (available &&
              (recordId(ref.watch(_unread).value?['count']) ?? 0) > 0)
            IconButton(
              tooltip: 'Mark all as read',
              icon: const Icon(Icons.done_all_rounded),
              onPressed: _busy ? null : () => _open(null),
            ),
        ],
      ),
      body: state == null
          ? const BrandState(
              'Notifications unavailable',
              'Return to Home to refresh your account access.',
            )
          : state.when(
              skipLoadingOnReload: false,
              loading: () => const BrandSkeleton(),
              error: (error, _) => BrandState(
                'Could not load notifications',
                socialError(error),
                action: BrandButton('Retry', onPressed: _refresh),
              ),
              data: (_) => RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: 8,
                        children: [
                          for (final filter in _filters.entries)
                            ChoiceChip(
                              label: Text(filter.value),
                              selected: _filter == filter.key,
                              onSelected: _busy
                                  ? null
                                  : (selected) {
                                      if (!selected) return;
                                      setState(() {
                                        _filter = filter.key;
                                        _older.clear();
                                        _read.clear();
                                        _paging = false;
                                        _next = null;
                                      });
                                    },
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_filter == 'all') const PendingConnectionRequests(),
                    if (rows.isEmpty)
                      BrandState(
                        _filter == 'all'
                            ? 'No activity yet'
                            : 'No ${_filters[_filter]!.toLowerCase()} activity yet',
                        'New activity will appear here.',
                      ),
                    for (final section in sections.entries) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 8),
                        child: Text(
                          section.key,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      for (final notice in section.value)
                        if (recordId(notice['id']) case final int id)
                          _NoticeTile(
                            notice: notice,
                            unread:
                                !_read.contains(id) &&
                                ((recordId(notice['unread_count']) ??
                                        (notice['read_at'] == null ? 1 : 0)) >
                                    0),
                            onTap: _busy ? null : () => _open(id),
                          ),
                    ],
                    if (next is String)
                      BrandButton(
                        'Older notifications',
                        secondary: true,
                        onPressed: _busy ? null : () => _loadMore(next),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

DateTime? _noticeDate(Object? value) {
  if (value is! String || value.isEmpty) return null;
  final stamp = value.replaceFirst(' ', 'T');
  return DateTime.tryParse(
    RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(stamp) ? stamp : '${stamp}Z',
  )?.toLocal();
}

String _noticeDay(DateTime? date, DateTime now) {
  if (DateUtils.isSameDay(date, now)) return 'Today';
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  if (DateUtils.isSameDay(date, yesterday)) return 'Yesterday';
  return 'Earlier';
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({required this.notice, required this.unread, this.onTap});
  final Json notice;
  final bool unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final kind = notice['activity_kind'] ?? notice['category'];
    final (label, icon) = switch (kind) {
      'game_invitation' => ('Game invitation', Icons.sports_esports_outlined),
      'post_published' => ('New gist', Icons.forum_outlined),
      'private_message' => ('New message', Icons.chat_bubble_outline_rounded),
      'voice_note' => ('New voice note', Icons.mic_none_rounded),
      'connection_request' => (
        'New connection request',
        Icons.person_add_alt_1_outlined,
      ),
      'connection_accepted' => (
        'Connection accepted',
        Icons.people_outline_rounded,
      ),
      'community_approved' => ('Community approved', Icons.groups_outlined),
      'community_comment' ||
      'post_comment' => ('New comment', Icons.mode_comment_outlined),
      'dating_match' => ('New match', Icons.favorite_border_rounded),
      _ => ('New activity', Icons.notifications_none_rounded),
    };
    final date = _noticeDate(notice['created_at']);
    final formats = MaterialLocalizations.of(context);
    final now = DateTime.now();
    final elapsed = date == null ? null : now.difference(date);
    final timestamp = elapsed == null || date == null
        ? null
        : elapsed.inMinutes < 1
        ? 'Just now'
        : elapsed.inHours < 1
        ? '${elapsed.inMinutes}m ago'
        : DateUtils.isSameDay(date, now)
        ? '${elapsed.inHours}h ago'
        : formats.formatShortDate(date);
    final actor = (notice['actor_name'] as String?)?.trim();
    final actorAvailable = actor != null && actor.isNotEmpty;
    final count = recordId(notice['activity_count']) ?? 1;
    final unreadCount = recordId(notice['unread_count']) ?? 0;
    final description = switch (kind) {
      'game_invitation' => 'Invited you to play',
      'private_message' || 'voice_note' when unread && unreadCount > 1 =>
        'Sent you $unreadCount new messages',
      'private_message' || 'voice_note'
          when unread && unreadCount == 1 && count > 1 =>
        'Sent you 1 new message',
      'private_message' || 'voice_note' when count > 1 => '$count messages',
      'private_message' => 'Sent you a message',
      'voice_note' => 'Sent you a voice note',
      'connection_request' => 'Sent you a connection request',
      'connection_accepted' => 'Accepted your connection request',
      _ => null,
    };
    final showDescription =
        description != null && (actorAvailable || count > 1);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: unread ? Brand.blush : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Brand.radius),
          side: const BorderSide(color: Brand.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: onTap,
          leading: Icon(icon, color: Brand.actionInk),
          title: Text(
            actorAvailable ? actor : label,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          subtitle: !showDescription && timestamp == null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showDescription) Text(description),
                    if (timestamp != null)
                      Padding(
                        padding: EdgeInsets.only(top: showDescription ? 3 : 0),
                        child: Text(
                          timestamp,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      ),
                  ],
                ),
          trailing: unread
              ? const Icon(
                  Icons.circle,
                  size: 9,
                  color: Brand.actionInk,
                  semanticLabel: 'Unread',
                )
              : null,
        ),
      ),
    );
  }
}
