import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import '../chat_file.dart';
import '../chat_presence.dart';
import '../lru_cache.dart';
import '../models/message_model.dart';
import 'message_repository.dart';

class MessageRepositoryImpl implements MessageRepository {
  final _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _messages(String applicationId) =>
      _db.collection('applications').doc(applicationId).collection('messages');

  @override
  Stream<List<MessageModel>> watchMessages(String applicationId,
      {int? limit}) {
    var query = _messages(applicationId).orderBy('createdAt', descending: true);
    if (limit != null) query = query.limit(limit);
    return query.snapshots().map((snap) => snap.docs
        .map((d) => MessageModel.fromJson(d.data(), id: d.id))
        .toList()
        .reversed
        .toList());
  }

  @override
  Future<void> sendMessage({
    required String applicationId,
    required String senderId,
    required String text,
  }) async {
    final doc = _messages(applicationId).doc();
    final message = MessageModel(
      id: doc.id,
      applicationId: applicationId,
      senderId: senderId,
      text: text,
    );
    await doc.set(message.toJson()
      ..remove('id')
      ..['createdAtTs'] = FieldValue.serverTimestamp());
  }

  // Bounded caches (entries + bytes) so a long thread cannot pin
  // unbounded decoded photo/file data in memory.
  static final _photoCache = LruCache<String, Uint8List?>(
    maxEntries: 24,
    maxBytes: 8 * 1024 * 1024,
    sizeOf: (b) => b?.length ?? 0,
  );
  static final _fileCache = LruCache<String, ChatFileData?>(
    maxEntries: 8,
    maxBytes: 6 * 1024 * 1024,
    sizeOf: (f) => f?.bytes.length ?? 0,
  );

  Future<void> _sendPhoto({
    required DocumentReference<Map<String, dynamic>> messageDoc,
    required MessageModel message,
    required String scope,
    required String scopeId,
    required Uint8List bytes,
  }) async {
    final batch = _db.batch();
    batch.set(
        messageDoc,
        message.toJson()
          ..remove('id')
          ..['createdAtTs'] = FieldValue.serverTimestamp());
    batch.set(_db.collection('chatPhotos').doc(message.id), {
      'senderId': message.senderId,
      'scope': scope,
      'scopeId': scopeId,
      'data': base64Encode(bytes),
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    _photoCache.put(message.id, bytes);
  }

  @override
  Future<void> sendPhotoMessage({
    required String applicationId,
    required String senderId,
    required Uint8List bytes,
  }) async {
    final doc = _messages(applicationId).doc();
    await _sendPhoto(
      messageDoc: doc,
      message: MessageModel(
          id: doc.id,
          applicationId: applicationId,
          senderId: senderId,
          text: '',
          kind: 'photo'),
      scope: 'application',
      scopeId: applicationId,
      bytes: bytes,
    );
  }

  @override
  Future<void> sendGroupPhotoMessage({
    required String requestId,
    required String senderId,
    required String senderName,
    required Uint8List bytes,
  }) async {
    final doc = _groupMessages(requestId).doc();
    await _sendPhoto(
      messageDoc: doc,
      message: MessageModel(
          id: doc.id,
          applicationId: requestId,
          senderId: senderId,
          senderName: senderName,
          text: '',
          kind: 'photo'),
      scope: 'group',
      scopeId: requestId,
      bytes: bytes,
    );
  }

  @override
  Future<Uint8List?> getChatPhoto(String messageId) async {
    if (_photoCache.containsKey(messageId)) return _photoCache.get(messageId);
    try {
      final snap =
          await _db.collection('chatPhotos').doc(messageId).get();
      final data = snap.data()?['data'] as String?;
      final bytes = data == null ? null : base64Decode(data);
      _photoCache.put(messageId, bytes);
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _sendFile({
    required DocumentReference<Map<String, dynamic>> messageDoc,
    required MessageModel message,
    required String scope,
    required String scopeId,
    required PickedChatFile file,
  }) async {
    final problem = validateChatFile(file.name, file.size);
    if (problem != null) throw problem;
    final batch = _db.batch();
    batch.set(
        messageDoc,
        message.toJson()
          ..remove('id')
          ..['createdAtTs'] = FieldValue.serverTimestamp());
    batch.set(_db.collection('chatFiles').doc(message.id), {
      'senderId': message.senderId,
      'scope': scope,
      'scopeId': scopeId,
      'name': file.name,
      'size': file.size,
      'mime': file.mime,
      'data': base64Encode(file.bytes),
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    _fileCache.put(message.id,
        ChatFileData(name: file.name, mime: file.mime, bytes: file.bytes));
  }

  @override
  Future<void> sendFileMessage({
    required String applicationId,
    required String senderId,
    required PickedChatFile file,
  }) async {
    final doc = _messages(applicationId).doc();
    await _sendFile(
      messageDoc: doc,
      message: MessageModel(
          id: doc.id,
          applicationId: applicationId,
          senderId: senderId,
          text: '',
          kind: 'file',
          fileName: file.name,
          fileSize: file.size,
          fileMime: file.mime),
      scope: 'application',
      scopeId: applicationId,
      file: file,
    );
  }

  @override
  Future<void> sendGroupFileMessage({
    required String requestId,
    required String senderId,
    required String senderName,
    required PickedChatFile file,
  }) async {
    final doc = _groupMessages(requestId).doc();
    await _sendFile(
      messageDoc: doc,
      message: MessageModel(
          id: doc.id,
          applicationId: requestId,
          senderId: senderId,
          senderName: senderName,
          text: '',
          kind: 'file',
          fileName: file.name,
          fileSize: file.size,
          fileMime: file.mime),
      scope: 'group',
      scopeId: requestId,
      file: file,
    );
  }

  @override
  Future<ChatFileData?> getChatFile(String messageId) async {
    if (_fileCache.containsKey(messageId)) return _fileCache.get(messageId);
    try {
      final snap = await _db.collection('chatFiles').doc(messageId).get();
      final data = snap.data();
      final raw = data?['data'] as String?;
      if (raw == null) {
        _fileCache.put(messageId, null);
        return null;
      }
      final bytes = base64Decode(raw);
      // Never hand back more than the cap, whatever is stored.
      if (bytes.length > kChatFileMaxBytes) return null;
      final name = sanitizeChatFileName((data?['name'] ?? '').toString());
      // MIME is re-derived from the allowlist, not trusted from
      // storage, so a tampered doc cannot relabel active content.
      final mime = chatFileMimeForName(name);
      if (mime == null) return null;
      final file = ChatFileData(name: name, mime: mime, bytes: bytes);
      _fileCache.put(messageId, file);
      return file;
    } catch (_) {
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>> _groupMessages(
          String requestId) =>
      _db.collection('requests').doc(requestId).collection('groupMessages');

  CollectionReference<Map<String, dynamic>> _communityMessages(
          String communityId) =>
      _db.collection('communities').doc(communityId).collection('messages');

  @override
  Stream<List<MessageModel>> watchCommunityMessages(String communityId,
      {int? limit}) {
    var query =
        _communityMessages(communityId).orderBy('createdAt', descending: true);
    if (limit != null) query = query.limit(limit);
    return query.snapshots().map((snap) => snap.docs
        .map((d) => MessageModel.fromJson(d.data(), id: d.id))
        .toList()
        .reversed
        .toList());
  }

  @override
  Future<void> sendCommunityMessage({
    required String communityId,
    required String senderId,
    required String senderName,
    required String text,
    bool pinned = false,
  }) async {
    final doc = _communityMessages(communityId).doc();
    final message = MessageModel(
      id: doc.id,
      applicationId: communityId,
      senderId: senderId,
      senderName: senderName,
      text: text,
      pinned: pinned,
    );
    await doc.set(message.toJson()
      ..remove('id')
      ..['createdAtTs'] = FieldValue.serverTimestamp());
  }

  @override
  Future<void> sendCommunityPhotoMessage({
    required String communityId,
    required String senderId,
    required String senderName,
    required Uint8List bytes,
  }) async {
    final doc = _communityMessages(communityId).doc();
    await _sendPhoto(
      messageDoc: doc,
      message: MessageModel(
          id: doc.id,
          applicationId: communityId,
          senderId: senderId,
          senderName: senderName,
          text: '',
          kind: 'photo'),
      scope: 'community',
      scopeId: communityId,
      bytes: bytes,
    );
  }

  @override
  Future<void> sendCommunityFileMessage({
    required String communityId,
    required String senderId,
    required String senderName,
    required PickedChatFile file,
  }) async {
    final doc = _communityMessages(communityId).doc();
    await _sendFile(
      messageDoc: doc,
      message: MessageModel(
          id: doc.id,
          applicationId: communityId,
          senderId: senderId,
          senderName: senderName,
          text: '',
          kind: 'file',
          fileName: file.name,
          fileSize: file.size,
          fileMime: file.mime),
      scope: 'community',
      scopeId: communityId,
      file: file,
    );
  }

  @override
  Future<void> setCommunityMessagePinned(
      String communityId, String messageId, bool pinned) async {
    await _communityMessages(communityId)
        .doc(messageId)
        .update({'pinned': pinned});
  }

  @override
  Future<void> deleteCommunityMessage(
      String communityId, String messageId) async {
    // Bytes first, best effort: a moderator deleting someone
    // else's photo message may not own the bytes doc (rules let
    // sender/admin delete it); the orphan stays members-only.
    try {
      await _db.collection('chatPhotos').doc(messageId).delete();
    } catch (_) {}
    try {
      await _db.collection('chatFiles').doc(messageId).delete();
    } catch (_) {}
    await _communityMessages(communityId).doc(messageId).delete();
  }

  @override
  Stream<List<MessageModel>> watchGroupMessages(String requestId,
      {int? limit}) {
    var query =
        _groupMessages(requestId).orderBy('createdAt', descending: true);
    if (limit != null) query = query.limit(limit);
    return query.snapshots().map((snap) => snap.docs
        .map((d) => MessageModel.fromJson(d.data(), id: d.id))
        .toList()
        .reversed
        .toList());
  }

  @override
  Future<void> sendGroupMessage({
    required String requestId,
    required String senderId,
    required String senderName,
    required String text,
  }) async {
    final doc = _groupMessages(requestId).doc();
    final message = MessageModel(
      id: doc.id,
      applicationId: requestId,
      senderId: senderId,
      senderName: senderName,
      text: text,
    );
    await doc.set(message.toJson()
      ..remove('id')
      ..['createdAtTs'] = FieldValue.serverTimestamp());
  }

  // ---- Presence (typing + read receipts) ----
  CollectionReference<Map<String, dynamic>> _chatPresence(
          String applicationId) =>
      _db.collection('applications').doc(applicationId).collection('presence');

  CollectionReference<Map<String, dynamic>> _groupPresence(String requestId) =>
      _db.collection('requests').doc(requestId).collection('groupPresence');

  Stream<List<ChatPresence>> _watchPresence(
      CollectionReference<Map<String, dynamic>> col) {
    return col.limit(60).snapshots().map((snap) => snap.docs
        .map((d) => ChatPresence.fromJson(d.data(), uid: d.id))
        .toList());
  }

  @override
  Stream<List<ChatPresence>> watchChatPresence(String applicationId) =>
      _watchPresence(_chatPresence(applicationId));

  @override
  Stream<List<ChatPresence>> watchGroupPresence(String requestId) =>
      _watchPresence(_groupPresence(requestId));

  Future<void> _writePresence(
    CollectionReference<Map<String, dynamic>> col,
    String uid,
    String name, {
    bool? typing,
    bool read = false,
  }) async {
    if (uid.isEmpty) return;
    try {
      await col.doc(uid).set({
        'name': name,
        if (typing != null)
          'typingUntil': typing
              ? Timestamp.fromDate(DateTime.now().add(kTypingWindow))
              : Timestamp.fromDate(DateTime.now()),
        if (read) 'lastReadAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      // Presence is best-effort; never block chat on it.
    }
  }

  @override
  Future<void> setChatTyping(
          String applicationId, String uid, String name, bool typing) =>
      _writePresence(_chatPresence(applicationId), uid, name, typing: typing);

  @override
  Future<void> setGroupTyping(
          String requestId, String uid, String name, bool typing) =>
      _writePresence(_groupPresence(requestId), uid, name, typing: typing);

  @override
  Future<void> markChatReadPresence(
          String applicationId, String uid, String name) =>
      _writePresence(_chatPresence(applicationId), uid, name, read: true);

  @override
  Future<void> markGroupReadPresence(
          String requestId, String uid, String name) =>
      _writePresence(_groupPresence(requestId), uid, name, read: true);
}
