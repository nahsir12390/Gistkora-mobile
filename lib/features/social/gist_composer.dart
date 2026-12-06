import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../design/brand.dart';
import '../auth/session.dart';
import 'social_api.dart';

class GistComposer extends ConsumerStatefulWidget {
  const GistComposer(
    this.limits, {
    super.key,
    this.post,
    this.startWithPhoto = false,
  });
  final Json limits;
  final Json? post;
  final bool startWithPhoto;

  @override
  ConsumerState<GistComposer> createState() => _GistComposerState();
}

class _GistComposerState extends ConsumerState<GistComposer> {
  late String _text = widget.post?['body'] as String? ?? '';
  late String _visibility = widget.post?['visibility'] as String? ?? 'private';
  final _images = <XFile>[];
  final _cancel = CancelToken();
  bool _busy = false, _picking = false;
  String? _error;
  double? _progress;
  String? _draftKey;
  Timer? _draftTimer;
  Future<void> _draftWrites = Future.value();
  String? _draftToken;
  String? _submissionId;
  String? _submissionContent;
  Json? _identity;
  String? _savedDraft;
  bool _closing = false;
  AccountSession? _owner;
  bool get _current =>
      identical(_owner, ref.read(sessionProvider).asData?.value);

  static const _audiences = {
    'private': ('Only me', 'Only you can see this gist.', Icons.lock_outline),
    'connections': (
      'My connections',
      'Your accepted connections can see this gist.',
      Icons.people_outline,
    ),
    'public': (
      'Everyone',
      'Eligible GistKora users can see this gist.',
      Icons.public,
    ),
  };
  String get _draft => jsonEncode({'body': _text, 'visibility': _visibility});
  bool get _edited =>
      _text != (widget.post?['body'] as String? ?? '') ||
      _visibility != (widget.post?['visibility'] as String? ?? 'private') ||
      _images.isNotEmpty ||
      _removed.isNotEmpty;

  String _newSubmissionId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    _owner = ref.read(sessionProvider).asData?.value;
    if (widget.post != null) _identity = widget.post?['author'] as Json?;
    if (widget.post == null) {
      _restoring = true;
      Future.microtask(_restoreDraft);
    }
  }

  Future<void> _restoreDraft() async {
    try {
      if (!mounted) return;
      final repo = ref.read(authRepositoryProvider);
      final token = await repo.storage.read(key: AuthRepository.key);
      final profile = await ref.read(socialData('me/profile').future);
      final id = recordId(profile['user_id']);
      if (id == null || !mounted) return;
      final key = 'gist_draft_v1_$id';
      final raw = await repo.storage.read(key: key);
      if (!mounted) return;
      final current = await ref.read(socialData('me/profile').future);
      if (!mounted ||
          recordId(current['user_id']) != id ||
          await repo.storage.read(key: AuthRepository.key) != token ||
          !mounted) {
        return;
      }
      _identity = current;
      _draftToken = token;
      _draftKey = key;
      if (raw != null) {
        final draft = jsonDecode(raw) as Map;
        _text = draft['body'] as String? ?? '';
        final visibility = draft['visibility'];
        if (['private', 'connections', 'public'].contains(visibility)) {
          _visibility = visibility as String;
        }
        _savedDraft = _draft;
      }
    } catch (_) {
      if (mounted) _error = 'Could not restore your saved draft.';
    } finally {
      if (mounted) {
        setState(() => _restoring = false);
        if (widget.startWithPhoto &&
            ModalRoute.of(context)?.isCurrent == true) {
          await _pick(ImageSource.gallery);
        }
      }
    }
  }

  void _queueDraft() {
    if (_draftKey == null || _draftToken == null || widget.post != null) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 350), _persistDraft);
  }

  Future<void> _persistDraft() {
    final key = _draftKey;
    final token = _draftToken;
    if (!mounted || key == null || token == null) return Future.value();
    final repo = ref.read(authRepositoryProvider);
    final payload = _draft;
    _draftWrites = _draftWrites
        .then((_) async {
          if (await repo.storage.read(key: AuthRepository.key) != token) return;
          await repo.storage.write(key: key, value: payload);
          if (mounted && payload == _draft) {
            setState(() => _savedDraft = payload);
          }
        })
        .catchError((Object _) {
          if (mounted) {
            setState(
              () => _error = 'Could not automatically save your text draft.',
            );
          }
        });
    return _draftWrites;
  }

  Future<void> _close() async {
    if (_busy || _picking || _closing) return;
    _closing = true;
    try {
      if (_edited && (widget.post != null || _images.isNotEmpty)) {
        final leave = await confirmAction(
          context,
          widget.post != null
              ? 'Close without saving your edits?'
              : 'Close this gist? Unpublished photos will be removed.',
        );
        if (!leave || !mounted) return;
      }
      if (widget.post == null && _edited && _draft != _savedDraft) {
        _draftTimer?.cancel();
        await _persistDraft();
        if (!mounted) return;
        if (_draft != _savedDraft &&
            _text.trim().isNotEmpty &&
            !await confirmAction(
              context,
              'The text draft could not be saved. Close anyway?',
            )) {
          return;
        }
      }
      if (mounted) Navigator.pop(context);
    } finally {
      _closing = false;
    }
  }

  Future<void> _chooseAudience() async {
    final value = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Who can see this gist?')),
          for (final item in _audiences.entries)
            ListTile(
              leading: Icon(item.value.$3),
              title: Text(item.value.$1),
              subtitle: Text(item.value.$2),
              trailing: item.key == _visibility
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(context, item.key),
            ),
        ],
      ),
    );
    if (mounted && value != null && value != _visibility) {
      setState(() => _visibility = value);
      _queueDraft();
    }
  }

  int get _bodyLimit => recordId(widget.limits['body']) ?? 2000;
  int get _imageLimit => recordId(widget.limits['image_count']) ?? 4;
  int get _maxBytes => (recordId(widget.limits['image_kib']) ?? 2048) * 1024;
  final _removed = <int>{};
  List<Json> get _retained =>
      items(widget.post?['images'])
          .where((image) => !_removed.contains(recordId(image['id'])))
          .toList();
  bool get _hasImages => _retained.isNotEmpty;
  int get _totalImages => _retained.length + _images.length;
  bool get _valid =>
      _text.trim().runes.length <= _bodyLimit &&
      (_text.trim().isNotEmpty || _images.isNotEmpty || _hasImages);

  Future<void> _pick(ImageSource source) async {
    if (_picking || _busy || _totalImages >= _imageLimit) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final image = await ImagePicker().pickImage(
        source: source,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 82,
      );
      if (image == null) return;
      final size = await image.length();
      if (!mounted) return;
      if (size > _maxBytes) {
        setState(
          () => _error = 'That photo is too large. Choose a smaller photo.',
        );
        return;
      }
      setState(() => _images.add(image));
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open the image picker.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (_busy || _picking || _closing || !_valid || !_current) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = _images.isEmpty ? null : 0;
    });
    try {
      final repo = ref.read(authRepositoryProvider);
      _draftTimer?.cancel();
      await _draftWrites;
      if (!mounted || !_current) return;
      final id = recordId(widget.post?['id']);
      final content = jsonEncode([
        _text.trim(),
        _visibility,
        _images.map((image) => image.path).toList(),
      ]);
      if (id == null &&
          (_submissionId == null || _submissionContent != content)) {
        _submissionId = _newSubmissionId();
        _submissionContent = content;
      }
      final data = {
        'body': _text.trim().isEmpty ? null : _text.trim(),
        'visibility': _visibility,
        if (id == null) 'submission_id': _submissionId,
        if (id != null && _removed.isNotEmpty)
          'remove_image_ids': _removed.toList(),
      };
      if (_images.isEmpty) {
        await repo.accountData(
          id == null ? 'posts' : 'posts/$id',
          method: id == null ? 'POST' : 'PATCH',
          cancel: _cancel,
          body: data,
        );
      } else {
        final form = FormData.fromMap({
          ...(Map.of(data)..remove('remove_image_ids')),
          if (id != null) '_method': 'PATCH',
          if (id != null) 'edit_images': '1',
        });
        for (final (index, removed) in _removed.indexed) {
          form.fields.add(
            MapEntry('remove_image_ids[$index]', removed.toString()),
          );
        }
        for (final (index, image) in _images.indexed) {
          form.files.add(MapEntry('images[$index]', await imagePart(image)));
        }
        if (!mounted || !_current) return;
        await repo.accountData(
          id == null ? 'posts' : 'posts/$id',
          method: 'POST',
          cancel: _cancel,
          body: form,
          progress: (sent, total) {
            if (mounted && total > 0) setState(() => _progress = sent / total);
          },
        );
      }
      if (_draftKey != null) {
        try {
          await repo.storage.delete(key: _draftKey!);
        } catch (_) {
          /* Publication already succeeded. */
        }
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _error = socialError(error);
        });
      }
    }
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(sessionProvider);
    if (!_current) {
      return Scaffold(
        appBar: AppBar(title: const Text('Gist composer')),
        body: const BrandState(
          'Composer unavailable',
          'Open a new gist from your current account.',
        ),
      );
    }
    final audience = _audiences[_visibility] ?? _audiences['private']!;
    final editing = widget.post != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_close());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(editing ? 'Edit gist' : 'New gist'),
          leading: IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded),
            onPressed: _busy || _picking ? null : _close,
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                onPressed: _restoring || _busy || _picking || !_valid
                    ? null
                    : _save,
                child: Text(editing ? 'Save' : 'Post'),
              ),
            ),
          ],
        ),
        body: _restoring
            ? const LinearProgressIndicator(semanticsLabel: 'Restoring draft')
            : Column(
                children: [
                  if (_busy)
                    LinearProgressIndicator(
                      value: _progress,
                      semanticsLabel: 'Publishing',
                    ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SocialImage(
                              ((_identity?['photo'] as Json?)?['path'] ??
                                      _identity?['photo_path'])
                                  as String?,
                              avatar: true,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (_identity?['display_name']
                                      case final String name)
                                    Text(
                                      name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall,
                                    ),
                                  TextButton.icon(
                                    onPressed: _busy ? null : _chooseAudience,
                                    icon: Icon(audience.$3, size: 18),
                                    label: Text(audience.$1),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          initialValue: _text,
                          enabled: !_busy,
                          minLines: 5,
                          maxLines: null,
                          maxLength: _bodyLimit,
                          decoration: const InputDecoration(
                            hintText: "What's the gist today?",
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                          onChanged: (value) {
                            setState(() => _text = value);
                            _queueDraft();
                          },
                        ),
                        for (final image in items(widget.post?['images']))
                          if (recordId(image['id']) case final int id)
                            ListTile(
                              leading: SizedBox(
                                width: 54,
                                child: SocialImage(image['path'] as String?),
                              ),
                              title: Text(
                                _removed.contains(id)
                                    ? 'Marked for removal'
                                    : 'Published photo',
                              ),
                              trailing: IconButton(
                                tooltip: _removed.contains(id)
                                    ? 'Keep photo'
                                    : 'Remove published photo',
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                        if (!_removed.remove(id)) {
                                          _removed.add(id);
                                        } else if (_totalImages > _imageLimit) {
                                          _removed.add(id);
                                          _error = 'Remove a new photo before restoring this one.';
                                        }
                                      }),
                                icon: Icon(
                                  _removed.contains(id)
                                      ? Icons.undo
                                      : Icons.close,
                                ),
                              ),
                            ),
                        for (final image in _images)
                          ListTile(
                            leading: FutureBuilder(
                              future: image.readAsBytes(),
                              builder: (_, snapshot) => snapshot.hasData
                                  ? Image.memory(
                                      snapshot.data!,
                                      width: 54,
                                      height: 54,
                                      fit: BoxFit.cover,
                                      cacheWidth: 160,
                                    )
                                  : const Icon(Icons.image_outlined),
                            ),
                            title: Text(
                              image.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: IconButton(
                              tooltip: 'Remove image',
                              onPressed: _busy
                                  ? null
                                  : () => setState(() => _images.remove(image)),
                              icon: const Icon(Icons.close),
                            ),
                          ),
                        if (_error case final String error)
                          Text(
                            error,
                            style: const TextStyle(color: Brand.actionInk),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Gallery',
                            onPressed:
                                _picking || _busy || _totalImages >= _imageLimit
                                ? null
                                : () => _pick(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library_outlined),
                          ),
                          IconButton(
                            tooltip: 'Camera',
                            onPressed:
                                _picking || _busy || _totalImages >= _imageLimit
                                ? null
                                : () => _pick(ImageSource.camera),
                            icon: const Icon(Icons.photo_camera_outlined),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _text.trim().isNotEmpty && _savedDraft == _draft
                                  ? 'Draft saved'
                                  : '',
                              textAlign: TextAlign.end,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
