import 'dart:async';
import 'dart:developer' as developer;
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../models/building.dart';
import '../../models/destination.dart';
import '../../models/floor.dart';
import '../../models/navigation_graph.dart';
import '../../models/qr_payload.dart';
import '../../navigation_core/graph_validator.dart';
import 'building_repository.dart';
import 'local_building_repository.dart';


class FirebaseBuildingRepository implements BuildingRepository {
  final FirebaseFirestore? _explicitFirestore;
  final LocalBuildingRepository _localFallback;
  final GraphValidator _validator = GraphValidator();

  FirebaseBuildingRepository({
    FirebaseFirestore? firestore,
    LocalBuildingRepository? localFallback,
  })  : _explicitFirestore = firestore,
        _localFallback = localFallback ?? LocalBuildingRepository();

  FirebaseFirestore? get _firestore {
    if (_explicitFirestore != null) return _explicitFirestore;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  CollectionReference<Map<String, dynamic>>? get _buildingsRef {
    final fs = _firestore;
    return fs?.collection('buildings');
  }

  CollectionReference<Map<String, dynamic>>? _floorsRef(String buildingId) =>
      _buildingsRef?.doc(buildingId).collection('floors');

  /// Whether a stored floor is the one this QR code was made for. Registering a
  /// floor again gives it a new origin, so an older stored map is out of date.
  static bool matchesQr(Floor floor, QRPayload payload) =>
      payload.originId == 'origin' || floor.origin?.originId == payload.originId;

  /// Picks the later version, so a failed upload does not let an old cloud copy
  /// replace the map that was just recorded on this phone.
  static Floor newest(Floor? local, Floor cloud) {
    final localTime = local?.updatedAt;
    final cloudTime = cloud.updatedAt;
    if (localTime == null || cloudTime == null) return cloud;
    return localTime.isAfter(cloudTime) ? local! : cloud;
  }

  Future<Floor> _syncToLocal(Floor cloud) async {
    final local = await _localFallback.getFloorById(cloud.buildingId, cloud.floorId);
    // Not uploaded yet: whether it replaces the cloud copy is decided there.
    final waiting = await _localFallback.waitingUploads();
    if (local != null && waiting.contains('${cloud.buildingId}/${cloud.floorId}')) return local;
    final floor = newest(local, cloud);
    if (!identical(floor, local)) await _localFallback.saveFloor(floor);
    return floor;
  }

  static const _timeout = Duration(seconds: 5);

  /// How many changes are only on this phone.
  Future<int> waitingUploads() async => (await _localFallback.waitingUploads()).length;

  Future<int>? _running;

  /// Uploads everything the cloud has not confirmed yet. Returns how many
  /// changes are still waiting.
  Future<int> uploadWaiting() => _running ??= _uploadAll().whenComplete(() => _running = null);

  Future<int> _uploadAll() async {
    // Sorted, so that a building goes before its floors.
    for (final key in (await _localFallback.waitingUploads()).toList()..sort()) {
      try {
        await _upload(key, isRetry: true);
      } catch (e) {
        developer.log('[PATHLUME_FIRESTORE] UPLOAD_STILL_WAITING key=$key error=$e');
      }
    }
    return waitingUploads();
  }

  /// Uploads what this phone has stored under [key] and takes it off the list.
  /// A map saved right now always wins. Only a late [isRetry] gives way to a map
  /// made since; comparing clocks earlier could discard the map just walked.
  Future<void> _upload(String key, {bool isRetry = false}) async {
    final parts = key.split('/');
    final buildingId = parts.first;
    final building = await _localFallback.getBuildingById(buildingId);
    final floor = parts.length > 1 ? await _localFallback.getFloorById(buildingId, parts[1]) : null;
    if (parts.length > 1 ? floor == null : building == null) {
      return _localFallback.setWaiting(key, false); // Deleted in the meantime.
    }
    final fs = _firestore;
    if (fs == null) throw Exception('Firebase uninitialized');

    final buildingRef = fs.collection('buildings').doc(buildingId);
    final floorRef = floor == null ? null : buildingRef.collection('floors').doc(floor.floorId);
    Floor? newerMap;
    // Both documents or none. Unlike a plain write, a transaction needs the
    // cloud's answer, so success means that other phones can load the map.
    await fs.runTransaction((transaction) async {
      newerMap = null;
      final storedBuilding = await transaction.get(buildingRef);
      if (floorRef != null) {
        final data = (await transaction.get(floorRef)).data();
        final cloud = data == null ? null : Floor.fromJson(data);
        final cloudTime = cloud?.updatedAt, ownTime = floor!.updatedAt;
        if (isRetry &&
            cloud != null &&
            cloud.originId != floor.originId &&
            cloudTime != null &&
            ownTime != null &&
            cloudTime.isAfter(ownTime)) {
          newerMap = cloud;
          return;
        }
      }
      transaction.set(buildingRef, {
        'buildingId': buildingId,
        'name': building?.name ?? 'Building $buildingId',
        if (building?.address != null) 'address': building!.address,
        'updatedAt': FieldValue.serverTimestamp(),
        if (!storedBuilding.exists) 'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (floorRef != null) {
        transaction.set(floorRef, {...floor!.toJson(), 'updatedAt': FieldValue.serverTimestamp()});
      }
    }).timeout(_timeout);

    if (newerMap != null) await _localFallback.saveFloor(newerMap!);
    // Saved again during the upload? Then the new version still has to go up.
    final now = floor == null ? null : await _localFallback.getFloorById(buildingId, floor.floorId);
    if (newerMap == null && now?.updatedAt != floor?.updatedAt) return;
    await _localFallback.setWaiting(key, false);
  }

  @override
  Future<List<Building>> getAllBuildings() async {
    try {
      developer.log('PATHLUME_DATA FETCH_ALL_BUILDINGS_START');
      final ref = _buildingsRef;
      if (ref == null) throw Exception('Firebase uninitialized');
      final snapshot = await ref.get().timeout(_timeout);
      // Offline, Firestore answers from its cache, which may be empty.
      if (snapshot.metadata.isFromCache) throw Exception('No connection to the cloud');
      final list = await Future.wait(snapshot.docs.map((doc) async {
        final data = doc.data();
        return Building(
          buildingId: doc.id,
          name: (data['name'] as String?) ?? 'Building ${doc.id}',
          address: data['address'] as String?,
          floors: await getFloorsForBuilding(doc.id),
        );
      }));

      // A building that is still waiting for its upload is unknown to the cloud.
      final waiting = {for (final key in await _localFallback.waitingUploads()) key.split('/').first};
      for (final id in waiting.difference({for (final b in list) b.buildingId})) {
        final building = await _localFallback.getBuildingById(id);
        if (building != null) list.add(building);
      }

      developer.log('PATHLUME_DATA FETCH_ALL_BUILDINGS_SUCCESS count=${list.length}');
      // Sync local fallback
      for (final b in list) {
        await _localFallback.saveBuilding(b);
      }
      return list;
    } catch (e) {
      developer.log('PATHLUME_DATA FETCH_ALL_BUILDINGS_FALLBACK error=$e');
      return _localFallback.getAllBuildings();
    }
  }

  @override
  Future<Building?> getBuildingById(String buildingId) async {
    try {
      developer.log('PATHLUME_DATA FETCH_BUILDING_START buildingId=$buildingId');
      final ref = _buildingsRef;
      if (ref == null) throw Exception('Firebase uninitialized');
      final doc = await ref.doc(buildingId).get().timeout(const Duration(seconds: 5));
      if (!doc.exists || doc.data() == null) {
        return await _localFallback.getBuildingById(buildingId);
      }
      final data = doc.data()!;
      final floors = await getFloorsForBuilding(buildingId);
      final building = Building(
        buildingId: buildingId,
        name: (data['name'] as String?) ?? 'Building $buildingId',
        address: data['address'] as String?,
        floors: floors,
      );
      await _localFallback.saveBuilding(building);
      return building;
    } catch (e) {
      developer.log('PATHLUME_DATA FETCH_BUILDING_FALLBACK buildingId=$buildingId error=$e');
      return await _localFallback.getBuildingById(buildingId);
    }
  }

  @override
  Future<void> saveBuilding(Building building) async {
    await _localFallback.saveBuilding(building);
    await _localFallback.setWaiting(building.buildingId, true);
    try {
      await _upload(building.buildingId);
    } catch (e) {
      developer.log('PATHLUME_DATA SAVE_BUILDING_FIRESTORE_ERROR buildingId=${building.buildingId} error=$e');
    }
    for (final floor in building.floors) {
      await saveFloor(floor);
    }
  }

  @override
  Future<void> deleteBuilding(String buildingId) async {
    await _localFallback.deleteBuilding(buildingId);
    for (final key in await _localFallback.waitingUploads()) {
      if (key.split('/').first == buildingId) await _localFallback.setWaiting(key, false);
    }
    try {
      developer.log('PATHLUME_DATA DELETE_BUILDING_START buildingId=$buildingId');
      final ref = _buildingsRef;
      final fRef = _floorsRef(buildingId);
      if (ref == null || fRef == null) throw Exception('Firebase uninitialized');
      final floorsSnap = await fRef.get().timeout(_timeout);
      for (final doc in floorsSnap.docs) {
        await doc.reference.delete().timeout(_timeout);
      }
      await ref.doc(buildingId).delete().timeout(_timeout);
      developer.log('PATHLUME_DATA DELETE_BUILDING_SUCCESS buildingId=$buildingId');
    } catch (e) {
      developer.log('PATHLUME_DATA DELETE_BUILDING_ERROR buildingId=$buildingId error=$e');
    }
  }

  @override
  Future<List<Floor>> getFloorsForBuilding(String buildingId) async {
    try {
      developer.log('PATHLUME_DATA FETCH_FLOORS_START buildingId=$buildingId');
      final fRef = _floorsRef(buildingId);
      if (fRef == null) throw Exception('Firebase uninitialized');
      final snapshot = await fRef.get().timeout(_timeout);
      if (snapshot.metadata.isFromCache) throw Exception('No connection to the cloud');
      final floors = [for (final doc in snapshot.docs) await _syncToLocal(Floor.fromJson(doc.data()))];

      final waiting = await _localFallback.waitingUploads();
      for (final local in await _localFallback.getFloorsForBuilding(buildingId)) {
        if (waiting.contains('$buildingId/${local.floorId}') && !floors.any((f) => f.floorId == local.floorId)) {
          floors.add(local);
        }
      }
      floors.sort((a, b) => a.floorNumber.compareTo(b.floorNumber));
      developer.log('PATHLUME_DATA FETCH_FLOORS_SUCCESS count=${floors.length}');
      return floors;
    } catch (e) {
      developer.log('PATHLUME_DATA FETCH_FLOORS_FALLBACK buildingId=$buildingId error=$e');
      return _localFallback.getFloorsForBuilding(buildingId);
    }
  }

  @override
  Future<Floor?> getFloorById(String buildingId, String floorId) async {
    try {
      developer.log('PATHLUME_DATA FETCH_FLOOR_START buildingId=$buildingId floorId=$floorId');
      final fRef = _floorsRef(buildingId);
      if (fRef == null) throw Exception('Firebase uninitialized');
      final doc = await fRef.doc(floorId).get().timeout(const Duration(seconds: 5));
      if (!doc.exists || doc.data() == null) {
        return await _localFallback.getFloorById(buildingId, floorId);
      }
      final floor = Floor.fromJson(doc.data()!);
      return await _syncToLocal(floor);
    } catch (e) {
      developer.log('PATHLUME_DATA FETCH_FLOOR_FALLBACK buildingId=$buildingId floorId=$floorId error=$e');
      return await _localFallback.getFloorById(buildingId, floorId);
    }
  }

  @override
  Future<Floor?> getFloorByQrPayload(String payload) async {
    developer.log('[PATHLUME_FIRESTORE] QR_RETRIEVAL_STARTED');
    developer.log('[PATHLUME_FIRESTORE] QR_PAYLOAD=$payload');

    final qrPayload = QRPayload.deserialize(payload);
    if (qrPayload == null) {
      developer.log('[PATHLUME_FIRESTORE] QR_DESERIALIZATION_FAILED');
      return null;
    }

    final docPath = 'buildings/${qrPayload.buildingId}/floors/${qrPayload.floorId}';
    developer.log('[PATHLUME_FIRESTORE] DOCUMENT_PATH=$docPath');

    // Fast Path 1: Check local cache first for sub-millisecond instant retrieval
    final localFloor = await _localFallback.getFloorByQrPayload(payload);
    if (localFloor != null && matchesQr(localFloor, qrPayload)) {
      developer.log('[PATHLUME_FIRESTORE] FAST_LOCAL_CACHE_HIT floorId=${localFloor.floorId}');
      developer.log('[PATHLUME_FIRESTORE] BUILDING_ID=${localFloor.buildingId}');
      developer.log('[PATHLUME_FIRESTORE] FLOOR_ID=${localFloor.floorId}');
      developer.log('[PATHLUME_FIRESTORE] NODE_COUNT=${localFloor.nodes.length}');
      developer.log('[PATHLUME_FIRESTORE] EDGE_COUNT=${localFloor.edges.length}');
      developer.log('[PATHLUME_FIRESTORE] DESTINATION_COUNT=${localFloor.destinations.length}');
      developer.log('[PATHLUME_FIRESTORE] QR_RETRIEVAL_SUCCESS');
      developer.log('[PATHLUME_FIRESTORE] GRAPH_DESERIALIZATION_SUCCESS');
      developer.log('[PATHLUME_FIRESTORE] DESTINATIONS_LOADED');
      return localFloor;
    }

    // Fast Path 2: Fetch from Firestore (try SDK cache first, then cloud server)
    try {
      final fRef = _floorsRef(qrPayload.buildingId);
      if (fRef == null) throw Exception('Firebase uninitialized');

      DocumentSnapshot<Map<String, dynamic>>? doc;

      // Try local Firestore SDK cache
      try {
        final cacheDoc = await fRef.doc(qrPayload.floorId).get(const GetOptions(source: Source.cache));
        if (cacheDoc.exists &&
            cacheDoc.data() != null &&
            matchesQr(Floor.fromJson(cacheDoc.data()!), qrPayload)) {
          doc = cacheDoc;
          developer.log('[PATHLUME_FIRESTORE] FIRESTORE_SDK_CACHE_HIT');
        }
      } catch (_) {}

      // If not in cache, fetch from Firestore cloud server
      if (doc == null || !doc.exists) {
        doc = await fRef.doc(qrPayload.floorId).get(const GetOptions(source: Source.server)).timeout(const Duration(seconds: 3, milliseconds: 500));
      }

      if (!doc.exists || doc.data() == null) {
        developer.log('[PATHLUME_FIRESTORE] QR_RETRIEVAL_FAILED: Document not found in cloud');
        return localFloor;
      }

      final data = doc.data()!;
      final floor = Floor.fromJson(data);

      developer.log('[PATHLUME_FIRESTORE] QR_RETRIEVAL_SUCCESS');
      developer.log('[PATHLUME_FIRESTORE] BUILDING_ID=${floor.buildingId}');
      developer.log('[PATHLUME_FIRESTORE] FLOOR_ID=${floor.floorId}');
      developer.log('[PATHLUME_FIRESTORE] NODE_COUNT=${floor.nodes.length}');
      developer.log('[PATHLUME_FIRESTORE] EDGE_COUNT=${floor.edges.length}');
      developer.log('[PATHLUME_FIRESTORE] DESTINATION_COUNT=${floor.destinations.length}');
      developer.log('[PATHLUME_FIRESTORE] GRAPH_DESERIALIZATION_SUCCESS');
      developer.log('[PATHLUME_FIRESTORE] DESTINATIONS_LOADED');

      return await _syncToLocal(floor);
    } catch (e) {
      developer.log('[PATHLUME_FIRESTORE] QR_RETRIEVAL_ERROR error=$e');
      return await _localFallback.getFloorByQrPayload(payload);
    }
  }


  @override
  Future<void> saveFloor(Floor floor, {bool rethrowCloudErrors = false}) async {
    // 1. Validate graph first
    final graph = NavigationGraph(
      floorId: floor.floorId,
      nodes: floor.nodes,
      edges: floor.edges,
    );
    final valResult = _validator.validateGraph(graph, destinations: floor.destinations);

    final targetStatus = valResult.isValid ? 'ready' : floor.registrationStatus;
    final updatedFloor = Floor(
      floorId: floor.floorId,
      buildingId: floor.buildingId,
      floorNumber: floor.floorNumber,
      name: floor.name,
      origin: floor.origin,
      nodes: floor.nodes,
      edges: floor.edges,
      destinations: floor.destinations,
      version: floor.version,
      registrationStatus: targetStatus,
      createdAt: floor.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
      coordinateMetadata: floor.coordinateMetadata,
    );

    // On this phone first. It stays on the list until the cloud confirms it.
    final key = '${floor.buildingId}/${floor.floorId}';
    await _localFallback.saveFloor(updatedFloor);
    await _localFallback.setWaiting(key, true);
    try {
      await _upload(key);
      developer.log('[PATHLUME_FIRESTORE] WRITE_SUCCESS $key');
    } catch (e) {
      developer.log('[PATHLUME_FIRESTORE] WRITE_FAILED $key: $e');
      if (rethrowCloudErrors) rethrow;
    }
  }

  Future<void> testFirestoreConnection() async {
    final db = _firestore;
    if (db == null) {
      developer.log('[PATHLUME_FIRESTORE] TEST_WRITE_FAILED: Firebase uninitialized');
      return;
    }
    try {
      developer.log('[PATHLUME_FIRESTORE] TEST_WRITE_STARTED');
      await db.collection('_pathlume_test').doc('connection').set({
        'message': 'PATHLUME Firestore connection successful',
        'timestamp': FieldValue.serverTimestamp(),
      });
      developer.log('[PATHLUME_FIRESTORE] TEST_WRITE_SUCCESS');
    } catch (e, stack) {
      developer.log('[PATHLUME_FIRESTORE] TEST_WRITE_FAILED: $e');
      developer.log('[PATHLUME_FIRESTORE] STACK: $stack');
      rethrow;
    }
  }





  @override
  Future<void> deleteFloor(String buildingId, String floorId) async {
    await _localFallback.deleteFloor(buildingId, floorId);
    await _localFallback.setWaiting('$buildingId/$floorId', false);
    try {
      developer.log('PATHLUME_DATA DELETE_FLOOR_START buildingId=$buildingId floorId=$floorId');
      final fRef = _floorsRef(buildingId);
      if (fRef == null) throw Exception('Firebase uninitialized');
      // Offline this never finishes; Firestore repeats it later by itself.
      await fRef.doc(floorId).delete().timeout(_timeout);
      developer.log('PATHLUME_DATA DELETE_FLOOR_SUCCESS buildingId=$buildingId floorId=$floorId');
    } catch (e) {
      developer.log('PATHLUME_DATA DELETE_FLOOR_ERROR buildingId=$buildingId floorId=$floorId error=$e');
    }
  }

  @override
  Future<NavigationGraph?> getGraphByFloorId(String buildingId, String floorId) async {
    final floor = await getFloorById(buildingId, floorId);
    if (floor == null) return null;
    return NavigationGraph(
      floorId: floor.floorId,
      nodes: floor.nodes,
      edges: floor.edges,
    );
  }

  @override
  Future<List<Destination>> getDestinations(String buildingId, String floorId) async {
    final floor = await getFloorById(buildingId, floorId);
    return floor?.destinations ?? [];
  }

  @override
  Future<Destination?> getDestinationById(String buildingId, String floorId, String destinationId) async {
    final dests = await getDestinations(buildingId, floorId);
    try {
      return dests.firstWhere((d) => d.destinationId == destinationId);
    } catch (_) {
      return null;
    }
  }
}
