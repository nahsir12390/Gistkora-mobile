import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/brand.dart';
import '../social/social_api.dart';
import 'session.dart';

class PrivateGoalsPage extends ConsumerStatefulWidget {
  const PrivateGoalsPage({super.key});

  @override
  ConsumerState<PrivateGoalsPage> createState() => _PrivateGoalsPageState();
}

class _PrivateGoalsPageState extends ConsumerState<PrivateGoalsPage> {
  static const _options = {
    'friends': 'Make new friends',
    'romance': 'Find romance',
    'gists': 'Find people to gist with',
    'communities': 'Explore communities',
    'exploring': 'Just exploring',
  };

  final _selection = <String>{};
  bool _initialized = false;
  bool _busy = false;
  String? _error;
  AccountSession? _owner;

  @override
  void initState() {
    super.initState();
    _owner = ref.read(sessionProvider).asData?.value;
  }

  Future<void> _save({bool skip = false}) async {
    if (_busy ||
        _owner == null ||
        !identical(ref.read(sessionProvider).asData?.value, _owner)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData(
            'me/profile',
            method: 'PATCH',
            body: {
              'onboarding_goals': skip
                  ? <String>[]
                  : [
                      for (final goal in _options.keys)
                        if (_selection.contains(goal)) goal,
                    ],
            },
          );
      if (!mounted ||
          !identical(ref.read(sessionProvider).asData?.value, _owner)) {
        return;
      }
      ref.invalidate(socialData('me/profile'));
      Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = socialError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(sessionProvider).asData?.value;
    final available = current != null && identical(current, _owner);
    final provider = socialData('me/profile');
    return Scaffold(
      appBar: AppBar(title: const Text('Your goals')),
      body: !available
          ? const BrandState(
              'Goals unavailable',
              'Open Settings from your current account.',
            )
          : ref
                .watch(provider)
                .when(
                  loading: () => const BrandSkeleton(),
                  error: (error, _) => BrandState(
                    'Could not open your goals',
                    socialError(error),
                    action: BrandButton(
                      'Retry',
                      onPressed: () => ref.invalidate(provider),
                    ),
                  ),
                  data: (profile) {
                    if (!profile.containsKey('onboarding_goals')) {
                      return const BrandState(
                        'Goals unavailable',
                        'Goals are unavailable on this server.',
                      );
                    }
                    final saved = profile['onboarding_goals'];
                    if (!_initialized) {
                      _initialized = true;
                      _selection.addAll(
                        (saved as List? ?? []).whereType<String>().where(
                          _options.containsKey,
                        ),
                      );
                    }
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text(
                          'What brings you here?',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Choose as many as you like. Your choices are private. Dating Mode has its own opt-in.',
                        ),
                        const SizedBox(height: 12),
                        BrandCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (final option in _options.entries)
                                CheckboxListTile(
                                  title: Text(option.value),
                                  value: _selection.contains(option.key),
                                  onChanged: _busy
                                      ? null
                                      : (value) => setState(() {
                                          if (value == true) {
                                            _selection.add(option.key);
                                          } else {
                                            _selection.remove(option.key);
                                          }
                                        }),
                                ),
                            ],
                          ),
                        ),
                        if (_error case final String error) ...[
                          const SizedBox(height: 8),
                          Text(
                            error,
                            style: const TextStyle(color: Brand.actionInk),
                          ),
                        ],
                        const SizedBox(height: 16),
                        BrandButton(
                          _busy ? 'Saving…' : 'Save goals',
                          onPressed: _busy ? null : _save,
                        ),
                        if (saved == null)
                          TextButton(
                            onPressed: _busy ? null : () => _save(skip: true),
                            child: const Text('Skip for now'),
                          ),
                      ],
                    );
                  },
                ),
    );
  }
}
