import 'dart:typed_data';

import '../chat_file.dart';
import '../chat_presence.dart';
import '../models/message_model.dart';

/// Chat is scoped to one application (one accepted connection), never
/// to the listing itself, so different applicants never share a thread.
abstract class MessageRepository {
  Stream<List<MessageModel>> watchMessages(String applicationId, {int? limit});
  Future<void> sendMessage({
    required String applicationId,
    required String senderId,
    required String text,
  });

  /// Group-activity chat: one thread per listing, visible to the
  /// organizer and accepted participants only (rules enforce via
  /// the listing's participants list).
  /// Photo message: bytes (recompressed JPEG, <=300 KB) stored
  /// separately in chatPhotos/{messageId}; message doc carries
  /// only kind='photo'. Written atomically with the message.
  Future<void> sendPhotoMessage({
    required String applicationId,
    required String senderId,
    required Uint8List bytes,
  });
  Future<void> sendGroupPhotoMessage({
    required String requestId,
    required String senderId,
    required String senderName,
    required Uint8List bytes,
  });
  Future<Uint8List?> getChatPhoto(String messageId);

  /// Small file message (<=700 KB, allowlisted types): bytes in
  /// chatFiles/{messageId}, metadata on the message doc, written
  /// atomically. See core/chat_file.dart for the caps.
  Future<void> sendFileMessage({
    required String applicationId,
    required String senderId,
    required PickedChatFile file,
  });
  Future<void> sendGroupFileMessage({
    required String requestId,
    required String senderId,
    required String senderName,
    required PickedChatFile file,
  });
  Future<ChatFileData?> getChatFile(String messageId);

  Stream<List<MessageModel>> watchGroupMessages(String requestId, {int? limit});

  // Typing indicator + read receipts (see chat_presence.dart).
  // Writes are best-effort and only happen when the user's
  // presence privacy toggle is on.
  Stream<List<ChatPresence>> watchChatPresence(String applicationId);
  Stream<List<ChatPresence>> watchGroupPresence(String requestId);
  Future<void> setChatTyping(
      String applicationId, String uid, String name, bool typing);
  Future<void> setGroupTyping(
      String requestId, String uid, String name, bool typing);
  Future<void> markChatReadPresence(
      String applicationId, String uid, String name);
  Future<void> markGroupReadPresence(
      String requestId, String uid, String name);
  Future<void> sendGroupMessage({
    required String requestId,
    required String senderId,
    required String senderName,
    required String text,
  });

  // Community chat: one thread per community, members only
  // (communities/{id}/messages; photo/file bytes reuse
  // chatPhotos/chatFiles with scope 'community'). Pinned
  // messages are owner/moderator announcements. Unread state is
  // the per-user readState marker communityThreadKey(id), see
  // PersonalRepository.markRead.
  Stream<List<MessageModel>> watchCommunityMessages(String communityId,
      {int? limit});
  Future<void> sendCommunityMessage({
    required String communityId,
    required String senderId,
    required String senderName,
    required String text,
    bool pinned = false,
  });
  Future<void> sendCommunityPhotoMessage({
    required String communityId,
    required String senderId,
    required String senderName,
    required Uint8List bytes,
  });
  Future<void> sendCommunityFileMessage({
    required String communityId,
    required String senderId,
    required String senderName,
    required PickedChatFile file,
  });

  /// Owner/moderator pin/unpin (rules enforce).
  Future<void> setCommunityMessagePinned(
      String communityId, String messageId, bool pinned);

  /// Sender, community owner/moderator or admin (rules enforce).
  /// Photo/file bytes are removed best effort.
  Future<void> deleteCommunityMessage(String communityId, String messageId);
}
