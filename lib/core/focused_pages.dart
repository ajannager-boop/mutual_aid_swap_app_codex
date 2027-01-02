import 'dart:async';

/// A deep link may point outside the first live page, or to a stale copy
/// retained by pagination. Only this listener sees the exact document.
/// Once it disappears or access is revoked, never fall back to a stale row.
Stream<List<T>> focusedPages<T extends Object>({
  required Stream<List<T>> pages,
  required Stream<T?> document,
  required String id,
  required String Function(T) idOf,
  bool requireConfirmation = false,
  Duration timeout = const Duration(seconds: 8),
}) =>
    Stream.multi((out) {
      List<T>? current;
      T? focus;
      var answered = false;
      void emit() {
        final rows = current;
        if (rows == null || !answered) return;
        final value = focus;
        out.add([
          if (value != null && idOf(value) == id) value,
          ...rows.where((row) => idOf(row) != id)
        ]);
      }

      void update(T? value) {
        answered = true;
        focus = value;
        emit();
      }

      void unavailable(Object error) {
        if (requireConfirmation) {
          answered = false;
          focus = null;
          out.addError(error);
        } else {
          update(null);
        }
      }

      final timer = Timer(timeout, () {
        if (!answered) unavailable(TimeoutException('Document not confirmed'));
      });
      final pageSub = pages.listen((rows) {
        current = rows;
        emit();
      }, onError: out.addError);
      final docSub = document.listen((value) {
        timer.cancel();
        update(value);
      }, onError: (Object error) {
        timer.cancel();
        unavailable(error);
      }, onDone: () {
        timer.cancel();
        if (!answered && !requireConfirmation) update(null);
      });
      out.onCancel = () async {
        timer.cancel();
        await Future.wait([pageSub.cancel(), docSub.cancel()]);
      };
    });
