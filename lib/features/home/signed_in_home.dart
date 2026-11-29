import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/brand.dart';
import '../auth/session.dart';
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

  void _select(int tab) => setState(() {
    _tab = tab;
    _loaded.add(tab);
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    body: IndexedStack(
      index: _tab,
      children: [
        SocialFeed(onDiscover: () => _select(1)),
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
          height: 70,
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
                onTap: () => socialMessage(
                  context,
                  'Private chats are currently unavailable.',
                ),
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
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(
                  color: selected ? Brand.blush : Colors.transparent,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(selected && label == 'Dating' ? Icons.favorite_rounded : icon, color: color, size: 22),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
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

class _DatingLanding extends ConsumerStatefulWidget {
  const _DatingLanding();

  @override
  ConsumerState<_DatingLanding> createState() => _DatingLandingState();
}

class _DatingLandingState extends ConsumerState<_DatingLanding> {
  bool _busy = false;

  Future<void> _change(String endpoint, Json body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).accountData(
        'me/dating/$endpoint', method: 'PUT', body: body,
      );
      if (mounted) ref.invalidate(socialData('me/dating/status'));
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final allowed = !session.isLoading && !session.hasError &&
        session.value?.capabilities['dating_participation'] == true;
    final provider = socialData('me/dating/status');
    return Scaffold(
      appBar: AppBar(title: const Text('Dating')),
      body: !allowed
          ? const BrandState('Dating eligibility', 'Dating is available to eligible adults.')
          : ref.watch(provider).when(
              skipLoadingOnRefresh: false,
              loading: () => const BrandSkeleton(),
              error: (error, _) => BrandState(
                'Dating unavailable', socialError(error),
                action: BrandButton('Retry', onPressed: () => ref.invalidate(provider)),
              ),
              data: (data) {
                final participation = data['participation'];
                final optedIn = participation == 'active' || participation == 'paused';
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    BrandCard(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [Brand.blush, Brand.lavender]),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Icon(Icons.favorite_rounded, size: 38, color: Brand.actionInk),
                            SizedBox(height: 12),
                            Text('Gist first. Sparks follow.', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Brand.plum)),
                            SizedBox(height: 4),
                            Text('Connect before you match.'),
                          ]),
                        ),
                        const SizedBox(height: 16),
                        Text('Ready to find your spark?', style: Theme.of(context).textTheme.headlineSmall),
                        const Text('Meet new people, build meaningful connections and discover something more. You choose when to start dating.'),
                        const SizedBox(height: 12),
                        BrandChip(participation == 'active' ? 'Dating active' : participation == 'paused' ? 'Paused' : 'Not dating yet'),
                        const SizedBox(height: 12),
                        Text(data['discovery_available'] == true
                            ? 'Discover compatible people and find your spark.'
                            : 'Discovery is coming soon. Get your dating profile ready.'),
                      ],
                    )),
                    const SizedBox(height: 12),
                    if (participation == 'active' && data['profile_complete'] == true && data['discovery_available'] == true && data['eligible_for_future_discovery'] == true) ...[
                      BrandButton('Discover people', onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _DatingDiscoveryPage()))),
                      const SizedBox(height: 12),
                    ],
                    if (participation == 'active' && data['eligible_for_future_discovery'] == true && data['discovery_available'] == true) ...[
                      Row(children: [
                        Expanded(child: BrandButton('My likes', secondary: true, onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _DatingActivityPage(matches: false))))),
                        const SizedBox(width: 10),
                        Expanded(child: BrandButton('Matches', secondary: true, onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _DatingActivityPage(matches: true))))),
                      ]),
                      const SizedBox(height: 12),
                    ],
                    if (!optedIn)
                      BrandButton('Start Dating', onPressed: _busy ? null : () => _change('participation', {'opted_in': true}))
                    else ...[
                      BrandButton(data['profile_complete'] == true ? 'Edit dating profile' : 'Set up dating profile',
                        onPressed: _busy ? null : () async {
                          await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _DatingProfileEditor()));
                          if (mounted) ref.invalidate(provider);
                        }),
                      const SizedBox(height: 10),
                      BrandButton('Dating preferences', secondary: true,
                        onPressed: _busy ? null : () => Navigator.push(context,
                          MaterialPageRoute<void>(builder: (_) => const _DatingPreferencesEditor()))),
                      const SizedBox(height: 10),
                      BrandButton(participation == 'paused' ? 'Resume Dating' : 'Take a Break',
                        secondary: true, onPressed: _busy ? null : () => _change('pause', {'paused': participation != 'paused'})),
                      const SizedBox(height: 10),
                      BrandButton('Leave Dating', secondary: true,
                        onPressed: _busy ? null : () async {
                          final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
                            title: const Text('Leave Dating?'),
                            content: const Text('Your dating profile will be hidden. You can still use the social features and return to dating later.'),
                            actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Stay')), TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Leave Dating'))],
                          ));
                          if (mounted && confirmed == true) await _change('participation', {'opted_in': false});
                        }),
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
  return ref.watch(authRepositoryProvider).accountData('me/dating/intentions', list: true);
}, retry: (_, _) => null);

const _datingStates = <String>['Abia', 'Adamawa', 'Akwa Ibom', 'Anambra', 'Bauchi', 'Bayelsa', 'Benue', 'Borno', 'Cross River', 'Delta', 'Ebonyi', 'Edo', 'Ekiti', 'Enugu', 'FCT', 'Gombe', 'Imo', 'Jigawa', 'Kaduna', 'Kano', 'Katsina', 'Kebbi', 'Kogi', 'Kwara', 'Lagos', 'Nasarawa', 'Niger', 'Ogun', 'Ondo', 'Osun', 'Oyo', 'Plateau', 'Rivers', 'Sokoto', 'Taraba', 'Yobe', 'Zamfara'];

String? _datingStateOf(String value) {
  final state = value.split(',').last.trim();
  for (final item in _datingStates) {
    if (item.toLowerCase() == state.toLowerCase()) return item;
  }
  return null;
}

class _DatingProfileEditor extends ConsumerStatefulWidget {
  const _DatingProfileEditor();

  @override
  ConsumerState<_DatingProfileEditor> createState() => _DatingProfileEditorState();
}

class _DatingProfileEditorState extends ConsumerState<_DatingProfileEditor> {
  final _bio = TextEditingController();
  final _datingName = TextEditingController();
  bool _shareBiography = false;
  final _location = TextEditingController();
  String? _state;
  DateTime? _birth;
  bool _birthLocked = false;

  String _date(DateTime value) => '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  Future<void> _pickBirth() async {
    final today = DateTime.now();
    final latest = DateTime(today.year - 18, today.month, today.day);
    final selected = await showDatePicker(context: context, initialDate: _birth ?? latest, firstDate: DateTime(today.year - 120, today.month, today.day), lastDate: latest, helpText: 'Select your date of birth');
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
    if (_birth == null) { socialMessage(context, 'Select your date of birth.'); return; }
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).accountData('me/dating/profile',
        method: 'PATCH', body: {
          'biography': _bio.text.trim(),
          'dating_display_name': _datingName.text.trim().isEmpty ? null : _datingName.text.trim(),
          'share_biography': _shareBiography,
          if (!_birthLocked) 'birth_date': _date(_birth!),
          'location': '${_location.text.trim()}, $_state',
          'dating_intention_id': _intention,
          'visibility': _visible ? 'discoverable' : 'hidden',
        });
      if (!mounted) return;
      ref.invalidate(socialData('me/dating/profile'));
      ref.invalidate(socialData('me/dating/status'));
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
      appBar: AppBar(title: const Text('Dating profile')),
      body: profile.when(
        loading: () => const BrandSkeleton(),
        error: (error, _) => BrandState('Profile unavailable', socialError(error),
          action: BrandButton('Retry', onPressed: () => ref.invalidate(socialData('me/dating/profile')))),
        data: (data) {
          if (!_initialized) {
            _initialized = true;
            _bio.text = data['biography'] as String? ?? '';
            _datingName.text = data['dating_display_name'] as String? ?? '';
            _shareBiography = data['share_biography'] == true;
            _birth = DateTime.tryParse(data['birth_date']?.toString() ?? '');
            _birthLocked = _birth != null;
            final savedLocation = data['location'] as String? ?? '';
            _state = _datingStateOf(savedLocation);
            _location.text = savedLocation.contains(',') ? savedLocation.split(',').first.trim() : '';
            _intention = recordId(data['dating_intention_id']);
            _visible = data['visibility'] == 'discoverable';
          }
          return intentions.when(
            loading: () => const BrandSkeleton(),
            error: (error, _) => BrandState('Intentions unavailable', socialError(error),
              action: BrandButton('Retry', onPressed: () => ref.invalidate(_datingIntentions))),
            data: (catalog) {
              final choices = items(catalog['items']).where((row) => recordId(row['id']) != null).toList();
              return Form(key: _form, child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text('Your dating profile is separate from your social profile.'),
                  const SizedBox(height: 16),
                  ListTile(contentPadding: EdgeInsets.zero, title: Text(_birth == null ? 'Select date of birth' : _date(_birth!)), subtitle: Text(_birthLocked ? 'Contact support to correct your birth date.' : '18+ only. Your full birth date stays private and cannot be changed after saving.'), trailing: Icon(_birthLocked ? Icons.lock_outline : Icons.calendar_today), onTap: _busy || _birthLocked ? null : _pickBirth),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(isExpanded: true, initialValue: _state, decoration: const InputDecoration(labelText: 'State or FCT'), items: [for (final state in _datingStates) DropdownMenuItem(value: state, child: Text(state))], onChanged: _busy ? null : (value) => setState(() => _state = value), validator: (value) => value == null ? 'Choose your state.' : null),
                  const SizedBox(height: 12),
                  TextFormField(controller: _location, enabled: !_busy, maxLength: 50, decoration: const InputDecoration(labelText: 'City or town', hintText: 'Keffi', helperText: 'Do not enter your street address.'), validator: (value) => (value ?? '').trim().isEmpty || value!.contains(',') ? 'Enter a city or town without commas.' : null),
                  const SizedBox(height: 12),
                  TextFormField(controller: _datingName, enabled: !_busy, maxLength: 50, decoration: const InputDecoration(labelText: 'Dating display name', helperText: 'Visible to eligible dating candidates when discoverable.')),
                  const SizedBox(height: 12),
                  TextFormField(controller: _bio, maxLength: 500, maxLines: 4,
                    enabled: !_busy,
                    decoration: const InputDecoration(labelText: 'About me'),
                    validator: (value) => (value ?? '').trim().isEmpty ? 'Enter a short biography.' : null),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: choices.any((row) => recordId(row['id']) == _intention) ? _intention : null,
                    decoration: const InputDecoration(labelText: 'Dating intention'),
                    items: [for (final row in choices) DropdownMenuItem(value: recordId(row['id'])!, child: Text(row['name'] as String? ?? 'Intention', maxLines: 1, overflow: TextOverflow.ellipsis))],
                    onChanged: _busy ? null : (value) => setState(() => _intention = value),
                    validator: (value) => value == null ? 'Choose your intention.' : null,
                  ),
                  SwitchListTile(title: const Text('Share my dating biography'), subtitle: const Text('Show your About me to eligible dating candidates. Avoid contact details.'), value: _shareBiography, onChanged: _busy ? null : (value) => setState(() => _shareBiography = value)),
                  SwitchListTile(title: const Text('Discoverable in dating'),
                    subtitle: const Text('Show your dating name, age, state and intention to eligible dating candidates.'),
                    value: _visible, onChanged: _busy ? null : (value) => setState(() => _visible = value)),
                  BrandButton(_busy ? 'Saving…' : 'Save dating profile', onPressed: _busy ? null : _save),
                ],
              ));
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
  ConsumerState<_DatingPreferencesEditor> createState() => _DatingPreferencesEditorState();
}

class _DatingPreferencesEditorState extends ConsumerState<_DatingPreferencesEditor> {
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
          ? null : 'Enter both ages.';
    }
    final age = int.tryParse(value!.trim());
    if (age == null || age < 18 || age > 120) return 'Enter an age from 18 to 120.';
    final min = int.tryParse(_min.text.trim());
    final max = int.tryParse(_max.text.trim());
    if (min != null && max != null && min > max) return 'Minimum must not exceed maximum.';
    return null;
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).accountData('me/dating/preferences',
        method: 'PUT', body: {
          'min_age': int.tryParse(_min.text.trim()),
          'max_age': int.tryParse(_max.text.trim()),
          'location_preference': _preferredState,
          'dating_intention_id': _intention,
          'interest_ids': _interests.toList(),
        });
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
          ? BrandState('Preferences unavailable', socialError(error),
              action: BrandButton('Retry', onPressed: () {
                ref.invalidate(preferences);
                ref.invalidate(_datingIntentions);
                ref.invalidate(socialData('interests'));
              }))
          : saved.isLoading || intentions.isLoading || interests.isLoading
              ? const BrandSkeleton()
              : _editor(saved.requireValue, intentions.requireValue, interests.requireValue),
    );
  }

  Widget _editor(Json saved, Json intentions, Json interests) {
    if (!_initialized) {
      _initialized = true;
      _min.text = saved['min_age']?.toString() ?? '';
      _max.text = saved['max_age']?.toString() ?? '';
      _preferredState = _datingStateOf(saved['location_preference'] as String? ?? '');
      _intention = recordId(saved['dating_intention_id']);
      _interests.addAll((saved['interest_ids'] as List? ?? []).map(recordId).whereType<int>());
    }
    final choices = items(intentions['items']).where((row) => recordId(row['id']) != null).toList();
    return Form(key: _form, child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Tell us what you are looking for. These preferences are optional and separate from your public profile.'),
        const SizedBox(height: 16),
        TextFormField(controller: _min, enabled: !_busy,
            keyboardType: TextInputType.number, validator: _ageError,
            decoration: const InputDecoration(labelText: 'Minimum age')),
        const SizedBox(height: 12),
        TextFormField(controller: _max, enabled: !_busy,
            keyboardType: TextInputType.number, validator: _ageError,
            decoration: const InputDecoration(labelText: 'Maximum age')),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(isExpanded: true, initialValue: _preferredState,
          decoration: const InputDecoration(labelText: 'Preferred state or FCT'),
          items: [const DropdownMenuItem<String>(value: null, child: Text('Anywhere in Nigeria')), for (final state in _datingStates) DropdownMenuItem(value: state, child: Text(state))],
          onChanged: _busy ? null : (value) => setState(() => _preferredState = value)),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
                    isExpanded: true,
          initialValue: choices.any((row) => recordId(row['id']) == _intention) ? _intention : null,
          decoration: const InputDecoration(labelText: 'Preferred dating intention'),
          items: [
            const DropdownMenuItem<int>(value: null, child: Text('Any compatible intention')),
            for (final row in choices) DropdownMenuItem(value: recordId(row['id'])!, child: Text(row['name'] as String? ?? 'Intention', maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: _busy ? null : (value) => setState(() => _intention = value),
        ),
        const SizedBox(height: 16),
        Text('Preferred interests (${_interests.length}/30)', style: Theme.of(context).textTheme.titleMedium),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final row in items(interests['items']))
            if (recordId(row['id']) case final int id)
              FilterChip(label: Text(row['name'] as String? ?? 'Interest'),
                selected: _interests.contains(id),
                onSelected: _busy ? null : (selected) => setState(() {
                  if (!selected) {
                    _interests.remove(id);
                  } else if (_interests.length < 30) {
                    _interests.add(id);
                  }
                })),
        ]),
        const SizedBox(height: 16),
        BrandButton(_busy ? 'Saving…' : 'Save preferences', onPressed: _busy ? null : _save),
      ],
    ));
  }
}


class _DatingDiscoveryPage extends ConsumerStatefulWidget {
  const _DatingDiscoveryPage();

  @override
  ConsumerState<_DatingDiscoveryPage> createState() => _DatingDiscoveryPageState();
}

class _DatingDiscoveryPageState extends ConsumerState<_DatingDiscoveryPage> {
  String? _cursor;
  bool _busy = false;

  Future<void> _interact(Json candidate, String action) async {
    final id = recordId(candidate['id']);
    if (_busy || id == null) return;
    setState(() => _busy = true);
    try {
      final result = await ref.read(authRepositoryProvider).accountData(
        'dating/interactions/$action', method: 'POST', body: {'candidate_id': id},
      );
      if (!mounted) return;
      setState(() => _cursor = null);
      ref.invalidate(homeDataProvider(('dating/discover', null)));
      if (result['status'] == 'matched') {
        await showDialog<void>(context: context, builder: (context) => AlertDialog(
          icon: const Icon(Icons.favorite_rounded, color: Brand.actionInk, size: 48),
          title: const Text("It's a match!"),
          content: const Text('You both liked each other. A mutual social connection is still required before private chatting.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Continue'))],
        ));
      } else if (action == 'like') {
        socialMessage(context, 'Like sent.');
      }
    } catch (error) {
      if (mounted) socialMessage(context, socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = homeDataProvider(('dating/discover', _cursor));
    return Scaffold(
      appBar: AppBar(title: const Text('Find your spark')),
      body: ref.watch(provider).when(
        skipLoadingOnRefresh: false,
        skipLoadingOnReload: false,
        loading: () => const BrandSkeleton(),
        error: (error, _) => BrandState('Discovery unavailable', socialError(error),
          action: BrandButton('Retry', onPressed: () => ref.invalidate(provider))),
        data: (data) {
          final candidates = items(data['items']);
          if (candidates.isEmpty) {
            return BrandState('No new sparks yet', 'Try adjusting your dating preferences or check again later.',
              action: BrandButton('Refresh', onPressed: () { setState(() => _cursor = null); ref.invalidate(homeDataProvider(('dating/discover', null))); }));
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final candidate in candidates) ...[
              BrandCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(width: double.infinity, height: 150, decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Brand.blush, Brand.lavender]),
                  borderRadius: BorderRadius.circular(18)),
                  child: const Icon(Icons.favorite_border_rounded, size: 56, color: Brand.actionInk)),
                const SizedBox(height: 14),
                Text('${candidate['display_name'] ?? 'Dating profile'}, ${candidate['age'] ?? '—'}', style: Theme.of(context).textTheme.headlineSmall),
                Text(candidate['state']?.toString() ?? 'Nigeria'),
                if (candidate['biography'] case final String bio) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(bio)),
                if (candidate['intention'] case final Map intention) BrandChip(intention['name']?.toString() ?? 'Dating'),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: BrandButton('Pass', secondary: true, onPressed: _busy ? null : () => _interact(candidate, 'pass'))),
                  const SizedBox(width: 12),
                  Expanded(child: BrandButton('Like', onPressed: _busy ? null : () => _interact(candidate, 'like'))),
                ]),
              ])),
              const SizedBox(height: 12),
            ],
            if (data['next_cursor'] case final String next)
              BrandButton('More people', secondary: true, onPressed: _busy ? null : () => setState(() => _cursor = next)),
          ]);
        },
      ),
    );
  }
}


class _DatingActivityPage extends ConsumerStatefulWidget {
  const _DatingActivityPage({required this.matches});
  final bool matches;

  @override
  ConsumerState<_DatingActivityPage> createState() => _DatingActivityPageState();
}

class _DatingActivityPageState extends ConsumerState<_DatingActivityPage> {
  String? _cursor;
  bool _busy = false;
  String get _path => widget.matches ? 'me/dating/matches' : 'me/dating/likes';

  Future<void> _connect(Json row, String action) async {
    final peer = recordId(row['peer_user_id']);
    if (_busy || peer == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).accountData(
        action == 'accept' ? 'users/$peer/connection/accept' : 'users/$peer/connection',
        method: action == 'accept' ? 'POST' : 'PUT',
      );
      if (!mounted) return;
      ref.read(networkRevision.notifier).changed();
      ref.invalidate(homeDataProvider((_path, _cursor)));
      socialMessage(context, action == 'accept' ? 'Connection accepted.' : 'Connection request sent.');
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
        await ref.read(authRepositoryProvider).accountData('me/reports',
          method: 'POST', body: {'reason': reason, 'target_user_id': peer});
        if (mounted) socialMessage(context, 'Report submitted.');
      } else {
        if (!await confirmAction(context, 'Block this person? Your match and social connection will end.') || !mounted) return;
        await ref.read(authRepositoryProvider).accountData('users/$peer/block', method: 'PUT');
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
        return const ListTile(leading: Icon(Icons.check_circle_outline), title: Text('Connected'), subtitle: Text('Private chat is not enabled yet.'));
      case 'outgoing_pending':
        return const ListTile(title: Text('Connection request sent'));
      case 'incoming_pending':
        return BrandButton('Accept request', onPressed: _busy ? null : () => _connect(row, 'accept'));
      default:
        return BrandButton('Send connection request', onPressed: _busy || relationship['can_request_connection'] != true ? null : () => _connect(row, 'request'));
    }
  }

  Future<void> _remove(Json row) async {
    final id = recordId(row[widget.matches ? 'id' : 'candidate_id']);
    if (_busy || id == null) return;
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: Text(widget.matches ? 'End this match?' : 'Withdraw this like?'),
        content: Text(widget.matches ? 'Your existing social connection will not be removed.' : 'This person will no longer have your active like.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm')),
        ],
      ));
      if (!mounted || confirmed != true) return;
      await ref.read(authRepositoryProvider).accountData(
        widget.matches ? 'me/dating/matches/$id' : 'dating/interactions/$id', method: 'DELETE',
      );
      if (!mounted) return;
      setState(() => _cursor = null);
      ref.invalidate(homeDataProvider((_path, null)));
      ref.invalidate(homeDataProvider(('dating/discover', null)));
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
      appBar: AppBar(title: Text(widget.matches ? 'Your matches' : 'Your likes')),
      body: ref.watch(provider).when(
        skipLoadingOnRefresh: false,
        skipLoadingOnReload: false,
        loading: () => const BrandSkeleton(),
        error: (error, _) => BrandState('Unable to load', socialError(error),
          action: BrandButton('Retry', onPressed: () => ref.invalidate(provider))),
        data: (data) => ListView(padding: const EdgeInsets.all(16), children: [
          if (items(data['items']).isEmpty)
            BrandState(widget.matches ? 'No matches yet' : 'No active likes', 'Discover new people to find your spark.'),
          for (final row in items(data['items'])) ...[
            BrandCard(child: Column(children: [ListTile(
              leading: const Icon(Icons.favorite_border, color: Brand.actionInk),
              title: Text("${row['display_name'] ?? 'Dating profile'}, ${row['age'] ?? '—'}"),
              subtitle: Text(row['state']?.toString() ?? 'Nigeria'),
              trailing: TextButton(onPressed: _busy ? null : () => _remove(row),
                child: Text(widget.matches ? 'Unmatch' : 'Withdraw')),
            ), if (widget.matches) ...[
              _connectionAction(row),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(onPressed: _busy ? null : () => _safety(row, 'report'), child: const Text('Report')),
                TextButton(onPressed: _busy ? null : () => _safety(row, 'block'), child: const Text('Block')),
              ]),
            ]])),
            const SizedBox(height: 10),
          ],
          if (data['next_cursor'] case final String next)
            BrandButton('More', secondary: true, onPressed: _busy ? null : () => setState(() => _cursor = next)),
        ]),
      ),
    );
  }
}
