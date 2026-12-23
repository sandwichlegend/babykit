interface Item {
  title: string;
  body: string;
}

interface Phrases {
  device: string;
  note: string;
  groups: { label: string; phrases: string[] }[];
}

export const AUTOMATIONS_PAGE = {
  title: "Shortcuts, Siri, and hands-free logging",
  intro: "Start timers, log diapers, and check recent care without opening the app.",
  jumps: [
    { id: "use-cases", label: "Ideas" },
    { id: "controls", label: "Controls" },
    { id: "siri", label: "Siri" },
    { id: "shortcuts", label: "Shortcuts" },
  ],
};

export const USE_CASES: (Item & { trigger: string; action: string })[] = [
  {
    trigger: "Action Button",
    action: "Start or End Breastfeed",
    title: "One-press 3am feeds",
    body: "Press once to start on the suggested next side. Press again when the feed is over.",
  },
  {
    trigger: "NFC tag",
    action: "Log Diaper Change",
    title: "Tap the changing table",
    body: "Stick a tag beside the wipes and tap it with your phone. The shortcut can log Wet every time, or ask Wet, Dirty, or Mixed.",
  },
  {
    trigger: "Bedtime shortcut",
    action: "Start Sleep",
    title: "One shortcut for bedtime",
    body: "Dim the lamp, turn on white noise, and start Sleep together. Add End Sleep to your morning shortcut.",
  },
  {
    trigger: "Time of day",
    action: "Log Dose",
    title: "Daily vitamins",
    body: "Run Log Dose each morning. Leave Amount blank to use that baby's Default dose.",
  },
];

export const CONTROLS: (Item & { icon: "heart" | "drop" })[] = [
  {
    title: "Breastfeed",
    body: "Shows whether a feed is running. Tap to start on the suggested next side, and tap again to end it.",
    icon: "heart",
  },
  {
    title: "Log Diaper Change",
    body: "Logs a diaper in one tap. Set each button to Wet, Dirty, or Mixed.",
    icon: "drop",
  },
];

/** Phrases come from `BabylogShortcuts.swift` and `WatchShortcutsProvider.swift`, without the "in BabyKit" that ends each one. */
export const SIRI: Phrases[] = [
  {
    device: "iPhone and iPad",
    note: "A diaper is Wet unless you say otherwise. Bottles reuse your last amount, and doses use the baby's Default dose.",
    groups: [
      { label: "Breastfeeding", phrases: ["Start breastfeeding", "Start the left side", "Switch to the right side", "End breastfeeding"] },
      { label: "Sleep", phrases: ["Baby fell asleep", "Baby woke up"] },
      { label: "Pumping", phrases: ["Start or stop pumping"] },
      { label: "Diapers", phrases: ["Log a diaper", "Log a dirty diaper"] },
      { label: "Bottles", phrases: ["Log a bottle"] },
      { label: "Medications", phrases: ["Log a dose", "Log medicine"] },
    ],
  },
  {
    device: "Apple Watch",
    note: "Siri asks for anything you leave out, and confirms every dose before saving it.",
    groups: [
      { label: "Recent care", phrases: ["When was the last feed", "When was the last sleep"] },
      { label: "Timers", phrases: ["Start sleep", "Start the left side", "Switch sides", "Stop sleep"] },
      { label: "Diapers", phrases: ["Log a wet diaper"] },
      { label: "Bottles", phrases: ["Log a breast milk bottle"] },
      { label: "Medications", phrases: ["Log medicine"] },
      { label: "Anything else", phrases: ["Log weight", "Log a note", "Log a custom category"] },
    ],
  },
];

export const SHORTCUTS: { group: string; actions: Item[] }[] = [
  {
    group: "Breastfeed",
    actions: [
      { title: "Start Breastfeed Side", body: "Starts on the side you choose or the suggested next one. If a feed is running, switches sides." },
      { title: "End Breastfeed", body: "Ends the running feed." },
      { title: "Start or End Breastfeed", body: "Ends the running feed, or starts one." },
    ],
  },
  {
    group: "Sleep",
    actions: [
      { title: "Start Sleep", body: "Starts the timer, or tells you it's already running." },
      { title: "End Sleep", body: "Ends the timer and saves the Sleep." },
      { title: "Start or End Sleep", body: "Ends the running timer, or starts one." },
    ],
  },
  {
    group: "Pumping",
    actions: [
      { title: "Start Pumping", body: "Starts on Left, Right, or Both. Both is the default." },
      { title: "End Pumping", body: "Ends the running session." },
      { title: "Start or End Pumping", body: "Ends the running session, or starts one." },
    ],
  },
  {
    group: "Quick logging",
    actions: [
      { title: "Log Diaper Change", body: "Wet, Dirty, or Mixed. Wet is the default." },
      { title: "Log Bottle Feed", body: "Leave Amount blank to reuse your last one." },
      { title: "Log Dose", body: "Leave Amount blank to use the Default dose." },
      { title: "Log Note", body: "Saves whatever you type or dictate." },
    ],
  },
];
