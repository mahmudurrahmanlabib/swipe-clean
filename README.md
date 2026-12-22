<p align="center"><img src="docs/icon.png" width="128" alt="Swipe Clean icon"></p>
<h1 align="center">Swipe Clean</h1>
<p align="center">Clean up your Mac one card at a time. Swipe left to trash, right to keep.</p>

<p align="center"><img src="docs/folder.png" width="48%" alt="A folder card showing the pictures inside it"> <img src="docs/swipe.png" width="48%" alt="A card being swiped to the Trash"></p>

## Install

1. Download the `.dmg` from the [latest release](https://github.com/mahmudurrahmanlabib/swipe-clean/releases/latest).
2. Open it and drag **Swipe Clean** to **Applications**.
3. Open the app. macOS will block it the first time, because the app is not notarized by Apple.
   Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.

Needs macOS 15 or later. Works on Apple silicon and Intel. macOS asks before the app can read each folder.

## Use

| Action | Key | Trackpad or mouse |
|---|---|---|
| Trash | ← | swipe or drag left |
| Keep | → | swipe or drag right |
| Look inside a folder | ↑ or Return | swipe up, double-click |
| Full preview | Space | eye button |
| Undo | Z or ⌘Z | undo button |
| Go back up | Esc | path at the top |

- Files go to the Mac Trash, never straight to deletion. The trash button lists them and can put them back.
- Kept files do not come up again, unless you ask to go through a folder again.
- Desktop, Documents, Downloads and similar folders can be opened but not trashed.
- Cards warn about hidden files, uncommitted or unpushed Git work, and Git projects deeper inside a folder.
- Nothing leaves your Mac. The app makes no network requests. Kept files and the trash list are saved in
  `~/Library/Application Support/SwipeClean/state.json`.

## Build

Only Apple's Command Line Tools are needed, not Xcode.

```sh
./build.sh     # build and install to ~/Applications
./test.sh      # check trash, undo and folders on a throwaway folder
./release.sh   # make the .dmg in build/
```

`@State` is avoided on purpose: its macro ships only with Xcode.

## License

[MIT](LICENSE)
