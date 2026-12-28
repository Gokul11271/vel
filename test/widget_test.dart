import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/app/app.dart';
import 'package:pathlume/services/repositories/local_building_repository.dart';

void main() {
  testWidgets('Home screen loads cleanly with primary actions', (WidgetTester tester) async {
    await tester.pumpWidget(PathlumeApp(repository: LocalBuildingRepository()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('PathLume'), findsAtLeastNWidgets(1));
    expect(find.text('Find your way'), findsOneWidget);
    expect(find.text('Add building'), findsOneWidget);
    expect(find.text('Scan QR code'), findsOneWidget);
    expect(find.text('Buildings'), findsOneWidget);
  });
}
