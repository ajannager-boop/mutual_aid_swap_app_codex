import '../model_parse.dart';

class MessageModel {
  final String id;
  final String applicationId;
  final String senderId;
  final String senderName;
  final String text;
  final DateTime createdAt;
  final bool read;

  /// 'text', 'photo' or 'file'. Photo bytes live in
  /// chatPhotos/{id} and file bytes in chatFiles/{id}, never in
  /// the message doc, so streams stay light. File messages carry
  /// only the metadata below.
  final String kind;
  final String fileName;
  final int fileSize;
  final String fileMime;

  /// Community chat only: owner/moderator pinned announcement.
  /// Stored only when true so application/group message documents
  /// keep their exact rules-validated shape.
  final bool pinned;
  bool get isPhoto => kind == 'photo';
  bool get isFile => kind == 'file';

  MessageModel({
    required this.id,
    this.applicationId = '',
    required this.senderId,
    this.senderName = '',
    required this.text,
    DateTime? createdAt,
    this.read = false,
    this.kind = 'text',
    this.fileName = '',
    this.fileSize = 0,
    this.fileMime = '',
    this.pinned = false,
  }) : createdAt = createdAt ?? DateTime.now();

  MessageModel copyWith({bool? pinned, String? senderName}) => MessageModel(
        id: id,
        applicationId: applicationId,
        senderId: senderId,
        senderName: senderName ?? this.senderName,
        text: text,
        createdAt: createdAt,
        read: read,
        kind: kind,
        fileName: fileName,
        fileSize: fileSize,
        fileMime: fileMime,
        pinned: pinned ?? this.pinned,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'applicationId': applicationId,
        'senderId': senderId,
        'senderName': senderName,
        'text': text,
        'createdAt': createdAt.toIso8601String(),
        'read': read,
        'kind': kind,
        if (kind == 'file') 'fileName': fileName,
        if (kind == 'file') 'fileSize': fileSize,
        if (kind == 'file') 'fileMime': fileMime,
        if (pinned) 'pinned': true,
      };

  factory MessageModel.fromJson(Map<String, dynamic> json, {String? id}) {
    return MessageModel(
      id: id ?? parseString(json['id']),
      applicationId: parseString(json['applicationId']),
      senderId: parseString(json['senderId']),
      senderName: parseString(json['senderName']),
      text: parseString(json['text']),
      createdAt: parseDate(json['createdAt']),
      read: parseBool(json['read']),
      kind: switch (parseString(json['kind'], 'text')) {
        'photo' => 'photo',
        'file' => 'file',
        _ => 'text',
      },
      fileName: parseString(json['fileName']),
      fileSize: parseInt(json['fileSize']),
      fileMime: parseString(json['fileMime']),
      pinned: parseBool(json['pinned']),
    );
  }
}
