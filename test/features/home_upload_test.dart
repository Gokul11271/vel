import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pathlume/app/app.dart';
import 'package:pathlume/models/building.dart';
import 'package:pathlume/services/repositories/firebase_building_repository.dart';
import 'package:pathlume/services/repositories/local_building_repository.dart';

class _Cloud extends FakeFirebaseFirestore {
  bool online = false;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    if (!online) throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    return super.collection(path);
  }
}

class _MemoryOnly extends LocalBuildingRepository {
  @override
  Future<Directory> getBuildingsDir() => throw UnsupportedError('No files in this test.');
}

void main() {
  testWidgets('the home screen uploads waiting maps when the internet returns', (tester) async {
    final cloud = _Cloud();
    final repository = FirebaseBuildingRepository(firestore: cloud, localFallback: _MemoryOnly());
    await repository.saveBuilding(const Building(buildingId: 'b1', name: 'Hospital'));

    await tester.pumpWidget(PathlumeApp(repository: repository));
    await tester.pumpAndSettle();
    expect(find.text('Hospital'), findsOneWidget);
    expect(find.text('Waiting for upload'), findsOneWidget);

    cloud.online = true;
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for upload'), findsNothing);
    expect(find.text('All maps are in the cloud'), findsOneWidget);
    expect((await cloud.collection('buildings').doc('b1').get()).data()!['name'], 'Hospital');
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
