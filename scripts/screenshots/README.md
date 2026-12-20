# Screenshots

The images in `docs/images/` are taken from the `-demo` build by `capture.sh`: one fresh launch per scene, with
throwaway settings, in British English. Your own notes, folder and settings are never touched.

- **On GitHub:** the **Screenshots** workflow runs on its own when the app or this folder changes on a
  `claude/**` branch (or by hand from the Actions tab). It sets the runner's display to 1920×1080, takes the
  shots on macOS 27, puts back the committed image wherever only a few pixels of rendering noise changed
  (`keep-unchanged.sh`), and uploads the rest as the `screenshots` artifact. It never pushes: run
  `scripts/screenshots/fetch.sh` to copy the newest images of your branch into `docs/images`, then commit
  them. That commit gets a CI run of its own, and a pull request is merged only when every required job passed
  on its last commit.
- **On your Mac:** build Release, then run
  `scripts/screenshots/capture.sh path/to/Elenath.app docs/images`. macOS asks Terminal for Screen Recording
  permission the first time. It quits any running Elenath before each shot.

The scenes come from the demo launch arguments (see `Elenath/App/DemoScene.swift`): `-demoAppearance night|dawn`,
`-demoWindowSize 1280x800`, `-demoNow 2026-11-10T14:30` (a pinned clock, so dates don't change between runs) and
`-demoScene today|note|inbox|space|search|sealed|capture|onboarding|week|month|event|sealedEvent|captureEvent|settings`.
Every scene is taken in Night and in Dawn: `<scene>-night.png` and `<scene>-dawn.png`. `icon-shown-night.png` and
`icon-shown-dawn.png` are the app's icon as macOS draws it in Finder and the Dock (`icon-as-shown.swift`), to see
whether macOS puts it in a grey box, and the uploaded logs hold one capture of the whole screen with the Dock.
