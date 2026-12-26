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
  }) : createdAt = createdAt ?? DateTime.now();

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
      };

  factory MessageModel.fromJson(Map<String, dynamic> json, {String? id}) {
    return MessageModel(
      id: id ?? (json['id'] ?? '').toString(),
      applicationId: (json['applicationId'] ?? '').toString(),
      senderId: (json['senderId'] ?? '').toString(),
      senderName: (json['senderName'] ?? '').toString(),
      text: (json['text'] ?? '').toString(),
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ?? DateTime.now(),
      read: json['read'] == true,
      kind: (json['kind'] ?? 'text').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      fileMime: (json['fileMime'] ?? '').toString(),
    );
  }
}