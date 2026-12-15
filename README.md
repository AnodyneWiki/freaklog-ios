# FreakLog

FreakLog is an open-source iOS journal for tracking substance use and a fork of [PsyLog](https://codeberg.org/PsyLog/PsyLog-iOS).

**Public TestFlight beta coming soon™.**

## What FreakLog adds

- **Assistant:** chat about your journal or summarize sessions, on-device (iOS 26) or with your OpenAI, Anthropic or Gemini key
- **AnodyneWiki:** dose tiers, timings, user notes, reports and structures next to PsychonautWiki
- **Apple Watch:** quick logging with undo
- **Formulations:** log multi-substance products in one step
- **Custom data:** rename, recategorize, recolor, merge substances; override doses and durations per route
- **Logging:** administration sites, locations, mood and energy, move or split ingestions
- **Views:** All Ingestions, unified search, timeline comparison, Apple Health heart rate
- **Data:** iCloud sync, lossless backups with optional password, PW Journal import/export, Discord webhooks
- **iOS:** Shortcuts, widget, reminders, app icons, Liquid Glass

**Triple-tap the closed eye in Settings to show all substances.**

For substance information, we recommend [AnodyneWiki](https://anodyne.wiki), with [TripSit](https://tripsit.me/) as a secondary reference.

<p>
<img src="README Assets/presentation.png" width="100%">
</p>

## Building

Open `FreakLog.xcodeproj` in Xcode. Targets iOS 16.2 and watchOS 10+; dependencies via Swift Package Manager.
