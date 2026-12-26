import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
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

  static final Map<String, Uint8List?> _photoCache = {};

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
    _photoCache[message.id] = bytes;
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
    if (_photoCache.containsKey(messageId)) return _photoCache[messageId];
    try {
      final snap =
          await _db.collection('chatPhotos').doc(messageId).get();
      final data = snap.data()?['data'] as String?;
      final bytes = data == null ? null : base64Decode(data);
      if (_photoCache.length > 40) _photoCache.clear();
      _photoCache[messageId] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>> _groupMessages(
          String requestId) =>
      _db.collection('requests').doc(requestId).collection('groupMessages');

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
}
