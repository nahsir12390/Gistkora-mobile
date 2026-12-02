import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../design/brand.dart';
import '../auth/onboarding.dart';
import '../auth/session.dart';
import '../messaging/chats.dart';
import 'social_api.dart';
import 'social_feed.dart';

Future<void> openPublicProfile(BuildContext context, String username) async {
  await Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => SocialProfile(username: username)),
  );
}

class SocialProfile extends ConsumerWidget {
  const SocialProfile({super.key, this.username});
  final String? username;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = username == null;
    final path = own ? 'me/profile' : 'profiles/$username';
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
              final photo = data['photo'] as Json?;
              final peer = recordId(data['user_id']);
              final handle = data['username'] as String?;
              final actor = ref
                  .watch(socialData('me/profile'))
                  .value?['user_id'];
              return RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(provider);
                  if (own) ref.invalidate(socialData('me/network-summary'));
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
                            Text(
                              '@$handle',
                              style: const TextStyle(
                                color: Brand.muted,
                                fontSize: 13,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          if (own) ...[
                            const SizedBox(height: 8),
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
                      BrandCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: const Icon(
                            Icons.person_add_alt_1_outlined,
                            color: Brand.actionInk,
                          ),
                          title: const Text(
                            'Connection requests',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: const Text(
                            'Manage incoming and sent requests',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                              color: Brand.muted,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (summary?.hasError != true &&
                                  (summary?.value?['incoming_requests']
                                              as num? ??
                                          0) >
                                      0)
                                Badge(
                                  label: Text(
                                    summary!.value!['incoming_requests']
                                        .toString(),
                                  ),
                                ),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                          onTap: () => openNetwork(0),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Your account',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      BrandCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: const Icon(
                            Icons.people_outline,
                            color: Brand.actionInk,
                          ),
                          title: const Text('Network and safety'),
                          subtitle: const Text(
                            'Manage your network and blocked accounts',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                              color: Brand.muted,
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const NetworkLists(),
                            ),
                          ),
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
                      const SizedBox(height: 12),
                      BrandCard(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: const Icon(
                            Icons.grid_view_rounded,
                            color: Brand.actionInk,
                          ),
                          title: Text(own ? 'My gists' : 'View gists'),
                          subtitle: const Text(
                            'Posts and conversations',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                              color: Brand.muted,
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => SocialFeed(
                                path: own
                                    ? 'me/posts'
                                    : 'profiles/$handle/posts',
                                title: own ? 'My gists' : 'Gists',
                              ),
                            ),
                          ),
                        ),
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
      await ref
          .read(authRepositoryProvider)
          .accountData('$_base/$suffix', method: method);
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
                value: _public,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _public = value),
              ),
              SwitchListTile(
                title: const Text('Show me in Discover'),
                value: _public && _discoverable,
                onChanged: _busy || !_public
                    ? null
                    : (value) => setState(() => _discoverable = value),
              ),
              SwitchListTile(
                title: const Text('Show interests on my profile'),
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
  Timer? _debounce;
  CancelToken? _request;
  String _search = '';
  bool _shared = false, _loading = true;
  String? _cursor, _error;
  final _rows = <Json>[];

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
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    if (!reset && (_request != null || _cursor == null)) return;
    _request?.cancel();
    final request = CancelToken();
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
      if (mounted && !request.isCancelled) {
        setState(() {
          _rows.addAll(items(page['items']));
          _cursor = page['next_cursor'] as String?;
        });
      }
    } catch (error) {
      if (mounted && !request.isCancelled) {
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

  @override
  Widget build(BuildContext context) {
    ref.listen(relationshipRevision, (_, _) => _load(reset: true));
    return Scaffold(
      appBar: AppBar(title: const Text('Discover people')),
      body: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              maxLength: 80,
              decoration: const InputDecoration(
                hintText: 'Search username or display name',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 320), () {
                  _search = value.trim();
                  _load(reset: true);
                });
              },
            ),
            if (widget.onCommunities != null)
              BrandButton(
                'Communities',
                icon: Icons.groups_outlined,
                secondary: true,
                onPressed: widget.onCommunities,
              ),
            FilterChip(
              label: const Text('Shared interests'),
              selected: _shared,
              onSelected: (value) {
                setState(() => _shared = value);
                _load(reset: true);
              },
            ),
            for (final row in _rows)
              if (row['username'] case final String handle)
                BrandCard(
                  child: ListTile(
                    leading: SocialImage(
                      row['photo_path'] as String?,
                      avatar: true,
                    ),
                    title: Text(row['display_name'] as String? ?? handle),
                    subtitle: Text('@$handle'),
                    onTap: () async {
                      await openPublicProfile(context, handle);
                      if (mounted) await _load(reset: true);
                    },
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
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
              const BrandState(
                'No people found',
                'Try a different search or interest filter.',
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

class NetworkLists extends StatefulWidget {
  const NetworkLists({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  State<NetworkLists> createState() => _NetworkListsState();
}

class _NetworkListsState extends State<NetworkLists> {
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
    return Scaffold(
      appBar: AppBar(title: const Text('Network and safety')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 6,
              children: [
                for (final (index, label) in [
                  'Requests',
                  'Connections',
                  'Followers',
                  'Following',
                  'Blocked',
                ].indexed)
                  ChoiceChip(
                    label: Text(label),
                    selected: _selected == index,
                    onSelected: (_) => setState(() => _selected = index),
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
        final rows = [...items(page['items']), ..._more];
        final cursor = _paged ? _cursor : page['next_cursor'] as String?;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (rows.isEmpty)
              const BrandState(
                'This list is empty',
                'New activity will appear here.',
              ),
            for (final row in rows)
              if (recordId(row['user_id']) case final int peer)
                BrandCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row['display_name'] as String? ?? 'Account #$peer'),
                      if (row['username'] case final String handle)
                        TextButton(
                          onPressed: () => openPublicProfile(context, handle),
                          child: Text('@$handle'),
                        ),
                      if (row['direction'] case final String direction)
                        Text(direction == 'incoming' ? 'Incoming' : 'Outgoing'),
                      if (widget.path == 'me/blocks')
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _change('users/$peer/block', 'DELETE'),
                          child: const Text('Unblock'),
                        )
                      else if (widget.path.contains('status=pending'))
                        Wrap(
                          spacing: 8,
                          children: [
                            if (row['direction'] == 'incoming') ...[
                              TextButton(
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
                            ] else
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _change(
                                        'users/$peer/connection/cancel',
                                        'POST',
                                      ),
                                child: const Text('Cancel request'),
                              ),
                          ],
                        )
                      else if (widget.path == 'me/connections') ...[
                        if (canChat(ref.watch(sessionProvider).value))
                          OpenChatButton(peer, enabled: !_busy),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () =>
                                    _change('users/$peer/connection', 'DELETE'),
                          child: const Text('Remove connection'),
                        ),
                      ] else if (widget.path == 'me/following')
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _change('users/$peer/follow', 'DELETE'),
                          child: const Text('Unfollow'),
                        ),
                    ],
                  ),
                ),
            if (cursor != null)
              BrandButton(
                'Load more',
                secondary: true,
                onPressed: _busy
                    ? null
                    : () async {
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
                          if (mounted) {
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
        );
      },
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
