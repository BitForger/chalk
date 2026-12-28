# App Store screenshots

Upload these in App Store Connect, in the order of their numbers. They are PNG files without transparency.

| Folder | Upload as | Size |
|---|---|---|
| `iphone-6.9` | iPhone with Dynamic Island (large) | 1320 × 2868 |
| `iphone-6.3` | iPhone with Dynamic Island (medium), required | 1206 × 2622 |
| `ipad-13` | iPad 13", required | 2064 × 2752 |
| `watch-46mm` | Apple Watch Series 10 to 12, required | 416 × 496 |

Apple's sizes change. Check the [current list](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications) before a release. From April 2027 it also requires iPhone Duo screenshots.

## Making them again

The words are at the top of `Brand/make-store-images.swift`. After changing them, run this from the repository root:

```sh
swift Brand/make-store-images.swift
```

If the app looks different, first replace the captures in `Brand/Screens`:

1. Run a debug build on an iPhone 18 Pro Max and a 13-inch iPad simulator with these launch arguments:
   `-in-memory -store-sample-data -skip-onboarding -weightUnit pounds -AppleLocale en_US@fw=mon`
2. Clean up the status bar:
   `xcrun simctl status_bar booted override --time 9:41 --batteryState discharging --batteryLevel 100 --wifiBars 3 --cellularBars 4`
3. Save each screen under the name it has now, at full size.
4. For the watch, use a 46 mm simulator and `-demo store`. Add `-script "wait 1, complete"` for the rest timer or `-list 1` for the list of sets. If the simulator shows a red phone icon because its iPhone is not connected, paint it black.
