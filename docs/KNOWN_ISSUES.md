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
