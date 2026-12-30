# App Store screenshots

Upload these in App Store Connect, in the order of their numbers. They are PNG files without transparency.

| Folder | Upload as | Size |
|---|---|---|
| `iphone-6.9` | iPhone with Dynamic Island (large) | 1320 × 2868 |
| `iphone-6.3` | iPhone with Dynamic Island (medium), required | 1206 × 2622 |
| `ipad-13` | iPad 13", required | 2064 × 2752 |
| `watch-46mm` | Apple Watch Series 10 to 12, required | 416 × 496 |

## App preview

`app-preview/iphone.mp4` is the video on the product page. Upload it under the large iPhone with Dynamic Island. App Store Connect scales it for the other iPhones. It is 886 × 1920, 29.6 seconds (30 is the most Apple allows), H.264 at 30 frames per second, with a silent stereo track. Apple's rules are in the [app preview specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications/).

## Header and search results

People on iOS 27 or later can see these on the product page and in search results. They are optional. In App Store Connect they go under Header and Search Results. Preview them there, because Apple crops them differently on each device.

| File in `header-and-search` | Upload as | Size |
|---|---|---|
| `header.png` | Product page header | 3840 × 1646 |
| `search-results.png` | Search results | 3840 × 2560 |
| `universal.png` | Universal: one picture for both places, instead of the other two | 5244 × 2950 |

Without a search picture, search results can show the first one to three screenshots, so the order of those matters. Sizes and safe areas are in Apple's [creative assets list](https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications).

## Keeping the sizes right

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
