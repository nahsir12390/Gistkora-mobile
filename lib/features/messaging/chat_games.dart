import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/network.dart';
import '../../design/brand.dart';
import '../auth/session.dart';
import '../social/social_api.dart';
import 'chat_realtime.dart';

class ChatGamesPanel extends ConsumerStatefulWidget {
  const ChatGamesPanel({
    required this.owner,
    required this.conversation,
    this.invitation,
    this.onClose,
    super.key,
  });

  final AccountSession owner;
  final int conversation;
  final int? invitation;
  final VoidCallback? onClose;

  @override
  ConsumerState<ChatGamesPanel> createState() => _ChatGamesPanelState();
}

class _ChatGamesPanelState extends ConsumerState<ChatGamesPanel> {
  final _cancel = CancelToken();
  final _answerText = TextEditingController();
  late final AppLifecycleListener _lifecycle;
  late final Timer _poll;
  bool _busy = false, _predicting = false;
  String? _error, _attemptKey, _attemptId, _formRound;
  int? _own, _prediction;
  String get _path => 'conversations/${widget.conversation}/games';
  bool get _current {
    final owner = ref.read(sessionProvider);
    return !owner.isLoading &&
        !owner.hasError &&
        identical(owner.value, widget.owner);
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _poll = Timer.periodic(const Duration(seconds: 12), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll.cancel();
    _lifecycle.dispose();
    _cancel.cancel();
    _answerText.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted ||
        !_current ||
        _busy ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    ref.invalidate(socialData(_path));
  }

  Future<void> _post(String path, Json data) async {
    if (_busy || !_current) return;
    final key = '$path:$data';
    if (_attemptKey != key) {
      _attemptKey = key;
      _attemptId = const Uuid().v4();
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .accountData(
            path,
            method: 'POST',
            body: {...data, 'request_id': _attemptId},
            cancel: _cancel,
          );
      if (mounted && _current) {
        _attemptKey = null;
        ref.invalidate(socialData(_path));
      }
    } catch (error) {
      if (mounted && _current) {
        setState(
          () => _error = error is ApiFailure && error.status == 409
              ? 'The game changed. Check the current round and try again.'
              : socialError(error),
        );
        if (error is ApiFailure &&
            [401, 403, 404, 409].contains(error.status)) {
          ref.invalidate(socialData(_path));
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _action(Json game, String action, [Json data = const {}]) =>
      _post('$_path/${game['id']}/actions', {
        'action': action,
        'revision': game['revision'],
        'round': game['round'],
        ...data,
      });

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionProvider);
    if (!_current) {
      return const Center(child: Text('Games unavailable'));
    }
    final provider = socialData(_path);
    ref.listen(chatChanges, (_, next) {
      if (!next.isLoading && next.value?.typingConversation == null) _refresh();
    });
    final resource = ref.watch(provider);
    final game = resource.value?['game'] as Json?;
    final expired =
        widget.invitation != null &&
        resource.hasValue &&
        recordId(game?['id']) != widget.invitation;
    final formRound = '${game?['id']}:${game?['round']}';
    if (_formRound != formRound) {
      _formRound = formRound;
      _own = null;
      _prediction = null;
      _predicting = false;
      if (_answerText.text.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _formRound == formRound) _answerText.clear();
        });
      }
    }
    return Material(
      color: Brand.cream,
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 16),
              const Icon(
                Icons.videogame_asset_outlined,
                color: Brand.actionInk,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Chat games',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Refresh game',
                icon: const Icon(Icons.refresh),
                onPressed: _busy ? null : () => ref.invalidate(provider),
              ),
              if (widget.onClose != null)
                IconButton(
                  tooltip: 'Close games',
                  icon: const Icon(Icons.close),
                  onPressed: widget.onClose,
                ),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: resource.hasError
                ? SingleChildScrollView(
                    child: BrandState(
                      'Games unavailable',
                      socialError(resource.error!),
                      action: BrandButton(
                        'Retry',
                        onPressed: () => ref.invalidate(provider),
                      ),
                    ),
                  )
                : resource.isLoading && !resource.hasValue
                ? const SingleChildScrollView(child: BrandSkeleton())
                : expired
                ? const SingleChildScrollView(
                    child: BrandState(
                      'Invitation unavailable',
                      'Close this invitation and open Chat games to see the current game.',
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_busy) const LinearProgressIndicator(),
                      if (_error case final error?)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            error,
                            style: const TextStyle(color: Brand.actionInk),
                          ),
                        ),
                      if (game != null)
                        AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          child: _gameCard(
                            game,
                            key: ValueKey(
                              '${game['id']}:${game['status']}:${game['round']}',
                            ),
                          ),
                        ),
                      if (game == null ||
                          !['pending', 'active'].contains(game['status'])) ...[
                        const SizedBox(height: 12),
                        BrandCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Choose a game',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Send an invitation. The game starts when your connection accepts.',
                              ),
                              const SizedBox(height: 12),
                              BrandButton(
                                'Truth or Dare',
                                icon: Icons.bolt_outlined,
                                onPressed: _busy
                                    ? null
                                    : () => _post(_path, {
                                        'kind': 'truth-or-dare',
                                      }),
                              ),
                              const SizedBox(height: 8),
                              BrandButton(
                                'Guess My Answer',
                                icon: Icons.psychology_outlined,
                                secondary: true,
                                onPressed: _busy
                                    ? null
                                    : () => _post(_path, {
                                        'kind': 'guess-my-answer',
                                      }),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _gameCard(Json game, {Key? key}) {
    final truth = game['kind'] == 'truth-or-dare';
    final status = game['status'];
    final inviter = game['invited_by_you'] == true;
    final options = (game['options'] as List? ?? [])
        .whereType<String>()
        .toList();
    final score = game['score'] as Json?;
    final rounds = recordId(game['rounds']) ?? 0;
    final revealed = game['revealed'] == true;
    Widget action(
      String label,
      String name, {
      Json data = const {},
      bool enabled = true,
    }) => TextButton(
      onPressed: _busy || !enabled ? null : () => _action(game, name, data),
      child: Text(label),
    );
    String result(Object? response, String field) {
      final index = response is Json ? recordId(response[field]) : null;
      return index != null && index >= 0 && index < options.length
          ? options[index]
          : '';
    }

    return BrandCard(
      key: key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            truth ? 'Truth or Dare' : 'Guess My Answer',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 10),
          if (status == 'pending') ...[
            Text(
              inviter
                  ? 'Waiting for your connection to accept.'
                  : 'Your connection invited you to play.',
            ),
            Wrap(
              children: [
                if (inviter)
                  action('Cancel invitation', 'cancel')
                else ...[
                  action('Accept', 'accept'),
                  action('Decline', 'decline'),
                ],
              ],
            ),
          ] else if (status == 'active' || status == 'completed') ...[
            Text(
              status == 'completed'
                  ? 'Game complete'
                  : truth
                  ? 'Round ${game['round']}'
                  : 'Round ${game['round']} of ${game['rounds']}',
            ),
            if (rounds > 0) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: ((recordId(game['round']) ?? 1) / rounds)
                    .clamp(0, 1)
                    .toDouble(),
                borderRadius: BorderRadius.circular(12),
                color: Brand.actionInk,
                backgroundColor: Brand.lavender,
                semanticsLabel: 'Round progress',
              ),
            ],
            const SizedBox(height: 12),
            if (status == 'active' && truth) ...[
              Text(
                game['your_turn'] == true
                    ? 'Your turn'
                    : 'Your connection’s turn',
              ),
              if (game['prompt'] case final String prompt) _prompt(prompt),
              if (game['your_turn'] == true) ...[
                if (game['choice'] != null)
                  TextField(
                    controller: _answerText,
                    enabled: !_busy,
                    onChanged: (_) => setState(() {}),
                    maxLength: 500,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Answer in chat',
                    ),
                  ),
                Wrap(
                  children: [
                    if (game['choice'] == null) ...[
                      FilledButton.tonalIcon(
                        onPressed: _busy ? null : () => _action(game, 'truth'),
                        icon: const Icon(Icons.favorite_border),
                        label: const Text('Truth'),
                      ),
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _action(game, 'dare'),
                        icon: const Icon(Icons.bolt_outlined),
                        label: const Text('Dare'),
                      ),
                    ] else
                      action(
                        'Send answer',
                        'answer',
                        enabled: _answerText.text.trim().isNotEmpty,
                        data: {'text': _answerText.text.trim()},
                      ),
                    action('Skip round', 'skip'),
                  ],
                ),
              ],
            ],
            if (!truth) ...[
              if (game['prompt'] case final String prompt) _prompt(prompt),
              if (revealed) ...[
                Text('Your answer: ${result(game['you'], 'answer')}'),
                Text('Your guess: ${result(game['you'], 'prediction')}'),
                Text('Their answer: ${result(game['peer'], 'answer')}'),
                Text('Their guess: ${result(game['peer'], 'prediction')}'),
                if (status == 'active')
                  action(
                    game['round'] == game['rounds']
                        ? 'View results'
                        : 'Next round',
                    'next',
                  ),
              ] else if (game['submitted'] == true)
                const Text(
                  'Your choices are saved. Waiting for your connection.',
                )
              else if (status == 'active') ...[
                const SizedBox(height: 12),
                Text(
                  _predicting ? 'Guess their answer' : 'Choose your answer',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                _choices(
                  options,
                  _predicting ? _prediction : _own,
                  (value) => setState(() {
                    if (_predicting) {
                      _prediction = value;
                    } else {
                      _own = value;
                    }
                  }),
                ),
                const SizedBox(height: 12),
                if (_predicting) ...[
                  FilledButton(
                    onPressed: _busy || _prediction == null
                        ? null
                        : () => _action(game, 'submit', {
                            'answer': _own,
                            'prediction': _prediction,
                          }),
                    child: const Text('Submit choices'),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() => _predicting = false),
                    child: const Text('Change your answer'),
                  ),
                ] else
                  FilledButton(
                    onPressed: _own == null
                        ? null
                        : () => setState(() => _predicting = true),
                    child: const Text('Continue'),
                  ),
              ],
              if (score != null)
                Text(
                  'Correct guesses  You ${score['you']} · Them ${score['peer']}',
                ),
            ],
            if (status == 'active') action('End game', 'end'),
          ] else
            Text(switch (status) {
              'declined' => 'Invitation declined',
              'cancelled' => 'Invitation cancelled',
              _ => 'Game ended',
            }),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back to chat'),
          ),
        ],
      ),
    );
  }

  Widget _prompt(String prompt) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Brand.plum,
      borderRadius: BorderRadius.circular(Brand.radius),
    ),
    child: Text(
      prompt,
      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
    ),
  );

  Widget _choices(
    List<String> options,
    int? selected,
    ValueChanged<int> select,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var index = 0; index < options.length; index++)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Semantics(
            selected: selected == index,
            child: OutlinedButton(
              onPressed: _busy ? null : () => select(index),
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                backgroundColor: selected == index ? Brand.blush : Colors.white,
              ),
              child: Text(options[index]),
            ),
          ),
        ),
    ],
  );
}
