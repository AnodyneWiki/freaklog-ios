# FreakLog

Open-source iOS journal for substance use, forked from [PsyLog](https://codeberg.org/PsyLog/PsyLog-iOS). It keeps PsyLog's offline PsychonautWiki data, effect timelines, ratings, timed notes, tolerance chart, Live Activities, custom substances and units, and spray calculator.

**Public TestFlight beta coming soon™.**

## What FreakLog adds

- **Assistant.** Chat about your whole journal (search, favorites, patterns, what's still active) or summarize a session into its notes. Runs on Apple Intelligence (iOS 26) or your own OpenAI-compatible, Anthropic or Gemini key; optional Wikipedia and web lookups.
- **AnodyneWiki.** Dose tiers from logged doses, timings, user notes, experience reports, legal status, reagent tests and molecule structures next to PsychonautWiki data, from an instance of your choice.
- **Apple Watch.** Log recent substances and formulations with the Digital Crown, undo, and queue entries while the iPhone is out of reach.
- **Formulations.** Presets for products with several actives, logged at once and scaled from one amount.
- **Your own substance data.** Rename substances, set categories, override doses and durations per route, merge duplicates, and pick any color.
- **Richer logging.** Administration sites, locations, mood and energy in timed notes, moving and splitting ingestions with undo, and journal days that end after midnight.
- **Journal views.** All Ingestions list with a timeline, combined search over journal and substances, calendar, favorites, comparing timelines on one axis, a substance's history, and one statistics screen.
- **Apple Health.** Heart rate in experiences and on effect timelines.
- **Sync and backups.** Optional iCloud sync, lossless backups of everything including settings (optionally password-protected), and import/export for PW Journal.
- **Webhooks.** Send ingestions and timed notes to several Discord-compatible webhooks, and edit or delete the sent messages.
- **Shortcuts, widget and reminders.** Prefill ingestions or export the journal from Shortcuts, a discreet widget, private reminders, and choosable app icons.
- **iOS 26 design.** Liquid Glass throughout.

**Triple-tap the closed eye in Settings to show all substances.**

For substance information, we recommend [AnodyneWiki](https://anodyne.wiki), with [TripSit](https://tripsit.me/) as a secondary reference.

<p>
<img src="README Assets/presentation.png" width="100%">
</p>

## Building

Open `FreakLog.xcodeproj` in Xcode. Targets iOS 16.2 and watchOS 10 or later; dependencies come from Swift Package Manager.
