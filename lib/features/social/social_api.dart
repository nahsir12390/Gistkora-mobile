import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/network.dart';
import '../../design/brand.dart';
import '../auth/session.dart';

final relationshipRevision = NotifierProvider<RelationshipRevision, int>(
  RelationshipRevision.new,
);

class RelationshipRevision extends Notifier<int> {
  @override
  int build() => 0;
  void changed() => state++;
}

final networkRevision = NotifierProvider<RelationshipRevision, int>(
  RelationshipRevision.new,
);

final notificationRevision = NotifierProvider<RelationshipRevision, int>(
  RelationshipRevision.new,
);

final datingRevision = NotifierProvider<RelationshipRevision, int>(
  RelationshipRevision.new,
);

typedef Json = Map<String, dynamic>;
List<Json> items(Object? value) =>
    (value as List? ?? []).whereType<Json>().toList();
int? recordId(Object? value) => int.tryParse(value.toString());

final socialData = FutureProvider.autoDispose.family<Json, String>((ref, path) {
  ref.watch(sessionProvider);
  ref.watch(relationshipRevision);
  if ((path.startsWith('me/') && path != 'me/profile') ||
      path.endsWith('/relationship')) {
    ref.watch(networkRevision);
  }
  final token = CancelToken();
  ref.onDispose(token.cancel);
  return ref
      .watch(authRepositoryProvider)
      .accountData(path, cancel: token, list: path == 'interests');
}, retry: (_, _) => null);

final protectedMedia = FutureProvider.autoDispose.family<Uint8List, String>((
  ref,
  path,
) {
  ref.watch(sessionProvider);
  ref.watch(relationshipRevision);
  if (path.contains('/dating/')) ref.watch(datingRevision);
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return ref.watch(authRepositoryProvider).accountImage(path, cancel);
}, retry: (_, _) => null);

class SocialImage extends ConsumerWidget {
  const SocialImage(
    this.path, {
    super.key,
    this.avatar = false,
    this.avatarSize = 44,
  });
  final String? path;
  final bool avatar;
  final double avatarSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fallback = Icon(avatar ? Icons.person_outline : Icons.image_outlined);
    final state = path == null ? null : ref.watch(protectedMedia(path!));
    final bytes = state == null || state.isLoading || state.hasError
        ? null
        : state.value;
    final image = bytes == null || bytes.isEmpty
        ? fallback
        : Image.memory(
            bytes,
            fit: BoxFit.cover,
            cacheWidth: avatar ? 160 : 900,
            errorBuilder: (_, _, _) => fallback,
          );
    return avatar
        ? CircleAvatar(
            radius: avatarSize / 2,
            backgroundColor: Brand.lavender,
            child: ClipOval(
              child: SizedBox.square(dimension: avatarSize, child: image),
            ),
          )
        : AspectRatio(
            aspectRatio: 4 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ColoredBox(color: Brand.blush, child: image),
            ),
          );
  }
}

String socialError(Object error) => error is ApiFailure
    ? error.message
    : 'Something went wrong. Please try again.';

void socialMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirmAction(BuildContext context, String label) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> composeConnectionIntroduction(BuildContext context) {
  var introduction = '';
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Send a connection request'),
      content: TextField(
        decoration: const InputDecoration(
          labelText: 'Introduction (optional)',
          hintText: 'Say what made you want to connect',
        ),
        maxLength: 240,
        minLines: 2,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (value) => introduction = value.trim(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, introduction),
          child: const Text('Send request'),
        ),
      ],
    ),
  );
}

Future<String?> reportReason(BuildContext context) => showDialog<String>(
  context: context,
  builder: (context) => SimpleDialog(
    title: const Text('Why are you reporting this?'),
    children: [
      for (final (value, label) in [
        ('harassment', 'Harassment'),
        ('suspected_underage', 'Suspected underage'),
        ('impersonation', 'Impersonation'),
        ('spam', 'Spam'),
        ('hate_speech', 'Hate speech'),
        ('safety_other', 'Another safety concern'),
      ])
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, value),
          child: Text(label),
        ),
    ],
  ),
);

Future<MultipartFile> imagePart(XFile image) async =>
    MultipartFile.fromBytes(await image.readAsBytes(), filename: image.name);
