# PC simulator

Runs the real app screens in a browser, inside a virtual building. No phone needed.

## Start
Double-click `run_simulator.bat` (needs Python and an internet connection for the font).
It opens http://localhost:8088. Close the black window to stop it.
Maps are kept in memory only: reloading the page deletes them.

## Test round
1. On the phone: **REGISTER BUILDING**, enter a name, then **START FLOOR REGISTRATION**.
2. Press **Stand at the poster**, then **+ ADD START NODE**.
3. Walk with W/A/S/D and turn with Q/E. Tap **+ ADD NODE** every 1-2 m and at every corner.
4. At a room: **+ ADD NODE**, **MARK DESTINATION**, enter a name, **SAVE ROUTE & GENERATE QR**.
   The code is hung on the virtual wall automatically.
5. Go back to the home screen, press **Stand at the poster**, tap **NAVIGATE** and choose the room.
6. Tap **START NAVIGATION**, then **I AM FACING THE POSTER**, then press **Follow the arrows**.
   The walker sees only the arrows. "Distance to the real rooms" shows whether they led to the right door.

Repeat with **RE-REGISTER FLOOR** to test a second QR code. The switches test an old poster,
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
