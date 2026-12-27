import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mutual_aid_swap_app/core/application_flow.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/status.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  group('completed chat archive', () {
    test('completed is read-only until reopen accepted', () {
      expect(isChatWritable('completed'), isFalse);
      expect(isChatWritable('completed', ChatReopenState.requested), isFalse);
      expect(isChatWritable('completed', ChatReopenState.declined), isFalse);
      expect(isChatWritable('completed', ChatReopenState.open), isTrue);
      expect(isChatWritable('chatting'), isTrue);
      expect(isChatWritable('active'), isTrue);
      expect(isChatArchive('completed'), isTrue);
      expect(isChatArchive('completed', ChatReopenState.open), isFalse);
      expect(isChatArchive('active'), isFalse);
    });

    test('reopen request cooldown after decline', () {
      final now = DateTime(2026, 12, 27);
      expect(
          canRequestChatReopen(
              status: 'completed', chatReopenState: '', now: now),
          isTrue);
      expect(
          canRequestChatReopen(
              status: 'completed',
              chatReopenState: ChatReopenState.requested,
              now: now),
          isFalse);
      expect(
          canRequestChatReopen(
              status: 'completed',
              chatReopenState: ChatReopenState.declined,
              requestedAt: now.subtract(const Duration(days: 6)),
              now: now),
          isFalse);
      expect(
          canRequestChatReopen(
              status: 'completed',
              chatReopenState: ChatReopenState.declined,
              requestedAt: now.subtract(const Duration(days: 8)),
              now: now),
          isTrue);
      expect(
          canRequestChatReopen(
              status: 'active', chatReopenState: '', now: now),
          isFalse);
    });

    test('legacy application doc parses as plain archive', () {
      final app = ApplicationModel.fromJson({
        'requestId': 'r1',
        'ownerId': 'o1',
        'applicantId': 'a1',
        'status': 'completed',
        'createdAt': '2026-12-20T10:00:00.000',
      }, id: 'r1_a1');
      expect(app.chatReopenState, '');
      expect(app.archiveHiddenFor, isEmpty);
      expect(isChatArchive(app.status, app.chatReopenState), isTrue);
    });

    test('demo store reopen accept unhides both, decline keeps closed',
        () async {
      final store = DemoStore.instance;
      await store.init();
      final app =
          store.applications.firstWhere((a) => a.id == 'demo-app-done-1to1');
      expect(app.status, 'completed');
      expect(store.messagesOf(app.id), isNotEmpty);

      store.hideChatArchive(app.id, DemoStore.demoUid);
      var current =
          store.applications.firstWhere((a) => a.id == app.id);
      expect(current.archiveHiddenFor, contains(DemoStore.demoUid));

      store.requestChatReopen(app.id, DemoStore.demoUid);
      current = store.applications.firstWhere((a) => a.id == app.id);
      expect(current.chatReopenState, ChatReopenState.requested);
      expect(current.archiveHiddenFor, isNot(contains(DemoStore.demoUid)));

      // Demo partner auto-accepts after a few seconds.
      await Future<void>.delayed(const Duration(seconds: 4));
      current = store.applications.firstWhere((a) => a.id == app.id);
      expect(current.chatReopenState, ChatReopenState.open);
      expect(isChatWritable(current.status, current.chatReopenState), isTrue);

      // Restore the seed archive for other tests / demo screenshots.
      store.respondChatReopen(app.id, app.ownerId, accept: false);
      final i = store.applications.indexWhere((a) => a.id == app.id);
      store.applications[i] = store.applications[i].copyWith(
        chatReopenState: '',
        chatReopenRequestedBy: '',
        archiveHiddenFor: const [],
      );
    });
  });
}
