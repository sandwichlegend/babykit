# BabyKit

BabyKit is a free baby tracker for iPhone, iPad and Apple Watch. Log feeds, diapers, sleep and growth. Share a log with your family through iCloud, or keep it on one device.

## Features

### Sharing

- Invite a partner, nanny, or grandparent with an iCloud link. Everyone in the family can log and edit.
- Every entry shows who logged it.
- Track one baby or several, such as twins, in the same family.

### Breastfeeding

- Track each side, and switch sides within a single feed.
- Start a live timer, and follow it from the Live Activity without opening the app.
- Fix the start and end times while the feed is still running or after it ends.
- Forgot to stop the timer? BabyKit checks in after 45 minutes on one side. You can change that limit.

### Bottle feeding

- Record the amount and what's in the bottle: breast milk, formula, or mixed.
- Set your family's usual contents once. The amount starts at your last bottle, so most bottles take one tap.

### Pumping

- Track each breast, with optional amounts.

### Sleep and diapers

- Time naps and night sleep, with an optional location.
- Log diapers as wet, dirty, or both.

### Growth

- Record weight, height, and head circumference.
- See percentile charts: WHO charts to 24 months, CDC charts after.
- Babies born early are charted by corrected age.

### Custom categories

- Track anything else, such as tummy time, medicine, or temperature, as a single moment or with a timer, with an optional number and unit.

### Everyday use

- Put the actions you use most on the Home Screen. Each family member arranges their own.
- See the last seven days at a glance.
- Log from widgets, Siri, or the Action button.
- Edit the start and end time of anything with a timer.
- Deleted something by mistake? Undo it, or restore it from Trash for up to 7 days.

### Your data

- Export to CSV for your pediatrician or a spreadsheet, along with a complete file you can restore from.
- Restore a BabyKit export from **Settings → Your Data → Import Data**.

## Contributing

See [Contributing](CONTRIBUTING.md) for setup and testing. Report security issues [privately](SECURITY.md).

## License

BabyKit's source code is available under the [MIT License](LICENSE). Read the [Terms of Use](docs/legal/terms-of-use.md) and [Privacy Policy](docs/legal/privacy-policy.md).

See [NOTICE](NOTICE) for the terms that cover third-party icons, data and website assets.

## Development

Install Xcode 27.2 or later, the iOS 27.2 and watchOS simulator runtimes, and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Simulator builds need no signing credentials. To use another installed runtime, set `BABYLOG_IOS_RUNTIME` to its name, for example `iOS 27.3`.

```sh
scripts/test.sh
```

That runs the core tests on your Mac, generates `App/babylog.xcodeproj` from `App/project.yml`, and builds the app for an iPhone simulator. The generated project is not checked in.

- `Sources/BabylogCore` holds the domain, the rules, and the store. It has no UI and no CloudKit.
- `Sources/BabylogSync` maps records to and from the shape iCloud stores.
- `App/iOS` is the SwiftUI app, `App/Widgets` the widget extension, and `App/Shared` what both compile.

All user-facing text lives in `App/iOS/Localizable.xcstrings`. Don't edit it by hand. Write the English text in code, then run `scripts/sync-strings.sh` after a build to bring the catalog up to date.
