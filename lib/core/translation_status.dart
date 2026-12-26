import 'package:flutter/foundation.dart';

/// Observable on-device translation state, shared by the inline
/// "translating / downloading model" hints and the Settings status
/// card. ML Kit model downloads expose no percentage, so mobile
/// shows an indeterminate progress state; Chrome's Translator API
/// reports real download progress, carried in [progress].
enum TranslationPhase {
  idle,
  ready,
  downloading,
  translating,
  offline,
  unavailable,
  failed,
}

class TranslationStatus {
  final TranslationPhase phase;

  /// Language whose model is downloading ('' when not applicable).
  final String languageCode;

  /// 0..1 download progress where the platform reports it (web).
  final double? progress;

  const TranslationStatus(this.phase,
      {this.languageCode = '', this.progress});

  static const idle = TranslationStatus(TranslationPhase.idle);

  @override
  bool operator ==(Object other) =>
      other is TranslationStatus &&
      other.phase == phase &&
      other.languageCode == languageCode &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(phase, languageCode, progress);
}

/// Single app-wide status. Last writer wins: concurrent card
/// translations share one model download, so one status is honest.
abstract final class TranslationStatusCenter {
  static final ValueNotifier<TranslationStatus> notifier =
      ValueNotifier<TranslationStatus>(TranslationStatus.idle);

  static TranslationStatus get current => notifier.value;

  static void set(TranslationStatus status) {
    if (notifier.value != status) notifier.value = status;
  }

  static void downloading(String languageCode, {double? progress}) {
    set(TranslationStatus(TranslationPhase.downloading,
        languageCode: languageCode, progress: progress));
  }
}

/// Why a translation attempt ended the way it did. The UI shows a
/// retry affordance only for [offline]/[failed] (and an unavailable
/// note on detail surfaces) — never for same-language text.
enum TranslationOutcome {
  translated,
  sameLanguage,
  undetected,
  unavailable,
  offline,
  failed,
  skipped,
}

/// Per-language model state for the Settings list.
enum ModelState {
  downloaded,
  notDownloaded,
  downloading,
  available,
  downloadable,
  unavailable,
  unknown,
}

class LanguageModelStatus {
  final String code;
  final ModelState state;
  const LanguageModelStatus(this.code, this.state);
}
