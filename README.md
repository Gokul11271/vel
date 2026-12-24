# 📍 PATHLUME — Indoor AR Navigation System

> **High-Precision Indoor Augmented Reality Navigation powered by Flutter, Native Android ARCore, OpenGL ES 3D Procedural Rendering, A* Graph Routing, and Cloud Firestore.**

---

## Current status

Based on [varunkumar7116/PathLume](https://github.com/varunkumar7116/PathLume), with the position, alignment and floor-arrow code reworked.

- Automated tests cover routing, alignment, the navigation screen and the floor/arrow geometry.
- **Not yet verified on a phone** since that rework. Follow `docs/physical_ar_validation_checklist.md` before relying on it.

### Known limits

- Android phones with ARCore only.
- One floor per map; a route cannot change floors.
- A floor is mapped as one continuous walk, so junctions with side branches are not supported.
- The visitor aligns the map by facing the start poster. An error of a few degrees grows with distance (about 0.9 m sideways after 10 m at 5 degrees).
- Release builds are signed with the debug key, and the repository contains no Firestore security rules.

---

## 🏗️ Core Architecture & System Constraints

- **User Interface**: Flutter (Dart)
- **Native AR Engine**: Android / Kotlin (`ARCore`, `GLSurfaceView`, `OpenGL ES 2.0/3.0`)
- **Rendering Pipeline**: Procedural 3D OpenGL ES shader-based rendering (No Unity, No GLB assets, No external heavy engines)
- **Backend & Persistence**: Firebase / Cloud Firestore (`cloud_firestore`)
- **Localization Method**: QR Code Origin Identification + ARCore 6DoF VIO (Visual Inertial Odometry) (No VPS, No GPS, No fake/mocked poses)
- **Pathfinding Algorithm**: Custom A* (A-Star) shortest path computation on `NavigationGraph`
- **Data Abstraction**: `BuildingRepository` interface with `FirebaseBuildingRepository` and `LocalBuildingRepository` implementations.

---

## 🔄 End-to-End System Workflows

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                         1. FLOOR REGISTRATION WORKFLOW                      │
└─────────────────────────────────────────────────────────────────────────────┘
  REGISTER BUILDING ──► CREATE FLOOR ──► OPEN AR CAMERA ──► WAIT FOR TRACKING
                                                                  │
  SUCCESS ANIMATION ◄── FIRESTORE WRITE ◄── SAVE ROUTE ◄── ADD NODES & DESTINATIONS
          │
  GENERATE QR ──► PRINTABLE / DISPLAYABLE FLOOR QR CODE (PATHLUME_V1)

┌─────────────────────────────────────────────────────────────────────────────┐
│                          2. AR NAVIGATION WORKFLOW                          │
└─────────────────────────────────────────────────────────────────────────────┘
  NAVIGATE MODE ──► SCAN FLOOR QR ──► DECODE (buildingId | floorId | originId)
                                                      │
  SELECT DESTINATION ◄── DESERIALIZE GRAPH ◄── QUERY FIRESTORE DATABASE
          │
  COMPUTE A* ROUTE ──► ROUTE PROJECTOR ──► NATIVE OPENGL ES 3D AR NAVIGATION
```

### 1. Registration Workflow
1. **Camera & AR Initialization**: The native `GLSurfaceView` mounts, binding the OES camera texture and starting an authoritative `ARCoreManager` session.
2. **Origin (Node 0)**: The mapper stands at arm's length from the wall where the start poster will hang, faces it with the phone upright, and adds Node 0. Visitors must later stand and face the same way.
3. **Multi-Node Mapping**: As the user walks, nodes are created at regular intervals. Specific nodes can be tagged as `TURN`, `DOOR`, or `DESTINATION` (with named labels).
4. **Graph Validation**: Prior to saving, `GraphValidator` checks:
   - Minimum required nodes and finite coordinates ($x, y, z \in \mathbb{R}$).
   - Absence of self-loops and presence of positive edge distances.
   - Graph connectivity and valid destination mapping.
5. **Firestore Persistence**: The validated `NavigationGraph` is serialized to `buildings/{buildingId}/floors/{floorId}`.
6. **QR Payload Generation**: Upon successful write, a high-contrast QR code encoding `PATHLUME_V1|<buildingId>|<floorId>|<originId>` is generated for printing/mounting at the origin.

### 2. Navigation Workflow
1. **QR Scanning & Decoding**: The user opens the Navigation camera and scans the floor's QR code.
2. **Database Lookup**: The app parses `PATHLUME_V1`, queries Cloud Firestore for the exact `floorId`, and reconstructs the precise 3D `NavigationGraph`.
3. **Alignment**: The visitor stands at the start poster, faces it and confirms. The map is turned to match the direction the phone is facing. Pitch and roll are ignored.
4. **Destination Selection & Routing**: The user selects a target destination. The A* algorithm computes the shortest path along physical waypoints.
5. **3D OpenGL AR Rendering**: `ARRenderer` finds the floor and draws solid 3D arrows on it about every metre, bending through corners, plus a path strip and a destination marker.

---

## 🛠️ AR Tracking Stability & Thread-Safety Engine

To eliminate tracking drops when adding multiple nodes, PATHLUME incorporates native hardening mechanisms:

| Architectural Component | Solution Implemented | Technical Benefit |
| :--- | :--- | :--- |
| **`ARAnchorManager.kt`** | `CopyOnWriteArrayList<Anchor>` & `ConcurrentHashMap` | Eliminates `ConcurrentModificationException` when mutating anchors on UI thread while rendering on GL thread. |
| **`FloorRegistrationScreen.dart`** | `key: const ValueKey('pathlume_registration_ar_view')` | Prevents `PlatformViewLink` unmounting and EGL context destruction during Flutter `setState()` rebuilds. |
| **`ARRenderer.kt`** | `try-finally` GL depth mask restoration | Guarantees `glDepthMask(true)` state restoration after custom 3D drawing to prevent camera background freezes. |
| **Diagnostics HUD** | Real-time `PATHLUME_AR` diagnostic overlay | Displays real-time session owner, tracking state, pose age, and GL surface state for debugging. |

---

## 📁 Repository Structure

```text
indoor navigation app/
├── android/
│   └── app/
│       ├── google-services.json           # Active Firebase configuration
│       └── src/main/kotlin/com/pathlume/app/ar/
│           ├── ARAnchorManager.kt         # Thread-safe 3D spatial anchor manager
│           ├── ARCoreManager.kt           # Authoritative ARCore session controller
│           ├── ARRenderer.kt              # OpenGL ES 2.0/3.0 procedural 3D renderer
│           ├── NativeARView.kt            # PlatformView GLSurfaceView wrapper
│           └── ARMethodChannel.kt         # Flutter <-> Kotlin bridge
├── lib/
│   ├── firebase_options.dart              # Default Firebase platform options
│   ├── main.dart                          # Application entry & Firebase initialization
│   ├── models/
│   │   ├── navigation_graph.dart          # Graph, Node, Edge, and Destination contracts
│   │   └── qr_payload.dart                # PATHLUME_V1 payload parser
│   ├── features/
│   │   ├── registration/                  # Floor registration & node placement UI
│   │   ├── navigation/                    # Destination selection & AR navigation UI
│   │   └── qr/                            # Printable QR code generation UI
│   └── services/
│       ├── graph_validator.dart           # Pre-save graph validation engine
│       ├── pathfinding/                   # A* (A-Star) routing implementation
│       └── repositories/
│           ├── building_repository.dart   # Abstract repository interface
│           └── firebase_building_repository.dart # Cloud Firestore implementation
├── test/                                  # Unit & widget tests
└── pubspec.yaml                           # Flutter package manifest
```

---

## ⚡ Developer Commands & Testing

### 1. Run Static Analysis
```bash
flutter analyze
```

### 2. Run Automated Unit & Widget Tests
```bash
flutter test
```

### 3. Build Production Release APK
```bash
flutter build apk --release
```
*Output binary location: `build/app/outputs/flutter-apk/app-release.apk`*

### 4. Install Release APK onto Physical ARCore Device
```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

---

## 📜 License & Project Credits![alt text](image.png)
Developed as part of the **PATHLUME** Indoor AR Navigation Project. Built with Flutter, ARCore, Cloud Firestore, and OpenGL ES.




The new APK with all the fixes is on GitHub. Open this link **on your phone** to download it:

**https://github.com/Gokul11271/vel/raw/pathlume-rebuild/apk/PathLume-arm64-test.apk**

It should install over the old app. If Android refuses, uninstall the old one first. **It hasn't run on a real phone yet**, so yours is the first real test.

I built it from the same app code that passed all 145 tests, and checked that the fixes are inside. Your own commit with the last tests and documents went up in the same push, so everything is now on the `pathlume-rebuild` branch.

## Test on the phone (about 10 minutes)
**Make a new map.** Don't reuse old maps or QR codes.

1. **Quick reopening:** open the AR test screen (flask icon, top right), go back, and open it again straight away. Do this 10 times. **Tracking** should show **TRACKING** each time.
2. **Scanner:** switch quickly between **NAVIGATE** and the AR test screen. The camera picture should always appear.
3. **Mapping:** map a short corridor with one turn, mark a room and save the QR code.
4. **Navigation:** scan the QR code, choose the room, face the poster squarely and follow the arrows.
5. **Second QR:** map the same floor again and scan the new code.

If something fails, send me the phone model, the step number and a screenshot. For AR problems, include the **Tracking** and **Anchors** boxes.

## Keep in mind
- **Arrows drifting sideways** is probably bug 5, which is still open. Note roughly how far off they are and after how many metres; that's the measurement we need.
- **Use the new file only.** `apk/PathLume-test.apk` in your project folder is still the old version.
- **Use made-up building names.** The app still saves to the PathLume author's online database.
- **The repo was public when I last checked,** and PathLume has no licence that allows sharing it. I still suggest making it private.
- **Each APK adds about 90 MB to the repo for good.** For the next one, I suggest GitHub Releases instead.
- 




