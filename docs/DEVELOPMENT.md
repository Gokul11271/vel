# PATHLUME Development Guide

## Environment Setup

### Prerequisites
- Flutter 3.44.x (built with 3.44.9). Flutter 3.50 needs Android Gradle Plugin 9.1.1 or newer; this project uses 8.11.1
- JDK 17 (`JAVA_HOME`)
- Android SDK
- Flutter SDK on `PATH`
- Android device with ARCore support (or Android Emulator with ARCore)

### Building & Running

```powershell
flutter test
flutter build apk --debug
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk

# Native floor and arrow geometry tests (after one flutter build)
cd android; .\gradlew :app:testDebugUnitTest
```

## Testing AR Features

1. Connect ARCore-supported Android device via USB with ADB debugging enabled.
2. Launch app and navigate to **Start AR Test**.
3. Accept camera permissions when prompted.
4. Move device around environment until tracking status displays `TRACKING`.
5. Tap **Place Test Marker** to place 3D marker in camera frame.
6. Verify marker remains anchored to physical coordinate system.
