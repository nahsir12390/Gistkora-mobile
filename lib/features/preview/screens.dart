import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../design/brand.dart';

const _tabs = ['Home', 'Discover', 'Create', 'Chats', 'Profile'];
const _icons = [
  Icons.home_rounded,
  Icons.explore_outlined,
  Icons.add,
  Icons.chat_bubble_outline_rounded,
  Icons.person_outline_rounded,
];

enum PreviewPerson {
  amina(
    'Amina Yusuf',
    'AY',
    'Creative student · Lagos',
    'Small joys, big ideas, and a good playlist.',
    ['Music', 'Design', 'Coffee'],
    Color(0xff714168),
    Color(0xfff6d3da),
  ),
  tobi(
    'Tobi A.',
    'TA',
    'Student · Ibadan',
    'I value consistency, good conversations, and showing up for people.',
    ['Tech', 'Music', 'Travel'],
    Color(0xff42466f),
    Color(0xffdcddf6),
  ),
  aisha(
    'Aisha Bello',
    'AB',
    'Student · Abuja',
    'I enjoy deep conversations, kind people, good food and meaningful connections.',
    ['Music', 'Books', 'Coffee', 'Tech', 'Food', 'Travel'],
    Color(0xff743b56),
    Color(0xfff5c6b4),
  ),
  chisom(
    'Chisom E.',
    'CE',
    'Student · Enugu',
    'A book and a long walk make an excellent weekend.',
    ['Books', 'Cooking', 'Nature'],
    Color(0xff365d51),
    Color(0xffcee6db),
  );

  const PreviewPerson(
    this.label,
    this.initials,
    this.subtitle,
    this.bio,
    this.interests,
    this.ink,
    this.tint,
  );
  final String label, initials, subtitle, bio;
  final List<String> interests;
  final Color ink, tint;
  bool get hasAcceptedConnection => this == PreviewPerson.aisha;
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.person, {this.size = 40});
  final PreviewPerson person;
  final double size;
  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: size / 2,
    backgroundColor: person.tint,
    foregroundColor: person.ink,
    child: Text(
      person.initials,
      style: TextStyle(fontSize: size * .32, fontWeight: FontWeight.w900),
    ),
  );
}

class _IdentityArt extends StatelessWidget {
  const _IdentityArt(this.person, {this.height = 130});
  final PreviewPerson person;
  final double height;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _IdentityPainter(person.ink, person.tint)),
          Center(child: _Avatar(person, size: height * .52)),
        ],
      ),
    ),
  );
}

class _IdentityPainter extends CustomPainter {
  const _IdentityPainter(this.ink, this.tint);
  final Color ink, tint;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(ink, BlendMode.src);
    final fill = Paint()..color = tint.withValues(alpha: .30);
    canvas.drawCircle(
      Offset(size.width * .16, size.height * .05),
      size.height * .72,
      fill,
    );
    canvas.drawCircle(
      Offset(size.width * .9, size.height * 1.12),
      size.height * .85,
      fill,
    );
    final line = Paint()
      ..color = tint.withValues(alpha: .48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(
        Offset(size.width * .77, size.height * .22),
        22.0 + i * 13,
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_IdentityPainter oldDelegate) =>
      oldDelegate.ink != ink || oldDelegate.tint != tint;
}

class PreviewShell extends StatelessWidget {
  const PreviewShell({super.key, required this.navigation});
  final StatefulNavigationShell navigation;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          const PreviewBanner(),
          Expanded(child: navigation),
        ],
      ),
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
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                  child: i == 2
                      ? Center(
                          child: IconButton.filled(
                            tooltip: 'Create a gist',
                            onPressed: () => _sheet(
                              context,
                              'Share a gist',
                              const TextField(
                                maxLines: 3,
                                maxLength: 500,
                                decoration: InputDecoration(
                                  hintText: 'What’s on your mind?',
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.add),
                          ),
                        )
                      : _TabButton(index: i, navigation: navigation),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.index, required this.navigation});
  final int index;
  final StatefulNavigationShell navigation;
  @override
  Widget build(BuildContext context) {
    final branch = index < 2 ? index : index - 1;
    final selected = branch == navigation.currentIndex;
    final color = selected ? Brand.actionInk : Brand.muted;
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: () => navigation.goBranch(branch),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(_icons[index], color: color, size: 22),
            const SizedBox(height: 4),
            Text(
              _tabs[index],
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PreviewBanner extends StatelessWidget {
  const PreviewBanner({super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: Brand.blush,
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: const Text(
      'DESIGN PREVIEW · SAMPLE DATA',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 9,
        letterSpacing: 1.25,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

Future<void> _sheet(BuildContext context, String title, Widget content) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            content,
          ],
        ),
      ),
    );

class PreviewPage extends StatelessWidget {
  const PreviewPage(
    this.title, {
    super.key,
    required this.children,
    this.back = false,
    this.actions = const [],
  });
  final String title;
  final List<Widget> children, actions;
  final bool back;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (title.isNotEmpty)
        AppBar(
          automaticallyImplyLeading: false,
          primary: false,
          leading: back
              ? BackButton(
                  onPressed: () => _backTo(context, '/preview/discover'),
                )
              : null,
          title: Text(title),
          actions: actions,
        ),
      Expanded(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView.separated(
              key: PageStorageKey(title.isEmpty ? 'home-feed' : title),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              itemCount: children.length,
              itemBuilder: (_, index) => children[index],
              separatorBuilder: (_, _) => const SizedBox(height: 12),
            ),
          ),
        ),
      ),
    ],
  );
}

void _backTo(BuildContext context, String fallback) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallback);
  }
}

void _openProfile(BuildContext context, PreviewPerson person) =>
    context.push('/preview/person/${person.name}');

void _previewFeedback(BuildContext context, String value) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));

class _Post extends StatefulWidget {
  const _Post(this.person, this.time, this.copy, this.likes, this.replies);
  final PreviewPerson person;
  final String time, copy;
  final int likes, replies;
  @override
  State<_Post> createState() => _PostState();
}

class _PostState extends State<_Post> {
  bool liked = false;
  bool saved = false;
  @override
  Widget build(BuildContext context) => BrandCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PersonLine(
          widget.person,
          detail: widget.time,
          onTap: () => _openProfile(context, widget.person),
        ),
        const SizedBox(height: 9),
        Text(widget.copy),
        Row(
          children: [
            _Action(
              icon: liked
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              label: '${widget.likes + (liked ? 1 : 0)}',
              tooltip: 'Like',
              onTap: () => setState(() => liked = !liked),
            ),
            _Action(
              icon: Icons.chat_bubble_outline_rounded,
              label: '${widget.replies}',
              tooltip: 'Replies',
              onTap: () => _previewFeedback(context, 'Sample conversation'),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Save gist',
              onPressed: () => setState(() => saved = !saved),
              icon: Icon(
                saved ? Icons.bookmark : Icons.bookmark_outline,
                size: 20,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String label, tooltip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 17),
    label: Text(label),
    style: TextButton.styleFrom(
      foregroundColor: Brand.actionInk,
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    key: ValueKey(tooltip),
  );
}

class _PersonLine extends StatelessWidget {
  const _PersonLine(
    this.person, {
    required this.detail,
    this.onTap,
    this.trailing,
  });
  final PreviewPerson person;
  final String detail;
  final VoidCallback? onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          _Avatar(person),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(detail, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}

class HomePreview extends StatelessWidget {
  const HomePreview({super.key});
  @override
  Widget build(BuildContext context) => PreviewPage(
    '',
    children: [
      Row(
        children: [
          Image.asset(Brand.logo, width: 122, semanticLabel: 'GistKora'),
          const Spacer(),
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => _sheet(
              context,
              'Notifications',
              const Text('You’re all caught up.'),
            ),
            icon: const Badge(
              smallSize: 7,
              backgroundColor: Brand.actionInk,
              child: Icon(Icons.notifications_none_rounded),
            ),
          ),
        ],
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Hi, Amina 👋',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  'What’s the gist today?',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 5),
                const Text(
                  'Share a thought, ask a question or jump into a conversation.',
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(left: 8),
            child: Icon(
              Icons.favorite_outline,
              size: 35,
              color: Brand.actionInk,
            ),
          ),
        ],
      ),
      OutlinedButton.icon(
        onPressed: () => _sheet(
          context,
          'Share a gist',
          const TextField(
            maxLines: 3,
            maxLength: 500,
            decoration: InputDecoration(hintText: 'What’s on your mind?'),
          ),
        ),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Share a gist…'),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          minimumSize: const Size(48, 48),
          backgroundColor: Colors.white,
          foregroundColor: Brand.plum,
          side: const BorderSide(color: Brand.border),
        ),
      ),
      const _FeaturedGist(),
      const _Post(
        PreviewPerson.tobi,
        '2h ago',
        'Being consistent with their words and actions. That’s rare. ❤️',
        56,
        12,
      ),
      const _Post(
        PreviewPerson.chisom,
        '4h ago',
        'What’s one small thing that made your week better?',
        28,
        7,
      ),
      const _Post(
        PreviewPerson.aisha,
        'Yesterday',
        'I’m looking for a new book for the weekend. What would you recommend?',
        34,
        16,
      ),
    ],
  );
}

class _FeaturedGist extends StatelessWidget {
  const _FeaturedGist();
  @override
  Widget build(BuildContext context) => BrandCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(Brand.radius),
          ),
          child: Stack(
            children: [
              const Positioned.fill(
                child: CustomPaint(
                  painter: _IdentityPainter(Brand.plum, Brand.coral),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const BrandChip(
                      'Today’s Gist',
                      icon: Icons.chat_bubble_outline_rounded,
                      color: Brand.blush,
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 265),
                      child: Text(
                        'What’s a small green flag you always notice?',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Icon(
                      Icons.favorite_outline,
                      size: 24,
                      color: Brand.coral,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              const Icon(
                Icons.favorite_rounded,
                color: Brand.actionInk,
                size: 16,
              ),
              const SizedBox(width: 4),
              const Text('382'),
              const SizedBox(width: 10),
              const Icon(Icons.chat_bubble_outline, size: 16),
              const SizedBox(width: 4),
              const Text('97'),
              const Spacer(),
              Flexible(
                flex: 6,
                child: TextButton(
                  onPressed: () => context.push('/preview/trail'),
                  child: const Text(
                    'View conversation',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class TrailPreview extends StatelessWidget {
  const TrailPreview({super.key});
  @override
  Widget build(BuildContext context) => PreviewPage(
    'Gist Trail',
    back: true,
    children: [
      const Text(
        'Follow the conversation and meet the person behind the gist.',
      ),
      const Column(
        children: [
          _TrailStep(
            Icons.chat_bubble_outline_rounded,
            'The Gist · Public',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('What’s a small green flag you always notice?'),
                SizedBox(height: 8),
                Text(
                  '382 likes · 97 replies',
                  style: TextStyle(color: Brand.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          _TrailStep(
            Icons.forum_outlined,
            'The Conversation',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PersonLine(PreviewPerson.tobi, detail: '2h ago · 56 likes'),
                Text(
                  'I really value consistency. When someone does what they say, it just hits different.',
                ),
              ],
            ),
          ),
          _TrailStep(
            Icons.person_outline_rounded,
            'Meet Tobi A.',
            last: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PersonLine(PreviewPerson.tobi, detail: 'Student · Ibadan'),
                _Interests(PreviewPerson.tobi),
              ],
            ),
          ),
        ],
      ),
      BrandButton(
        'View Tobi’s profile',
        icon: Icons.arrow_forward_rounded,
        onPressed: () => _openProfile(context, PreviewPerson.tobi),
      ),
    ],
  );
}

class _TrailStep extends StatelessWidget {
  const _TrailStep(
    this.icon,
    this.title, {
    required this.child,
    this.last = false,
  });
  final IconData icon;
  final String title;
  final Widget child;
  final bool last;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      if (!last)
        const Positioned(
          left: 16,
          top: 24,
          bottom: 0,
          child: SizedBox(width: 2, child: ColoredBox(color: Brand.blush)),
        ),
      Padding(
        padding: EdgeInsets.only(left: 45, bottom: last ? 0 : 12),
        child: BrandCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              child,
            ],
          ),
        ),
      ),
      Positioned(
        left: 0,
        top: 10,
        child: CircleAvatar(
          radius: 17,
          backgroundColor: last ? Brand.lavender : Brand.purple,
          foregroundColor: last ? Brand.purple : Colors.white,
          child: Icon(icon, size: 18),
        ),
      ),
    ],
  );
}

class _Interests extends StatelessWidget {
  const _Interests(this.person);
  final PreviewPerson person;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [for (final interest in person.interests) BrandChip(interest)],
  );
}

class DiscoverPreview extends StatelessWidget {
  const DiscoverPreview({super.key});
  @override
  Widget build(BuildContext context) => PreviewPage(
    'Discover',
    children: [
      Text(
        'Find people you click with',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const Text(
        'Meet people through shared interests, or explore dating and communities.',
      ),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          FilledButton.tonalIcon(
            onPressed: () => context.push('/preview/dating'),
            icon: const Icon(Icons.favorite_outline),
            label: const Text('Dating'),
          ),
          OutlinedButton.icon(
            onPressed: () => context.push('/preview/communities'),
            icon: const Icon(Icons.groups_outlined),
            label: const Text('Communities'),
          ),
        ],
      ),
      for (final person in [
        PreviewPerson.aisha,
        PreviewPerson.tobi,
        PreviewPerson.chisom,
      ])
        _DiscoveryCard(person),
    ],
  );
}

class _DiscoveryCard extends StatelessWidget {
  const _DiscoveryCard(this.person, {this.dating = false});
  final PreviewPerson person;
  final bool dating;
  @override
  Widget build(BuildContext context) => BrandCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _IdentityArt(person, height: dating ? 166 : 115),
        _PersonLine(
          person,
          detail: dating
              ? (person == PreviewPerson.tobi
                    ? 'Looking for a long-term relationship'
                    : 'Open to a meaningful relationship')
              : person.subtitle,
          onTap: dating ? null : () => _openProfile(context, person),
        ),
        const SizedBox(height: 6),
        _Interests(person),
        const SizedBox(height: 10),
        if (dating)
          Row(
            children: [
              Expanded(
                child: BrandButton(
                  'Pass',
                  secondary: true,
                  onPressed: () => _previewFeedback(context, 'Sample passed'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: BrandButton(
                  'Like',
                  icon: Icons.favorite_outline,
                  onPressed: () => _previewFeedback(context, 'Sample liked'),
                ),
              ),
            ],
          )
        else
          _ConnectionAction(person),
      ],
    ),
  );
}

class DatingPreview extends StatefulWidget {
  const DatingPreview({super.key});
  @override
  State<DatingPreview> createState() => _DatingPreviewState();
}

class _DatingPreviewState extends State<DatingPreview> {
  int selection = 0;
  @override
  Widget build(BuildContext context) => PreviewPage(
    'Dating discovery',
    back: true,
    children: [
      const Text('Dating matches are separate from social connections.'),
      _SectionPicker(
        labels: const ['Browse', 'Opt in', 'Restricted'],
        selected: selection,
        onSelect: (index) => setState(() => selection = index),
      ),
      if (selection == 0)
        for (final person in [PreviewPerson.tobi, PreviewPerson.chisom])
          _DiscoveryCard(person, dating: true),
      if (selection == 1)
        BrandState(
          'Choose to be discoverable',
          'Dating is optional. Eligible adults can opt in and control their dating visibility.',
          icon: Icons.favorite_outline,
          action: BrandButton(
            'Preview opt-in',
            onPressed: () =>
                _previewFeedback(context, 'Sample preference only'),
          ),
        ),
      if (selection == 2)
        const BrandState(
          'Dating access restricted',
          'Verified adult eligibility is required before you can opt in or view dating profiles.',
          icon: Icons.lock_outline,
        ),
    ],
  );
}

class _SectionPicker extends StatelessWidget {
  const _SectionPicker({
    required this.labels,
    required this.selected,
    required this.onSelect,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      for (var i = 0; i < labels.length; i++)
        ChoiceChip(
          label: Text(labels[i]),
          selected: selected == i,
          onSelected: (_) => onSelect(i),
          selectedColor: Brand.blush,
          materialTapTargetSize: MaterialTapTargetSize.padded,
        ),
    ],
  );
}

class CommunitiesPreview extends StatefulWidget {
  const CommunitiesPreview({super.key});
  @override
  State<CommunitiesPreview> createState() => _CommunitiesPreviewState();
}

class _CommunitiesPreviewState extends State<CommunitiesPreview> {
  int tab = 0;
  @override
  Widget build(BuildContext context) => PreviewPage(
    'Communities',
    back: true,
    children: [
      const Text('Find your people and join the conversation.'),
      _SectionPicker(
        labels: const ['Posts', 'Live Room'],
        selected: tab,
        onSelect: (index) => setState(() => tab = index),
      ),
      if (tab == 0) ...[
        BrandCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: ColoredBox(
                  color: Brand.cream,
                  child: Image.asset(
                    Brand.skyline,
                    width: double.infinity,
                    height: 102,
                    fit: BoxFit.contain,
                    cacheWidth: 850,
                    semanticLabel: 'GistKora city skyline',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Campus Gist',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              const Text(
                'Life on campus, study, relationships and everything in between.',
              ),
              const SizedBox(height: 9),
              const Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  BrandChip('12.4k members', icon: Icons.groups_outlined),
                  BrandChip(
                    'Joined',
                    icon: Icons.check_rounded,
                    color: Brand.blush,
                  ),
                ],
              ),
            ],
          ),
        ),
        const _Post(
          PreviewPerson.chisom,
          '4h ago · Campus Gist',
          'Do you think friendship can grow into something more? Let’s gist!',
          128,
          54,
        ),
      ] else
        const BrandState(
          'Live Room is unavailable',
          'Live discussions happen separately from community posts.',
          icon: Icons.podcasts_rounded,
        ),
    ],
  );
}

class ProfilePreview extends StatelessWidget {
  const ProfilePreview({super.key, this.person = PreviewPerson.amina});
  final PreviewPerson person;
  bool get own => person == PreviewPerson.amina;
  @override
  Widget build(BuildContext context) => PreviewPage(
    own ? 'My profile' : 'Profile',
    back: !own,
    actions: [
      IconButton(
        tooltip: own ? 'Settings' : 'Safety options',
        icon: Icon(own ? Icons.settings_outlined : Icons.more_horiz),
        onPressed: () => _sheet(
          context,
          own ? 'Settings' : 'Safety options',
          own
              ? const Text('Settings preview')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      leading: const Icon(Icons.flag_outlined),
                      title: const Text('Report profile'),
                      onTap: () {
                        Navigator.pop(context);
                        _previewFeedback(context, 'Sample report action');
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.block),
                      title: const Text('Block profile'),
                      onTap: () {
                        Navigator.pop(context);
                        _previewFeedback(context, 'Sample block action');
                      },
                    ),
                  ],
                ),
        ),
      ),
    ],
    children: [
      _IdentityArt(person, height: 165),
      Center(
        child: Column(
          children: [
            Text(
              person.label,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(person.subtitle, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      BrandCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.format_quote, color: Brand.actionInk),
            const SizedBox(width: 9),
            Expanded(child: Text(person.bio)),
          ],
        ),
      ),
      Text('Interests', style: Theme.of(context).textTheme.titleMedium),
      _Interests(person),
      if (own)
        BrandButton(
          'Edit profile',
          icon: Icons.edit_outlined,
          onPressed: () => _sheet(
            context,
            'Edit profile',
            const Text('Profile editing preview'),
          ),
        )
      else ...[
        _ConnectionAction(person),
        if (!person.hasAcceptedConnection)
          const BrandCard(
            child: Row(
              children: [
                Icon(Icons.lock_outline_rounded, color: Brand.purple, size: 20),
                SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Private chat unlocks when a connection is accepted.',
                  ),
                ),
              ],
            ),
          ),
      ],
    ],
  );
}

class _ConnectionAction extends StatelessWidget {
  const _ConnectionAction(this.person);
  final PreviewPerson person;
  @override
  Widget build(BuildContext context) => person.hasAcceptedConnection
      ? BrandButton(
          'Message',
          icon: Icons.chat_bubble_outline_rounded,
          onPressed: () => context.push('/preview/conversation'),
        )
      : BrandButton(
          'Send connection request',
          icon: Icons.person_add_alt_1_outlined,
          onPressed: () =>
              _previewFeedback(context, 'Sample connection request'),
        );
}

class ChatsPreview extends StatelessWidget {
  const ChatsPreview({super.key});
  @override
  Widget build(BuildContext context) => PreviewPage(
    'Chats',
    children: [
      Text('Messages', style: Theme.of(context).textTheme.headlineSmall),
      BrandCard(
        child: _PersonLine(
          PreviewPerson.aisha,
          detail: 'Hello! I loved your take on the gist.',
          onTap: () => context.push('/preview/conversation'),
          trailing: Column(
            children: [
              const Text(
                '10:36',
                style: TextStyle(fontSize: 11, color: Brand.muted),
              ),
              const SizedBox(height: 4),
              Semantics(
                label: '1 unread',
                child: const CircleAvatar(
                  radius: 9,
                  backgroundColor: Brand.purple,
                  foregroundColor: Colors.white,
                  child: Text('1', style: TextStyle(fontSize: 10)),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class ConversationPreview extends StatefulWidget {
  const ConversationPreview({super.key});
  @override
  State<ConversationPreview> createState() => _ConversationPreviewState();
}

class _ConversationPreviewState extends State<ConversationPreview> {
  final _draft = TextEditingController();
  final _scroll = ScrollController();
  final _local = <String>[];
  bool _playing = false;

  @override
  void dispose() {
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final text = _draft.text.trim();
    if (text.isEmpty) return;
    setState(() => _local.add(text));
    _draft.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: true,
    appBar: AppBar(
      leading: BackButton(onPressed: () => _backTo(context, '/preview/chats')),
      title: _PersonLine(PreviewPerson.aisha, detail: 'Connected ✓'),
      centerTitle: false,
    ),
    body: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            children: [
              const PreviewBanner(),
              Expanded(
                child: ListView(
                  controller: _scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(14),
                  children: [
                    const Center(child: BrandChip('Today')),
                    const _Bubble(
                      'Hey! 👋 I loved your take on consistency in the gist. It really stood out.',
                      '10:24',
                    ),
                    const _Bubble(
                      'Aww, thanks! You added a really good point too.',
                      '10:31',
                      outgoing: true,
                    ),
                    _Bubble(
                      null,
                      '10:33',
                      voice: _Waveform(
                        playing: _playing,
                        onPlay: () => setState(() => _playing = !_playing),
                      ),
                    ),
                    const _Bubble(
                      'This is so true! Consistency really is key. 💛',
                      '10:36',
                      outgoing: true,
                    ),
                    for (final text in _local)
                      _Bubble(text, 'Just now', outgoing: true),
                  ],
                ),
              ),
              Material(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 5,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Attachments',
                        onPressed: () => _sheet(
                          context,
                          'Attachments',
                          const Text('Attachment controls are a preview.'),
                        ),
                        icon: const Icon(Icons.attach_file_rounded),
                      ),
                      Expanded(
                        child: TextField(
                          key: const Key('message-composer'),
                          controller: _draft,
                          minLines: 1,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            hintText: 'Type a message…',
                            isDense: true,
                          ),
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _draft,
                        builder: (_, value, _) {
                          final hasText = value.text.trim().isNotEmpty;
                          return IconButton.filled(
                            tooltip: hasText ? 'Send message' : 'Voice note',
                            onPressed: hasText
                                ? _send
                                : () => _sheet(
                                    context,
                                    'Voice note',
                                    const Text(
                                      'Recording is unavailable in the design preview.',
                                    ),
                                  ),
                            icon: Icon(
                              hasText
                                  ? Icons.send_rounded
                                  : Icons.mic_none_rounded,
                              size: 20,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.copy, this.time, {this.outgoing = false, this.voice});
  final String? copy;
  final String time;
  final bool outgoing;
  final Widget? voice;
  @override
  Widget build(BuildContext context) => Align(
    alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: .84,
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: Align(
        alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: outgoing ? Brand.blush : Brand.lavender,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(outgoing ? 16 : 4),
              bottomRight: Radius.circular(outgoing ? 4 : 16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (copy != null) Text(copy!),
              ?voice,
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    time,
                    style: const TextStyle(fontSize: 11, color: Brand.muted),
                  ),
                  if (outgoing) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.done_all_rounded,
                      size: 14,
                      color: Brand.purple,
                      semanticLabel: 'Delivered in preview',
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Waveform extends StatelessWidget {
  const _Waveform({required this.playing, required this.onPlay});
  final bool playing;
  final VoidCallback onPlay;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 208,
    child: Row(
      children: [
        IconButton(
          tooltip: playing
              ? 'Pause sample voice note'
              : 'Play sample voice note',
          onPressed: onPlay,
          color: Brand.purple,
          icon: Icon(
            playing ? Icons.pause_circle_filled : Icons.play_circle_filled,
          ),
        ),
        Expanded(
          child: CustomPaint(
            painter: _WavePainter(playing),
            size: const Size.fromHeight(24),
          ),
        ),
        const SizedBox(width: 8),
        const Text('0:28', style: TextStyle(fontSize: 12)),
      ],
    ),
  );
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.playing);
  final bool playing;
  static const bars = [
    5,
    10,
    7,
    14,
    22,
    12,
    8,
    17,
    24,
    11,
    6,
    20,
    14,
    8,
    11,
    4,
  ];
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeWidth = math.min(2, size.width / bars.length / 2)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < bars.length; i++) {
      paint.color = playing && i >= bars.length ~/ 2
          ? Brand.muted
          : Brand.purple;
      final x = (i + .5) * size.width / bars.length;
      final half = bars[i] * size.height / 48;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) =>
      oldDelegate.playing != playing;
}
