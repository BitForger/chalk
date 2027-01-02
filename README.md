![Chalk. A free workout tracker for your first set or your thousandth.](docs/images/banner.png)

Chalk is a workout tracker for iPhone, iPad and Apple Watch. It is quick to log with, needs no account, and your history stays yours.

<p align="center">
  <img src="docs/images/set.png" width="23%" alt="Logging a set of barbell squats: weight, reps and one large button">
  <img src="docs/images/rest.png" width="23%" alt="The rest timer, filling the screen, with the next set below it">
  <img src="docs/images/progress.png" width="23%" alt="Progress: this week, the last twelve weeks and the muscles trained">
  <img src="docs/images/month.png" width="23%" alt="History as a calendar, with a color for each kind of workout">
</p>

## What it does

- **Log a set with one tap.** The weight and reps are already filled in.
- **Get stronger without the math.** Routines ask for one more rep each time, then more weight once every set reaches the top of its rep range.
- **Time your rest** on a screen you can read from the bench, on the Lock Screen or on your wrist.
- **Follow your own routines,** or answer a few questions and let Chalk build a plan.
- **See your progress:** records, charts for every lift, and the muscles you have trained.
- **Load the bar** with a plate calculator that knows your target weight.
- **Look up** 983 exercises, or add your own.
- **Sync your devices.** Keep your iPhone and iPad the same through your own iCloud. This is off until you turn it on.
- **Train with a partner.** Invite someone through iCloud to follow your finished workouts. This is off until you turn it on.
- **Bring your history** from Strong, Hevy or Fitbod as a CSV file. Chalk suggests routines from the workouts in it. Export your history whenever you want.

There are no ads, analytics or tracking. Your workouts are stored on your device. The [privacy policy](PRIVACY.md) has the details, including the optional use of Apple Health and what a training partner can see.

## What you need

### To use it

- An iPhone or iPad with iOS 18 or later
- Optional: an Apple Watch with watchOS 11 or later

Chalk is not on the App Store yet. Until then, you can build it yourself.

### To build it

- A Mac with Xcode 27 or later, including the iOS and watchOS platforms
- An internet connection for the first build, when Xcode downloads [Yams](https://github.com/jpsim/Yams), the only outside package
- For the simulator, nothing else. For your own iPhone, a paid Apple Developer Program membership, because Chalk uses iCloud, push and time-sensitive notification entitlements

## Build and run

```sh
git clone https://github.com/BitForger/chalk.git
cd chalk
open Chalk.xcodeproj
```

Choose the `Chalk` scheme and an iPhone simulator, then press Run. To start with example workouts, add `-in-memory -sample-data -skip-onboarding` under Product > Scheme > Edit Scheme > Run > Arguments. Nothing is saved in that mode.

To run it on your own device, change these to your own:

- the team and the bundle identifiers of the app, widgets, plan preview and watch app, in Xcode under Signing & Capabilities
- the watch app's `WKCompanionAppBundleIdentifier` build setting, which must match the app's bundle identifier
- the app group in `Config/*.entitlements` and in `ChalkStore.appGroup`
- the iCloud container in `Config/Chalk.entitlements`

## Tests

```sh
cd Packages/ChalkCore && swift test     # models and logic, a few seconds
```

```sh
# Everything, from the repository root
xcodebuild test -project Chalk.xcodeproj -scheme Chalk -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

## Find your way around

| Folder | Contents |
|---|---|
| `Chalk` | The iPhone and iPad app |
| `ChalkWatch`, `ChalkWidgets` | The watch app, and the widgets and Live Activity |
| `ChalkPreview` | The Quick Look preview of plan files, which Messages needs to open them |
| `Packages/ChalkCore` | Models, exercises, calculations and storage, without any UI |
| `Brand`, [`BRAND.md`](BRAND.md) | The logo, colors, voice and the scripts that draw the artwork |
| [`AppStore`](AppStore/README.md) | Screenshots for the App Store |

Found a problem? [Open an issue](https://github.com/BitForger/chalk/issues). Issues are public, so leave out personal information.

## Credits

Exercise names and instructions come from [free-exercise-db](https://github.com/yuhonas/free-exercise-db) (The Unlicense), which is based on [exercises.json](https://github.com/wrkout/exercises.json). Its photos are not included.

Shared plans follow [OpenSet](https://github.com/getdiby/openset), written as YAML. [openset-yaml](https://github.com/BitForger/openset-yaml) describes the files. They are read and written with [Yams](https://github.com/jpsim/Yams) (MIT).

The headlines in the pictures are set in [Familjen Grotesk](https://github.com/Familjen-Sthlm/Familjen-Grotesk) (SIL Open Font License).

## License Notes

We commit not to pursue any license violation that results solely from the conflict between GPLv3 and the Apple App Store terms of service, provided you comply with the GPL in all other respects. Clones and significantly similar works are the exception to this.
