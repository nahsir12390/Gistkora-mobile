import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network.dart';
import '../../design/brand.dart';
import '../home/signed_in_home.dart' show DatingMatchManagement;
import '../notifications/notification_inbox.dart' show NotificationInbox;
import '../social/profiles.dart' show NetworkLists, ProfileEditSettings;
import 'session.dart';

class AccountStage extends ConsumerStatefulWidget {
  const AccountStage(this.path, {super.key, this.header});
  final String path;
  final Widget? header;

  @override
  ConsumerState<AccountStage> createState() => _AccountStageState();
}

class _AccountStageState extends ConsumerState<AccountStage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _username = TextEditingController();
  bool _initialized = false;
  bool? _adult;
  bool _accept = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _submit(Future<void> Function(AuthRepository) action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(ref.read(authRepositoryProvider));
      if (mounted) ref.invalidate(sessionProvider);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      if ([401, 403].contains(error.status) ||
          error.code == 'age_policy_changed') {
        ref.invalidate(sessionProvider);
      } else {
        setState(
          () => _error = switch (error.status) {
            422 =>
              'Check your profile details. That username may already be taken.',
            409 => 'Your declaration needs independent review. Check your account status.',
            _ => error.message,
          },
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save your changes. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final google = ref.read(googleIdentityProvider);
    var revocationConfirmed = true;
    try {
      try {
        await ref.read(authRepositoryProvider).logout();
      } on ApiFailure {
        revocationConfirmed = false;
      }
      try {
        await google.signOut();
      } catch (_) {
        // Local Sanctum logout is independent of Google availability.
      }
      if (!mounted) return;
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
      ref.invalidate(sessionProvider);
      router.go('/sign-in');
      if (!revocationConfirmed) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Signed out on this device. Server revocation could not be confirmed.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not clear this device’s session. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showNotices() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final messages = await ref.read(authRepositoryProvider).safetyNotices();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Account notices'),
          content: SingleChildScrollView(
            child: Text(
              messages.isEmpty ? 'No account notices.' : messages.join('\n\n'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } on ApiFailure catch (error) {
      if (mounted) {
        if (error.status == 401) {
          ref.invalidate(sessionProvider);
        } else {
          setState(() => _error = error.message);
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _settings() {
    final account = ref.watch(sessionProvider).value;
    final capabilities = account?.capabilities;
    void open(Widget page) =>
        Navigator.of(context)
            .push<void>(MaterialPageRoute(builder: (_) => page));
    return Scaffold(
      backgroundColor: Brand.cream,
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Account', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            BrandCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.manage_accounts_outlined),
                    title: const Text('Profile and discoverability'),
                    subtitle: const Text(
                      'Edit your profile and who can find you',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => open(const ProfileEditSettings()),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.shield_outlined),
                    title: const Text('Account status'),
                    subtitle: const Text(
                      'Review your eligibility and account access',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const AccountStage('/home'),
                            ),
                          ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.notifications_none),
                    title: const Text('Account notices'),
                    subtitle: const Text('Safety and account updates'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : _showNotices,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (capabilities?['in_app_notifications'] == true) ...[
              Text(
                'Notifications',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              BrandCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Notification settings'),
                  subtitle: const Text(
                    'Manage alerts and notification preferences',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => open(NotificationInbox(account!)),
                ),
              ),
              const SizedBox(height: 24),
            ],
            if (capabilities?['adult_social'] == true) ...[
              Text(
                'Privacy and safety',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              BrandCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.block_outlined),
                  title: const Text('Blocked accounts'),
                  subtitle: const Text('Review and manage people you blocked'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => open(const NetworkLists(initialTab: 4)),
                ),
              ),
              const SizedBox(height: 24),
            ],
            Text('Session', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            BrandCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.logout, color: Brand.actionInk),
                title: const Text(
                  'Sign out',
                  style: TextStyle(color: Brand.actionInk),
                ),
                subtitle: const Text('Sign out of this device'),
                onTap: _busy
                    ? null
                    : () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('Sign out?'),
                            content: const Text(
                              'You can sign in again with your Google account.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('Sign out'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true && mounted) await _logout();
                      },
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Brand.actionInk),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(sessionProvider).value;
    if (widget.path == '/settings') return _settings();
    if (!_initialized && widget.path == '/setup' && account != null) {
      _initialized = true;
      _name.text = account.displayName;
      _username.text = account.username;
    }
    final (title, detail, icon) = switch (widget.path) {
      '/declare-age' => (
        'Confirm your age',
        'GistKora is an adults-only platform.',
        Icons.shield_outlined,
      ),
      '/setup' => (
        'Set up your profile',
        'Choose how people will see you. You can add more later.',
        Icons.person_outline,
      ),
      '/eligibility-review' => (
        'Eligibility review',
        'Check your account status to see when you can continue.',
        Icons.hourglass_top,
      ),
      '/account-status' => (
        'Account access restricted',
        account?.eligibility == 'rejected'
            ? 'Your age eligibility was rejected.'
            : 'Your account is limited to safety services.',
        Icons.lock_outline,
      ),
      '/session-error' => (
        'Couldn’t restore your session',
        'Check your connection and try again.',
        Icons.cloud_off_outlined,
      ),
      _ => (
        'My profile',
        account?.eligibility == 'verified' ? 'Your account setup is complete.' : 'Your basic profile is complete and your age declaration is on file.',
        Icons.home_outlined,
      ),
    };
    return Scaffold(
      appBar: AppBar(title: const Text('GistKora')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(20),
              children: [
                BrandState(title, detail, icon: icon),
                if (widget.header != null) widget.header!,
                const SizedBox(height: 12),
                if (widget.path == '/declare-age' && account != null) ...[
                  BrandCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Are you at least ${account.minimumAge}?',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final choice in [true, false])
                              ChoiceChip(
                                label: Text(choice ? 'Yes' : 'No'),
                                selected: _adult == choice,
                                onSelected: _busy
                                    ? null
                                    : (selected) => setState(
                                        () => _adult = selected ? choice : null,
                                      ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        CheckboxListTile(
                          value: _accept,
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                          onChanged: _busy
                              ? null
                              : (value) =>
                                    setState(() => _accept = value ?? false),
                          title: const Text(
                            'I confirm my answer and accept the age declaration policy.',
                          ),
                          subtitle: Text(
                            'Policy ${account.policyVersion ?? 'unavailable'}. A declaration does not verify your age.',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  BrandButton(
                    'Submit declaration',
                    onPressed:
                        !_busy &&
                            _accept &&
                            _adult != null &&
                            account.policyVersion != null
                        ? () => _submit(
                            (repo) => repo.declareAge(
                              _adult!,
                              account.policyVersion!,
                            ),
                          )
                        : null,
                  ),
                ],
                if (widget.path == '/setup') ...[
                  Form(
                    key: _form,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _name,
                          enabled: !_busy,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Display name',
                          ),
                          validator: (value) =>
                              value == null ||
                                  value.trim().isEmpty ||
                                  value.trim().runes.length > 80
                              ? 'Enter a display name up to 80 characters.'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _username,
                          enabled: !_busy,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                            helperText: '3–24 lowercase letters, numbers or underscores',
                          ),
                          validator: (value) =>
                              RegExp(r'^[a-z0-9_]{3,24}$')
                                  .hasMatch(value?.trim() ?? '')
                              ? null
                              : 'Enter a valid username.',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  BrandButton(
                    'Save profile',
                    onPressed: _busy
                        ? null
                        : () {
                            if (_form.currentState!.validate()) {
                              _submit(
                                (repo) => repo.saveProfile(
                                  _name.text.trim(),
                                  _username.text.trim(),
                                ),
                              );
                            }
                          },
                  ),
                ],
                if ([
                  '/session-error',
                  '/eligibility-review',
                  '/home',
                  '/account-status',
                ].contains(widget.path))
                  BrandButton(
                    widget.path == '/session-error'
                        ? 'Try again'
                        : 'Check status',
                    onPressed: _busy
                        ? null
                        : () => ref.invalidate(sessionProvider),
                  ),
                if (widget.path == '/account-status' || widget.path == '/home')
                  TextButton(
                    onPressed: _busy ? null : _showNotices,
                    child: const Text('Account notices'),
                  ),
                if (widget.path == '/account-status' ||
                    widget.path == '/eligibility-review' ||
                    widget.path == '/declare-age')
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const DatingMatchManagement(),
                            ),
                          ),
                    child: const Text('Manage existing matches'),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Brand.actionInk),
                      ),
                    ),
                  ),
                if (_busy) const Center(child: CircularProgressIndicator()),
                const SizedBox(height: 8),
                BrandButton(
                  'Sign out',
                  secondary: true,
                  onPressed: _busy ? null : _logout,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
