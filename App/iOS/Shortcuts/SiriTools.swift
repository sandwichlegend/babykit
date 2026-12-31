import AppIntents

// The actions Siri may choose from any wording, filling in details such as "2 ounces" itself. While they are active,
// Siri ignores every App Shortcut phrase, so each phrase in BabylogShortcuts needs an action here that covers it. The
// "Toggle" phrases are the exception: Siri could pick "Start or End Sleep" for "start sleep" and end a running one.
// ToolIntent first appears in the 27.3 SDK, and hosted CI still builds with Xcode 27.2.
#if canImport(AppIntents, _version: 301.2)
@available(iOS 27.3, *) extension StartBreastfeedIntent: ToolIntent {}
@available(iOS 27.3, *) extension EndBreastfeedIntent: ToolIntent {}
@available(iOS 27.3, *) extension StartSleepIntent: ToolIntent {}
@available(iOS 27.3, *) extension EndSleepIntent: ToolIntent {}
@available(iOS 27.3, *) extension StartPumpingIntent: ToolIntent {}
@available(iOS 27.3, *) extension EndPumpingIntent: ToolIntent {}
@available(iOS 27.3, *) extension LogBottleFeedIntent: ToolIntent {}
@available(iOS 27.3, *) extension LogDiaperChangeIntent: ToolIntent {}
@available(iOS 27.3, *) extension LogDoseIntent: ToolIntent {}
@available(iOS 27.3, *) extension LogNoteIntent: ToolIntent {}
#endif
