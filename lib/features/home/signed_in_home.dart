import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/brand.dart';
import '../auth/session.dart';
import '../social/gist_composer.dart';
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

  Future<void> _compose() async {
    final provider = homeDataProvider(('feed', null));
    final limits = ref.read(provider).value?['limits'] as Json? ?? const {};
    final posted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => GistComposer(limits),
    );
    if (posted == true && mounted) {
      _select(0);
      ref.invalidate(provider);
      socialMessage(context, 'Gist published.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: IndexedStack(
      index: _tab,
      children: [
        SocialFeed(onCreate: _compose),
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
          height: 62,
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
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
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

class _DatingLanding extends ConsumerWidget {
  const _DatingLanding();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final allowed = !session.isLoading && !session.hasError &&
        session.value?.capabilities['dating_participation'] == true;
    final provider = socialData('me/dating/status');
    return Scaffold(
      appBar: AppBar(title: const Text('Dating')),
      body: !allowed
          ? const BrandState('Dating eligibility', 'Dating is available to eligible adults.')
          : ref.watch(provider).when(
              loading: () => const BrandSkeleton(),
              error: (error, _) => BrandState(
                'Dating unavailable', socialError(error),
                action: BrandButton('Retry', onPressed: () => ref.invalidate(provider)),
              ),
              data: (data) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  BrandCard(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.favorite_border_rounded, size: 40, color: Brand.actionInk),
                      Text('Gist first. Sparks follow.', style: Theme.of(context).textTheme.headlineSmall),
                      const Text('Connect before you match. Dating participation is your choice.'),
                      const SizedBox(height: 12),
                      BrandChip(data['participation'] == 'opted_in' ? 'Opted in' : data['participation'] == 'paused' ? 'Paused' : 'Not opted in'),
                      const SizedBox(height: 12),
                      Text(data['discovery_available'] == true
                          ? 'Your dating discovery is available on the server. The mobile browsing experience is not ready yet.'
                          : 'Dating discovery is not available yet. Your dating profile remains separate from your social profile.'),
                    ],
                  )),
                ],
              ),
            ),
    );
  }
}
