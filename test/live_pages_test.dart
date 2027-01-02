import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/live_pages.dart';
import 'package:mutual_aid_swap_app/core/pagination.dart';

void main() {
  test('failure keeps the first page and retries only the failed cursor',
      () async {
    final requests = <Object?>[];
    final out = StreamIterator(livePages<int>(
        id: (n) => '$n',
        read: (cursor) {
          requests.add(cursor);
          if (cursor == null) return Stream.value(const Slice([3, 2], 2));
          if (requests.length == 2) return Stream.error(StateError('offline'));
          return Stream.value(const Slice([2, 1], null));
        }));
    expect(await out.moveNext(), isTrue);
    final load = out.current.next!;
    load();
    load();
    await out.moveNext();
    expect(out.current.loading, isTrue);
    await out.moveNext();
    expect(out.current.failed, isTrue);
    expect(out.current.rows, [3, 2]);
    out.current.next!();
    await out.moveNext();
    await out.moveNext();
    expect(out.current.rows, [3, 2, 1]);
    expect(out.current.complete, isTrue);
    expect(requests, [null, 2, 2]);
    await out.cancel();
  });
  test(
      'cache cannot establish a boundary and a moving cursor rebinds its successor',
      () async {
    final head = StreamController<Slice<int>>();
    final requests = <Object?>[];
    final out = StreamIterator(livePages<int>(
        id: (n) => '$n',
        read: (cursor) {
          requests.add(cursor);
          if (cursor == null) return head.stream;
          return Stream.value(
              Slice([for (int i = (cursor as int) - 1; i >= 1; i--) i], null));
        }));
    head.add(const Slice([3], null, confirmed: false));
    await out.moveNext();
    expect(out.current.complete, isFalse);
    expect(out.current.next, isNull);
    head.add(const Slice([3, 2], 2));
    await out.moveNext();
    out.current.next!();
    await out.moveNext();
    await out.moveNext();
    expect(out.current.rows, [3, 2, 1]);
    head.add(const Slice([4, 3], 3));
    await out.moveNext();
    await out.moveNext();
    expect(out.current.rows, [4, 3, 2, 1]);
    expect(requests, [null, 2, 3]);
    await out.cancel();
    await head.close();
  });
  test('201 tied rows request 50 at a time and never repeat earlier reads',
      () async {
    final reads = <int>[];
    final out = StreamIterator(livePages<int>(
        id: (n) => '$n',
        read: (cursor) {
          final last = cursor as int? ?? 202;
          final rows = [
            for (var i = last - 1; i > 0 && i >= last - historyPageSize; i--) i
          ];
          reads.add(rows.length);
          return Stream.value(
              Slice(rows, rows.length == historyPageSize ? rows.last : null));
        }));
    while (await out.moveNext()) {
      if (out.current.complete) break;
      out.current.next?.call();
    }
    expect(reads, [50, 50, 50, 50, 1]);
    expect(out.current.rows, List.generate(201, (i) => 201 - i));
    await out.cancel();
  });
  test('only confirmed totals display zero or exact counts', () {
    expect(loadedCount(0, false), '—');
    expect(loadedCount(12, false), '12+');
    expect(loadedCount(0, true), '0');
    expect(loadedCount(12, true), '12');
  });
}
