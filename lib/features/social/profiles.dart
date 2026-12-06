import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../design/brand.dart';
import '../auth/onboarding.dart';
import '../auth/session.dart';
import '../messaging/chat_realtime.dart';
import '../messaging/chats.dart';
import 'social_api.dart';
import 'social_feed.dart';

Future<void> openPublicProfile(BuildContext context, String username) async {
  await Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => SocialProfile(username: username)),
  );
}

Future<void> openConnectionProfile(BuildContext context, int peer) =>
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => SocialProfile(connectionPeer: peer)),
    );

class _CopyableUsername extends StatelessWidget {
  const _CopyableUsername(this.username, {this.style});

  final String username;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    Future<void> copy() async {
      await Clipboard.setData(ClipboardData(text: username));
      if (context.mounted) socialMessage(context, 'Username copied');
    }

    return Semantics(
      onLongPress: copy,
      hint: 'Long press to copy username',
      child: InkWell(
        onLongPress: copy,
        child: Text('@$username', style: style),
      ),
    );
  }
}

class SocialProfile extends ConsumerWidget {
  const SocialProfile({super.key, this.username, this.connectionPeer});
  final String? username;
  final int? connectionPeer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = username == null && connectionPeer == null;
    final path = connectionPeer != null
        ? 'me/connections/$connectionPeer/profile'
        : own
        ? 'me/profile'
        : 'profiles/$username';
    final provider = socialData(path);
    final summary = own ? ref.watch(socialData('me/network-summary')) : null;
    Future<void> openNetwork(int tab) async {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => NetworkLists(initialTab: tab)),
      );
      if (context.mounted) ref.invalidate(socialData('me/network-summary'));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(own ? 'My profile' : 'Profile'),
        actions: [
          if (own)
            IconButton(
              tooltip: 'Account settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const AccountStage('/settings'),
                ),
              ),
            ),
        ],
      ),
      body: ref
          .watch(provider)
          .when(
            loading: () => const BrandSkeleton(),
            error: (error, _) => BrandState(
              'Profile unavailable',
              socialError(error),
              action: BrandButton(
                'Retry',
                onPressed: () => ref.invalidate(provider),
              ),
            ),
            data: (data) {
              if (!own && data['visibility'] == 'private') {
                return const Center(
                  child: SingleChildScrollView(
                    child: BrandState(
                      'Private profile',
                      'This member keeps their profile details private.',
                    ),
                  ),
                );
              }
              final photo = data['photo'] as Json?;
              final peer = recordId(data['user_id']);
              final handle = data['username'] as String?;
              final actor = ref
                  .watch(socialData('me/profile'))
                  .value?['user_id'];
              return RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(provider);
                  if (own) {
                    ref.invalidate(socialData('me/network-summary'));
                    ref.invalidate(homeDataProvider(('me/posts', null)));
                  } else if (handle != null) {
                    ref.invalidate(
                      homeDataProvider(('profiles/$handle/posts', null)),
                    );
                  }
                  try {
                    await ref.read(provider.future);
                  } catch (_) {}
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    BrandCard(
                      child: Column(
                        children: [
                          if (own)
                            Row(
                              children: [
                                SocialImage(
                                  photo?['path'] as String?,
                                  avatar: true,
                                  avatarSize: 64,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        data['display_name'] as String? ??
                                            'GistKora member',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge,
                                      ),
                                      if (handle != null)
                                        _CopyableUsername(
                                          handle,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      const SizedBox(height: 6),
                                      BrandChip(
                                        data['visibility'] == 'public'
                                            ? 'Public profile'
                                            : 'Private profile',
                                        icon: data['visibility'] == 'public'
                                            ? Icons.public
                                            : Icons.lock_outline,
                                        color: Brand.cream,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            Stack(
                              alignment: Alignment.topCenter,
                              children: [
                                Container(
                                  height: 64,
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Brand.plum,
                                        Brand.purple,
                                        Brand.coral,
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 18),
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: const BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                    ),
                                    child: SocialImage(
                                      photo?['path'] as String?,
                                      avatar: true,
                                      avatarSize: 84,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              data['display_name'] as String? ??
                                  'GistKora member',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            if (handle != null)
                              _CopyableUsername(
                                handle,
                                style: const TextStyle(
                                  color: Brand.muted,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                          ],
                          if ((data['biography'] as String? ?? '').isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                data['biography'] as String,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ),
                          if (own) ...[
                            const Divider(color: Brand.border),
                            Row(
                              children: [
                                for (final (label, key, tab) in [
                                  ('Followers', 'followers', 2),
                                  ('Following', 'following', 3),
                                  ('Connections', 'connections', 1),
                                ])
                                  Expanded(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () => openNetwork(tab),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                          horizontal: 2,
                                        ),
                                        child: Column(
                                          children: [
                                            Text(
                                              summary?.hasError == true
                                                  ? '—'
                                                  : (summary?.value?[key]
                                                            ?.toString() ??
                                                        '—'),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleLarge,
                                            ),
                                            Text(
                                              label,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                                color: Brand.muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            if (summary?.hasError == true)
                              TextButton(
                                onPressed: () => ref.invalidate(
                                  socialData('me/network-summary'),
                                ),
                                child: const Text('Retry counts'),
                              ),
                          ],
                          if (items(data['interests']).isNotEmpty) ...[
                            const Divider(color: Brand.border),
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: const Text(
                                'Interests',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final interest in items(data['interests']))
                                  BrandChip(interest['name'] as String? ?? ''),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (own) ...[
                      BrandButton(
                        'Edit profile',
                        icon: Icons.edit_outlined,
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => _EditProfile(data),
                            ),
                          );
                          ref.invalidate(provider);
                        },
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'People',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      PendingConnectionRequests(
                        showWhenEmpty: true,
                        onOpen: () => openNetwork(0),
                      ),
                      const SizedBox(height: 8),
                      BrandCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: const Icon(
                            Icons.people_outline,
                            color: Brand.actionInk,
                          ),
                          title: const Text('Connections'),
                          subtitle: Text(
                            'Accepted connections',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => openNetwork(1),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Safety',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      BrandCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: const Icon(
                            Icons.block_outlined,
                            color: Brand.actionInk,
                          ),
                          title: const Text('Blocked accounts'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => openNetwork(4),
                        ),
                      ),
                    ] else if (peer != null && recordId(actor) != peer)
                      RelationshipControls(
                        peer,
                        onBlock: () {
                          ref.invalidate(homeDataProvider);
                          ref.invalidate(socialData);
                          Navigator.pop(context);
                        },
                      ),
                    if (own || handle != null) ...[
                      const SizedBox(height: 16),
                      _ProfileGists(
                        path: own ? 'me/posts' : 'profiles/$handle/posts',
                        title: own ? 'My gists' : 'Gists',
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
    );
  }
}

class _ProfileGists extends ConsumerWidget {
  const _ProfileGists({required this.path, required this.title});

  final String path, title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = homeDataProvider((path, null));
    final resource = ref.watch(provider);
    final limits = (resource.value?['limits'] as Json?) ?? const {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        resource.when(
          skipLoadingOnReload: false,
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => TextButton(
            onPressed: () => ref.invalidate(provider),
            child: const Text('Retry gists'),
          ),
          data: (data) {
            final posts = items(data['items'])
                .where((post) => recordId(post['id']) != null)
                .toList();
            if (posts.isEmpty) return const Text('No gists to show yet.');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final post in posts.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GistCard(
                      post,
                      key: ValueKey(post['id']),
                      limits: limits,
                      onChange: (_) => ref.invalidate(provider),
                    ),
                  ),
                if (posts.length > 3 || data['next_cursor'] is String)
                  TextButton(
                    onPressed: () async {
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => SocialFeed(path: path, title: title),
                        ),
                      );
                      if (context.mounted) ref.invalidate(provider);
                    },
                    child: const Text('View all gists'),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class RelationshipControls extends ConsumerStatefulWidget {
  const RelationshipControls(this.peer, {super.key, this.onBlock});
  final int peer;
  final VoidCallback? onBlock;

  @override
  ConsumerState<RelationshipControls> createState() =>
      _RelationshipControlsState();
}

class _RelationshipControlsState extends ConsumerState<RelationshipControls> {
  bool _busy = false;
  String get _base => 'users/${widget.peer}';

  Future<void> _mutate(String suffix, String method) async {
    if (_busy) return;
    final owner = ref.read(sessionProvider).value;
    if (owner == null || owner.restricted) return;
    if (suffix == 'connection' && method == 'DELETE') {
      if (!await confirmAction(
            context,
            'Remove this connection? Private chat access will end.',
          ) ||
          !mounted ||
          _busy) {
        return;
      }
    }
    setState(() => _busy = true);
    try {
      String? introduction;
      if (suffix == 'connection' && method == 'PUT') {
        introduction = await composeConnectionIntroduction(context);
        if (introduction == null) return;
      }
      if (!mounted || !identical(owner, ref.read(sessionProvider).value)) {
        return;
      }
      await ref
          .read(authRepositoryProvider)
          .accountData(
            '$_base/$suffix',
            method: method,
            body: introduction?.isNotEmpty == true
                ? {'introduction': introduction}
                : null,
          );
      if (!mounted) return;
      if (suffix == 'block' || (suffix == 'connection' && method == 'DELETE')) {
        ref.read(relationshipRevision.notifier).changed();
        if (suffix == 'block') widget.onBlock?.call();
      } else {
        ref.invalidate(socialData('$_base/relationship'));
        ref.read(networkRevision.notifier).changed();
      }
    } catch (error) {
      if (mounted) {
        ref.invalidate(socialData('$_base/relationship'));
        socialMessage(context, socialError(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _report() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final reason = await reportReason(context);
      if (reason == null || !mounted) return;
      await ref
          .read(authRepositoryProvider)
          .accountData(
            'me/reports',
            method: 'POST',
            body: {'reason': reason, 'target_user_id': widget.peer},
          );
      if (mounted) socialMessage(context, 'Report submitted.');
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = socialData('$_base/relationship');
    return ref
        .watch(provider)
        .when(
          skipLoadingOnRefresh: true,
          loading: () => const BrandSkeleton(),
          error: (error, _) => BrandState(
            'Relationship unavailable',
            socialError(error),
            action: BrandButton(
              'Retry',
              onPressed: () => ref.invalidate(provider),
            ),
          ),
          data: (data) {
            final following = data['following'] == true;
            final connection = data['connection'] as String? ?? 'none';
            final actions = switch (connection) {
              'outgoing_pending' => [
                ('Cancel request', 'connection/cancel', 'POST'),
              ],
              'incoming_pending' => [
                ('Accept request', 'connection/accept', 'POST'),
                ('Decline request', 'connection/reject', 'POST'),
              ],
              'connected' => [('Remove connection', 'connection', 'DELETE')],
              _ => [
                if (data['can_request_connection'] != false)
                  ('Send connection request', 'connection', 'PUT'),
              ],
            };
            return BrandCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          switch (connection) {
                            'outgoing_pending' => 'Request sent',
                            'incoming_pending' => 'Incoming request',
                            'connected' => 'Connected',
                            _ => 'Get to know each other',
                          },
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Safety options',
                        enabled: !_busy,
                        onSelected: (value) async {
                          if (value == 'report') {
                            await _report();
                          } else if (await confirmAction(
                                context,
                                'Block this account?',
                              ) &&
                              mounted) {
                            await _mutate('block', 'PUT');
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'report', child: Text('Report')),
                          PopupMenuItem(value: 'block', child: Text('Block')),
                        ],
                      ),
                    ],
                  ),
                  if (connection == 'none')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        data['can_request_connection'] == false
                            ? 'This member is not accepting connection requests.'
                            : 'Connect to start a private conversation.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Brand.muted,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ),
                  if (connection == 'connected' &&
                      canChat(ref.watch(sessionProvider).value))
                    OpenChatButton(widget.peer, enabled: !_busy),
                  for (final (label, path, method) in actions) ...[
                    if (connection == 'none' || path == 'connection/accept')
                      BrandButton(
                        label,
                        icon: Icons.person_add_alt_1_outlined,
                        onPressed: _busy ? null : () => _mutate(path, method),
                      )
                    else
                      BrandButton(
                        label,
                        secondary: true,
                        onPressed: _busy ? null : () => _mutate(path, method),
                      ),
                    const SizedBox(height: 8),
                  ],
                  BrandButton(
                    following ? 'Unfollow' : 'Follow',
                    secondary: true,
                    icon: following ? Icons.check : Icons.add,
                    onPressed:
                        _busy || (!following && data['can_follow'] == false)
                        ? null
                        : () => _mutate('follow', following ? 'DELETE' : 'PUT'),
                  ),
                ],
              ),
            );
          },
        );
  }
}

class _EditProfile extends ConsumerStatefulWidget {
  const _EditProfile(this.profile);
  final Json profile;
  @override
  ConsumerState<_EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends ConsumerState<_EditProfile> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.profile['display_name'] as String?,
  );
  late final _username = TextEditingController(
    text: widget.profile['username'] as String?,
  );
  late final _bio = TextEditingController(
    text: widget.profile['biography'] as String?,
  );
  late bool _public = widget.profile['visibility'] == 'public';
  late bool _showInterests = widget.profile['show_interests'] == true;
  late bool _discoverable = widget.profile['is_discoverable'] == true;
  late final _interests = items(widget.profile['interests'])
      .map((value) => recordId(value['id']))
      .whereType<int>()
      .toSet();
  XFile? _photo;
  Uint8List? _photoPreview;
  bool _removePhoto = false, _busy = false, _picking = false;
  String? _error;
  Map<String, dynamic>? _savedDetails;
  Set<int>? _savedInterests;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_picking || _busy) return;
    setState(() => _picking = true);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 80,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      final size = bytes.length;
      if (!mounted) return;
      setState(() {
        _error = size > 2048 * 1024 ? 'Choose a photo under 2 MB.' : null;
        if (_error == null) {
          _photo = picked;
          _photoPreview = bytes;
          _removePhoto = false;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open photos.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (_busy || _picking || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var stage = 'profile details';
    final saved = <String>[];
    try {
      final repo = ref.read(authRepositoryProvider);
      final details = <String, dynamic>{
        'display_name': _name.text.trim(),
        'username': _username.text.trim(),
        'biography': _bio.text.trim(),
        'visibility': _public ? 'public' : 'private',
        'is_discoverable': _public && _discoverable,
        'show_interests': _showInterests,
      };
      if (_savedDetails == null ||
          details.entries.any(
            (entry) => _savedDetails![entry.key] != entry.value,
          )) {
        await repo.accountData('me/profile', method: 'PATCH', body: details);
        _savedDetails = details;
      }
      saved.add('profile details');
      stage = 'interests';
      if (_savedInterests == null ||
          _savedInterests!.length != _interests.length ||
          !_savedInterests!.containsAll(_interests)) {
        await repo.accountData(
          'me/interests',
          method: 'PUT',
          list: true,
          body: {'interest_ids': _interests.toList()},
        );
        _savedInterests = Set<int>.of(_interests);
      }
      saved.add('interests');
      stage = 'profile photo';
      if (_photo case final XFile photo) {
        await repo.accountData(
          'me/profile/photo',
          method: 'POST',
          body: FormData.fromMap({'photo': await imagePart(photo)}),
        );
      } else if (_removePhoto) {
        await repo.accountData('me/profile/photo', method: 'DELETE');
      }
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = saved.isEmpty
              ? socialError(error)
              : 'Saved ${saved.join(' and ')}. Could not confirm saving $stage. ${socialError(error)}',
        );
      }
    } finally {
      if (mounted) {
        ref.read(datingRevision.notifier).changed();
        ref.invalidate(socialData('me/profile'));
        ref.invalidate(protectedMedia('/api/v1/me/profile/photo'));
        ref.invalidate(homeDataProvider);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(socialData('interests'));
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Edit profile')),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error != null)
                  Text(_error!, style: const TextStyle(color: Brand.actionInk)),
                if (_busy) const LinearProgressIndicator(),
                BrandButton(
                  'Save profile',
                  onPressed: _picking || _busy ? null : _save,
                ),
              ],
            ),
          ),
        ),
        body: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              BrandCard(
                child: Column(
                  children: [
                    if (_photoPreview case final Uint8List bytes)
                      ClipOval(
                        child: Image.memory(
                          bytes,
                          width: 92,
                          height: 92,
                          fit: BoxFit.cover,
                        ),
                      )
                    else
                      SocialImage(
                        _removePhoto
                            ? null
                            : (widget.profile['photo'] as Json?)?['path']
                                  as String?,
                        avatar: true,
                        avatarSize: 92,
                      ),
                    const SizedBox(height: 8),
                    Text(
                      _photoPreview == null
                          ? 'Profile photo'
                          : 'New photo selected',
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: _busy || _picking ? null : _pick,
                          icon: const Icon(Icons.photo_library_outlined),
                          label: Text(
                            _photoPreview == null &&
                                    widget.profile['photo'] == null
                                ? 'Choose photo'
                                : 'Change photo',
                          ),
                        ),
                        if (_photo != null ||
                            (!_removePhoto && widget.profile['photo'] != null))
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                    _photo = null;
                                    _photoPreview = null;
                                    _removePhoto = true;
                                  }),
                            child: const Text('Remove photo'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _name,
                enabled: !_busy,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Display name'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a display name.'
                    : null,
              ),
              TextFormField(
                controller: _username,
                enabled: !_busy,
                maxLength: 24,
                decoration: const InputDecoration(labelText: 'Username'),
                validator: (value) =>
                    RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(value?.trim() ?? '')
                    ? null
                    : 'Use 3–24 lowercase letters, numbers or underscores.',
              ),
              TextFormField(
                controller: _bio,
                enabled: !_busy,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Biography'),
              ),
              SwitchListTile(
                title: const Text('Public profile'),
                subtitle: const Text(
                  'Allow other eligible users to view your profile.',
                ),
                value: _public,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _public = value),
              ),
              SwitchListTile(
                title: const Text('Show me in Discover'),
                subtitle: const Text(
                  'Allow new people to find your public profile in Discover.',
                ),
                value: _public && _discoverable,
                onChanged: _busy || !_public
                    ? null
                    : (value) => setState(() => _discoverable = value),
              ),
              SwitchListTile(
                title: const Text('Show interests on my profile'),
                subtitle: const Text(
                  'Let people who can view your profile see your interests.',
                ),
                value: _showInterests,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _showInterests = value),
              ),
              Text('Interests', style: Theme.of(context).textTheme.titleMedium),
              if (catalog.isLoading) const BrandSkeleton(),
              if (catalog.hasError)
                BrandButton(
                  'Retry interests',
                  secondary: true,
                  onPressed: () => ref.invalidate(socialData('interests')),
                ),
              Wrap(
                spacing: 6,
                children: [
                  for (final item in items(catalog.value?['items']))
                    if (recordId(item['id']) case final int id)
                      FilterChip(
                        label: Text(item['name'] as String? ?? ''),
                        selected: _interests.contains(id),
                        onSelected: _busy
                            ? null
                            : (selected) {
                                setState(() {
                                  if (selected && _interests.length < 30) {
                                    _interests.add(id);
                                  }
                                  if (!selected) _interests.remove(id);
                                });
                              },
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PeoplePage extends ConsumerStatefulWidget {
  const PeoplePage({super.key, this.onCommunities});
  final VoidCallback? onCommunities;
  @override
  ConsumerState<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends ConsumerState<PeoplePage> {
  final _searchField = TextEditingController();
  Timer? _debounce;
  CancelToken? _request;
  String _search = '';
  bool _shared = false, _loading = true;
  String? _cursor, _error;
  final _rows = <Json>[];
  final _pendingActions = <int>{};

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) _load(reset: true);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _request?.cancel();
    _searchField.dispose();
    super.dispose();
  }

  void _searchChanged(String value) {
    _debounce?.cancel();
    _request?.cancel();
    _request = null;
    _search = value.trim();
    setState(() {
      _rows.clear();
      _cursor = null;
      _error = null;
      _loading = true;
    });
    _debounce = Timer(const Duration(milliseconds: 320), () {
      if (mounted) _load(reset: true);
    });
  }

  Future<void> _load({required bool reset}) async {
    if (!reset && (_request != null || _cursor == null)) return;
    _request?.cancel();
    final request = CancelToken();
    final owner = ref.read(sessionProvider).asData?.value;
    _request = request;
    setState(() {
      _error = null;
      _loading = true;
      if (reset) {
        _rows.clear();
        _cursor = null;
      }
    });
    try {
      final page = await ref
          .read(authRepositoryProvider)
          .accountData(
            'people',
            cancel: request,
            query: {
              if (_search.isNotEmpty) 'search': _search,
              if (_shared) 'shared': 1,
              if (!reset) 'cursor': _cursor,
            },
          );
      if (mounted &&
          !request.isCancelled &&
          identical(owner, ref.read(sessionProvider).asData?.value)) {
        setState(() {
          _rows.addAll(items(page['items']));
          _cursor = page['next_cursor'] as String?;
        });
      }
    } catch (error) {
      if (mounted &&
          !request.isCancelled &&
          identical(owner, ref.read(sessionProvider).asData?.value)) {
        setState(() => _error = socialError(error));
      }
    } finally {
      if (mounted && identical(_request, request)) {
        setState(() {
          _request = null;
          _loading = false;
        });
      }
    }
  }

  Future<void> _connectionAction(int peer, {required bool accept}) async {
    final owner = ref.read(sessionProvider).asData?.value;
    if (owner == null || owner.restricted || _pendingActions.contains(peer)) {
      return;
    }
    setState(() => _pendingActions.add(peer));
    try {
      final introduction = accept
          ? null
          : await composeConnectionIntroduction(context);
      if ((!accept && introduction == null) ||
          !mounted ||
          !identical(owner, ref.read(sessionProvider).asData?.value)) {
        return;
      }
      await ref
          .read(authRepositoryProvider)
          .accountData(
            'users/$peer/connection${accept ? '/accept' : ''}',
            method: accept ? 'POST' : 'PUT',
            body: introduction?.isNotEmpty == true
                ? {'introduction': introduction}
                : null,
          );
      if (!mounted ||
          !identical(owner, ref.read(sessionProvider).asData?.value)) {
        return;
      }
      ref.invalidate(socialData('users/$peer/relationship'));
      ref.read(networkRevision.notifier).changed();
      await _load(reset: true);
    } catch (error) {
      if (mounted &&
          identical(owner, ref.read(sessionProvider).asData?.value)) {
        socialMessage(context, socialError(error));
        await _load(reset: true);
      }
    } finally {
      if (mounted) setState(() => _pendingActions.remove(peer));
    }
  }

  Widget _personCard(Json row, String handle) {
    final peer = recordId(row['user_id']);
    final state = row['connection'];
    final busy = peer != null && _pendingActions.contains(peer);
    final shared = (row['shared_interests'] as List? ?? []).whereType<String>();
    Future<void> view() async {
      await openPublicProfile(context, handle);
      if (mounted) await _load(reset: true);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: BrandCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SocialImage(row['photo_path'] as String?, avatar: true),
              title: Text(row['display_name'] as String? ?? handle),
              subtitle: Text('@$handle'),
              onTap: view,
              trailing: const Icon(Icons.chevron_right),
            ),
            if (row['biography'] case final String bio
                when bio.trim().isNotEmpty)
              Text(bio, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (shared.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Shared interests: ${shared.join(', ')}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            if (peer != null)
              Align(
                alignment: Alignment.centerRight,
                child: switch (state) {
                  'connected' when canChat(ref.watch(sessionProvider).value) =>
                    OpenChatButton(peer),
                  'connected' => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Connected'),
                  ),
                  'outgoing_pending' => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Request sent'),
                  ),
                  'incoming_pending' => TextButton(
                    onPressed: busy
                        ? null
                        : () => _connectionAction(peer, accept: true),
                    child: const Text('Accept request'),
                  ),
                  _ when row['can_request_connection'] == true => TextButton(
                    onPressed: busy
                        ? null
                        : () => _connectionAction(peer, accept: false),
                    child: const Text('Connect'),
                  ),
                  _ => const SizedBox.shrink(),
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (previous, next) {
      if (identical(previous?.asData?.value, next.asData?.value)) return;
      _debounce?.cancel();
      _searchField.clear();
      _search = '';
      _shared = false;
      unawaited(_load(reset: true));
    });
    ref.listen(relationshipRevision, (_, _) => _load(reset: true));
    return Scaffold(
      backgroundColor: Brand.cream,
      appBar: AppBar(title: const Text('Discover people')),
      body: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _searchField,
              maxLength: 80,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              decoration: InputDecoration(
                hintText: 'Search people',
                prefixIcon: const Icon(Icons.search),
                counterText: '',
                suffixIcon: _searchField.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchField.clear();
                          _searchChanged('');
                        },
                        icon: const Icon(Icons.close),
                      ),
              ),
              onChanged: _searchChanged,
              onSubmitted: (_) {
                _debounce?.cancel();
                _load(reset: true);
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  avatar: const Icon(Icons.interests_outlined, size: 18),
                  label: const Text('Shared interests'),
                  selected: _shared,
                  onSelected: (value) {
                    _debounce?.cancel();
                    setState(() => _shared = value);
                    _load(reset: true);
                  },
                ),
                if (widget.onCommunities != null)
                  ActionChip(
                    avatar: const Icon(Icons.groups_outlined, size: 18),
                    label: const Text('Communities'),
                    onPressed: widget.onCommunities,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (final row in _rows)
              if (row['username'] case final String handle)
                _personCard(row, handle),
            if (_loading) const BrandSkeleton(),
            if (_error != null)
              BrandState(
                'Couldn’t load people',
                _error!,
                action: BrandButton(
                  'Retry',
                  onPressed: () => _load(reset: _rows.isEmpty),
                ),
              ),
            if (!_loading && _error == null && _rows.isEmpty)
              BrandState(
                _search.isEmpty
                    ? 'No people to show yet'
                    : 'No matching profiles',
                _shared ? 'Turn off Shared interests to search more profiles.' : 'Only people with a public profile and Show me in Discover enabled appear here.',
                action: _shared
                    ? BrandButton(
                        'Show all interests',
                        secondary: true,
                        onPressed: () {
                          setState(() => _shared = false);
                          _load(reset: true);
                        },
                      )
                    : null,
              ),
            if (!_loading && _cursor != null)
              BrandButton(
                'Load more',
                secondary: true,
                onPressed: () => _load(reset: false),
              ),
          ],
        ),
      ),
    );
  }
}

class PendingConnectionRequests extends ConsumerWidget {
  const PendingConnectionRequests({
    super.key,
    this.showWhenEmpty = false,
    this.onOpen,
  });

  final bool showWhenEmpty;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session.isLoading ||
        session.hasError ||
        session.value?.capabilities['adult_social'] != true) {
      return const SizedBox.shrink();
    }
    final summary = socialData('me/network-summary');
    ref.listen(chatChanges, (_, next) {
      if (next.value?.notificationOnly == true && !next.isLoading) {
        ref.invalidate(summary);
      }
    });
    final state = ref.watch(summary);
    final count = state.hasError || state.isReloading
        ? 0
        : recordId(state.value?['incoming_requests']) ?? 0;
    if (count == 0 && !showWhenEmpty) return const SizedBox.shrink();
    return Material(
      color: count > 0 ? Brand.blush : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Brand.radius),
        side: const BorderSide(color: Brand.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: const Icon(
          Icons.person_add_alt_1_outlined,
          color: Brand.actionInk,
        ),
        title: const Text(
          'Connection requests',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          count == 1
              ? '1 request waiting for you'
              : count > 1
              ? '$count requests waiting for you'
              : state.hasError
              ? 'Open to check requests'
              : state.isLoading && !state.hasValue
              ? 'Checking requests...'
              : 'No incoming requests',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap:
            onOpen ??
            () async {
              await Navigator.push<void>(
                context,
                MaterialPageRoute(builder: (_) => const NetworkLists()),
              );
              if (context.mounted) ref.invalidate(summary);
            },
      ),
    );
  }
}

class ConnectionRequestsButton extends ConsumerStatefulWidget {
  const ConnectionRequestsButton({super.key});

  @override
  ConsumerState<ConnectionRequestsButton> createState() =>
      _ConnectionRequestsButtonState();
}

class _ConnectionRequestsButtonState
    extends ConsumerState<ConnectionRequestsButton> {
  late final Timer _poll;
  late final AppLifecycleListener _lifecycle;
  final _summary = socialData('me/network-summary');

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => _refresh());
  }

  void _refresh() {
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final session = ref.read(sessionProvider);
    if (session.isLoading ||
        session.value?.capabilities['adult_social'] != true ||
        ref.read(_summary).isLoading) {
      return;
    }
    ref.invalidate(_summary);
  }

  @override
  void dispose() {
    _poll.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session.isLoading ||
        session.value?.capabilities['adult_social'] != true) {
      return const SizedBox.shrink();
    }
    ref.listen(chatChanges, (_, next) {
      if (!next.isLoading && next.value?.notificationOnly == true) _refresh();
    });
    final state = ref.watch(_summary);
    final count = state.isReloading || state.hasError
        ? 0
        : recordId(state.value?['incoming_requests']) ?? 0;
    return IconButton(
      tooltip: count == 0
          ? 'Connection requests'
          : 'Connection requests, $count pending',
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text(count > 99 ? '99+' : '$count'),
        child: const Icon(Icons.person_add_alt_1_outlined),
      ),
      onPressed: () async {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const NetworkLists()),
        );
        _refresh();
      },
    );
  }
}

class NetworkLists extends ConsumerStatefulWidget {
  const NetworkLists({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  ConsumerState<NetworkLists> createState() => _NetworkListsState();
}

class _NetworkListsState extends ConsumerState<NetworkLists> {
  late int _selected = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    const paths = [
      'me/connections?status=pending',
      'me/connections',
      'me/followers',
      'me/following',
      'me/blocks',
    ];
    const labels = ['Requests', 'Connections', 'Followers', 'Following'];
    final blocked = _selected == 4;
    final requestPage = _selected == 0;
    final summary = socialData('me/network-summary');
    final requests = socialData(paths.first);
    if (!blocked) {
      ref.listen(chatChanges, (_, next) {
        if (next.value?.notificationOnly != true || next.isLoading) return;
        ref.invalidate(summary);
        if (_selected == 0) ref.invalidate(requests);
      });
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          blocked
              ? 'Blocked accounts'
              : requestPage
              ? 'Connection requests'
              : 'Connections',
        ),
      ),
      body: Column(
        children: [
          if (!blocked && !requestPage)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  for (final (index, label) in labels.indexed.skip(1))
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: _selected == index,
                        showCheckmark: false,
                        selectedColor: Brand.blush,
                        backgroundColor: Colors.white,
                        shape: const StadiumBorder(
                          side: BorderSide(color: Brand.border),
                        ),
                        labelStyle: TextStyle(
                          color: _selected == index
                              ? Brand.actionInk
                              : Brand.plum,
                          fontWeight: FontWeight.w700,
                        ),
                        onSelected: (_) => setState(() => _selected = index),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: _NetworkList(paths[_selected], key: ValueKey(_selected)),
          ),
        ],
      ),
    );
  }
}

class _NetworkList extends ConsumerStatefulWidget {
  const _NetworkList(this.path, {super.key});
  final String path;
  @override
  ConsumerState<_NetworkList> createState() => _NetworkListState();
}

class _NetworkListState extends ConsumerState<_NetworkList> {
  final _more = <Json>[];
  String? _cursor;
  bool _paged = false, _busy = false;

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (previous, next) {
      if (!identical(previous?.value, next.value)) {
        _more.clear();
        _paged = false;
        _cursor = null;
      }
    });
    final uri = Uri.parse(widget.path);
    final first = socialData(widget.path);
    final state = ref.watch(first);
    return state.when(
      loading: () => const BrandSkeleton(),
      error: (error, _) => BrandState(
        'Couldn’t load this list',
        socialError(error),
        action: BrandButton('Retry', onPressed: () => ref.invalidate(first)),
      ),
      data: (page) {
        final pending = uri.queryParameters['status'] == 'pending';
        final rows = [...items(page['items']), ..._more];
        if (pending) {
          final incoming = rows
              .where((row) => row['direction'] == 'incoming')
              .toList();
          final outgoing = rows
              .where((row) => row['direction'] != 'incoming')
              .toList();
          rows
            ..clear()
            ..addAll(incoming)
            ..addAll(outgoing);
        }
        final cursor = _paged ? _cursor : page['next_cursor'] as String?;
        return RefreshIndicator(
          onRefresh: () async {
            if (_busy) return;
            setState(() {
              _more.clear();
              _paged = false;
              _cursor = null;
            });
            ref.invalidate(socialData('me/network-summary'));
            ref.invalidate(first);
            try {
              await ref.read(first.future);
            } catch (_) {
              // The request state displays the error and retry action.
            }
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              if (rows.isEmpty)
                BrandState(
                  pending ? 'No connection requests' : 'No people here yet',
                  pending
                      ? 'Incoming and sent requests will appear here.'
                      : 'This list is empty for now.',
                ),
              for (final (index, row) in rows.indexed)
                if (recordId(row['user_id']) case final int peer) ...[
                  if (pending &&
                      (index == 0 ||
                          rows[index - 1]['direction'] != row['direction']))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                      child: Text(
                        row['direction'] == 'incoming' ? 'Received' : 'Sent',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  _personCard(row, peer, pending),
                ],
              if (cursor != null)
                BrandButton(
                  'Load more',
                  secondary: true,
                  onPressed: _busy
                      ? null
                      : () async {
                          final owner = ref.read(sessionProvider).value;
                          setState(() => _busy = true);
                          try {
                            final next = await ref
                                .read(authRepositoryProvider)
                                .accountData(
                                  uri.path,
                                  query: {
                                    ...uri.queryParameters,
                                    'cursor': cursor,
                                  },
                                );
                            if (mounted &&
                                identical(
                                  owner,
                                  ref.read(sessionProvider).value,
                                )) {
                              setState(() {
                                _more.addAll(items(next['items']));
                                _paged = true;
                                _cursor = next['next_cursor'] as String?;
                              });
                            }
                          } catch (error) {
                            if (mounted) {
                              socialMessage(this.context, socialError(error));
                            }
                          } finally {
                            if (mounted) setState(() => _busy = false);
                          }
                        },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _reportIntroduction(int peer, int requestId) async {
    final owner = ref.read(sessionProvider).value;
    if (_busy || owner == null || owner.restricted) return;
    setState(() => _busy = true);
    try {
      final reason = await reportReason(context);
      if (reason == null ||
          !mounted ||
          !identical(owner, ref.read(sessionProvider).value)) {
        return;
      }
      await ref
          .read(authRepositoryProvider)
          .accountData(
            'users/$peer/connection/report',
            method: 'POST',
            body: {'request_id': requestId, 'reason': reason},
          );
      if (mounted && identical(owner, ref.read(sessionProvider).value)) {
        socialMessage(context, 'Introduction reported.');
      }
    } catch (error) {
      if (mounted && identical(owner, ref.read(sessionProvider).value)) {
        socialMessage(context, socialError(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _personCard(Json row, int peer, bool pending) {
    final name = row['display_name'] as String?;
    final handle = row['username'] as String?;
    final title = name?.trim().isNotEmpty == true ? name! : 'Private profile';
    final connected = widget.path == 'me/connections';
    final incoming = row['direction'] == 'incoming';
    final introduction = row['introduction'] as String?;
    final requestId = recordId(row['request_id']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: BrandCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: Brand.blush,
                  foregroundColor: Brand.actionInk,
                  child: name?.trim().isNotEmpty == true
                      ? Text(title.characters.first.toUpperCase())
                      : const Icon(Icons.person_outline_rounded),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: pending || connected
                        ? () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  SocialProfile(connectionPeer: peer),
                            ),
                          )
                        : handle == null
                        ? null
                        : () => openPublicProfile(context, handle),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (handle != null)
                          Text(
                            '@$handle',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ),
                if (connected)
                  PopupMenuButton<String>(
                    tooltip: 'Connection options',
                    enabled: !_busy,
                    onSelected: (_) =>
                        _change('users/$peer/connection', 'DELETE'),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'remove',
                        child: Text('Remove connection'),
                      ),
                    ],
                  ),
              ],
            ),
            if (pending && introduction != null) ...[
              const SizedBox(height: 12),
              Text(
                'Introduction',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              SelectableText(introduction),
              if (incoming && requestId != null)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _reportIntroduction(peer, requestId),
                  child: const Text('Report introduction'),
                ),
            ],
            if (pending && incoming)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _change(
                              'users/$peer/connection/accept',
                              'POST',
                            ),
                      child: const Text('Accept'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _change(
                              'users/$peer/connection/reject',
                              'POST',
                            ),
                      child: const Text('Decline'),
                    ),
                  ],
                ),
              )
            else if (pending)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _change('users/$peer/connection/cancel', 'POST'),
                child: const Text('Cancel request'),
              )
            else if (connected && canChat(ref.watch(sessionProvider).value))
              OpenChatButton(peer, enabled: !_busy)
            else if (widget.path == 'me/blocks')
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _change('users/$peer/block', 'DELETE'),
                child: const Text('Unblock'),
              )
            else if (widget.path == 'me/following')
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _change('users/$peer/follow', 'DELETE'),
                child: const Text('Unfollow'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _change(String path, String method) async {
    if (_busy) return;
    if (path.endsWith('/connection') && method == 'DELETE') {
      if (!await confirmAction(
            context,
            'Remove this connection? Private chat access will end.',
          ) ||
          !mounted ||
          _busy) {
        return;
      }
    }
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).accountData(path, method: method);
      if (mounted) {
        setState(() {
          _more.clear();
          _paged = false;
          _cursor = null;
        });
        ref.read(relationshipRevision.notifier).changed();
      }
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
