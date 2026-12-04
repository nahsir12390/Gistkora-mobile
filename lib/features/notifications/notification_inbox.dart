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
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return ref
      .watch(authRepositoryProvider)
      .accountData(
        'me/notifications${request.$1}',
        query: request.$2 == null ? null : {'cursor': request.$2},
        cancel: cancel,
      );
}, retry: (_, _) => null);

final _unread = _notices(('/unread-count', null));
final _firstPage = _notices(('', null));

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
    _opening?.cancel();
    _poll.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!identical(_owner, session.value)) {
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('You have a new notification.'),
            action: SnackBarAction(
              label: 'Open',
              onPressed: () => _openPush(notice.id, owner),
            ),
          ),
        );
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

  bool _busy = false;
  String? _next;

  bool get _current {
    final state = ref.read(sessionProvider);
    return _available(state) && identical(widget.owner, state.value);
  }

  @override
  void dispose() {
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
    setState(() => _busy = true);
    try {
      final page = await ref
          .read(authRepositoryProvider)
          .accountData(
            'me/notifications',
            query: {'cursor': cursor},
            cancel: _cancel,
          );
      if (!mounted || !_current || revision != ref.read(relationshipRevision)) {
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
      if (mounted) setState(() => _busy = false);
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
      if (mounted) setState(() => _busy = false);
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
    if (available) {
      ref.listen(chatChanges, (_, next) {
        if (!_busy &&
            !_paging &&
            next.hasValue &&
            !next.isLoading &&
            next.value?.typingConversation == null &&
            ModalRoute.of(context)?.isCurrent == true) {
          ref.invalidate(_firstPage);
          ref.invalidate(_unread);
        }
      });
    }
    final state = available ? ref.watch(_firstPage) : null;
    final page = state?.value;
    final rows = <int, Json>{
      for (final notice in [...items(page?['items']), ..._older])
        if (recordId(notice['id']) case final int id) id: notice,
    };
    final next = _paging ? _next : page?['next_cursor'];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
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
                    const PendingConnectionRequests(),
                    if (rows.isNotEmpty) const SizedBox(height: 10),
                    if (rows.isEmpty)
                      const BrandState(
                        'No notifications yet',
                        'New activity will appear here.',
                      ),
                    for (final MapEntry(:key, value: notice) in rows.entries)
                      _NoticeTile(
                        notice: notice,
                        unread:
                            notice['read_at'] == null && !_read.contains(key),
                        onTap: _busy ? null : () => _open(key),
                      ),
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

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({required this.notice, required this.unread, this.onTap});
  final Json notice;
  final bool unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (label, icon) = switch (notice['category']) {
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
    final rawDate = notice['created_at'];
    final stamp = rawDate is String ? rawDate.replaceFirst(' ', 'T') : '';
    final date = DateTime.tryParse(
      RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(stamp) ? stamp : '${stamp}Z',
    )?.toLocal();
    final formats = MaterialLocalizations.of(context);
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
            label,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: date == null
              ? null
              : Text(
                  '${formats.formatShortDate(date)} ${formats.formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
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
