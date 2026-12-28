# Known open issues

## Issue 5: a poor line-up at the poster is not noticed
**Status: open. Needs ARCore tests on real phones.**

The visitor lines up the map by hand. The app cannot tell when that is wrong, or when tracking drifts later.
In the simulator, 5 degrees off still arrived; 10 degrees or more, or drift of 1 degree per metre, led into a wall.
- **Proposed fix:** recognise the printed poster with ARCore Augmented Images, and add more posters along long routes.
- **Done when:** measured on at least two phone models, walking 20 m with one turn from several start angles,
  the arrows stay within 0.5 m of the real path.
- The simulator does not run ARCore. A passing simulator test must not close this issue.

## Issue 8: a second room needs a new scan of the poster
**Status: built, works in the simulator. Accuracy still needs a real phone.**

After arriving, **Go to another room** starts the next route from where the visitor stands.
- **To check on a phone:** poster, room A, room B, without scanning again. Drift adds up over the longer
  walk (issue 5), so note how far the arrows are off at room B. **Line up again** at the poster corrects it.

## Issue 11: the cloud database is open and belongs to someone else
**Status: open. Blocks real buildings.**

The app uses the Firebase project of the original PathLume author. On 28 December 2026 it answered a read
without any login, so anyone can read the stored maps. The app has no login, so nobody owns a map either.
- **Proposed fix:** an own Firebase project, a login for the people who map, and Firestore rules: everyone may
  read a published map, only its owner may change or delete it.
- **Done when:** rules tests show that a stranger can neither change nor delete a map.

## Issue 12: nodes and arrows moved away from where they were marked
**Status: fixed in the code and the simulator (1.2.0). Must be confirmed on a phone.**

Found on a phone on 28 December 2026: right at first, shifted after turning round or walking on.
- **Likely cause:** ARCore corrects its coordinates while it learns the building. The arrows and the saved map used the
  numbers from the moment of the tap. Also, the floor height was guessed until the floor was found, and arrows
  behind the visitor were hidden.
- **Fix:** every node hangs on an ARCore anchor, and the arrows and the saved map follow it. While navigating, an
  invisible anchor every 3 m keeps the arrows nearby in place.
- **Not fixed by this:** real drift on long walks or past plain walls and shiny floors (issue 5).
- **Maps saved before 1.2.0** may hold shifted positions. Map those floors again.
- **Done when:** on a phone, map 20 m with one turn, walk back to the start, and every marker is within 0.3 m of its
  tape mark on the floor; the same after saving, scanning and navigating.

## Issue 13: the button for adding points seemed to be missing
**Status: fixed in the code (1.2.1). Must be confirmed on a phone.**

Found on a phone with 1.2.0. While ARCore has no position the button was disabled, and a disabled button is almost
transparent over the camera picture.
- **Likely trigger:** 1.2.0 switched camera auto-focus off. At arm's length from a wall the picture is then blurred on
  many phones and tracking stops. Auto-focus is on again, as in 1.1.0.
- **Fix:** the button is always visible. Tapping it while there is no position says why, with ARCore's own reason.
- **Done when:** on the same phone, the button is visible all the time and a start point can be added at the wall.
