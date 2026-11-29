import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/network.dart';
import '../design/brand.dart';
import '../features/auth/onboarding.dart';
import '../features/auth/session.dart';
import '../features/home/signed_in_home.dart';
import '../features/preview/screens.dart';

final preferencesProvider = Provider((ref) => SharedPreferencesAsync());

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    redirect: (_, state) {
      final path = state.uri.path;
      if (previewEnabled &&
          (path == '/preview' || path.startsWith('/preview/'))) {
        return null;
      }
      final session = ref.read(sessionProvider);
      if (session.isLoading) return path == '/' ? null : '/';
      if (session.hasError) {
        return path == '/session-error' ? null : '/session-error';
      }
      final account = session.value;
      if (account == null) {
        return ['/welcome', '/sign-in'].contains(path) ? null : '/welcome';
      }
      final destination = account.destination;
      return path == destination ? null : destination;
    },
    routes: [
      GoRoute(path: '/', builder: (_, _) => const _Splash()),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
      for (final path in [
        '/session-error',
        '/account-status',
        '/declare-age',
        '/setup',
        '/eligibility-review',
      ])
        GoRoute(path: path, builder: (_, _) => AccountStage(path)),
      GoRoute(path: '/home', builder: (_, _) => const SignedInHome()),
      if (previewEnabled)
        StatefulShellRoute.indexedStack(
          builder: (_, _, navigation) => PreviewShell(navigation: navigation),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/preview',
                  builder: (_, _) => const HomePreview(),
                  routes: [
                    GoRoute(
                      path: 'trail',
                      builder: (_, _) => const TrailPreview(),
                    ),
                  ],
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/preview/discover',
                  builder: (_, _) => const DiscoverPreview(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/preview/chats',
                  builder: (_, _) => const ChatsPreview(),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/preview/profile',
                  builder: (_, _) => const ProfilePreview(),
                ),
              ],
            ),
          ],
        ),
      if (previewEnabled) ...[
        GoRoute(
          path: '/preview/dating',
          builder: (_, _) => const _PreviewDetail(DatingPreview()),
        ),
        GoRoute(
          path: '/preview/communities',
          builder: (_, _) => const _PreviewDetail(CommunitiesPreview()),
        ),
        GoRoute(
          path: '/preview/person/:id',
          builder: (_, state) {
            final person = PreviewPerson.values
                .asNameMap()[state.pathParameters['id']];
            return _PreviewDetail(
              person == null || person == PreviewPerson.amina
                  ? const PreviewPage(
                      'Profile unavailable',
                      back: true,
                      children: [],
                    )
                  : ProfilePreview(person: person),
            );
          },
        ),
        GoRoute(
          path: '/preview/conversation',
          builder: (_, _) => const ConversationPreview(),
        ),
      ],
    ],
  );
  ref.listen(sessionProvider, (_, _) => router.refresh());
  ref.onDispose(router.dispose);
  return router;
});

class _PreviewDetail extends StatelessWidget {
  const _PreviewDetail(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          const PreviewBanner(),
          Expanded(child: child),
        ],
      ),
    ),
  );
}

class GistKoraApp extends ConsumerWidget {
  const GistKoraApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'GistKora',
    debugShowCheckedModeBanner: false,
    theme: Brand.theme,
    routerConfig: ref.watch(routerProvider),
  );
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(Brand.logo, width: 230, semanticLabel: 'GistKora'),
          const SizedBox(height: 25),
          const CircularProgressIndicator(),
        ],
      ),
    ),
  );
}

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: DecoratedBox(
      decoration: const BoxDecoration(
        image: DecorationImage(
          image: AssetImage(Brand.peach),
          fit: BoxFit.cover,
        ),
      ),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(22),
              children: [
                Center(
                  child: Image.asset(
                    Brand.logo,
                    width: 212,
                    semanticLabel: 'GistKora',
                  ),
                ),
                const SizedBox(height: 18),
                ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: Image.asset(
                    Brand.couple,
                    height: (MediaQuery.sizeOf(context).height * .31).clamp(
                      158.0,
                      270.0,
                    ),
                    fit: BoxFit.cover,
                    cacheWidth: 800,
                    semanticLabel: 'Two people sharing a moment together',
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Connect before\nyou match',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Genuine conversations, shared interests and meaningful connections.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                BrandButton(
                  'Get started',
                  icon: Icons.arrow_forward,
                  onPressed: () {
                    context.go('/sign-in');
                  },
                ),
                if (previewEnabled) ...[
                  const SizedBox(height: 8),
                  BrandButton(
                    'Open design preview',
                    secondary: true,
                    onPressed: () => context.go('/preview'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _signIn() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final google = ref.read(googleIdentityProvider);
      final signedIn = await ref.read(authRepositoryProvider).signIn(google);
      if (mounted && signedIn) ref.invalidate(sessionProvider);
    } on ApiFailure catch (error) {
      if (!mounted) return;
      setState(
        () => _error = switch (error.code) {
          'invalid_google_token' =>
            'Google sign-in could not be verified. Please try again.',
          'account_link_required' =>
            'This Google account could not be linked. Choose another account.',
          'google_sign_in_unavailable' =>
            'Google sign-in is temporarily unavailable. Try again shortly.',
          _ => error.message,
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Sign-in could not finish. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back to welcome',
          icon: const Icon(Icons.arrow_back),
          onPressed: _busy ? null : () => context.go('/welcome'),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                Image.asset(Brand.logo, height: 77, semanticLabel: 'GistKora'),
                const SizedBox(height: 24),
                Text(
                  'Welcome to GistKora',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Sign in to continue. GistKora is for adults aged 18 and over.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                OutlinedButton(
                  onPressed: _busy ? null : _signIn,
                  style: const ButtonStyle(
                    backgroundColor: WidgetStatePropertyAll(Colors.white),
                    foregroundColor: WidgetStatePropertyAll(Brand.muted),
                    side: WidgetStatePropertyAll(
                      BorderSide(color: Color(0xff747775)),
                    ),
                    minimumSize: WidgetStatePropertyAll(Size.fromHeight(48)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Image.asset(
                        'assets/images/google-g.png',
                        width: 18,
                        height: 18,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 10),
                      const Flexible(child: Text('Continue with Google')),
                    ],
                  ),
                ),
                if (_busy) ...[
                  const SizedBox(height: 12),
                  const Center(child: CircularProgressIndicator()),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Brand.actionInk),
                    ),
                  ),
                ],
                if (previewEnabled) ...[
                  const SizedBox(height: 18),
                  const _HealthCheck(),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _HealthCheck extends ConsumerWidget {
  const _HealthCheck();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final health = ref.watch(healthProvider);
    return BrandCard(
      child: Column(
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              health.when(
                loading: () => 'Checking backend…',
                error: (_, _) => 'Backend unavailable',
                data: (ok) =>
                    ok ? 'Backend connected' : 'Unexpected backend response',
              ),
            ),
          ),
          TextButton(
            onPressed: health.isLoading
                ? null
                : () => ref.invalidate(healthProvider),
            child: const Text('Check again'),
          ),
        ],
      ),
    );
  }
}
