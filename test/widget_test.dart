// Basic smoke test for the "500 Family Chutkule" app.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:parivarik_chutkule/data/jokes_repository.dart';
import 'package:parivarik_chutkule/main.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('catalogue holds 500 unique jokes with ids 1..500', () {
    expect(allJokes.length, 500);

    final Set<int> ids = allJokes.map((joke) => joke.id).toSet();
    expect(ids.length, 500);
    expect(ids.containsAll(List<int>.generate(500, (int i) => i + 1)), isTrue);
  });

  testWidgets('home screen shows the book title', (WidgetTester tester) async {
    await tester.pumpWidget(const ParivarikChutkuleApp());
    await tester.pump();

    expect(find.text('500 Family Chutkule'), findsOneWidget);
  });
}
