import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gistkora/core/network.dart';
import 'package:gistkora/features/auth/session.dart';
import 'package:gistkora/features/messaging/chat_activities.dart';
import 'package:gistkora/features/messaging/chat_games.dart';
import 'package:gistkora/features/messaging/chat_gists.dart';
import 'package:gistkora/features/social/social_api.dart';

const _owner = AccountSession(false, true, 'verified', {'private_chat': true});

class _ActivityRepository extends AuthRepository {
  _ActivityRepository(this.handle)
    : super(ApiClient(Dio()), const FlutterSecureStorage());

  final FutureOr<Json> Function(
    String path,
    String method,
    Json? query,
    Object? body,
  )
  handle;

  @override
  Future<Json> accountData(
    String path, {
    String method = 'GET',
    Json? query,
    Object? body,
    CancelToken? cancel,
    ProgressCallback? progress,
    bool list = false,
  }) async => handle(path, method, query, body);
}

Future<void> _open(
  WidgetTester tester,
  _ActivityRepository repo,
  void Function(BuildContext) open,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        sessionProvider.overrideWith((_) async => _owner),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => open(context),
              child: const Text('Open activity'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open activity'));
  await tester.pumpAndSettle();
}

Future<void> _openGamePanel(BuildContext context) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => const Scaffold(
      body: SafeArea(child: ChatGamesPanel(owner: _owner, conversation: 4)),
    ),
  ),
);

void main() {
  testWidgets('switching accounts hides an open private game', (tester) async {
    var account = _owner;
    final repo = _ActivityRepository(
      (_, _, _, _) => {
        'game': {
          'id': 1,
          'kind': 'guess-my-answer',
          'status': 'active',
          'revision': 0,
          'round': 1,
          'rounds': 3,
          'prompt': 'Private prompt',
          'options': ['A', 'B', 'C'],
        },
      },
    );
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        sessionProvider.overrideWith((_) async => account),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => _openGamePanel(context),
                child: const Text('Open activity'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open activity'));
    await tester.pumpAndSettle();
    expect(find.text('Private prompt'), findsOneWidget);
    account = const AccountSession(false, true, 'verified', {
      'private_chat': true,
    }, username: 'other');
    container.invalidate(sessionProvider);
    await tester.pumpAndSettle();
    expect(find.text('Games unavailable'), findsOneWidget);
    expect(find.text('Private prompt'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('topics cycle and sharing retries reuse the request ID', (
    tester,
  ) async {
    final attempts = <Json>[];
    final repo = _ActivityRepository((path, method, _, body) {
      expect(path, 'conversations/4/topics');
      if (method == 'POST') {
        attempts.add(body as Json);
        if (attempts.length == 1) throw const ApiFailure('Offline');
        return {
          'message': {'id': 5, 'body': 'What makes you laugh?'},
        };
      }
      return {
        'items': [
          {
            'id': 'fun',
            'label': 'Fun',
            'topics': [
              {'id': 'fun-1', 'question': 'What made your day?'},
              {'id': 'fun-2', 'question': 'What makes you laugh?'},
            ],
          },
        ],
      };
    });
    Json? shared;
    await _open(tester, repo, (context) async {
      shared = await openConversationTopics(
        context,
        conversation: 4,
        owner: _owner,
      );
    });
    final first = find.text('What made your day?').evaluate().isNotEmpty
        ? 'What made your day?'
        : 'What makes you laugh?';
    final second = first == 'What made your day?'
        ? 'What makes you laugh?'
        : 'What made your day?';
    await tester.tap(find.text('Another topic'));
    await tester.pumpAndSettle();
    expect(find.text(first), findsNothing);
    expect(find.text(second), findsOneWidget);
    await tester.tap(find.text('Share in chat'));
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);
    await tester.tap(find.text('Share in chat'));
    await tester.pumpAndSettle();
    expect(attempts.first, attempts.last);
    expect(
      attempts.last['topic_id'],
      second == 'What made your day?' ? 'fun-1' : 'fun-2',
    );
    expect(shared?['id'], 5);
  });

  testWidgets(
    'gist sharing searches authorized recipients and submits a note',
    (tester) async {
      Json? shared;
      String? search;
      final repo = _ActivityRepository((path, method, query, body) {
        if (path == 'me/chat-share-targets') {
          search = query?['search'] as String?;
          return {
            'items': [
              if (search == 'amina')
                {'user_id': 8, 'display_name': 'Amina', 'username': 'amina'},
            ],
          };
        }
        if (path == 'conversations') {
          expect(body, {'peer_id': 8});
          return {'id': 4};
        }
        expect(path, 'conversations/4/shared-gists');
        shared = body as Json;
        return {};
      });
      await _open(
        tester,
        repo,
        (context) => openShareGist(context, _owner, post: {'id': 6}),
      );
      await tester.enterText(find.byType(TextField).first, '@amina');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Amina'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        'This made me think of you',
      );
      await tester.ensureVisible(find.text('Share in chat'));
      await tester.tap(find.text('Share in chat'));
      await tester.pumpAndSettle();
      expect(shared?['post_id'], 6);
      expect(shared?['body'], 'This made me think of you');
    },
  );

  testWidgets('the shared collection can remove an unavailable source', (
    tester,
  ) async {
    var removed = false;
    final repo = _ActivityRepository((path, method, _, _) {
      if (method == 'DELETE') {
        expect(path, 'conversations/4/saved-gists/2');
        removed = true;
        return {};
      }
      return {
        'items': [
          if (!removed) {'id': 2, 'saved_by': 'You', 'gist': null},
        ],
      };
    });
    await _open(
      tester,
      repo,
      (context) => openSharedCollection(context, _owner, 4),
    );
    expect(find.text('Gist unavailable'), findsOneWidget);
    expect(find.text('Open gist'), findsNothing);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('No saved gists yet'), findsOneWidget);
  });

  testWidgets('guess game waits for consent and keeps choices hidden', (
    tester,
  ) async {
    final game = <String, dynamic>{
      'id': 2,
      'kind': 'guess-my-answer',
      'status': 'pending',
      'invited_by_you': false,
      'round': 1,
      'rounds': 3,
      'revision': 0,
    };
    final repo = _ActivityRepository((path, method, _, body) {
      if (method == 'POST') {
        expect(path, 'conversations/4/games/2/actions');
        final action = body as Json;
        if (action['action'] == 'accept') {
          game.addAll({
            'status': 'active',
            'revision': 1,
            'prompt': 'How do you relax?',
            'options': ['Books', 'Music', 'Walks'],
            'revealed': false,
          });
        } else {
          expect(action['answer'], 0);
          expect(action['prediction'], 1);
          game['submitted'] = true;
        }
      }
      return {
        'game': {...game},
      };
    });
    await _open(tester, repo, (context) => _openGamePanel(context));
    expect(find.text('How do you relax?'), findsNothing);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(find.text('How do you relax?'), findsOneWidget);
    await tester.tap(find.text('Books').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Music'));
    await tester.tap(find.text('Music'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submit choices'));
    await tester.tap(find.text('Submit choices'));
    await tester.pumpAndSettle();
    expect(
      find.text('Your choices are saved. Waiting for your connection.'),
      findsOneWidget,
    );
    expect(find.textContaining('Their answer:'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
