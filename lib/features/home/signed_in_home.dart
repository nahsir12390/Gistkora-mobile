import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/brand.dart';
import '../auth/session.dart';
import '../messaging/chats.dart';
import '../notifications/android_push.dart';
import '../notifications/notification_inbox.dart';
import '../social/profiles.dart';
import '../social/social_api.dart';
import '../social/social_feed.dart';

export '../social/social_feed.dart' show homeDataProvider;

class SignedInHome extends ConsumerStatefulWidget {
  const SignedInHome({super.key});

  @override
  ConsumerState<SignedInHome> createState() => _SignedInHomeState();
}

class _SignedInHomeState extends ConsumerState<SignedInHome> {
  int _tab = 0;
  final _loaded = <int>{0};
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!_loaded.contains(4)) return;
        ref.invalidate(socialData('me/dating/status'));
        ref.read(datingRevision.notifier).changed();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _select(int tab) => setState(() {
    _tab = tab;
    _loaded.add(tab);
  });

  @override
  Widget build(BuildContext context) {
    ref.watch(keepPushRegistered);
    final session = ref.watch(sessionProvider);
    final canUseDating =
        !session.isLoading &&
        !session.hasError &&
        session.value?.capabilities['dating_participation'] == true;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          IndexedStack(
            index: _tab,
            children: [
              SocialFeed(
                onDiscover: () => _select(1),
                liveActive: _tab == 0,
                onDating: canUseDating ? () => _select(4) : null,
                notifications: const NotificationBell(),
              ),
              if (_loaded.contains(1))
                PeoplePage(onCommunities: () => _select(3))
              else
                const SizedBox.shrink(),
              if (_loaded.contains(2))
                const SocialProfile()
              else
                const SizedBox.shrink(),
              if (_loaded.contains(3))
                _CommunityList(onBack: () => _select(1))
              else
                const SizedBox.shrink(),
              if (_loaded.contains(4))
                const _DatingLanding()
              else
                const SizedBox.shrink(),
              if (_tab == 5)
                ChatsPage(
                  onOpenConnections: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => const NetworkLists(initialTab: 1),
                    ),
                  ),
                )
              else
                const SizedBox.shrink(),
            ],
          ),
          FirstPushPrompt(active: _tab == 0),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Brand.border)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 52 + MediaQuery.textScalerOf(context).scale(12),
            child: Row(
              children: [
                _NavItem(
                  'Home',
                  Icons.home_rounded,
                  selected: _tab == 0,
                  onTap: () => _select(0),
                ),
                _NavItem(
                  'Discover',
                  Icons.explore_outlined,
                  selected: _tab == 1 || _tab == 3,
                  onTap: () => _select(1),
                ),
                _NavItem(
                  'Dating',
                  Icons.favorite_border_rounded,
                  selected: _tab == 4,
                  onTap: () => _select(4),
                ),
                _NavItem(
                  'Chats',
                  Icons.chat_bubble_outline_rounded,
                  selected: _tab == 5,
                  onTap: () => _select(5),
                ),
                _NavItem(
                  'Profile',
                  Icons.person_outline_rounded,
                  selected: _tab == 2,
                  onTap: () => _select(2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem(
    this.label,
    this.icon, {
    required this.onTap,
    this.selected = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Brand.actionInk : Brand.muted;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: selected ? Brand.blush : Colors.transparent,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  selected && label == 'Dating' ? Icons.favorite_rounded : icon,
                  color: color,
                  size: 22,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CommunityList extends ConsumerStatefulWidget {
  const _CommunityList({required this.onBack});
  final VoidCallback onBack;
  @override
  ConsumerState<_CommunityList> createState() => _CommunityListState();
}

class _CommunityListState extends ConsumerState<_CommunityList> {
  String? _cursor;

  @override
  Widget build(BuildContext context) {
    final provider = homeDataProvider(('communities', _cursor));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Communities'),
        leading: _cursor == null
            ? BackButton(onPressed: widget.onBack)
            : IconButton(
                tooltip: 'Back to latest',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _cursor = null),
              ),
      ),
      body: ref
          .watch(provider)
          .when(
            loading: () => const BrandSkeleton(),
            error: (error, _) => BrandState(
              'Couldn’t load communities',
              socialError(error),
              action: BrandButton(
                'Retry',
                onPressed: () => ref.invalidate(provider),
              ),
            ),
            data: (data) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (items(data['items']).isEmpty)
                  const BrandState(
                    'No communities yet',
                    'Public communities appear here once they’re approved.',
                  ),
                for (final row in items(data['items']))
                  BrandCard(
                    child: ListTile(
                      title: Text(row['name'] as String? ?? 'Community'),
                      subtitle: Text(row['description'] as String? ?? ''),
                    ),
                  ),
                if (data['next_cursor'] case final String next)
                  BrandButton(
                    'More',
                    secondary: true,
                    onPressed: () => setState(() => _cursor = next),
                  ),
              ],
            ),
          ),
    );
  }
}

class DatingSettings extends StatelessWidget {
  const DatingSettings({super.key});

  @override
  Widget build(BuildContext context) =>
      const _DatingLanding(settingsOnly: true);
}

class _DatingLanding extends ConsumerStatefulWidget {
  const _DatingLanding({this.settingsOnly = false});

  final bool settingsOnly;

  @override
  ConsumerState<_DatingLanding> createState() => _DatingLandingState();
}

class _DatingLandingState extends ConsumerState<_DatingLanding> {
  bool _busy = false;

  Future<void> _change(String endpoint, Json body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData('me/dating/$endpoint', method: 'PUT', body: body);
      if (mounted) {
        ref.invalidate(socialData('me/dating/status'));
        ref.read(datingRevision.notifier).changed();
      }
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final allowed =
        !session.isLoading &&
        !session.hasError &&
        session.value?.capabilities['dating_participation'] == true;
    final provider = socialData('me/dating/status');
    final status = allowed ? ref.watch(provider) : null;
    final data = status?.value;
    if (!widget.settingsOnly &&
        status?.isLoading == false &&
        status?.hasError == false &&
        data?['participation'] == 'active' &&
        data?['profile_complete'] == true &&
        data?['discovery_available'] == true &&
        data?['eligible_for_future_discovery'] == true) {
      return _DatingDiscoveryPage(
        onSettings: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const DatingSettings()),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.settingsOnly ? 'Dating settings' : 'Dating'),
        actions: [
          IconButton(
            tooltip: 'Manage existing matches',
            icon: const Icon(Icons.more_horiz),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const DatingMatchManagement(),
              ),
            ),
          ),
        ],
      ),
      body: !allowed
          ? const BrandState(
              'Dating eligibility',
              'Dating is available to eligible adults.',
            )
          : ref
                .watch(provider)
                .when(
                  skipLoadingOnRefresh: false,
                  loading: () => const BrandSkeleton(),
                  error: (error, _) => BrandState(
                    'Dating unavailable',
                    socialError(error),
                    action: BrandButton(
                      'Retry',
                      onPressed: () => ref.invalidate(provider),
                    ),
                  ),
                  data: (data) {
                    final participation = data['participation'];
                    final optedIn =
                        participation == 'active' || participation == 'paused';
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Brand.blush, Brand.lavender],
                            ),
                            borderRadius: BorderRadius.circular(Brand.radius),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const CircleAvatar(
                                backgroundColor: Colors.white,
                                foregroundColor: Brand.actionInk,
                                child: Icon(Icons.favorite_rounded),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Gist first. Sparks follow.',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      participation == 'paused'
                                          ? 'Dating is paused'
                                          : optedIn
                                          ? data['profile_complete'] != true
                                                ? 'Complete your dating details to start discovering people.'
                                                : data['visibility'] == 'hidden'
                                                ? 'Your dating card is hidden. Change visibility in your dating details.'
                                                : 'Discovery is currently unavailable.'
                                          : 'Use your GistKora profile and choose what to share in Dating.',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (data['matching_available'] == true) ...[
                          Row(
                            children: [
                              Expanded(
                                child: BrandButton(
                                  'My likes',
                                  secondary: true,
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => const _DatingActivityPage(
                                        matches: false,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: BrandButton(
                                  'Matches',
                                  secondary: true,
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => const _DatingActivityPage(
                                        matches: true,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                        if (!optedIn)
                          BrandButton(
                            'Activate Dating Mode',
                            icon: Icons.favorite_border,
                            onPressed: _busy
                                ? null
                                : () async {
                                    await Navigator.push<void>(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const _DatingProfileEditor(
                                              activate: true,
                                            ),
                                      ),
                                    );
                                    if (mounted) ref.invalidate(provider);
                                  },
                          )
                        else ...[
                          BrandButton(
                            data['profile_complete'] == true
                                ? 'Edit dating profile'
                                : 'Continue setup',
                            onPressed: _busy
                                ? null
                                : () async {
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const _DatingProfileEditor(),
                                      ),
                                    );
                                    if (mounted) ref.invalidate(provider);
                                  },
                          ),
                          const SizedBox(height: 10),
                          BrandButton(
                            'Dating preferences',
                            secondary: true,
                            onPressed: _busy
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          const _DatingPreferencesEditor(),
                                    ),
                                  ),
                          ),
                          const SizedBox(height: 10),
                          BrandButton(
                            participation == 'paused'
                                ? 'Resume Dating'
                                : 'Take a Break',
                            secondary: true,
                            onPressed: _busy
                                ? null
                                : () => _change('pause', {
                                    'paused': participation != 'paused',
                                  }),
                          ),
                          const SizedBox(height: 10),
                          BrandButton(
                            'Leave Dating',
                            secondary: true,
                            onPressed: _busy
                                ? null
                                : () async {
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (dialogContext) => AlertDialog(
                                        title: const Text('Leave Dating?'),
                                        content: const Text(
                                          'Your dating profile will be hidden. You can still use the social features and return to dating later.',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              false,
                                            ),
                                            child: const Text('Stay'),
                                          ),
                                          TextButton(
                                            onPressed: () => Navigator.pop(
                                              dialogContext,
                                              true,
                                            ),
                                            child: const Text('Leave Dating'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (mounted && confirmed == true) {
                                      await _change('participation', {
                                        'opted_in': false,
                                      });
                                    }
                                  },
                          ),
                        ],
                      ],
                    );
                  },
                ),
    );
  }
}

final _datingIntentions = FutureProvider.autoDispose<Json>((ref) {
  ref.watch(sessionProvider);
  return ref
      .watch(authRepositoryProvider)
      .accountData('me/dating/intentions', list: true);
}, retry: (_, _) => null);

const _datingStates = <String>[
  'Abia',
  'Adamawa',
  'Akwa Ibom',
  'Anambra',
  'Bauchi',
  'Bayelsa',
  'Benue',
  'Borno',
  'Cross River',
  'Delta',
  'Ebonyi',
  'Edo',
  'Ekiti',
  'Enugu',
  'FCT',
  'Gombe',
  'Imo',
  'Jigawa',
  'Kaduna',
  'Kano',
  'Katsina',
  'Kebbi',
  'Kogi',
  'Kwara',
  'Lagos',
  'Nasarawa',
  'Niger',
  'Ogun',
  'Ondo',
  'Osun',
  'Oyo',
  'Plateau',
  'Rivers',
  'Sokoto',
  'Taraba',
  'Yobe',
  'Zamfara',
];

String? _datingStateOf(String value) {
  final state = value.split(',').last.trim();
  for (final item in _datingStates) {
    if (item.toLowerCase() == state.toLowerCase()) return item;
  }
  return null;
}

final datingPhotoPickerProvider = Provider<Future<XFile?> Function()>((ref) {
  return () => ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 2048,
    maxHeight: 2048,
    imageQuality: 85,
  );
});

class _DatingProfileEditor extends ConsumerStatefulWidget {
  const _DatingProfileEditor({this.activate = false});

  final bool activate;

  @override
  ConsumerState<_DatingProfileEditor> createState() =>
      _DatingProfileEditorState();
}

class _DatingProfileEditorState extends ConsumerState<_DatingProfileEditor> {
  final _bio = TextEditingController();
  final _datingName = TextEditingController();
  bool _shareBiography = false;
  bool _useMainName = false;
  String? _mainName;
  Json? _mainSources;
  bool _shareMainPhoto = false, _shareMainBio = false;
  final _sharedMainInterests = <int>{};
  final _location = TextEditingController();
  String? _state;
  DateTime? _birth;
  bool _birthLocked = false;

  String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  Future<void> _updatePhoto({required bool remove}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      if (remove) {
        if (!await confirmAction(context, 'Remove your dating photo?') ||
            !mounted) {
          return;
        }
        await repo.accountData('me/dating/photo', method: 'DELETE');
      } else {
        final photo = await ref.read(datingPhotoPickerProvider)();
        if (photo == null || !mounted) return;
        if (await photo.length() > 2048 * 1024) {
          if (mounted) socialMessage(context, 'Choose a photo under 2 MB.');
          return;
        }
        final bytes = await photo.readAsBytes();
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Preview dating photo'),
            content: Image.memory(
              bytes,
              fit: BoxFit.contain,
              semanticLabel: 'Selected dating photo',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Save photo'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        await repo.accountData(
          'me/dating/photo',
          method: 'POST',
          body: FormData.fromMap({
            'photo': MultipartFile.fromBytes(bytes, filename: photo.name),
          }),
        );
      }
      if (!mounted) return;
      if (!remove) _shareMainPhoto = false;
      ref.read(datingRevision.notifier).changed();
      ref.invalidate(protectedMedia('/api/v1/me/dating/photo'));
      ref.invalidate(socialData('me/dating/profile'));
      socialMessage(
        context,
        remove ? 'Dating photo removed.' : 'Dating photo saved.',
      );
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBirth() async {
    final today = DateTime.now();
    final latest = DateTime(today.year - 18, today.month, today.day);
    final selected = await showDatePicker(
      context: context,
      initialDate: _birth ?? latest,
      firstDate: DateTime(today.year - 120, today.month, today.day),
      lastDate: latest,
      helpText: 'Select your date of birth',
    );
    if (mounted && selected != null) setState(() => _birth = selected);
  }

  final _form = GlobalKey<FormState>();
  int? _intention;
  bool _visible = false, _initialized = false, _busy = false;

  @override
  void dispose() {
    _bio.dispose();
    _datingName.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate() || _intention == null) return;
    if (_useMainName && (_mainName?.trim().isEmpty ?? true)) {
      socialMessage(context, 'Add a display name to your main profile first.');
      return;
    }
    if (_birth == null) {
      socialMessage(context, 'Select your date of birth.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData(
            'me/dating/profile',
            method: 'PATCH',
            body: {
              'biography': _bio.text.trim(),
              if (widget.activate) 'activate': true,
              if (_useMainName) ...{
                'use_main_display_name': true,
                'previewed_display_name': _mainName,
              },
              if (!_useMainName)
                'dating_display_name': _datingName.text.trim().isEmpty
                    ? null
                    : _datingName.text.trim(),
              'share_biography': _shareBiography && !_shareMainBio,
              if (_mainSources case final Json source)
                'main_sources': {
                  'photo_revision': _shareMainPhoto
                      ? source['photo_revision']
                      : null,
                  'bio_revision': _shareMainBio ? source['bio_revision'] : null,
                  'interests_revision': source['interests_revision'],
                  'interest_ids': _sharedMainInterests.toList(),
                },
              if (!_birthLocked) 'birth_date': _date(_birth!),
              'location': '${_location.text.trim()}, $_state',
              'dating_intention_id': _intention,
              'visibility': _visible ? 'discoverable' : 'hidden',
            },
          );
      if (!mounted) return;
      ref.invalidate(socialData('me/dating/profile'));
      ref.invalidate(socialData('me/dating/status'));
      ref.read(datingRevision.notifier).changed();
      Navigator.pop(context);
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(socialData('me/dating/profile'));
    final intentions = ref.watch(_datingIntentions);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.activate ? 'Activate Dating Mode' : 'Dating profile',
        ),
      ),
      body: profile.when(
        loading: () => const BrandSkeleton(),
        error: (error, _) => BrandState(
          'Profile unavailable',
          socialError(error),
          action: BrandButton(
            'Retry',
            onPressed: () => ref.invalidate(socialData('me/dating/profile')),
          ),
        ),
        data: (data) {
          if (!_initialized) {
            _initialized = true;
            _bio.text = data['biography'] as String? ?? '';
            _datingName.text = data['dating_display_name'] as String? ?? '';
            _shareBiography = data['share_biography'] == true;
            _mainName = data['main_display_name'] as String?;
            _mainSources = data['main_sources'] as Json?;
            _shareMainPhoto = _mainSources?['photo_selected'] == true;
            _shareMainBio = _mainSources?['bio_selected'] == true;
            final available = items(_mainSources?['interests'])
                .map((interest) => recordId(interest['id']))
                .whereType<int>()
                .toSet();
            _sharedMainInterests.addAll(
              (_mainSources?['interest_ids'] as List? ?? [])
                  .map(recordId)
                  .whereType<int>()
                  .where(available.contains),
            );
            _useMainName =
                widget.activate || data['use_main_display_name'] == true;
            _birth = DateTime.tryParse(data['birth_date']?.toString() ?? '');
            _birthLocked = _birth != null;
            final savedLocation = data['location'] as String? ?? '';
            _state = _datingStateOf(savedLocation);
            _location.text = savedLocation.contains(',')
                ? savedLocation.split(',').first.trim()
                : '';
            _intention = recordId(data['dating_intention_id']);
            _visible = widget.activate || data['visibility'] == 'discoverable';
          }
          return intentions.when(
            loading: () => const BrandSkeleton(),
            error: (error, _) => BrandState(
              'Intentions unavailable',
              socialError(error),
              action: BrandButton(
                'Retry',
                onPressed: () => ref.invalidate(_datingIntentions),
              ),
            ),
            data: (catalog) {
              final choices = items(catalog['items'])
                  .where((row) => recordId(row['id']) != null)
                  .toList();
              final theme = Theme.of(context);
              Widget section(String title, List<Widget> fields) => BrandCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 12),
                    ...fields,
                  ],
                ),
              );
              return Form(
                key: _form,
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            BrandCard(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (data['photo_path'] case final String path)
                                    SocialImage(
                                      path,
                                      avatar: true,
                                      avatarSize: 56,
                                    )
                                  else
                                    const CircleAvatar(
                                      radius: 28,
                                      backgroundColor: Brand.blush,
                                      foregroundColor: Brand.actionInk,
                                      child: Icon(Icons.add_a_photo_outlined),
                                    ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Dating photo',
                                          style: theme.textTheme.titleMedium,
                                        ),
                                        Text(
                                          'Separate from your social photo.',
                                          style: theme.textTheme.bodySmall,
                                        ),
                                        Wrap(
                                          children: [
                                            TextButton(
                                              onPressed: _busy
                                                  ? null
                                                  : () => _updatePhoto(
                                                      remove: false,
                                                    ),
                                              child: Text(
                                                data['photo_path'] == null
                                                    ? 'Add dating photo'
                                                    : 'Replace dating photo',
                                              ),
                                            ),
                                            if (data['photo_path'] != null)
                                              TextButton(
                                                onPressed: _busy
                                                    ? null
                                                    : () => _updatePhoto(
                                                        remove: true,
                                                      ),
                                                child: const Text(
                                                  'Remove dating photo',
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            section('About you', [
                              if (_useMainName)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: const Icon(Icons.person_outline),
                                  title: Text(
                                    _mainName ??
                                        'Main profile name unavailable',
                                  ),
                                  subtitle: const Text(
                                    'Your main profile name appears in Dating Mode.',
                                  ),
                                )
                              else ...[
                                TextFormField(
                                  controller: _datingName,
                                  enabled: !_busy,
                                  maxLength: 50,
                                  buildCounter: (
                                    _, {
                                    required currentLength,
                                    required isFocused,
                                    maxLength,
                                  }) => null,
                                  decoration: const InputDecoration(
                                    labelText: 'Dating display name',
                                    hintText: 'Name shown in dating',
                                  ),
                                ),

                                if (_mainName case final String name)
                                  TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () => setState(
                                            () => _useMainName = true,
                                          ),
                                    child: Text(
                                      'Use $name from my main profile',
                                    ),
                                  ),
                              ],
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _bio,
                                maxLength: 500,
                                minLines: 2,
                                maxLines: 4,
                                enabled: !_busy,
                                decoration: const InputDecoration(
                                  labelText:
                                      'About me (optional in Dating Mode)',
                                ),
                                validator: (value) =>
                                    !_useMainName &&
                                        (value ?? '').trim().isEmpty
                                    ? 'Enter a short biography.'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<int>(
                                isExpanded: true,
                                initialValue:
                                    choices.any(
                                      (row) =>
                                          recordId(row['id']) == _intention,
                                    )
                                    ? _intention
                                    : null,
                                decoration: const InputDecoration(
                                  labelText: 'Dating intention',
                                ),
                                items: [
                                  for (final row in choices)
                                    DropdownMenuItem(
                                      value: recordId(row['id'])!,
                                      child: Text(
                                        row['name'] as String? ?? 'Intention',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: _busy
                                    ? null
                                    : (value) =>
                                          setState(() => _intention = value),
                                validator: (value) => value == null
                                    ? 'Choose your intention.'
                                    : null,
                              ),
                            ]),
                            const SizedBox(height: 12),
                            section('Age and location', [
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  _birth == null
                                      ? 'Select date of birth'
                                      : _date(_birth!),
                                ),
                                subtitle: Text(
                                  _birthLocked
                                      ? 'Private. Contact support to make a correction.'
                                      : 'Private. You must be 18 or older.',
                                ),
                                trailing: Icon(
                                  _birthLocked
                                      ? Icons.lock_outline
                                      : Icons.calendar_today,
                                ),
                                onTap: _busy || _birthLocked
                                    ? null
                                    : _pickBirth,
                              ),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<String>(
                                isExpanded: true,
                                initialValue: _state,
                                decoration: const InputDecoration(
                                  labelText: 'State or FCT',
                                ),
                                items: [
                                  for (final state in _datingStates)
                                    DropdownMenuItem(
                                      value: state,
                                      child: Text(state),
                                    ),
                                ],
                                onChanged: _busy
                                    ? null
                                    : (value) => setState(() => _state = value),
                                validator: (value) =>
                                    value == null ? 'Choose your state.' : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _location,
                                enabled: !_busy,
                                maxLength: 50,
                                buildCounter: (
                                  _, {
                                  required currentLength,
                                  required isFocused,
                                  maxLength,
                                }) => null,
                                decoration: const InputDecoration(
                                  labelText: 'City or town',
                                  hintText: 'City only, no street address',
                                ),
                                validator: (value) =>
                                    (value ?? '').trim().isEmpty ||
                                        value!.contains(',')
                                    ? 'Enter a city or town without commas.'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                            ]),
                            const SizedBox(height: 12),
                            if (_mainSources case final Json source) ...[
                              section('Share from your main profile', [
                                const Text(
                                  'These choices apply only in Dating Mode.',
                                ),
                                if (source['photo_path']
                                    case final String path) ...[
                                  const SizedBox(height: 12),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: SocialImage(
                                      path,
                                      avatar: true,
                                      avatarSize: 80,
                                    ),
                                  ),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text(
                                      'Use this photo in Dating',
                                    ),
                                    subtitle: Text(
                                      data['photo_path'] != null
                                          ? 'Remove your dating-only photo to use this one.'
                                          : 'A new main photo requires your approval.',
                                    ),
                                    value: _shareMainPhoto,
                                    onChanged:
                                        _busy ||
                                            data['photo_path'] != null ||
                                            (!_shareMainPhoto &&
                                                !ref
                                                    .watch(protectedMedia(path))
                                                    .hasValue)
                                        ? null
                                        : (value) => setState(
                                            () => _shareMainPhoto = value,
                                          ),
                                  ),
                                ],
                                if (source['bio_revision'] != null)
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text(
                                      'Share this biography in Dating',
                                    ),
                                    subtitle: Text(
                                      source['biography'] as String? ?? '',
                                    ),
                                    value: _shareMainBio,
                                    onChanged: _busy
                                        ? null
                                        : (value) => setState(() {
                                            _shareMainBio = value;
                                            if (value) _shareBiography = false;
                                          }),
                                  ),
                                for (final interest in items(
                                  source['interests'],
                                ))
                                  if (recordId(interest['id'])
                                      case final int id)
                                    CheckboxListTile(
                                      contentPadding: EdgeInsets.zero,
                                      controlAffinity:
                                          ListTileControlAffinity.leading,
                                      title: Text(interest['name'] as String),
                                      value: _sharedMainInterests.contains(id),
                                      onChanged: _busy
                                          ? null
                                          : (value) => setState(() {
                                              if (value == true) {
                                                _sharedMainInterests.add(id);
                                              } else {
                                                _sharedMainInterests.remove(id);
                                              }
                                            }),
                                    ),
                              ]),
                              const SizedBox(height: 12),
                            ],
                            section('Dating privacy', [
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Share my dating biography'),
                                subtitle: const Text(
                                  'Show your bio to eligible people.',
                                ),
                                value: _shareBiography,
                                onChanged: _busy || _shareMainBio
                                    ? null
                                    : (value) => setState(
                                        () => _shareBiography = value,
                                      ),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Discoverable in dating'),
                                subtitle: const Text(
                                  'Show your dating profile to eligible people.',
                                ),
                                value: _visible,
                                onChanged: _busy
                                    ? null
                                    : (value) =>
                                          setState(() => _visible = value),
                              ),
                            ]),
                          ],
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Brand.cream,
                        border: Border(top: BorderSide(color: Brand.border)),
                      ),
                      child: SafeArea(
                        top: false,
                        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: SizedBox(
                          width: double.infinity,
                          child: BrandButton(
                            _busy
                                ? 'Saving...'
                                : widget.activate
                                ? 'Activate Dating Mode'
                                : 'Save dating profile',
                            onPressed: _busy ? null : _save,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _DatingPreferencesEditor extends ConsumerStatefulWidget {
  const _DatingPreferencesEditor();

  @override
  ConsumerState<_DatingPreferencesEditor> createState() =>
      _DatingPreferencesEditorState();
}

class _DatingPreferencesEditorState
    extends ConsumerState<_DatingPreferencesEditor> {
  final _form = GlobalKey<FormState>();
  final _min = TextEditingController();
  final _max = TextEditingController();
  String? _preferredState;
  final _interests = <int>{};
  int? _intention;
  bool _initialized = false, _busy = false;

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  String? _ageError(String? value) {
    if ((value ?? '').trim().isEmpty) {
      return _min.text.trim().isEmpty && _max.text.trim().isEmpty
          ? null
          : 'Enter both ages.';
    }
    final age = int.tryParse(value!.trim());
    if (age == null || age < 18 || age > 120) {
      return 'Enter an age from 18 to 120.';
    }
    final min = int.tryParse(_min.text.trim());
    final max = int.tryParse(_max.text.trim());
    if (min != null && max != null && min > max) {
      return 'Minimum must not exceed maximum.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData(
            'me/dating/preferences',
            method: 'PUT',
            body: {
              'min_age': int.tryParse(_min.text.trim()),
              'max_age': int.tryParse(_max.text.trim()),
              'location_preference': _preferredState,
              'dating_intention_id': _intention,
              'interest_ids': _interests.toList(),
            },
          );
      if (!mounted) return;
      ref.invalidate(socialData('me/dating/preferences'));
      ref.invalidate(socialData('me/dating/status'));
      socialMessage(context, 'Dating preferences saved.');
      Navigator.pop(context);
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preferences = socialData('me/dating/preferences');
    final saved = ref.watch(preferences);
    final intentions = ref.watch(_datingIntentions);
    final interests = ref.watch(socialData('interests'));
    final error = saved.error ?? intentions.error ?? interests.error;
    return Scaffold(
      appBar: AppBar(title: const Text('Dating preferences')),
      body: error != null
          ? BrandState(
              'Preferences unavailable',
              socialError(error),
              action: BrandButton(
                'Retry',
                onPressed: () {
                  ref.invalidate(preferences);
                  ref.invalidate(_datingIntentions);
                  ref.invalidate(socialData('interests'));
                },
              ),
            )
          : saved.isLoading || intentions.isLoading || interests.isLoading
          ? const BrandSkeleton()
          : _editor(
              saved.requireValue,
              intentions.requireValue,
              interests.requireValue,
            ),
    );
  }

  Widget _editor(Json saved, Json intentions, Json interests) {
    if (!_initialized) {
      _initialized = true;
      _min.text = saved['min_age']?.toString() ?? '';
      _max.text = saved['max_age']?.toString() ?? '';
      _preferredState = _datingStateOf(
        saved['location_preference'] as String? ?? '',
      );
      _intention = recordId(saved['dating_intention_id']);
      _interests.addAll(
        (saved['interest_ids'] as List? ?? []).map(recordId).whereType<int>(),
      );
    }
    final choices = items(intentions['items'])
        .where((row) => recordId(row['id']) != null)
        .toList();
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          BrandCard(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.tune_rounded, color: Brand.actionInk),
              title: const Text('Who you would like to meet'),
              subtitle: const Text(
                'Optional preferences. Only you can see them.',
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _min,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            validator: _ageError,
            decoration: const InputDecoration(labelText: 'Minimum age'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _max,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            validator: _ageError,
            decoration: const InputDecoration(labelText: 'Maximum age'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _preferredState,
            decoration: const InputDecoration(
              labelText: 'Preferred state or FCT',
            ),
            items: [
              const DropdownMenuItem<String>(
                value: null,
                child: Text('Anywhere in Nigeria'),
              ),
              for (final state in _datingStates)
                DropdownMenuItem(value: state, child: Text(state)),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _preferredState = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue:
                choices.any((row) => recordId(row['id']) == _intention)
                ? _intention
                : null,
            decoration: const InputDecoration(
              labelText: 'Preferred dating intention',
            ),
            items: [
              const DropdownMenuItem<int>(
                value: null,
                child: Text('Any compatible intention'),
              ),
              for (final row in choices)
                DropdownMenuItem(
                  value: recordId(row['id'])!,
                  child: Text(
                    row['name'] as String? ?? 'Intention',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _intention = value),
          ),
          const SizedBox(height: 16),
          Text(
            'Preferred interests (${_interests.length}/30)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final row in items(interests['items']))
                if (recordId(row['id']) case final int id)
                  FilterChip(
                    label: Text(row['name'] as String? ?? 'Interest'),
                    selected: _interests.contains(id),
                    onSelected: _busy
                        ? null
                        : (selected) => setState(() {
                            if (!selected) {
                              _interests.remove(id);
                            } else if (_interests.length < 30) {
                              _interests.add(id);
                            }
                          }),
                  ),
            ],
          ),
          const SizedBox(height: 16),
          BrandButton(
            _busy ? 'Saving…' : 'Save preferences',
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _DatingDiscoveryPage extends ConsumerStatefulWidget {
  const _DatingDiscoveryPage({this.onSettings});

  final VoidCallback? onSettings;

  @override
  ConsumerState<_DatingDiscoveryPage> createState() =>
      _DatingDiscoveryPageState();
}

class _DatingDiscoveryPageState extends ConsumerState<_DatingDiscoveryPage> {
  String? _cursor;
  bool _busy = false;

  Future<void> _candidateSafety(Json candidate, String action) async {
    final id = recordId(candidate['id']);
    if (_busy || id == null) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      if (action == 'report') {
        final reason = await reportReason(context);
        if (!mounted || reason == null) return;
        await repo.accountData(
          'dating/discover/$id/report',
          method: 'POST',
          body: {'reason': reason},
        );
        if (mounted) socialMessage(context, 'Report submitted.');
      } else {
        if (!await confirmAction(context, 'Block this person?') || !mounted) {
          return;
        }
        await repo.accountData('dating/discover/$id/block', method: 'PUT');
        if (!mounted) return;
        ref.read(relationshipRevision.notifier).changed();
        setState(() => _cursor = null);
        socialMessage(context, 'Account blocked.');
      }
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _interact(Json candidate, String action) async {
    final id = recordId(candidate['id']);
    if (_busy || id == null) return;
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .accountData(
            'dating/interactions/$action',
            method: 'POST',
            body: {'candidate_id': id},
          );
      if (!mounted) return;
      setState(() => _cursor = null);
      ref.invalidate(homeDataProvider(('dating/discover', null)));
      if (action == 'like') ref.read(datingRevision.notifier).changed();
      if (result['status'] == 'matched') {
        final viewMatches = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            icon: const CircleAvatar(
              backgroundColor: Brand.blush,
              foregroundColor: Brand.actionInk,
              radius: 32,
              child: Icon(Icons.favorite_rounded, size: 32),
            ),
            title: const Text("It's a match!"),
            content: const Text(
              'You both liked each other. Send a connection request when you are ready.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Keep browsing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('View matches'),
              ),
            ],
          ),
        );
        if (mounted && viewMatches == true) {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => const _DatingActivityPage(matches: true),
            ),
          );
        }
      } else if (action == 'like') {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text('Like saved to My likes.'),
              action: SnackBarAction(
                label: 'View likes',
                onPressed: () {
                  if (mounted) _openActivity(matches: false);
                },
              ),
            ),
          );
      }
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openActivity({required bool matches}) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _DatingActivityPage(matches: matches),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = homeDataProvider(('dating/discover', _cursor));
    final status = ref.watch(socialData('me/dating/status'));
    final matchingAvailable =
        !status.isLoading &&
        !status.hasError &&
        status.value?['matching_available'] == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Find your spark'),
        bottom: matchingAvailable
            ? PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    const BrandChip('Discover'),
                    TextButton(
                      onPressed: () => _openActivity(matches: false),
                      child: const Text('My likes'),
                    ),
                    TextButton(
                      onPressed: () => _openActivity(matches: true),
                      child: const Text('Matches'),
                    ),
                  ],
                ),
              )
            : null,
        actions: [
          if (widget.onSettings case final VoidCallback settings)
            IconButton(
              tooltip: 'Dating settings',
              icon: const Icon(Icons.tune_rounded),
              onPressed: settings,
            ),
          IconButton(
            tooltip: 'Refresh discovery',
            icon: const Icon(Icons.refresh),
            onPressed: _busy
                ? null
                : () {
                    setState(() => _cursor = null);
                    ref.invalidate(socialData('me/dating/status'));
                    ref.read(datingRevision.notifier).changed();
                  },
          ),
        ],
      ),
      body: ref
          .watch(provider)
          .when(
            skipLoadingOnRefresh: false,
            skipLoadingOnReload: false,
            loading: () => const BrandSkeleton(),
            error: (error, _) => BrandState(
              'Discovery unavailable',
              socialError(error),
              action: BrandButton(
                'Retry',
                onPressed: () => ref.invalidate(provider),
              ),
            ),
            data: (data) {
              final candidates = items(data['items']);
              if (candidates.isEmpty) {
                return BrandState(
                  'No new sparks yet',
                  'Try adjusting your dating preferences or check again later.',
                  action: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BrandButton(
                        'Dating preferences',
                        onPressed: () async {
                          await Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const _DatingPreferencesEditor(),
                            ),
                          );
                          if (!mounted) return;
                          setState(() => _cursor = null);
                          ref.read(datingRevision.notifier).changed();
                        },
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() => _cursor = null);
                          ref.invalidate(
                            homeDataProvider(('dating/discover', null)),
                          );
                        },
                        child: const Text('Refresh'),
                      ),
                    ],
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final candidate in candidates) ...[
                    BrandCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ClipRRect(
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(19),
                            ),
                            child: AspectRatio(
                              aspectRatio: 1.25,
                              child: ColoredBox(
                                color: Brand.blush,
                                child: candidate['photo_path'] is String
                                    ? SocialImage(
                                        candidate['photo_path'] as String,
                                      )
                                    : const Icon(
                                        Icons.person_outline_rounded,
                                        size: 56,
                                        color: Brand.actionInk,
                                      ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${candidate['display_name'] ?? 'Dating profile'}${candidate['age'] == null ? '' : ', ${candidate['age']}'}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleLarge,
                                          ),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              const Icon(
                                                Icons.location_on_outlined,
                                                size: 16,
                                                color: Brand.muted,
                                              ),
                                              const SizedBox(width: 4),
                                              Flexible(
                                                child: Text(
                                                  candidate['state']
                                                          ?.toString() ??
                                                      'Nigeria',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    PopupMenuButton<String>(
                                      tooltip: 'Dating safety options',
                                      enabled: !_busy,
                                      onSelected: (action) =>
                                          _candidateSafety(candidate, action),
                                      itemBuilder: (_) => const [
                                        PopupMenuItem(
                                          value: 'report',
                                          child: Text('Report'),
                                        ),
                                        PopupMenuItem(
                                          value: 'block',
                                          child: Text('Block'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                if (candidate['intention']
                                    case final Map intention) ...[
                                  const SizedBox(height: 12),
                                  BrandChip(
                                    intention['name']?.toString() ?? 'Dating',
                                    icon: Icons.favorite_border_rounded,
                                  ),
                                ],
                                if (candidate['biography']
                                    case final String bio) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    bio,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium,
                                  ),
                                ],
                                if (items(candidate['interests'])
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      for (final interest in items(
                                        candidate['interests'],
                                      ))
                                        if (interest['name']
                                            case final String name)
                                          BrandChip(name),
                                    ],
                                  ),
                                ],
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: BrandButton(
                                        'Pass',
                                        secondary: true,
                                        icon: Icons.close_rounded,
                                        onPressed: _busy || !matchingAvailable
                                            ? null
                                            : () =>
                                                  _interact(candidate, 'pass'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: BrandButton(
                                        'Like',
                                        icon: Icons.favorite_rounded,
                                        onPressed: _busy || !matchingAvailable
                                            ? null
                                            : () =>
                                                  _interact(candidate, 'like'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (data['next_cursor'] case final String next)
                    BrandButton(
                      'More people',
                      secondary: true,
                      onPressed: _busy
                          ? null
                          : () => setState(() => _cursor = next),
                    ),
                ],
              );
            },
          ),
    );
  }
}

class DatingMatchManagement extends StatelessWidget {
  const DatingMatchManagement({super.key});

  @override
  Widget build(BuildContext context) =>
      const _DatingActivityPage(matches: true, manage: true);
}

class _DatingActivityPage extends ConsumerStatefulWidget {
  const _DatingActivityPage({required this.matches, this.manage = false});
  final bool matches, manage;

  @override
  ConsumerState<_DatingActivityPage> createState() =>
      _DatingActivityPageState();
}

class _DatingActivityPageState extends ConsumerState<_DatingActivityPage> {
  String? _cursor;
  bool _busy = false;
  String get _path => widget.manage
      ? 'me/dating/matches/manage'
      : widget.matches
      ? 'me/dating/matches'
      : 'me/dating/likes';

  Future<void> _connect(Json row, String action) async {
    final peer = recordId(row['peer_user_id']);
    final owner = ref.read(sessionProvider).value;
    if (_busy || peer == null || owner == null || owner.restricted) return;
    setState(() => _busy = true);
    try {
      final introduction = action == 'request'
          ? await composeConnectionIntroduction(context)
          : null;
      if ((action == 'request' && introduction == null) ||
          !mounted ||
          !identical(owner, ref.read(sessionProvider).value)) {
        return;
      }
      await ref
          .read(authRepositoryProvider)
          .accountData(
            action == 'request'
                ? 'users/$peer/connection'
                : 'users/$peer/connection/$action',
            method: action == 'request' ? 'PUT' : 'POST',
            body: introduction?.isNotEmpty == true
                ? {'introduction': introduction}
                : null,
          );
      if (!mounted) return;
      ref.read(networkRevision.notifier).changed();

      socialMessage(context, switch (action) {
        'accept' => 'Connection accepted.',
        'reject' => 'Connection request declined.',
        'cancel' => 'Connection request cancelled.',
        _ => 'Connection request sent.',
      });
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _safety(Json row, String action) async {
    final peer = recordId(row['peer_user_id']);
    if (_busy || peer == null) return;
    setState(() => _busy = true);
    try {
      if (action == 'report') {
        final reason = await reportReason(context);
        if (!mounted || reason == null) return;
        await ref
            .read(authRepositoryProvider)
            .accountData(
              'me/reports',
              method: 'POST',
              body: {'reason': reason, 'target_user_id': peer},
            );
        if (mounted) socialMessage(context, 'Report submitted.');
      } else {
        if (!await confirmAction(
              context,
              'Block this person? Your match and social connection will end.',
            ) ||
            !mounted) {
          return;
        }
        await ref
            .read(authRepositoryProvider)
            .accountData('users/$peer/block', method: 'PUT');
        if (!mounted) return;
        ref.read(relationshipRevision.notifier).changed();
        setState(() => _cursor = null);
        ref.invalidate(homeDataProvider((_path, null)));
        ref.invalidate(homeDataProvider(('dating/discover', null)));
        socialMessage(context, 'Account blocked.');
      }
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _connectionAction(Json row) {
    final relationship = row['relationship'];
    if (relationship is! Map) return const SizedBox.shrink();
    switch (relationship['connection']) {
      case 'connected':
        final peer = recordId(row['peer_user_id']);
        final session = ref.watch(sessionProvider);
        final available =
            !session.isLoading &&
            !session.hasError &&
            canChat(session.value) &&
            peer != null;
        return SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BrandChip('Connected', icon: Icons.check_circle_outline),
              const SizedBox(height: 6),
              Text(
                available
                    ? 'Your social connection allows private chat.'
                    : 'Private chat is currently unavailable.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              TextButton(
                onPressed: available && !_busy
                    ? () async {
                        setState(() => _busy = true);
                        try {
                          await openChatWithPeer(context, ref, peer);
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      }
                    : null,
                child: const Text('Open chat'),
              ),
            ],
          ),
        );
      case 'outgoing_pending':
        return SizedBox(
          width: double.infinity,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              const BrandChip('Request sent', icon: Icons.schedule_rounded),
              TextButton(
                onPressed: _busy ? null : () => _connect(row, 'cancel'),
                child: const Text('Cancel request'),
              ),
            ],
          ),
        );
      case 'incoming_pending':
        return Wrap(
          children: [
            BrandButton(
              'Accept request',
              onPressed: _busy ? null : () => _connect(row, 'accept'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _connect(row, 'reject'),
              child: const Text('Decline'),
            ),
          ],
        );
      default:
        return BrandButton(
          'Send connection request',
          onPressed: _busy || relationship['can_request_connection'] != true
              ? null
              : () => _connect(row, 'request'),
        );
    }
  }

  Future<void> _remove(Json row) async {
    final id = recordId(row[widget.matches ? 'id' : 'candidate_id']);
    if (_busy || id == null) return;
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            widget.matches ? 'End this match?' : 'Withdraw this like?',
          ),
          content: Text(
            widget.matches
                ? 'Your existing social connection will not be removed.'
                : 'This person will no longer have your active like.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      await ref
          .read(authRepositoryProvider)
          .accountData(
            widget.matches
                ? 'me/dating/matches/$id'
                : 'dating/interactions/$id',
            method: 'DELETE',
          );
      if (!mounted) return;
      setState(() => _cursor = null);
      ref.read(datingRevision.notifier).changed();
      socialMessage(
        context,
        widget.matches ? 'Match ended.' : 'Like withdrawn.',
      );
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = homeDataProvider((_path, _cursor));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.manage
              ? 'Manage matches'
              : widget.matches
              ? 'Your matches'
              : 'Your likes',
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh dating activity',
            icon: const Icon(Icons.refresh),
            onPressed: _busy
                ? null
                : () {
                    setState(() => _cursor = null);
                    ref.read(datingRevision.notifier).changed();
                  },
          ),
        ],
      ),
      body: ref
          .watch(provider)
          .when(
            skipLoadingOnRefresh: false,
            skipLoadingOnReload: false,
            loading: () => const BrandSkeleton(),
            error: (error, _) => BrandState(
              'Unable to load',
              socialError(error),
              action: BrandButton(
                'Retry',
                onPressed: () => ref.invalidate(provider),
              ),
            ),
            data: (data) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (items(data['items']).isEmpty)
                  BrandState(
                    widget.manage
                        ? 'No matches yet'
                        : widget.matches
                        ? 'No visible matches'
                        : 'No active likes',
                    widget.manage
                        ? 'Existing matches you can end appear here.'
                        : widget.matches
                        ? 'Unavailable profiles may be hidden from this list.'
                        : 'People you like appear here until you match or withdraw.',
                    action: widget.matches && !widget.manage
                        ? BrandButton(
                            'Manage existing matches',
                            secondary: true,
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => const DatingMatchManagement(),
                              ),
                            ),
                          )
                        : null,
                  ),
                for (final row in items(data['items'])) ...[
                  BrandCard(
                    child: Column(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (widget.manage)
                              const CircleAvatar(
                                backgroundColor: Brand.blush,
                                foregroundColor: Brand.actionInk,
                                child: Icon(Icons.favorite_border),
                              )
                            else
                              SocialImage(
                                row['photo_path'] as String?,
                                avatar: true,
                                avatarSize: 64,
                              ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.manage
                                        ? 'Match #${row['id']}'
                                        : '${row['display_name'] ?? 'Dating profile'}${row['age'] == null ? '' : ', ${row['age']}'}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    widget.manage
                                        ? (row['matched_at']
                                                  ?.toString()
                                                  .split(' ')
                                                  .first ??
                                              '')
                                        : row['state']?.toString() ?? 'Nigeria',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            if (widget.matches && !widget.manage)
                              PopupMenuButton<String>(
                                tooltip: 'Match safety options',
                                enabled: !_busy,
                                onSelected: (action) => _safety(row, action),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'report',
                                    child: Text('Report'),
                                  ),
                                  PopupMenuItem(
                                    value: 'block',
                                    child: Text('Block'),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        if (widget.matches && !widget.manage) ...[
                          const SizedBox(height: 14),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Brand.cream,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: _connectionAction(row),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _busy ? null : () => _remove(row),
                            child: Text(
                              widget.matches ? 'Unmatch' : 'Withdraw',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (data['next_cursor'] case final String next)
                  BrandButton(
                    'More',
                    secondary: true,
                    onPressed: _busy
                        ? null
                        : () => setState(() => _cursor = next),
                  ),
              ],
            ),
          ),
    );
  }
}
