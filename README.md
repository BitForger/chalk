# Chalk

A free workout tracker for iPhone, iPad and Apple Watch.

## Requirements

- Xcode 27 or later
- iOS 18 / watchOS 11 or later

Open `Chalk.xcodeproj` and run the `Chalk` scheme. To build with your own developer account, change the team, the bundle identifiers and the app group.

## Tests

```sh
cd Packages/ChalkCore && swift test     # models and logic, a few seconds
xcodebuild test -project Chalk.xcodeproj -scheme Chalk -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

## Credits

Exercise names and instructions come from [free-exercise-db](https://github.com/yuhonas/free-exercise-db) (The Unlicense), which is based on [exercises.json](https://github.com/wrkout/exercises.json). Its photos are not included.

Shared plans follow [OpenSet](https://github.com/getdiby/openset), written as YAML. [openset-yaml](https://github.com/BitForger/openset-yaml) describes the files. They are read and written with [Yams](https://github.com/jpsim/Yams) (MIT).
