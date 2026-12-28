# PC simulator

Runs the real app screens in a browser, inside a virtual building. No phone needed.

## Start
Double-click `run_simulator.bat` (needs Python and an internet connection for the font).
It opens http://localhost:8088. Close the black window to stop it.
Maps are kept in memory only: reloading the page deletes them.

## Quick look
A demo building is already mapped and its QR code hangs on the virtual wall:
1. On the phone tap **Scan QR code** and choose a room.
2. Tap **Start navigation**, then **I am facing the poster**.
3. The pointer shows that the path is behind you. Press **Follow the arrows** and watch the camera.

## Test round with your own map
1. On the phone: **Add building**, enter a name, then **Start mapping**.
2. Press **Stand at the poster**, then **Add start point**.
3. Walk with W/A/S/D and turn with Q/E. Tap **Add point** every 1-2 m and at every corner.
4. At a room: tap **Destination**, enter a name and kind, then **Save and create QR code**.
   The code is hung on the virtual wall automatically.
5. Go back to the home screen, press **Stand at the poster**, tap **Scan QR code** and choose the room.
6. Tap **Start navigation**, then **I am facing the poster**, then press **Follow the arrows**.
   The walker sees only the arrows. "Distance to the real rooms" shows whether they led to the right door.

After arriving, **Go to another room** starts the next route without a new scan.

Repeat with **Map again** to test a second QR code. The switches test an old poster,
a covered camera and tracking drift.

## What it cannot test
ARCore itself: finding the real floor, real tracking quality, the Android 3D drawing (OpenGL),
the phone camera reading a printed QR code, and the cloud upload. These need a phone.

## After changing the app
With Flutter 3.44.9:

    flutter test
    flutter build web -t lib/main_simulator.dart --no-web-resources-cdn

Then replace the contents of `simulator_build` with those of `build/web`.
During development, `flutter run -d chrome -t lib/main_simulator.dart` is quicker.

Open problems are listed in [KNOWN_ISSUES.md](KNOWN_ISSUES.md).

## Check that nodes stay in place
Set **Tracking drift** to 1.0, map a corridor, then press **Let AR correct its drift** below the slider. The markers and
arrows must jump back onto the places where you marked them, together. Real accuracy still needs a phone.
