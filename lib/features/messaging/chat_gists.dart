import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../design/brand.dart';
import '../auth/session.dart';
import '../social/social_api.dart';
import '../social/social_feed.dart' show GistDetails;
import 'chat_realtime.dart';

final _shareChoices = FutureProvider.autoDispose.family<Json, (String, String)>(
  (ref, query) {
    ref.watch(sessionProvider);
    ref.watch(relationshipRevision);
    final cancel = CancelToken();
    ref.onDispose(cancel.cancel);
    return ref
        .watch(authRepositoryProvider)
        .accountData(
          query.$1,
          query: query.$2.isEmpty ? null : {'search': query.$2},
          cancel: cancel,
        );
  },
  retry: (_, _) => null,
);

Future<void> openShareGist(
  BuildContext context,
  AccountSession owner, {
  Json? post,
  int? conversation,
}) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => _ShareGist(owner, post: post, conversation: conversation),
  ),
);

Future<void> openSharedCollection(
  BuildContext context,
  AccountSession owner,
  int conversation,
) => Navigator.push<void>(
  context,
  MaterialPageRoute(builder: (_) => _SharedCollection(owner, conversation)),
);

void _openGist(BuildContext context, Json gist) {
  final community = recordId(gist['community_id']);
  final id = recordId(gist['id']);
  if (id == null) return;
  Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) =>
          GistDetails({'id': id, 'community_id': ?community}, const {}, (_) {}),
    ),
  );
}

class SharedGistCard extends StatelessWidget {
  const SharedGistCard(this.gist, {super.key, this.onSave, this.footer});

  final Json? gist;
  final VoidCallback? onSave;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final source = gist;
    final image = items(source?['images']).firstOrNull?['path'];
    final body = (source?['body'] as String?)?.trim();
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 240),
      child: BrandCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: Brand.cream,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: source == null ? null : () => _openGist(context, source),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            source == null
                                ? Icons.lock_outline_rounded
                                : Icons.forum_outlined,
                            color: Brand.actionInk,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              source == null
                                  ? 'Gist unavailable'
                                  : 'Shared gist',
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          if (source != null)
                            const Icon(Icons.chevron_right_rounded, size: 20),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        source == null
                            ? 'This gist is no longer available.'
                            : (body?.isNotEmpty ?? false)
                            ? body!
                            : image is String
                            ? 'Photo gist'
                            : 'Open the gist to see the conversation.',
                        style: theme.textTheme.bodyMedium,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (image is String) ...[
                        const SizedBox(height: 10),
                        SocialImage(image),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (source != null)
              Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: () => _openGist(context, source),
                    child: const Text('Open gist'),
                  ),
                  if (onSave != null)
                    TextButton.icon(
                      onPressed: onSave,
                      icon: const Icon(Icons.bookmark_border_rounded, size: 17),
                      label: const Text('Save for later'),
                    ),
                ],
              ),
            ?footer,
          ],
        ),
      ),
    );
  }
}

class _ShareGist extends ConsumerStatefulWidget {
  const _ShareGist(this.owner, {this.post, this.conversation});
  final AccountSession owner;
  final Json? post;
  final int? conversation;

  @override
  ConsumerState<_ShareGist> createState() => _ShareGistState();
}

class _ShareGistState extends ConsumerState<_ShareGist> {
  final _cancel = CancelToken();
  final _note = TextEditingController();
  String _filter = '';
  int? _peer;
  Json? _post;
  ({int conversation, int post, String body, String id})? _attempt;
  String? _error;
  bool _busy = false;
  final _extra = <Json>[];
  String? _cursor;
  bool _paged = false;
  bool _showCommunities = false;
  int? _community;
  int _listGeneration = 0;
  Timer? _debounce;

  bool get _current {
    final state = ref.read(sessionProvider);
    return !state.isLoading &&
        !state.hasError &&
        identical(state.value, widget.owner);
  }

  String get _listPath {
    if (widget.conversation == null) return 'me/chat-share-targets';
    if (!_showCommunities) return 'feed';
    return _community == null
        ? 'conversations/${widget.conversation}/share-communities'
        : 'communities/$_community/posts';
  }

  void _resetList() {
    _listGeneration++;
    _extra.clear();
    _cursor = null;
    _paged = false;
    _peer = null;
    _post = null;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _cancel.cancel();
    _note.dispose();
    super.dispose();
  }

  Future<void> _more(String cursor) async {
    if (_busy || !_current) return;
    final generation = _listGeneration;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(authRepositoryProvider)
          .accountData(
            _listPath,
            query: {
              'cursor': cursor,
              if (widget.conversation == null && _filter.isNotEmpty)
                'search': _filter,
            },
            cancel: _cancel,
          );
      if (!mounted || !_current || generation != _listGeneration) return;
      setState(() {
        _extra.addAll(items(page['items']));
        _cursor = page['next_cursor'] as String?;
        _paged = true;
      });
    } catch (error) {
      if (mounted) setState(() => _error = socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send(int post) async {
    if (_busy || !_current) return;
    final peer = _peer;
    final body = _note.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(authRepositoryProvider);
      final id =
          widget.conversation ??
          recordId(
            (await repo.accountData(
              'conversations',
              method: 'POST',
              body: {'peer_id': peer},
              cancel: _cancel,
            ))['id'],
          );
      if (id == null || !mounted || !_current) return;
      final old = _attempt;
      if (old == null ||
          old.post != post ||
          old.conversation != id ||
          old.body != body) {
        _attempt = (
          conversation: id,
          post: post,
          body: body,
          id: const Uuid().v4(),
        );
      }
      await repo.accountData(
        'conversations/$id/shared-gists',
        method: 'POST',
        body: {
          'post_id': post,
          'body': body,
          'client_message_id': _attempt!.id,
        },
        cancel: _cancel,
      );
      if (!mounted || !_current) return;
      socialMessage(context, 'Gist shared');
      Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionProvider);
    if (!_current) {
      return const Scaffold(
        body: BrandState('Sharing unavailable', 'Sign in to continue.'),
      );
    }
    final provider = _shareChoices((
      _listPath,
      widget.conversation == null ? _filter : '',
    ));
    ref.listen(relationshipRevision, (_, _) => setState(_resetList));
    final resource = ref.watch(provider);
    final post = widget.post ?? _post;
    final postId = recordId(post?['id']);
    final page = resource.value;
    final visibleRows = [...items(page?['items']), ..._extra].where((row) {
      final terms =
          '${row['display_name'] ?? ''} ${row['username'] ?? ''} ${row['body'] ?? ''} ${row['name'] ?? ''}';
      return widget.conversation == null ||
          terms.toLowerCase().contains(_filter);
    }).toList();
    final next = _paged ? _cursor : page?['next_cursor'] as String?;
    return Scaffold(
      backgroundColor: Brand.cream,
      appBar: AppBar(title: const Text('Share a Gist')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          if (post != null) ...[
            BrandCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (items(post['images']).firstOrNull?['path']
                      case final String path)
                    SocialImage(path, avatar: true)
                  else
                    const CircleAvatar(
                      backgroundColor: Brand.lavender,
                      foregroundColor: Brand.plum,
                      child: Icon(Icons.ios_share_outlined),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sharing this gist',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          (post['body'] as String?)?.trim().isNotEmpty == true
                              ? post['body'] as String
                              : 'Photo gist',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (widget.conversation == null || postId == null) ...[
            if (widget.conversation == null) ...[
              Text('Send to', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
            ],
            if (widget.conversation != null)
              Wrap(
                children: [
                  ChoiceChip(
                    label: const Text('Home feed'),
                    selected: !_showCommunities,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() {
                            _showCommunities = false;
                            _community = null;
                            _resetList();
                          }),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Communities'),
                    selected: _showCommunities,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() {
                            _showCommunities = true;
                            _community = null;
                            _resetList();
                          }),
                  ),
                ],
              ),
            TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: widget.conversation == null
                    ? 'Search connections'
                    : _showCommunities && _community == null
                    ? 'Find a community'
                    : 'Find a gist',
              ),
              onChanged: (value) {
                _debounce?.cancel();
                final filter = value.trim().toLowerCase().replaceFirst(
                  RegExp(r'^@'),
                  '',
                );
                if (widget.conversation != null) {
                  setState(() => _filter = filter);
                  return;
                }
                _debounce = Timer(const Duration(milliseconds: 280), () {
                  if (!mounted) return;
                  setState(() {
                    _filter = filter;
                    _resetList();
                  });
                });
              },
            ),
            const SizedBox(height: 10),
            if (resource.isLoading)
              const BrandSkeleton()
            else if (resource.hasError)
              BrandState(
                'Could not load choices',
                socialError(resource.error!),
                action: BrandButton(
                  'Retry',
                  onPressed: () => ref.invalidate(provider),
                ),
              )
            else ...[
              if (visibleRows.isEmpty)
                BrandState(
                  _filter.isEmpty
                      ? 'Nothing to show yet'
                      : 'No matching results',
                  _filter.isNotEmpty
                      ? 'Try a different search.'
                      : widget.conversation == null
                      ? 'Accept a connection to share a gist in chat.'
                      : 'Choose another source to find a gist.',
                ),
              for (final row in visibleRows)
                if (widget.conversation == null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: BrandCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        leading: BrandAvatar(
                          (row['display_name'] as String?)
                                  ?.trim()
                                  .characters
                                  .firstOrNull ??
                              '?',
                        ),
                        title: Text(
                          row['display_name'] as String? ?? 'Private profile',
                        ),
                        subtitle: row['username'] == null
                            ? null
                            : Text('@${row['username']}'),
                        selected: _peer == recordId(row['user_id']),
                        trailing: _peer == recordId(row['user_id'])
                            ? const Icon(Icons.check)
                            : const Icon(
                                Icons.radio_button_unchecked,
                                size: 18,
                              ),
                        onTap: _busy
                            ? null
                            : () => setState(
                                () => _peer = recordId(row['user_id']),
                              ),
                      ),
                    ),
                  )
                else if (_showCommunities && _community == null)
                  ListTile(
                    title: Text(row['name'] as String? ?? 'Community'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy || recordId(row['id']) == null
                        ? null
                        : () => setState(() {
                            _resetList();
                            _community = recordId(row['id']);
                            _filter = '';
                          }),
                  )
                else
                  ListTile(
                    title: Text(
                      (row['body'] as String?)?.trim().isNotEmpty == true
                          ? row['body'] as String
                          : 'Photo gist',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy || row['visibility'] == 'private'
                        ? null
                        : () => setState(() => _post = row),
                  ),
              if (next != null)
                TextButton(
                  onPressed: _busy ? null : () => _more(next),
                  child: const Text('Load more'),
                ),
            ],
          ],
          if (postId != null) ...[
            if (widget.conversation != null)
              TextButton(
                onPressed: _busy ? null : () => setState(() => _post = null),
                child: const Text('Choose another gist'),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              enabled: !_busy,
              maxLength: 2000,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: 'Add a message (optional)',
              ),
            ),
            BrandButton(
              _busy ? 'Sharing…' : 'Share in chat',
              icon: Icons.send_outlined,
              onPressed: _busy || (widget.conversation == null && _peer == null)
                  ? null
                  : () => _send(postId),
            ),
          ],
          if (_error case final error?)
            Text(error, style: const TextStyle(color: Brand.actionInk)),
        ],
      ),
    );
  }
}

class _SharedCollection extends ConsumerStatefulWidget {
  const _SharedCollection(this.owner, this.conversation);
  final AccountSession owner;
  final int conversation;

  @override
  ConsumerState<_SharedCollection> createState() => _SharedCollectionState();
}

class _SharedCollectionState extends ConsumerState<_SharedCollection> {
  final _cancel = CancelToken();
  final _extra = <Json>[];
  late final AppLifecycleListener _lifecycle;
  int _generation = 0;
  int? _before;
  bool _paged = false;
  bool _busy = false;
  String get _path => 'conversations/${widget.conversation}/saved-gists';

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _reload);
  }

  void _reload() {
    if (!mounted || !identical(ref.read(sessionProvider).value, widget.owner)) {
      return;
    }
    setState(() {
      _generation++;
      _extra.clear();
      _before = null;
      _paged = false;
    });
    ref.invalidate(socialData(_path));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!identical(session.value, widget.owner) ||
        session.isLoading ||
        session.hasError) {
      return const Scaffold(
        body: BrandState(
          'Collection unavailable',
          'Return to Chats to continue.',
        ),
      );
    }
    final provider = socialData(_path);
    ref.listen(chatChanges, (_, next) {
      if (next.hasValue &&
          !next.isLoading &&
          next.value?.typingConversation == null) {
        _reload();
      }
    });
    ref.listen(relationshipRevision, (_, _) => _reload());
    Future<void> request({int? item, int? before}) async {
      if (_busy) return;
      final generation = _generation;
      setState(() => _busy = true);
      try {
        final repo = ref.read(authRepositoryProvider);
        if (item != null) {
          await repo.accountData(
            '$_path/$item',
            method: 'DELETE',
            cancel: _cancel,
          );
          if (mounted) _reload();
        } else if (before != null) {
          final result = await repo.accountData(
            _path,
            query: {'before_id': before},
            cancel: _cancel,
          );
          if (mounted &&
              generation == _generation &&
              identical(ref.read(sessionProvider).value, widget.owner)) {
            setState(() {
              _extra.addAll(items(result['items']));
              _before = recordId(result['next_before_id']);
              _paged = true;
            });
          }
        }
      } catch (error) {
        if (context.mounted) socialMessage(context, socialError(error));
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Shared Collection'),
        actions: [
          IconButton(
            tooltip: 'Refresh collection',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ref
          .watch(provider)
          .when(
            loading: () => const BrandSkeleton(),
            error: (error, _) => BrandState(
              'Collection unavailable',
              socialError(error),
              action: BrandButton('Retry', onPressed: _reload),
            ),
            data: (page) {
              final saved = [...items(page['items']), ..._extra];
              final next = _paged ? _before : recordId(page['next_before_id']);
              if (saved.isEmpty) {
                return const BrandState(
                  'No saved gists yet',
                  'Save a shared gist from your conversation.',
                );
              }
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final row in saved)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SharedGistCard(
                        row['gist'] as Json?,
                        footer: Wrap(
                          children: [
                            Text('Saved by ${row['saved_by']}'),
                            if (recordId(row['id']) case final int id)
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => request(item: id),
                                child: const Text('Remove'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (next != null)
                    BrandButton(
                      'Load more',
                      onPressed: _busy ? null : () => request(before: next),
                    ),
                ],
              );
            },
          ),
    );
  }
}
