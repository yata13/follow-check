import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:follow_check/logic.dart';
import 'package:follow_check/main.dart';
import 'package:follow_check/store.dart';

/// Keeps data in memory, so the test does not need a phone.
class FakeStore extends Store {
  FakeStore([this.data]);
  AppData? data;

  @override
  Future<AppData?> load() async => data;

  @override
  Future<bool> save(AppData d) async {
    data = d;
    return true;
  }

  @override
  Future<void> clear() async => data = null;
}

AppData twoFiles() => AppData(
      account: '@studio.one',
      snaps: [
        Snap(
          account: '@studio.one',
          date: DateTime(2026, 12, 8),
          followers: const {'friend': 1600000000000, 'newbie': 1600000000000},
          following: const {'friend': 1600000000000, 'star': 1600000000000},
        ),
        Snap(
          account: '@studio.one',
          date: DateTime(2026, 12, 1),
          followers: const {'friend': 1600000000000, 'gone.x': 1600000000000},
          following: const {'friend': 1600000000000, 'star': 1600000000000},
        ),
      ],
    );

Future<void> start(WidgetTester tester, Store store) async {
  // A tall phone, so the whole list is on the screen.
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 1800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(FollowCheckApp(store: store));
  await tester.pumpAndSettle();
}

String listTitle(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('list-title'))).data!;

void main() {
  testWidgets('first time: only the steps, no fake numbers', (tester) async {
    await start(tester, FakeStore());
    expect(find.text('Start here'), findsOneWidget);
    expect(find.text('41'), findsNothing);
    expect(find.text('Add Instagram file'), findsOneWidget);
  });

  testWidgets('the example is clearly marked and can be closed',
      (tester) async {
    await start(tester, FakeStore());
    await tester.tap(find.text('See an example first'));
    await tester.pumpAndSettle();
    expect(find.text('Example: not real accounts'), findsOneWidget);
    expect(find.text('41'), findsOneWidget);
    expect(listTitle(tester), "Don't follow you back");

    await tester.enterText(find.byType(EditableText), '@yared__te');
    await tester.pumpAndSettle();
    expect(find.textContaining('your name is not here'), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Start here'), findsOneWidget);
    expect(find.text('41'), findsNothing);
  });

  testWidgets('real file: no start screen, no example bar', (tester) async {
    await start(tester, FakeStore(twoFiles()));
    expect(find.text('Start here'), findsNothing);
    expect(find.text('Example: not real accounts'), findsNothing);
  });

  testWidgets('shows who unfollowed you', (tester) async {
    await start(tester, FakeStore(twoFiles()));
    expect(find.text('star'), findsOneWidget);
    await tester.tap(find.text('Unfollowed you'));
    await tester.pumpAndSettle();
    expect(listTitle(tester), 'Unfollowed you');
    expect(find.text('gone.x'), findsOneWidget);
    expect(find.text('star'), findsNothing);
  });

  testWidgets('Keep hides a person and saves it', (tester) async {
    final store = FakeStore(twoFiles());
    await start(tester, store);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(find.text('star'), findsNothing);
    expect(find.text('Kept (1)'), findsOneWidget);
    expect(store.data!.keep, {'@studio.one|star'});
  });

  testWidgets('help page opens', (tester) async {
    await start(tester, FakeStore());
    await tester.tap(find.text('Show me how'));
    await tester.pumpAndSettle();
    expect(find.text('Set All time and JSON'), findsOneWidget);
  });
}
