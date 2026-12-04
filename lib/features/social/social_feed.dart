import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/brand.dart';
import '../auth/session.dart';
import '../messaging/chat_gists.dart';
import 'gist_composer.dart';
import 'profiles.dart';
import 'social_api.dart';

final homeDataProvider = FutureProvider.autoDispose
    .family<Json, (String, String?)>((ref, request) {
      ref.watch(sessionProvider);
      ref.watch(relationshipRevision);
      if (request.$1.startsWith('me/dating/') ||
          request.$1 == 'dating/discover') {
        ref.watch(datingRevision);
      }
      if (request.$1 == 'me/dating/matches') ref.watch(networkRevision);
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return ref
          .watch(authRepositoryProvider)
          .accountData(
            request.$1,
            query: request.$2 == null ? null : {'cursor': request.$2},
            cancel: cancel,
          );
    }, retry: (_, _) => null);

class SocialFeed extends ConsumerStatefulWidget {
  const SocialFeed({
    super.key,
    this.path = 'feed',
    this.title = 'Home',
    this.onDiscover,
    this.notifications,
  });
  final String path, title;
  final VoidCallback? onDiscover;
  final Widget? notifications;

  @override
  ConsumerState<SocialFeed> createState() => _SocialFeedState();
}

class _SocialFeedState extends ConsumerState<SocialFeed> {
  final _scroll = ScrollController();
  final _more = <Json>[];
  final _changes = <int, Json?>{};
  CancelToken? _cancel;
  String? _next, _error;
  bool _pagingStarted = false;
  bool get _home => widget.path == 'feed';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
  }

  void _nearEnd() {
    if (_scroll.position.extentAfter < 300 && _error == null) _loadMore();
  }

  Future<void> _loadMore() async {
    if (_cancel != null) return;
    final firstState = ref.read(homeDataProvider((widget.path, null)));
    if (firstState.isLoading || firstState.hasError) return;
    final first = firstState.value;
    final cursor = _pagingStarted ? _next : first?['next_cursor'] as String?;
    if (cursor == null) return;
    final cancel = CancelToken();
    setState(() {
      _cancel = cancel;
      _error = null;
    });
    try {
      final page = await ref
          .read(authRepositoryProvider)
          .accountData(widget.path, query: {'cursor': cursor}, cancel: cancel);
      if (mounted && !cancel.isCancelled) {
        setState(() {
          _pagingStarted = true;
          _next = page['next_cursor'] == cursor
              ? null
              : page['next_cursor'] as String?;
          _more.addAll(items(page['items']));
        });
      }
    } catch (error) {
      if (mounted && !cancel.isCancelled) {
        setState(() => _error = socialError(error));
      }
    } finally {
      if (mounted && identical(cancel, _cancel)) setState(() => _cancel = null);
    }
  }

  Future<void> _refresh() async {
    _cancel?.cancel();
    setState(() {
      _cancel = null;
      _more.clear();
      _changes.clear();
      _pagingStarted = false;
      _next = null;
      _error = null;
    });
    final provider = homeDataProvider((widget.path, null));
    ref.invalidate(provider);
    try {
      await ref.read(provider.future);
    } catch (_) {}
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = homeDataProvider((widget.path, null));
    ref.listen(provider, (previous, next) {
      if (next.isLoading ||
          next.hasError ||
          (next.hasValue && !identical(previous?.value, next.value))) {
        _cancel?.cancel();
        _cancel = null;
        _more.clear();
        _changes.clear();
        _pagingStarted = false;
        _next = null;
        _error = null;
      }
    });
    final state = ref.watch(provider);
    final page = state.isLoading || state.hasError ? null : state.value;
    final limitPage = _home
        ? page
        : ref.watch(homeDataProvider(('feed', null))).value;
    final limits = limitPage?['limits'] as Json?;
    final rows = <int, Json>{};
    for (final post in [...items(page?['items']), if (page != null) ..._more]) {
      final id = recordId(post['id']);
      if (id != null && (!_changes.containsKey(id) || _changes[id] != null)) {
        rows[id] = _changes[id] ?? post;
      }
    }
    final profile = _home ? ref.watch(socialData('me/profile')).value : null;
    final displayName = (profile?['display_name'] as String?)?.trim();
    final posts = rows.values.toList();
    Future<void> compose() async {
      final posted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => GistComposer(limits ?? const {}),
      );
      if (posted == true && mounted) {
        socialMessage(this.context, 'Gist published.');
        await _refresh();
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: _home
            ? Image.asset(Brand.logo, width: 156, semanticLabel: 'GistKora')
            : Text(widget.title),
        centerTitle: !_home,
        actions: [
          if (_home && widget.notifications != null) widget.notifications!,
          if (_home) const ConnectionRequestsButton(),
          if (_home && widget.onDiscover != null)
            IconButton(
              tooltip: 'Find people',
              onPressed: widget.onDiscover,
              icon: const Icon(Icons.search_rounded),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView.builder(
          key: PageStorageKey(widget.path),
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: posts.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) {
              if (!_home) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (displayName != null && displayName.isNotEmpty)
                      Text(
                        'Hi, ${displayName.split(' ').first} 👋',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    Text(
                      'What’s the gist today?',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 10),
                    const PendingConnectionRequests(),
                    const SizedBox(height: 8),
                    BrandCard(
                      child: Column(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: compose,
                            child: Row(
                              children: [
                                SocialImage(
                                  (profile?['photo'] as Json?)?['path']
                                      as String?,
                                  avatar: true,
                                ),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Text(
                                    'What’s on your mind?',
                                    style: TextStyle(color: Brand.muted),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 22, color: Brand.border),
                          OverflowBar(
                            alignment: MainAxisAlignment.spaceBetween,
                            overflowAlignment: OverflowBarAlignment.end,
                            spacing: 8,
                            children: [
                              TextButton.icon(
                                onPressed: compose,
                                icon: const Icon(Icons.image_outlined),
                                label: const Text('Photo'),
                              ),
                              FilledButton(
                                onPressed: compose,
                                child: const Text('Share a gist'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (widget.onDiscover != null) ...[
                      const SizedBox(height: 12),
                      Material(
                        color: const Color(0xffffede8),
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: widget.onDiscover,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Explore people',
                                        style: TextStyle(
                                          color: Brand.actionInk,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Icon(
                                  Icons.arrow_forward_rounded,
                                  color: Brand.actionInk,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text(
                      'Latest gists',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              );
            }
            if (index <= posts.length) {
              final post = posts[index - 1];
              final id = recordId(post['id'])!;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GistCard(
                  post,
                  key: ValueKey(id),
                  limits: limits ?? const {},
                  onChange: (next) => setState(() => _changes[id] = next),
                ),
              );
            }
            if (state.isLoading && posts.isEmpty) return const BrandSkeleton();
            if (state.hasError) {
              return BrandState(
                'Couldn’t load gists',
                socialError(state.error!),
                action: BrandButton('Retry', onPressed: _refresh),
              );
            }
            if (posts.isEmpty) {
              return const BrandState(
                'No gists yet',
                'Start the conversation with a gist.',
                icon: Icons.forum_outlined,
              );
            }
            if (_cancel != null) return const BrandSkeleton();
            if (_error != null) {
              return BrandState(
                'Couldn’t load more',
                _error!,
                action: BrandButton('Retry', onPressed: _loadMore),
              );
            }
            if ((_pagingStarted ? _next : page?['next_cursor']) != null) {
              return BrandButton(
                'Load more',
                secondary: true,
                onPressed: _loadMore,
              );
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }
}

class GistCard extends ConsumerStatefulWidget {
  const GistCard(
    this.post, {
    super.key,
    required this.limits,
    required this.onChange,
    this.details = false,
  });
  final Json post, limits;
  final ValueChanged<Json?> onChange;
  final bool details;

  @override
  ConsumerState<GistCard> createState() => _GistCardState();
}

class _GistCardState extends ConsumerState<GistCard> {
  Json? _optimistic;
  bool _busy = false;
  Json get _post => _optimistic ?? widget.post;
  int get _id => recordId(widget.post['id'])!;
  AuthRepository get _repo => ref.read(authRepositoryProvider);

  Future<void> _like() async {
    if (_busy) return;
    final liked = _post['liked'] == true;
    final previous = _post;
    final nextCount =
        ((recordId(previous['like_count']) ?? 0) + (liked ? -1 : 1)).clamp(
          0,
          1 << 31,
        );
    setState(() {
      _busy = true;
      _optimistic = {...previous, 'liked': !liked, 'like_count': nextCount};
    });
    try {
      final result = await _repo.accountData(
        'posts/$_id/like',
        method: liked ? 'DELETE' : 'POST',
      );
      if (mounted) widget.onChange({...previous, ...result});
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _optimistic = null;
        });
      }
    }
  }

  Future<void> _option(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      switch (action) {
        case 'edit':
          final saved = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => GistComposer(widget.limits, post: _post),
          );
          if (saved != true || !mounted) return;
          final updated = await _repo.accountData('posts/$_id');
          if (mounted) widget.onChange(updated);
        case 'delete':
          if (!await confirmAction(context, 'Delete this gist?') || !mounted) {
            return;
          }
          await _repo.accountData('posts/$_id', method: 'DELETE');
          if (mounted) widget.onChange(null);
        case 'report':
          final reason = await reportReason(context);
          if (reason == null || !mounted) return;
          await _repo.accountData(
            'posts/$_id/report',
            method: 'POST',
            body: {'reason': reason},
          );
          if (mounted) socialMessage(context, 'Report submitted.');
      }
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _details() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => GistDetails(_post, widget.limits, widget.onChange),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final author = _post['author'] as Json?;
    final owner = _post['is_owner'] == true;
    final username = author?['username'] as String?;
    final rawTimestamp = _post['created_at']?.toString() ?? '';
    final parsedTimestamp = DateTime.tryParse(
      RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$').hasMatch(rawTimestamp)
          ? '${rawTimestamp.replaceFirst(' ', 'T')}Z'
          : rawTimestamp,
    )?.toLocal();
    final locale = MaterialLocalizations.of(context);
    final elapsed = parsedTimestamp == null
        ? null
        : DateTime.now().difference(parsedTimestamp);
    final date = parsedTimestamp == null
        ? ''
        : elapsed != null && !elapsed.isNegative && elapsed.inMinutes < 1
        ? 'Just now'
        : elapsed != null && !elapsed.isNegative && elapsed.inHours < 1
        ? '${elapsed.inMinutes}m ago'
        : elapsed != null && !elapsed.isNegative && elapsed.inDays < 1
        ? '${elapsed.inHours}h ago'
        : '${locale.formatShortDate(parsedTimestamp)} · ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(parsedTimestamp))}';
    final liked = _post['liked'] == true;
    return BrandCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SocialImage(
              author?['photo_path'] as String?,
              avatar: true,
            ),
            title: Text(
              author?['display_name'] as String? ?? 'GistKora member',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                if (username != null) '@$username',
                if (date.isNotEmpty) date,
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            onTap: username == null || owner
                ? null
                : () => openPublicProfile(context, username),
            trailing: PopupMenuButton<String>(
              enabled: !_busy,
              onSelected: _option,
              itemBuilder: (_) => owner
                  ? const [
                      PopupMenuItem(value: 'edit', child: Text('Edit gist')),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete gist'),
                      ),
                    ]
                  : const [
                      PopupMenuItem(
                        value: 'report',
                        child: Text('Report gist'),
                      ),
                    ],
            ),
          ),
          if (_post['visibility'] case final String visibility)
            Align(
              alignment: Alignment.centerLeft,
              child: BrandChip(switch (visibility) {
                'private' => 'Only me',
                'connections' => 'Connections',
                _ => 'Public',
              }),
            ),
          if (_post['body'] case final String body)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(body),
            ),
          for (final image in items(_post['images']))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SocialImage(image['path'] as String?),
            ),
          Wrap(
            spacing: 5,
            children: [
              TextButton.icon(
                onPressed: _busy ? null : _like,
                icon: Icon(liked ? Icons.favorite : Icons.favorite_border),
                label: Text(
                  '${_post['like_count'] ?? 0} ${_post['like_count'] == 1 ? 'like' : 'likes'}',
                ),
              ),
              TextButton.icon(
                onPressed: widget.details ? null : _details,
                icon: const Icon(Icons.chat_bubble_outline),
                label: Text(
                  '${_post['comment_count'] ?? 0} ${_post['comment_count'] == 1 ? 'reply' : 'replies'}',
                ),
              ),
              if (_post['visibility'] != 'private' &&
                  ref
                          .watch(sessionProvider)
                          .value
                          ?.capabilities['private_chat'] ==
                      true)
                TextButton.icon(
                  onPressed: () {
                    final owner = ref.read(sessionProvider).value;
                    if (owner != null) {
                      openShareGist(context, owner, post: _post);
                    }
                  },
                  icon: const Icon(Icons.send_outlined),
                  label: const Text('Share to chat'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class GistDetails extends ConsumerStatefulWidget {
  const GistDetails(this.initial, this.limits, this.onChange, {super.key});
  final Json initial, limits;
  final ValueChanged<Json?> onChange;
  @override
  ConsumerState<GistDetails> createState() => _GistDetailsState();
}

class _GistDetailsState extends ConsumerState<GistDetails> {
  late Json _post = widget.initial;
  final _comment = TextEditingController();
  final _commentFocus = FocusNode();
  final _composerKey = GlobalKey();
  Json? _replyTarget;
  final _older = <Json>[];
  String? _cursor;
  bool _paged = false, _pending = false, _loadingOlder = false;
  int _privacyGeneration = 0;
  int get _id => recordId(_post['id'])!;
  int? get _community => recordId(widget.initial['community_id']);
  String get _prefix => _community == null ? '' : 'communities/$_community/';
  String get _postPath => '${_prefix}posts/$_id';
  String get _thread => '$_postPath/comments';

  @override
  void dispose() {
    _comment.dispose();
    _commentFocus.dispose();
    super.dispose();
  }

  Future<void> _more(String cursor) async {
    if (_loadingOlder) return;
    final generation = _privacyGeneration;
    setState(() => _loadingOlder = true);
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .accountData(_thread, query: {'cursor': cursor});
      if (mounted && generation == _privacyGeneration) {
        setState(() {
          _paged = true;
          _cursor = result['next_cursor'] as String?;
          _older.addAll(items(result['items']));
        });
      }
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _commentAction(String action, [int? id]) async {
    if (_pending || (action == 'add' && _comment.text.trim().isEmpty)) return;
    setState(() => _pending = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      if (action == 'report') {
        final reason = await reportReason(context);
        if (reason == null || !mounted) return;
        await repo.accountData(
          '${_prefix}comments/$id/report',
          method: 'POST',
          body: {'reason': reason},
        );
        if (mounted) socialMessage(context, 'Report submitted.');
        return;
      }
      if (action == 'delete' &&
          (!await confirmAction(context, 'Delete this reply?') || !mounted)) {
        return;
      }
      await repo.accountData(
        action == 'add' ? _thread : '${_prefix}comments/$id',
        method: action == 'add' ? 'POST' : 'DELETE',
        body: action == 'add'
            ? {
                'body': _comment.text.trim(),
                if (recordId(_replyTarget?['id']) case final int target)
                  'reply_to_comment_id': target,
              }
            : null,
      );
      if (!mounted) return;
      if (action == 'add') _comment.clear();
      ref.invalidate(socialData(_thread));
      setState(() {
        _older.clear();
        _paged = false;
        _cursor = null;
        if (action == 'add') _replyTarget = null;
      });
      final updated = await repo.accountData(_postPath);
      if (mounted) _sync(updated);
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  void _sync(Json? post) {
    widget.onChange(post);
    if (post == null) {
      Navigator.pop(context);
    } else {
      setState(() => _post = post);
    }
  }

  void _replyTo(Json entry) {
    setState(() => _replyTarget = entry);
    _commentFocus.requestFocus();
    if (_composerKey.currentContext case final target?) {
      Scrollable.ensureVisible(
        target,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        alignment: .2,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(socialData(_postPath), (_, next) {
      if (next.hasValue && !_pending) {
        _sync(next.value);
      }
    });
    ref.listen(relationshipRevision, (_, _) {
      setState(() {
        _privacyGeneration++;
        _older.clear();
        _paged = false;
        _cursor = null;
        _replyTarget = null;
      });
    });
    final access = ref.watch(socialData(_postPath));
    final comments = ref.watch(socialData(_thread));
    if (access.isLoading || access.hasError || !access.hasValue) {
      return Scaffold(
        appBar: AppBar(title: const Text('Gist Trail')),
        body: access.hasError
            ? BrandState(
                'Gist unavailable',
                'This gist may no longer be accessible.',
                action: BrandButton(
                  'Retry',
                  onPressed: () => ref.invalidate(socialData(_postPath)),
                ),
              )
            : const BrandSkeleton(),
      );
    }
    final next = comments.isLoading || comments.hasError
        ? null
        : (_paged ? _cursor : comments.value?['next_cursor'] as String?);
    final entries = [...items(comments.value?['items']), ..._older];
    return Scaffold(
      appBar: AppBar(title: const Text('Gist Trail')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_community == null)
            GistCard(
              _post,
              limits: widget.limits,
              details: true,
              onChange: _sync,
            )
          else
            BrandCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (access.value?['body'] case final String body) Text(body),
                  for (final image in items(access.value?['images']))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SocialImage(image['path'] as String?),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'The conversation',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (_replyTarget case final target?)
            BrandCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.reply_rounded),
                title: Text(
                  'Replying to ${(target['author'] as Json?)?['display_name'] ?? 'a member'}',
                ),
                subtitle: Text(
                  target['body'] as String? ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Cancel comment reply',
                  onPressed: _pending
                      ? null
                      : () => setState(() => _replyTarget = null),
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          TextField(
            key: _composerKey,
            controller: _comment,
            focusNode: _commentFocus,
            enabled: !_pending,
            maxLength: recordId(widget.limits['comment']) ?? 1000,
            decoration: const InputDecoration(labelText: 'Write a reply'),
          ),
          BrandButton(
            'Reply',
            onPressed: _pending ? null : () => _commentAction('add'),
          ),
          if (comments.isLoading) const BrandSkeleton(),
          if (comments.hasError)
            BrandButton(
              'Retry replies',
              onPressed: () => ref.invalidate(socialData(_thread)),
            ),
          if (comments.hasValue && !comments.isLoading && !comments.hasError)
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Center(child: Text('No comments yet')),
              )
            else
              for (final entry in entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: SocialImage(
                    (entry['author'] as Json?)?['photo_path'] as String?,
                    avatar: true,
                  ),
                  title: Text(
                    (entry['author'] as Json?)?['display_name'] as String? ??
                        'GistKora member',
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (entry['reply_to'] case final Json reply)
                        Container(
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Brand.lavender,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            reply['available'] == true
                                ? '${(reply['author'] as Json?)?['display_name'] ?? 'GistKora member'} · ${reply['excerpt'] ?? ''}'
                                : 'Original comment unavailable',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      Text(entry['body'] as String? ?? ''),
                      TextButton.icon(
                        onPressed: _pending || recordId(entry['id']) == null
                            ? null
                            : () => _replyTo(entry),
                        icon: const Icon(Icons.reply_rounded, size: 16),
                        label: const Text('Reply to comment'),
                      ),
                    ],
                  ),
                  onTap: switch ((entry['author'] as Json?)?['username']) {
                    final String handle when entry['is_owner'] != true =>
                      () => openPublicProfile(context, handle),
                    _ => null,
                  },
                  trailing: PopupMenuButton<String>(
                    enabled: !_pending,
                    onSelected: (action) =>
                        _commentAction(action, recordId(entry['id'])),
                    itemBuilder: (_) => [
                      if (entry['is_owner'] == true)
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete reply'),
                        )
                      else
                        const PopupMenuItem(
                          value: 'report',
                          child: Text('Report reply'),
                        ),
                    ],
                  ),
                ),
          if (next != null)
            BrandButton(
              'Older replies',
              secondary: true,
              onPressed: _loadingOlder ? null : () => _more(next),
            ),
        ],
      ),
    );
  }
}
