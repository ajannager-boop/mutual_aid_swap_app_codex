import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'constants.dart';
import 'rate_limiter.dart';

/// In-app feedback, adapted from Çetele's FeedbackSender.
///
/// Posts to the same Formspree form Çetele uses, so feedback lands in
/// Ercan's mailbox; the subject carries "[Elver]" to tell the two apps
/// apart. No recipient address is ever shown in the UI. If the post
/// fails the screen offers a mailto fallback.
class FeedbackSender {
  static const String endpoint = 'https://formspree.io/f/mljnblzk';

  /// Generous: real feedback is rare, spam is not.
  static const limit = RateLimitWindow(5, Duration(days: 1));

  /// Form fields, mirroring Çetele's sender (category/name/message/
  /// device/_subject) plus optional reply email.
  static Map<String, String> buildFields({
    required String categoryLabel,
    required String name,
    required String email,
    required String message,
    required String deviceInfo,
  }) {
    return {
      'app': 'Elver',
      'category': categoryLabel,
      'name': name,
      if (email.isNotEmpty) 'email': email,
      'message': message,
      'device': deviceInfo,
      '_subject': '[Elver] $categoryLabel',
    };
  }

  static String deviceInfo(String languageCode) {
    final platform = kIsWeb ? 'Web' : defaultTargetPlatform.name;
    return 'Elver $kAppVersion · $platform · $languageCode';
  }

  /// Returns true when Formspree accepted the submission.
  static Future<bool> send({
    required String categoryLabel,
    required String name,
    required String email,
    required String message,
    required String languageCode,
    http.Client? client,
  }) async {
    if (!await RateLimiter.tryAcquire('feedback', limit)) return false;
    final fields = buildFields(
      categoryLabel: categoryLabel,
      name: name,
      email: email,
      message: message,
      deviceInfo: deviceInfo(languageCode),
    );
    try {
      final response = await (client ?? http.Client())
          .post(
            Uri.parse(endpoint),
            headers: const {'Accept': 'application/json'},
            body: fields,
          )
          .timeout(const Duration(seconds: 10));
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    }
  }
}
