import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gistkora/app/gistkora_app.dart';
import 'package:gistkora/features/auth/session.dart';
import 'package:gistkora/features/home/signed_in_home.dart';
import 'package:gistkora/features/preview/screens.dart';
import 'package:gistkora/features/social/social_api.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('signed-out launch uses official welcome and no demo entry', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sessionProvider.overrideWith((ref) async => null)],
        child: const GistKoraApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Get started'), findsOneWidget);
    expect(find.text('Open design preview'), findsNothing);
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Continue with Google'),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'self-declared adult can browse the feed and communities and open profile',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(
              (ref) async => const AccountSession(
                false,
                true,
                'review_required',
                {'complete_profile': true},
                ageDeclaration: 'self_declared_adult',
                policyVersion: 'v1',
                acceptedPolicy: 'v1',
              ),
            ),
            socialData.overrideWith(
              (ref, path) async => path == 'me/profile'
                  ? {
                      'display_name': 'Test Member',
                      'username': 'test_member',
                      'user_id': 1,
                    }
                  : {'items': []},
            ),
            homeDataProvider.overrideWith(
              (ref, request) async => switch (request.$1) {
                'feed' => {
                  'items': [
                    {
                      'id': 1,
                      'body': 'A real gist',
                      'like_count': 0,
                      'comment_count': 0,
                    },
                  ],
                },
                'communities' => {
                  'items': [
                    {'name': 'Campus circle', 'description': 'A community'},
                  ],
                },
                'me/posts' => {'items': []},
                'me/profile' => {
                  'display_name': 'Test Member',
                  'username': 'test_member',
                },
                _ => throw StateError('Unexpected request'),
              },
            ),
          ],
          child: const GistKoraApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('A real gist'), findsOneWidget);
      expect(find.text('Check status'), findsNothing);
      await tester.tap(find.text('Share a gist'));
      await tester.pumpAndSettle();
      expect(find.text('Only me'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discover'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Communities'));
      await tester.pumpAndSettle();
      expect(find.text('Campus circle'), findsOneWidget);
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('@test_member'), findsOneWidget);
      await tester.tap(find.byTooltip('Account settings'));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Account notices'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.text('Check status'), findsNothing);
      await tester.tap(find.text('Account status'));
      await tester.pumpAndSettle();
      expect(find.text('Check status'), findsOneWidget);
      expect(find.text('Eligibility review'), findsNothing);
    },
  );

  testWidgets('restricted account reaches account status', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(
            (ref) async => const AccountSession(true, false, 'pending', {}),
          ),
        ],
        child: const GistKoraApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Account access restricted'), findsOneWidget);
    expect(find.text('Get started'), findsNothing);
  });

  testWidgets('compact profile and chat fixtures render without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final screen in [
      const ProfilePreview(),
      const ConversationPreview(),
    ]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
