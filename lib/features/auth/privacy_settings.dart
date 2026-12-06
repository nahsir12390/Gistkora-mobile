import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/brand.dart';
import '../home/signed_in_home.dart' show DatingSettings;
import '../notifications/notification_inbox.dart';
import '../social/profiles.dart' show NetworkLists;
import '../social/social_api.dart';
import '../social/social_feed.dart' show homeDataProvider;
import 'session.dart';

class PrivacySettings extends ConsumerStatefulWidget {
  const PrivacySettings({super.key});

  @override
  ConsumerState<PrivacySettings> createState() => _PrivacySettingsState();
}

class _PrivacySettingsState extends ConsumerState<PrivacySettings> {
  bool _saving = false;
  String? _error;

  Future<void> _save(AccountSession owner, Json changes) async {
    if (_saving || !identical(owner, ref.read(sessionProvider).value)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData('me/profile', method: 'PATCH', body: changes);
      if (!mounted || !identical(owner, ref.read(sessionProvider).value)) {
        return;
      }
      ref.invalidate(socialData('me/profile'));
      ref.invalidate(homeDataProvider);
      ref.read(datingRevision.notifier).changed();
    } catch (error) {
      if (mounted && identical(owner, ref.read(sessionProvider).value)) {
        ref.invalidate(socialData('me/profile'));
        setState(() => _error = socialError(error));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final account = session.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy and safety')),
      backgroundColor: Brand.cream,
      body: SafeArea(
        child: session.isLoading
            ? const Center(child: CircularProgressIndicator())
            : account == null || account.restricted
            ? const Center(child: Text('Privacy settings are unavailable.'))
            : _settings(account),
      ),
    );
  }

  Widget _settings(AccountSession account) {
    final profile = ref.watch(socialData('me/profile'));
    final capabilities = account.capabilities;
    final locked = _saving || profile.isLoading;
    void open(Widget page) =>
        Navigator.of(context)
            .push<void>(MaterialPageRoute(builder: (_) => page));
    Widget destination(
      IconData icon,
      String title,
      String subtitle,
      Widget page,
    ) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => open(page),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (locked) const LinearProgressIndicator(),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(error, style: const TextStyle(color: Brand.actionInk)),
          ),
        profile.when(
          loading: () => const BrandSkeleton(),
          error: (_, _) => BrandButton(
            'Retry loading privacy settings',
            secondary: true,
            onPressed: () => ref.invalidate(socialData('me/profile')),
          ),
          data: (data) {
            final isPublic = data['visibility'] == 'public';
            return BrandCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Public profile'),
                    subtitle: const Text(
                      'Let eligible people see your social profile.',
                    ),
                    value: isPublic,
                    onChanged: locked
                        ? null
                        : (value) => _save(account, {
                            'visibility': value ? 'public' : 'private',
                            if (!value) 'is_discoverable': false,
                          }),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Show me in Discover'),
                    subtitle: Text(
                      isPublic
                          ? 'Let people find your public profile in Discover.'
                          : 'Requires a public profile.',
                    ),
                    value: isPublic && data['is_discoverable'] == true,
                    onChanged: locked || !isPublic
                        ? null
                        : (value) => _save(account, {'is_discoverable': value}),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Show interests on my profile'),
                    subtitle: const Text(
                      'Share interests with people who can view your profile.',
                    ),
                    value: data['show_interests'] == true,
                    onChanged: locked
                        ? null
                        : (value) => _save(account, {'show_interests': value}),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Allow new connection requests'),
                    subtitle: const Text(
                      'Control whether eligible people can send you a new request.',
                    ),
                    value: data['allow_connection_requests'] == true,
                    onChanged: locked
                        ? null
                        : (value) => _save(account, {
                            'allow_connection_requests': value,
                          }),
                  ),
                ],
              ),
            );
          },
        ),
        if (capabilities['dating_participation'] == true ||
            capabilities['in_app_notifications'] == true ||
            capabilities['adult_social'] == true) ...[
          const SizedBox(height: 16),
          BrandCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                if (capabilities['dating_participation'] == true)
                  destination(
                    Icons.favorite_border,
                    'Dating settings',
                    'Manage dating participation and visibility',
                    const DatingSettings(),
                  ),
                if (capabilities['in_app_notifications'] == true)
                  destination(
                    Icons.notifications_none,
                    'Notification settings',
                    'Manage activity and phone alerts',
                    NotificationInbox(account),
                  ),
                if (capabilities['adult_social'] == true)
                  destination(
                    Icons.block_outlined,
                    'Blocked accounts',
                    'Review and manage people you blocked',
                    const NetworkLists(initialTab: 4),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
