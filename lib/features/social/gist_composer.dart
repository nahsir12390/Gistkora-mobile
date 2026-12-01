import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../auth/session.dart';
import 'social_api.dart';

class GistComposer extends ConsumerStatefulWidget {
  const GistComposer(this.limits, {super.key, this.post});
  final Json limits;
  final Json? post;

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
      _draftToken = token;
      _draftKey = key;
      if (raw != null) {
        final draft = jsonDecode(raw) as Map;
        _text = draft['body'] as String? ?? '';
        final visibility = draft['visibility'];
        if (['private', 'connections', 'public'].contains(visibility)) {
          _visibility = visibility as String;
        }
      }
    } catch (_) {
      if (mounted) _error = 'Could not restore your saved draft.';
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  void _queueDraft() {
    if (_draftKey == null || _draftToken == null || widget.post != null) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 350), _persistDraft);
  }

  void _persistDraft() {
    if (!mounted || _draftKey == null || _draftToken == null) return;
    final repo = ref.read(authRepositoryProvider);
    final key = _draftKey!;
    final token = _draftToken;
    final payload = jsonEncode({'body': _text, 'visibility': _visibility});
    _draftWrites = _draftWrites
        .then((_) async {
          if (await repo.storage.read(key: AuthRepository.key) == token) {
            await repo.storage.write(key: key, value: payload);
          }
        })
        .catchError((Object error) {
          if (mounted) {
            setState(
              () => _error = 'Could not automatically save your text draft.',
            );
          }
        });
  }

  Future<void> _keepDraft() async {
    if (_busy || _draftKey == null) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(authRepositoryProvider);
      _draftTimer?.cancel();
      await _draftWrites;
      final profile = await repo.accountData('me/profile');
      if (_draftKey != 'gist_draft_v1_${recordId(profile['user_id'])}') {
        throw StateError('Account changed');
      }
      await repo.storage.write(
        key: _draftKey!,
        value: jsonEncode({'body': _text, 'visibility': _visibility}),
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save your draft. Try again.';
        });
      }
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
    if (_busy || _picking || !_valid) return;
    setState(() {
      _busy = true;
      _error = null;
      _progress = _images.isEmpty ? null : 0;
    });
    try {
      final repo = ref.read(authRepositoryProvider);
      _draftTimer?.cancel();
      await _draftWrites;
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
  Widget build(BuildContext context) => _restoring
      ? const AlertDialog(content: LinearProgressIndicator())
      : PopScope(
          canPop: !_busy,
          child: AlertDialog(
            title: Text(widget.post == null ? 'Share a gist' : 'Edit gist'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      initialValue: _text,
                      enabled: !_busy,
                      minLines: 2,
                      maxLines: 5,
                      maxLength: _bodyLimit,
                      decoration: const InputDecoration(labelText: 'Your gist'),
                      onChanged: (value) {
                        setState(() => _text = value);
                        _queueDraft();
                      },
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: _visibility,
                      decoration: const InputDecoration(
                        labelText: 'Who can see this',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'private',
                          child: Text('Only me'),
                        ),
                        DropdownMenuItem(
                          value: 'connections',
                          child: Text('My connections'),
                        ),
                        DropdownMenuItem(
                          value: 'public',
                          child: Text('Everyone'),
                        ),
                      ],
                      onChanged: _busy
                          ? null
                          : (value) {
                              if (value != null) {
                                setState(() => _visibility = value);
                                _queueDraft();
                              }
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
                              _removed.contains(id) ? Icons.undo : Icons.close,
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
                    Wrap(
                      children: [
                        TextButton.icon(
                          onPressed:
                              _picking || _busy || _totalImages >= _imageLimit
                              ? null
                              : () => _pick(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text('Gallery'),
                        ),
                        TextButton.icon(
                          onPressed:
                              _picking || _busy || _totalImages >= _imageLimit
                              ? null
                              : () => _pick(ImageSource.camera),
                          icon: const Icon(Icons.photo_camera_outlined),
                          label: const Text('Camera'),
                        ),
                      ],
                    ),
                    if (_busy)
                      LinearProgressIndicator(
                        value: _progress,
                        semanticsLabel: 'Publishing',
                      ),
                    if (_error != null) Text(_error!),
                  ],
                ),
              ),
            ),
            actions: [
              if (widget.post == null && _draftKey != null)
                TextButton(
                  onPressed: _busy ? null : _keepDraft,
                  child: const Text('Save text draft'),
                ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () async {
                        if (_text.trim().isNotEmpty || _images.isNotEmpty) {
                          if (!await confirmAction(
                                context,
                                'Close composer? Your text draft may be saved automatically. Unpublished photos will not be kept.',
                              ) ||
                              !mounted) {
                            return;
                          }
                        }
                        if (context.mounted) Navigator.pop(context);
                      },
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: _busy || _picking || !_valid ? null : _save,
                child: Text(widget.post == null ? 'Post' : 'Save'),
              ),
            ],
          ),
        );
}
