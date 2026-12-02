import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

String voiceDuration(Duration duration) {
  final seconds = duration.inSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class VoiceDraftSheet extends StatefulWidget {
  const VoiceDraftSheet({
    super.key,
    required this.limit,
    required this.maxBytes,
    required this.revocation,
  });

  final Duration limit;
  final int maxBytes;
  final ValueNotifier<bool> revocation;

  @override
  State<VoiceDraftSheet> createState() => _VoiceDraftSheetState();
}

class _VoiceDraftSheetState extends State<VoiceDraftSheet> {
  final _recorder = AudioRecorder();
  final _elapsed = Stopwatch();
  late final AppLifecycleListener _lifecycle;
  Directory? _folder;
  Timer? _timer;
  Uint8List? _draft;
  String? _error;
  bool _recording = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.revocation.addListener(_closeRevokedDraft);
    _lifecycle = AppLifecycleListener(
      onPause: () {
        if (_recording && !_busy) unawaited(_stop());
      },
    );
  }

  void _closeRevokedDraft() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) {
          setState(
            () => _error = 'Allow microphone access in Settings to record.',
          );
        }
        return;
      }
      if (!mounted) return;
      final root = await getTemporaryDirectory();
      final folder = await root.createTemp('gistkora-voice-');
      if (!mounted) {
        await folder.delete(recursive: true);
        return;
      }
      _folder = folder;
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          numChannels: 1,
          bitRate: 48000,
          sampleRate: 24000,
        ),
        path: '${folder.path}/draft.m4a',
      );
      if (!mounted) return;
      _elapsed
        ..reset()
        ..start();
      _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (_elapsed.elapsed >=
            widget.limit - const Duration(milliseconds: 350)) {
          unawaited(_stop());
        } else {
          setState(() {});
        }
      });
      setState(() => _recording = true);
    } catch (_) {
      await _removeDraftFile();
      if (mounted) {
        setState(() => _error = 'Could not start recording. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    _timer?.cancel();
    _elapsed.stop();
    setState(() => _busy = true);
    try {
      final path = await _recorder.stop();
      if (path == null) throw const FormatException();
      final file = File(path);
      final length = await file.length();
      if (length == 0 || length > widget.maxBytes) {
        throw const FormatException();
      }
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _draft = bytes);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not save the recording. Try a shorter voice note.',
        );
      }
    } finally {
      await _removeDraftFile();
      if (mounted) {
        setState(() {
          _recording = false;
          _busy = false;
        });
      }
    }
  }

  Future<void> _removeDraftFile() async {
    final folder = _folder;
    _folder = null;
    try {
      await folder?.delete(recursive: true);
    } on FileSystemException {
      // The OS can still clear its temporary cache.
    }
  }

  Future<void> _disposeRecording() async {
    try {
      await _recorder.dispose();
    } catch (_) {
      // The platform recorder may already have been released.
    } finally {
      await _removeDraftFile();
    }
  }

  @override
  void dispose() {
    widget.revocation.removeListener(_closeRevokedDraft);
    _lifecycle.dispose();
    _timer?.cancel();
    unawaited(_disposeRecording());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Voice note', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_draft case final bytes?) ...[
            VoicePlayback(duration: _elapsed.elapsed, load: (_) async => bytes),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(bytes),
              child: const Text('Send voice note'),
            ),
            TextButton(
              onPressed: () => setState(() => _draft = null),
              child: const Text('Discard recording'),
            ),
          ] else ...[
            Text(
              _recording
                  ? 'Recording: ${voiceDuration(_elapsed.elapsed)}'
                  : 'Maximum length ${voiceDuration(widget.limit)}',
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : _recording
                  ? _stop
                  : _start,
              icon: Icon(_recording ? Icons.stop_rounded : Icons.mic_rounded),
              label: Text(_recording ? 'Stop and preview' : 'Record'),
            ),
          ],
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    ),
  );
}

class VoicePlayback extends StatefulWidget {
  const VoicePlayback({
    super.key,
    required this.duration,
    required this.load,
    this.color,
    this.onActive,
  });

  final Duration duration;
  final Future<Uint8List> Function(CancelToken) load;
  final Color? color;
  final ValueChanged<bool>? onActive;

  @override
  State<VoicePlayback> createState() => _VoicePlaybackState();
}

class _VoicePlaybackState extends State<VoicePlayback> {
  final _player = AudioPlayer();
  late final StreamSubscription<void> _complete;
  late final AppLifecycleListener _lifecycle;
  bool _busy = false;
  bool _playing = false;
  bool _failed = false;
  int _request = 0;
  CancelToken? _cancel;

  @override
  void initState() {
    super.initState();
    _complete = _player.onPlayerComplete.listen((_) {
      widget.onActive?.call(false);
      if (mounted) setState(() => _playing = false);
    });
    _lifecycle = AppLifecycleListener(
      onPause: () {
        _request++;
        widget.onActive?.call(false);
        _cancel?.cancel();
        unawaited(_player.stop());
        if (mounted) {
          setState(() {
            _busy = false;
            _playing = false;
          });
        }
      },
    );
  }

  Future<void> _toggle() async {
    final request = ++_request;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      if (_playing) {
        await _player.stop();
        widget.onActive?.call(false);
        if (mounted) setState(() => _playing = false);
      } else {
        widget.onActive?.call(true);
        final bytes = await widget.load(_cancel = CancelToken());
        if (!mounted || request != _request) return;
        await _player.play(BytesSource(bytes, mimeType: 'audio/mp4'));
        if (mounted && request == _request) setState(() => _playing = true);
      }
    } catch (_) {
      widget.onActive?.call(false);
      if (mounted && request == _request) setState(() => _failed = true);
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    widget.onActive?.call(false);
    _lifecycle.dispose();
    _cancel?.cancel();
    unawaited(_complete.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        color: widget.color,
        tooltip: _playing
            ? 'Stop voice note'
            : _failed
            ? 'Retry voice note'
            : 'Play voice note',
        onPressed: _busy ? null : _toggle,
        icon: Icon(_playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
      ),
      Flexible(
        child: Text(
          _busy
              ? 'Loading audio...'
              : _failed
              ? 'Audio unavailable'
              : voiceDuration(widget.duration),
          style: TextStyle(color: widget.color),
        ),
      ),
    ],
  );
}
