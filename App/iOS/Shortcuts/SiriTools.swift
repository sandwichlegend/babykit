import AppIntents

// The actions Siri may choose from any wording, filling in details such as "2 ounces" itself. While they are active,
// Siri ignores every App Shortcut phrase, so each phrase in BabylogShortcuts needs an action here that covers it. The
// "Start or End" actions are left out because Siri would have to guess between them and the separate ones.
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
