import 'dart:async';

/// A live, ordered page. The cursor includes the document ID even for ties.
class Slice<T> {
  final List<T> rows;
  final Object? cursor;
  final bool confirmed;
  const Slice(this.rows, this.cursor, {this.confirmed = true});
}

class LoadedRows<T> {
  final List<T> rows;
  final bool complete, loading, failed;
  final void Function()? next;
  const LoadedRows(this.rows,
      {required this.complete,
      this.loading = false,
      this.failed = false,
      this.next});
}

const historyPageSize = 50;

/// Keep a live subscription only for each requested slice. If a boundary
/// moves, reconnect its successors from the new cursor. Never page from cache.
Stream<LoadedRows<T>> livePages<T>({
  required Stream<Slice<T>> Function(Object? after) read,
  required String Function(T) id,
}) {
  final pages = <Slice<T>>[];
  final subs = <int, StreamSubscription<Slice<T>>>{};
  final epochs = <int, Object>{};
  var wanted = 1;
  int? failed;
  var stopped = false;
  late final StreamController<LoadedRows<T>> out;
  late void Function(int) start;

  void discard(int index) {
    for (final i in epochs.keys.where((i) => i >= index).toList()) {
      epochs.remove(i);
      subs.remove(i)?.cancel();
    }
    if (pages.length > index) pages.removeRange(index, pages.length);
    failed = null;
  }

  void emit() {
    if (stopped || pages.isEmpty) return;
    final confirmed = pages.every((p) => p.confirmed);
    final complete = confirmed && pages.last.cursor == null && failed == null;
    final busy = !complete && failed == null && pages.length < wanted;
    final unique = {
      for (final p in pages)
        for (final row in p.rows) id(row): row
    };
    final count = pages.length;
    final token = epochs[count - 1];
    out.add(LoadedRows(unique.values.toList(),
        complete: complete,
        loading: busy,
        failed: failed != null,
        next: complete || busy || !confirmed
            ? null
            : () {
                if (stopped ||
                    count != pages.length ||
                    token != epochs[count - 1] ||
                    (failed == null && wanted != count)) {
                  return;
                }
                if (failed != null) {
                  final i = failed!;
                  discard(i);
                  start(i);
                } else if (wanted == count) {
                  wanted++;
                  start(count);
                }
                emit();
              }));
  }

  start = (i) {
    final token = epochs[i] = Object();
    final cursor = i == 0 ? null : pages[i - 1].cursor;
    subs[i] = read(cursor).listen((slice) {
      if (stopped || epochs[i] != token) return;
      if (pages.length == i) {
        pages.add(slice);
      } else {
        final old = pages[i];
        if (old.confirmed && !slice.confirmed) {
          pages[i] = Slice(old.rows, old.cursor, confirmed: false);
          emit();
          return;
        }
        if (old.cursor != slice.cursor) discard(i + 1);
        pages[i] = slice;
      }
      if (slice.confirmed &&
          slice.cursor != null &&
          i + 1 < wanted &&
          failed == null &&
          !epochs.containsKey(i + 1)) {
        start(i + 1);
      }
      emit();
    }, onError: (Object error, StackTrace stack) {
      if (stopped || epochs[i] != token) return;
      if (i == 0) {
        discard(0);
        out.addError(error, stack);
        return;
      }
      discard(i);
      failed = i;
      emit();
    });
  };
  out = StreamController<LoadedRows<T>>(
      onListen: () => start(0),
      onCancel: () {
        stopped = true;
        discard(0);
      });
  return out.stream;
}

Stream<LoadedRows<T>> localPages<T>(
    Stream<void> changes,
    Iterable<T> Function() rows,
    String Function(T) id,
    DateTime Function(T) time) {
  Stream<Slice<T>> read(Object? cursor) async* {
    Slice<T> current() {
      final sorted = rows().toList()
        ..sort((a, b) {
          final order = time(b).compareTo(time(a));
          return order == 0 ? id(b).compareTo(id(a)) : order;
        });
      final start =
          cursor == null ? 0 : sorted.indexWhere((r) => id(r) == cursor) + 1;
      final page = sorted.skip(start).take(historyPageSize).toList();
      return Slice(page, page.length < historyPageSize ? null : id(page.last));
    }

    yield current();
    await for (final _ in changes) {
      yield current();
    }
  }

  return livePages(read: read, id: id);
}
