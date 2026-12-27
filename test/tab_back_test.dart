import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/ui/widgets/tab_back_scope.dart';

void main() {
  Widget harness({required int tab, required ValueChanged<int> onSelect}) {
    return MaterialApp(
      home: TabBackScope(
        tab: tab,
        onSelectTab: onSelect,
        child: Scaffold(body: Text('tab $tab')),
      ),
    );
  }

  testWidgets('back on non-home tab goes home instead of popping',
      (tester) async {
    int? selected;
    await tester.pumpWidget(harness(tab: 1, onSelect: (i) => selected = i));
    final popped =
        await tester.binding.handlePopRoute();
    await tester.pump();
    expect(popped, isTrue); // handled by the scope, app not exited
    expect(selected, 0);
  });

  testWidgets('back on home tab is not intercepted', (tester) async {
    int? selected;
    await tester.pumpWidget(harness(tab: 0, onSelect: (i) => selected = i));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(selected, isNull);
  });

  testWidgets('nested pushed route pops before tab handling',
      (tester) async {
    int? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TabBackScope(
            tab: 3,
            onSelectTab: (i) => selected = i,
            child: Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        const Scaffold(body: Text('nested')),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('nested'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('nested'), findsNothing);
    expect(selected, isNull); // still on tab 3, only route popped
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(selected, 0); // now back goes home
  });
}
