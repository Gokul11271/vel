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
**Status: open.**

After arriving, the app forgets where the visitor is, so they must walk back to the poster.
- **Proposed fix:** keep the AR session after arrival and offer "Go to another room" from the current position.
- **Done when:** a visitor can go poster, room A, room B without scanning again. Drift adds up over the
  longer walk, so this depends on issue 5.
