import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/privacy_settings.dart';
import 'package:gistkora/features/auth/session.dart';
import 'package:gistkora/features/messaging/chat_realtime.dart';
import 'package:gistkora/features/home/signed_in_home.dart'
    show DatingMatchManagement, SignedInHome, datingPhotoPickerProvider;
import 'package:gistkora/features/social/gist_composer.dart';
import 'package:gistkora/features/social/profiles.dart';
import 'package:gistkora/features/social/social_api.dart';
import 'package:gistkora/features/social/social_feed.dart';
import 'package:image_picker/image_picker.dart';

class _Repository extends AuthRepository {
  _Repository(this.answer)
    : super(ApiClient(Dio()), const FlutterSecureStorage());

  final FutureOr<Json> Function(String, String, Object?, Map<String, dynamic>?)
  answer;

  @override
  Future<Json> accountData(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? query,
    Object? body,
    CancelToken? cancel,
    ProgressCallback? progress,
    bool list = false,
  }) async => answer(path, method, body, query);
}

class _MediaRepository extends _Repository {
  _MediaRepository(this.owner) : super((_, _, _, _) => {});
  final int owner;

  int reads = 0;

  @override
  Future<Uint8List> accountImage(String path, CancelToken cancel) async {
    reads++;
    return Uint8List.fromList([owner]);
  }
}

Future<void> _launch(
  WidgetTester tester,
  _Repository repo,
  Widget page, {
  AccountSession? session,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        sessionProvider.overrideWith((ref) async => session),
      ],
      child: MaterialApp(home: page),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('privacy settings reconcile failed and successful saves', (
    tester,
  ) async {
    final saved = <String, dynamic>{
      'visibility': 'public',
      'is_discoverable': true,
      'allow_connection_requests': true,
    };
    final writes = <Json>[];
    final repo = _Repository((path, method, body, _) {
      expect(path, 'me/profile');
      if (method == 'PATCH') {
        writes.add(body as Json);
        if (writes.length == 1) throw Exception('offline');
        saved.addAll(body);
      }
      return Map<String, dynamic>.of(saved);
    });
    await _launch(
      tester,
      repo,
      const PrivacySettings(),
      session: const AccountSession(false, true, 'verified', {
        'adult_social': true,
        'dating_participation': true,
        'in_app_notifications': true,
      }),
    );
    final public = find.widgetWithText(SwitchListTile, 'Public profile');
    final discover = find.widgetWithText(SwitchListTile, 'Show me in Discover');
    await tester.tap(public);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(public).value, isTrue);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    await tester.tap(public);
    await tester.pumpAndSettle();
    expect(
      writes,
      List.filled(2, {'visibility': 'private', 'is_discoverable': false}),
    );
    expect(tester.widget<SwitchListTile>(public).value, isFalse);
    expect(tester.widget<SwitchListTile>(discover).onChanged, isNull);
    expect(find.text('Dating settings'), findsOneWidget);
  });

  for (final skip in [false, true]) {
    testWidgets('optional goals return to Home (skip: $skip)', (tester) async {
      List<Object?>? saved;
      final requests = <String>[];
      final repo = _Repository((path, method, body, _) {
        requests.add('$method $path');
        if (path == 'me/profile') {
          if (method == 'PATCH') {
            saved = (body as Json)['onboarding_goals'] as List<Object?>;
          }
          return {'user_id': 1, 'onboarding_goals': saved};
        }
        return {'items': []};
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(repo),
            sessionProvider.overrideWith(
              (_) async => const AccountSession(false, true, 'verified', {
                'adult_social': true,
              }),
            ),
          ],
          child: const MaterialApp(home: SocialFeed()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose your goals'));
      await tester.pumpAndSettle();
      expect(find.text('What brings you here?'), findsOneWidget);
      if (skip) {
        await tester.ensureVisible(find.text('Skip for now'));
        await tester.tap(find.text('Skip for now'));
      } else {
        await tester.tap(find.text('Find romance'));
        await tester.tap(find.text('Make new friends'));
        await tester.ensureVisible(find.text('Save goals'));
        await tester.tap(find.text('Save goals'));
      }
      await tester.pumpAndSettle();
      expect(saved, skip ? isEmpty : ['friends', 'romance']);
      expect(find.text('Choose your goals'), findsNothing);
      expect(find.text('Share a gist'), findsOneWidget);
      expect(requests.where((path) => path.contains('dating')), isEmpty);
    });
  }

  testWidgets('Home adds an authorized gist on a live update', (tester) async {
    final events = StreamController<ChatSignal>();
    addTearDown(events.close);
    var published = false;
    final repo = _Repository((path, _, _, _) {
      if (path != 'feed') return {};
      return {
        'items': [
          if (published) {'id': 2, 'body': 'Live gist'},
          {'id': 1, 'body': 'Earlier gist'},
        ],
      };
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          chatChanges.overrideWith((_) => events.stream),
          sessionProvider.overrideWith(
            (_) async => const AccountSession(false, true, 'verified', {
              'adult_social': true,
            }),
          ),
        ],
        child: const MaterialApp(home: SocialFeed()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Earlier gist'), findsOneWidget);
    published = true;
    events.add((revision: 1, typingConversation: null, notificationOnly: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pumpAndSettle();
    expect(find.text('Live gist'), findsOneWidget);
    expect(find.text('Earlier gist'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Home composer fits narrow screens with large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _Repository((_, _, _, _) => {'items': []});
    await _launch(
      tester,
      repo,
      const MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
        child: SocialFeed(),
      ),
    );
    expect(find.byTooltip('Photo'), findsOneWidget);
    expect(find.text('Share a gist'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Discover sends a permitted request and updates the row', (
    tester,
  ) async {
    var requested = false;
    final repo = _Repository((path, method, body, _) {
      if (path == 'users/9/connection') {
        expect(method, 'PUT');
        expect(body, {'introduction': 'I also make music.'});
        requested = true;
        return {};
      }
      if (path == 'people') {
        return {
          'items': [
            {
              'id': 8,
              'user_id': 9,
              'username': 'amira',
              'display_name': 'Amira',
              'biography': 'I make music.',
              'shared_interests': ['Music'],
              'connection': requested ? 'outgoing_pending' : 'none',
              'can_request_connection': true,
            },
          ],
        };
      }
      return {};
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          sessionProvider.overrideWith(
            (_) async => const AccountSession(false, true, 'verified', {
              'adult_social': true,
            }),
          ),
        ],
        child: const MaterialApp(home: PeoplePage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('I make music.'), findsOneWidget);
    expect(find.text('Shared interests: Music'), findsOneWidget);
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(requested, isFalse);
    await tester.enterText(find.byType(TextField).last, 'I also make music.');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(requested, isTrue);
    expect(find.text('Request sent'), findsOneWidget);
  });

  testWidgets('people search ignores stale results and clears the query', (
    tester,
  ) async {
    final stale = Completer<Json>();
    final repo = _Repository((path, _, _, query) {
      expect(path, 'people');
      return switch (query?['search']) {
        'old' => stale.future,
        '@campus' => {
          'items': [
            {'username': 'campus_reader', 'display_name': 'Amina Reader'},
          ],
        },
        _ => {'items': []},
      };
    });
    await _launch(tester, repo, const PeoplePage());
    final field = find.byType(TextField);
    await tester.enterText(field, 'old');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(field, '@campus');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    stale.complete({
      'items': [
        {'username': 'old_result', 'display_name': 'Old result'},
      ],
    });
    await tester.pumpAndSettle();
    expect(find.text('@campus_reader'), findsOneWidget);
    expect(find.text('Old result'), findsNothing);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('No people to show yet'), findsOneWidget);
  });

  testWidgets('match management can end a match without exposing a peer', (
    tester,
  ) async {
    var ended = false;
    final repo = _Repository((path, method, _, _) {
      if (path == 'me/dating/matches/42' && method == 'DELETE') {
        ended = true;
        return {};
      }
      expect(path, 'me/dating/matches/manage');
      return {
        'items': ended
            ? []
            : [
                {'id': 42, 'matched_at': '2026-11-29 10:00:00'},
              ],
      };
    });
    await _launch(tester, repo, const DatingMatchManagement());
    expect(find.text('Match #42'), findsOneWidget);
    expect(find.text('Open chat'), findsNothing);
    expect(find.text('Report'), findsNothing);
    await tester.tap(find.text('Unmatch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(ended, isTrue);
    expect(find.text('Match #42'), findsNothing);
    expect(find.text('No matches yet'), findsOneWidget);
  });

  for (final mutual in [false, true]) {
    testWidgets(
      mutual
          ? 'mutual like opens matches and connected chat stays disabled'
          : 'a one-way like opens My likes from the confirmation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(450, 950));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        var liked = false;
        final repo = _Repository(
          (path, method, body, _) => switch (path) {
            'me/dating/status' => {
              'participation': 'active',
              'profile_complete': true,
              'eligible_for_future_discovery': true,
              'discovery_available': true,
              'matching_available': true,
            },
            'dating/discover' => {
              'items': liked
                  ? []
                  : [
                      {'id': 11, 'display_name': 'Ada', 'age': 23},
                    ],
            },
            'dating/interactions/like' => (() {
              expect(method, 'POST');
              expect(body, {'candidate_id': 11});
              liked = true;
              return {
                'status': mutual ? 'matched' : 'liked',
                'match_id': mutual ? 42 : null,
              };
            })(),
            'me/dating/likes' => {
              'items': [
                {'candidate_id': 11, 'display_name': 'Ada', 'age': 23},
              ],
            },
            'me/dating/matches' => {
              'items': [
                {
                  'id': 42,
                  'candidate_id': 11,
                  'display_name': 'Ada',
                  'age': 23,
                  'relationship': {'connection': 'connected'},
                },
              ],
            },
            _ => {},
          },
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(repo),
              sessionProvider.overrideWith(
                (ref) async => const AccountSession(false, true, 'verified', {
                  'dating_participation': true,
                }),
              ),
            ],
            child: const MaterialApp(home: SignedInHome()),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dating'));
        await tester.pumpAndSettle();
        expect(find.text('Find your spark'), findsOneWidget);
        await tester.tap(find.text('Like'));
        await tester.pumpAndSettle();
        if (!mutual) {
          expect(find.text('Like saved to My likes.'), findsOneWidget);
          await tester.tap(find.text('View likes'));
          await tester.pumpAndSettle();
          expect(find.text('Your likes'), findsOneWidget);
          expect(find.text('Ada, 23'), findsOneWidget);
          return;
        }
        expect(find.text("It's a match!"), findsOneWidget);
        await tester.tap(find.text('View matches'));
        await tester.pumpAndSettle();
        expect(find.text('Your matches'), findsOneWidget);
        final chat = tester.widget<TextButton>(
          find.widgetWithText(TextButton, 'Open chat'),
        );
        expect(chat.onPressed, isNull);
      },
    );
  }

  testWidgets('dating photo preview only uploads after confirmation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(450, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var uploads = 0;
    final repo = _Repository((path, method, body, _) {
      if (path == 'me/dating/photo') {
        expect(method, 'POST');
        expect((body as FormData).files.single.value.filename, 'dating.png');
        uploads++;
      }
      return switch (path) {
        'me/dating/status' => {
          'participation': 'active',
          'profile_complete': true,
        },
        _ => {},
      };
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          datingPhotoPickerProvider.overrideWithValue(
            () async => XFile.fromData(
              base64Decode(
                'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAACXBIWXMAAA7EAAAOxAGVKw4bAAAADElEQVQImWNgYGAAAAAEAAGjChXjAAAAAElFTkSuQmCC',
              ),
              path: 'dating.png',
            ),
          ),
          sessionProvider.overrideWith(
            (ref) async => const AccountSession(false, true, 'verified', {
              'dating_participation': true,
            }),
          ),
        ],
        child: const MaterialApp(home: SignedInHome()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dating'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit dating profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add dating photo'));
    await tester.pumpAndSettle();
    expect(find.text('Preview dating photo'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(uploads, 0);
    await tester.tap(find.text('Add dating photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save photo'));
    await tester.pumpAndSettle();
    expect(uploads, 1);
  });

  testWidgets('Dating Mode submits only selected main profile sources', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(450, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Json? activation;
    final repo = _Repository((path, method, body, _) {
      if (path == 'me/dating/profile' && method == 'PATCH') {
        activation = body as Json;
      }
      return switch (path) {
        'me/dating/status' => {'participation': 'opted_out'},
        'me/dating/profile' => {
          'main_display_name': 'Main Name',
          'birth_date': '1998-06-01',
          'location': 'Ikeja, Lagos',
          'dating_intention_id': 1,
          'main_sources': {
            'biography': 'A private bio',
            'bio_revision': 'bio-current',
            'interests_revision': 'interests-current',
            'interests': [
              {'id': 1, 'name': 'Photography'},
              {'id': 2, 'name': 'Gardening'},
            ],
          },
        },
        'me/dating/intentions' => {
          'items': [
            {'id': 1, 'name': 'Exploring'},
          ],
        },
        _ => {},
      };
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          sessionProvider.overrideWith(
            (ref) async => const AccountSession(false, true, 'verified', {
              'dating_participation': true,
            }),
          ),
        ],
        child: const MaterialApp(home: SignedInHome()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dating'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activate Dating Mode'));
    await tester.pumpAndSettle();
    final bio = find.widgetWithText(
      SwitchListTile,
      'Share this biography in Dating',
    );
    final selected = find.widgetWithText(CheckboxListTile, 'Photography');
    await tester.ensureVisible(bio);
    expect(tester.widget<SwitchListTile>(bio).value, isFalse);
    await tester.ensureVisible(selected);
    expect(tester.widget<CheckboxListTile>(selected).value, isFalse);
    await tester.tap(selected);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Activate Dating Mode'));
    await tester.pumpAndSettle();
    expect(activation?['previewed_display_name'], 'Main Name');
    expect(activation?['main_sources'], {
      'photo_revision': null,
      'bio_revision': null,
      'interests_revision': 'interests-current',
      'interest_ids': [1],
    });
  });

  for (final discovery in [true, false]) {
    testWidgets('dating capabilities are independent (discovery: $discovery)', (
      tester,
    ) async {
      final repo = _Repository(
        (path, _, _, _) => switch (path) {
          'me/dating/status' => {
            'participation': 'active',
            'profile_complete': true,
            'eligible_for_future_discovery': true,
            'discovery_available': discovery,
            'matching_available': !discovery,
          },
          _ => {},
        },
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(repo),
            sessionProvider.overrideWith(
              (ref) async => const AccountSession(false, true, 'verified', {
                'dating_participation': true,
              }),
            ),
          ],
          child: const MaterialApp(home: SignedInHome()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dating'));
      await tester.pumpAndSettle();

      expect(
        find.text('Find your spark'),
        discovery ? findsOneWidget : findsNothing,
      );
      expect(find.text('My likes'), discovery ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('feed appends the cursor page and preserves earlier gists', (
    tester,
  ) async {
    final repo = _Repository(
      (path, method, body, query) => query == null
          ? {
              'items': [
                {'id': 1, 'body': 'First gist'},
              ],
              'next_cursor': 'next',
            }
          : {
              'items': [
                {'id': 2, 'body': 'Second gist'},
              ],
            },
    );
    await _launch(tester, repo, const SocialFeed());
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.text('First gist'), findsOneWidget);
    expect(find.text('Second gist'), findsOneWidget);
  });

  testWidgets('composer submits text with private visibility', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      AuthRepository.key: 'test-token',
    });
    Object? written;
    final repo = _Repository((path, method, body, _) {
      if (path == 'me/profile') return {'user_id': 1};
      expect(path, 'posts');
      expect(method, 'POST');
      written = body;
      return {};
    });
    await _launch(
      tester,
      repo,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => const GistComposer({'body': 30}),
              ),
            ),
            child: const Text('Open composer'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open composer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Hello GistKora');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Post'));
    await tester.pumpAndSettle();
    final payload = written as Map;
    expect(payload['body'], 'Hello GistKora');
    expect(payload['visibility'], 'private');
    expect(
      payload['submission_id'],
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(payload.length, 3);
  });

  testWidgets(
    'full-screen composer saves the text and selected audience on close',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({
        AuthRepository.key: 'test-session',
      });
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final repo = _Repository(
        (path, _, _, _) =>
            path == 'me/profile' ? {'user_id': 1, 'display_name': 'Ada'} : {},
      );
      await _launch(
        tester,
        repo,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push<bool>(
                context,
                MaterialPageRoute(builder: (_) => const GistComposer({})),
              ),
              child: const Text('Open composer'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open composer'));
      await tester.pumpAndSettle();
      expect(find.text('New gist'), findsOneWidget);
      await tester.tap(find.text('Only me'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My connections'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'A private draft');
      expect(find.text('Draft saved'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Open composer'), findsOneWidget);
      await tester.tap(find.text('Open composer'));
      await tester.pumpAndSettle();
      expect(find.text('A private draft'), findsOneWidget);
      expect(find.text('My connections'), findsOneWidget);
      expect(find.text('Draft saved'), findsOneWidget);
    },
  );

  testWidgets('profile shows authorized gists inline', (tester) async {
    final repo = _Repository(
      (path, _, _, _) => switch (path) {
        'me/profile' => {
          'user_id': 1,
          'display_name': 'Ada',
          'username': 'ada',
        },
        'me/posts' => {
          'items': [
            {
              'id': 8,
              'body': 'A gist shown on my profile',
              'visibility': 'private',
            },
          ],
        },
        _ => {},
      },
    );
    await _launch(tester, repo, const SocialProfile());
    expect(find.text('My gists'), findsOneWidget);
    expect(find.text('A gist shown on my profile'), findsOneWidget);
  });

  test('picked photo becomes a named multipart upload', () async {
    final picked = XFile.fromData(
      Uint8List.fromList([1, 2, 3]),
      path: 'sample.jpg',
    );
    final file = await imagePart(picked);
    expect(file.filename, 'sample.jpg');
    expect(file.length, 3);
  });

  testWidgets('like is optimistic, and a failed request rolls back', (
    tester,
  ) async {
    final result = Completer<Json>();
    final repo = _Repository((path, method, _, _) {
      expect(path, 'posts/1/like');
      expect(method, 'POST');
      return result.future;
    });
    await _launch(
      tester,
      repo,
      Scaffold(
        body: GistCard(
          const {'id': 1, 'liked': false, 'like_count': 4},
          limits: const {},
          onChange: (_) => fail('Failed mutation must not commit.'),
        ),
      ),
    );
    await tester.tap(find.text('4 likes'));
    await tester.pump();
    expect(find.text('5 likes'), findsOneWidget);
    result.completeError(const ApiFailure('Retry later.'));
    await tester.pumpAndSettle();
    expect(find.text('4 likes'), findsOneWidget);
  });

  testWidgets(
    'follow, unfollow and connection request reconcile with Laravel',
    (tester) async {
      var followed = false;
      var state = 'none';
      final calls = <String>[];
      final repo = _Repository((path, method, _, _) {
        calls.add('$method $path');
        switch (path) {
          case 'users/12/follow':
            followed = method == 'PUT';
          case 'users/12/connection':
            state = 'outgoing_pending';
        }
        return {'following': followed, 'connection': state};
      });
      await _launch(
        tester,
        repo,
        const Scaffold(body: RelationshipControls(12)),
        session: const AccountSession(false, true, 'verified', {
          'adult_social': true,
        }),
      );
      await tester.tap(find.text('Follow'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unfollow'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send connection request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      expect(find.text('Request sent'), findsOneWidget);
      expect(
        calls,
        containsAllInOrder([
          'PUT users/12/follow',
          'DELETE users/12/follow',
          'PUT users/12/connection',
        ]),
      );
    },
  );

  testWidgets('comment reply submits its parent and reconciles the count', (
    tester,
  ) async {
    var posted = false;
    Json? changed;
    final repo = _Repository((path, method, body, _) {
      if (path == 'posts/1/comments' && method == 'POST') {
        expect(body, {'body': 'A reply', 'reply_to_comment_id': 12});
        posted = true;
        return {};
      }
      if (path == 'posts/1/comments') {
        return {
          'items': [
            if (posted) {'id': 13, 'body': 'A reply', 'is_owner': true},
            {
              'id': 12,
              'body': 'Original comment',
              'author': {'display_name': 'Ada'},
            },
          ],
        };
      }
      return {'id': 1, 'comment_count': 1};
    });
    await _launch(
      tester,
      repo,
      GistDetails(const {'id': 1}, const {}, (post) => changed = post),
    );
    await tester.ensureVisible(find.text('Reply to comment'));
    await tester.tap(find.text('Reply to comment'));
    await tester.pumpAndSettle();
    expect(find.text('Replying to Ada'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'A reply');
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.text('A reply'), findsOneWidget);
    expect(changed?['comment_count'], 1);
  });

  testWidgets('incoming introduction can be reported from the request', (
    tester,
  ) async {
    var reported = false;
    final repo = _Repository((path, method, body, _) {
      if (path == 'users/12/connection/report') {
        expect(method, 'POST');
        expect(body, {'request_id': 42, 'reason': 'spam'});
        reported = true;
        return {};
      }
      return {
        'items': [
          {
            'user_id': 12,
            'display_name': 'Ada',
            'direction': 'incoming',
            'introduction': 'I saw your gist.',
            'request_id': 42,
          },
        ],
      };
    });
    await _launch(
      tester,
      repo,
      const NetworkLists(),
      session: const AccountSession(false, true, 'verified', {
        'adult_social': true,
      }),
    );
    expect(find.text('I saw your gist.'), findsOneWidget);
    await tester.tap(find.text('Report introduction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spam'));
    await tester.pumpAndSettle();
    expect(reported, isTrue);
    expect(find.text('Introduction reported.'), findsOneWidget);
  });

  testWidgets('Home request badge opens incoming requests directly', (
    tester,
  ) async {
    final repo = _Repository((path, method, _, _) {
      if (path == 'me/network-summary') return {'incoming_requests': 1};
      return {
        'items': [
          {'user_id': 12, 'display_name': 'Ada', 'direction': 'incoming'},
          {'user_id': 13, 'display_name': 'Bayo', 'direction': 'outgoing'},
        ],
      };
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          sessionProvider.overrideWith(
            (_) async => const AccountSession(false, true, 'verified', {
              'adult_social': true,
            }),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: ConnectionRequestsButton()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Connection requests, 1 pending'));
    await tester.pumpAndSettle();
    expect(find.text('Received'), findsOneWidget);
    expect(find.text('Sent'), findsOneWidget);
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('Accept'), findsOneWidget);
    expect(find.text('Cancel request'), findsOneWidget);
    expect(find.text('Network and safety'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a connection with no public username opens its private profile page',
    (tester) async {
      final repo = _Repository((path, method, _, _) {
        if (path == 'me/connections/12/profile') {
          return {'visibility': 'private'};
        }
        if (path == 'me/connections') {
          return {
            'items': [
              {'user_id': 12, 'direction': 'incoming'},
            ],
          };
        }
        return {};
      });
      await _launch(tester, repo, const NetworkLists(initialTab: 1));
      await tester.tap(find.text('Private profile'));
      await tester.pumpAndSettle();
      expect(find.text('Profile'), findsOneWidget);
      expect(
        find.text('This member keeps their profile details private.'),
        findsOneWidget,
      );
      expect(find.text('Profile unavailable'), findsNothing);
    },
  );

  testWidgets('incoming requests send explicit accept and decline actions', (
    tester,
  ) async {
    final actions = <String>[];
    final repo = _Repository((path, method, _, _) {
      if (method == 'POST') actions.add(path);
      return {
        'items': [
          if (!actions.contains('users/12/connection/accept'))
            {'user_id': 12, 'direction': 'incoming'},
          if (!actions.contains('users/13/connection/reject'))
            {'user_id': 13, 'direction': 'incoming'},
        ],
      };
    });
    await _launch(tester, repo, const NetworkLists());
    await tester.tap(find.text('Accept').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Decline'));
    await tester.pumpAndSettle();
    expect(actions, [
      'users/12/connection/accept',
      'users/13/connection/reject',
    ]);
  });

  testWidgets(
    'profile edits post fields without publishing private account data',
    (tester) async {
      Json? change;
      final repo = _Repository((path, method, body, _) {
        if (path == 'me/profile' && method == 'PATCH') change = body as Json;
        if (path == 'me/profile') {
          return {
            'user_id': 1,
            'display_name': 'Test Member',
            'username': 'member_1',
            'visibility': 'private',
          };
        }
        return {'items': []};
      });
      await _launch(tester, repo, const SocialProfile());
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Display name'),
        'Updated Name',
      );
      final save = find.text('Save profile');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(change?['display_name'], 'Updated Name');
      expect(change?['visibility'], 'private');
      expect(change?.containsKey('email'), isFalse);
    },
  );

  testWidgets('feed shows a recoverable error and retries', (tester) async {
    var offline = true;
    final repo = _Repository((path, method, body, query) {
      if (offline) {
        throw const ApiFailure('Temporary network fault.');
      }
      return {'items': []};
    });
    await _launch(tester, repo, const SocialFeed());
    expect(find.text('Temporary network fault.'), findsOneWidget);
    offline = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No gists yet'), findsOneWidget);
  });

  testWidgets(
    'report sends the selected reason and blocking requires confirmation',
    (tester) async {
      final calls = <String>[];
      final repo = _Repository((path, method, body, query) {
        if (method != 'GET') {
          calls.add('$method $path');
        }
        if (path == 'me/reports') {
          expect(body, {'target_user_id': 12, 'reason': 'spam'});
        }
        return {'following': false, 'connection': 'none'};
      });
      var blocked = false;
      await _launch(
        tester,
        repo,
        Scaffold(body: RelationshipControls(12, onBlock: () => blocked = true)),
        session: const AccountSession(false, true, 'verified', {
          'adult_social': true,
        }),
      );
      await tester.tap(find.byTooltip('Safety options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spam'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Safety options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block'));
      await tester.pumpAndSettle();
      expect(blocked, isFalse);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(blocked, isTrue);
      expect(calls, ['POST me/reports', 'PUT users/12/block']);
    },
  );

  test(
    'protected image data does not survive disposal of the session scope',
    () async {
      const path = '/api/v1/me/profile/photo';
      for (final owner in [1, 2]) {
        final scope = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(_MediaRepository(owner)),
            sessionProvider.overrideWith((ref) async => null),
          ],
        );
        final subscription = scope.listen(protectedMedia(path), (_, _) {});
        expect(await scope.read(protectedMedia(path).future), [owner]);
        subscription.close();
        scope.dispose();
      }
    },
  );

  test('dating refresh reauthorizes an already loaded match photo', () async {
    const path = '/api/v1/me/dating/matches/42/photo';
    final repo = _MediaRepository(1);
    final scope = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        sessionProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(scope.dispose);
    await scope.read(sessionProvider.future);
    final subscription = scope.listen(protectedMedia(path), (_, _) {});
    addTearDown(subscription.close);

    expect(await scope.read(protectedMedia(path).future), [1]);
    expect(repo.reads, 1);
    scope.read(datingRevision.notifier).changed();
    expect(await scope.read(protectedMedia(path).future), [1]);
    expect(repo.reads, 2);
  });

  testWidgets('unlike reconciles the server count', (tester) async {
    Json? update;
    final repo = _Repository((path, method, _, _) {
      expect(path, 'posts/1/like');
      expect(method, 'DELETE');
      return {'liked': false, 'like_count': 3};
    });
    await _launch(
      tester,
      repo,
      Scaffold(
        body: GistCard(
          const {'id': 1, 'liked': true, 'like_count': 5},
          limits: const {},
          onChange: (result) => update = result,
        ),
      ),
    );
    await tester.tap(find.text('5 likes'));
    await tester.pumpAndSettle();
    expect(update?['liked'], false);
    expect(update?['like_count'], 3);
  });
}
