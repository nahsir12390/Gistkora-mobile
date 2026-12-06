import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../design/brand.dart';
import '../auth/session.dart';
import '../social/social_api.dart';

final _topicDecks = Provider<Map<(int, String), _TopicDeck>>((ref) {
  ref.watch(sessionProvider.select((session) => session.value));
  return {};
});

class _TopicDeck {
  List<String> _remaining = [];
  String? _last;

  String draw(List<String> ids) {
    _remaining.removeWhere((id) => !ids.contains(id));
    if (_remaining.isEmpty) {
      _remaining = [...ids]..shuffle();
      if (_remaining.length > 1 && _remaining.last == _last) {
        final first = _remaining.first;
        _remaining[0] = _remaining.last;
        _remaining[_remaining.length - 1] = first;
      }
    }
    final id = _remaining.removeLast();
    _last = id;
    return id;
  }
}

Future<Json?> openConversationTopics(
  BuildContext context, {
  required int conversation,
  required AccountSession owner,
}) => showModalBottomSheet<Json>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => FractionallySizedBox(
    heightFactor: .83,
    child: _ConversationTopics(conversation, owner),
  ),
);

class _ConversationTopics extends ConsumerStatefulWidget {
  const _ConversationTopics(this.conversation, this.owner);

  final int conversation;
  final AccountSession owner;

  @override
  ConsumerState<_ConversationTopics> createState() =>
      _ConversationTopicsState();
}

class _ConversationTopicsState extends ConsumerState<_ConversationTopics> {
  final _cancel = CancelToken();
  String? _category;
  String? _requestId;
  String? _error;
  final _shown = <String, String>{};
  bool _sending = false;

  String get _path => 'conversations/${widget.conversation}/topics';

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  Future<void> _share(String topic) async {
    if (_sending || !identical(ref.read(sessionProvider).value, widget.owner)) {
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final response = await ref
          .read(authRepositoryProvider)
          .accountData(
            _path,
            method: 'POST',
            body: {
              'topic_id': topic,
              'client_message_id': _requestId ??= const Uuid().v4(),
            },
            cancel: _cancel,
          );
      if (!mounted ||
          !identical(ref.read(sessionProvider).value, widget.owner)) {
        return;
      }
      if (response['message'] case final Json message) {
        Navigator.pop(context, message);
      } else {
        setState(() => _error = 'Could not confirm sharing. Try again.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = socialError(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _choose(String category, {bool another = false}) => setState(() {
    _category = category;
    if (another) _shown.remove(category);
    _requestId = null;
    _error = null;
  });

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!identical(session.value, widget.owner) ||
        session.isLoading ||
        session.hasError) {
      return const BrandState(
        'Topics unavailable',
        'Return to Chats to continue.',
      );
    }
    final provider = socialData(_path);
    return Column(
      children: [
        Text(
          'Give Us a Topic',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Expanded(
          child: ref
              .watch(provider)
              .when(
                loading: () =>
                    const SingleChildScrollView(child: BrandSkeleton()),
                error: (error, _) => SingleChildScrollView(
                  child: BrandState(
                    'Could not load topics',
                    socialError(error),
                    action: BrandButton(
                      'Retry',
                      onPressed: () => ref.invalidate(provider),
                    ),
                  ),
                ),
                data: (data) {
                  final categories = items(data['items'])
                      .where(
                        (row) =>
                            row['id'] is String &&
                            items(row['topics']).isNotEmpty,
                      )
                      .toList();
                  if (categories.isEmpty) {
                    return const BrandState(
                      'No topics yet',
                      'Check back for conversation starters.',
                    );
                  }
                  final current =
                      categories
                          .where((row) => row['id'] == _category)
                          .firstOrNull ??
                      categories.first;
                  final topics = items(current['topics']);
                  final categoryId = current['id'] as String;
                  final ids = topics
                      .map((topic) => topic['id'] as String)
                      .toList();
                  final decks = ref.watch(_topicDecks);
                  final key = (widget.conversation, categoryId);
                  if (!decks.containsKey(key) && decks.length >= 100) {
                    decks.remove(decks.keys.first);
                  }
                  final deck = decks.putIfAbsent(key, _TopicDeck.new);
                  final shown = _shown[categoryId];
                  final id = ids.contains(shown) ? shown! : deck.draw(ids);
                  _shown[categoryId] = id;
                  final question = topics.firstWhere(
                    (topic) => topic['id'] == id,
                  );
                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final category in categories)
                            ChoiceChip(
                              label: Text(category['label'] as String),
                              selected: current['id'] == category['id'],
                              onSelected: _sending
                                  ? null
                                  : (_) => _choose(category['id'] as String),
                            ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: BrandCard(
                          key: ValueKey(question['id']),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.lightbulb_outline,
                                color: Brand.actionInk,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                question['question'] as String,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      BrandButton(
                        _sending ? 'Sharing…' : 'Share in chat',
                        icon: Icons.send_outlined,
                        onPressed: _sending
                            ? null
                            : () => _share(question['id'] as String),
                      ),
                      const SizedBox(height: 8),
                      BrandButton(
                        'Another topic',
                        icon: Icons.shuffle,
                        secondary: true,
                        onPressed: _sending || topics.length < 2
                            ? null
                            : () => _choose(categoryId, another: true),
                      ),
                      if (_error case final error?)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            error,
                            style: const TextStyle(color: Brand.actionInk),
                          ),
                        ),
                    ],
                  );
                },
              ),
        ),
      ],
    );
  }
}
