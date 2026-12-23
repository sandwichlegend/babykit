import rawCopy from "./copy.json";

export const SITE = {
  /** Set this once BabyKit is live on the App Store to turn every Coming Soon badge into a download link. */
  appStoreUrl: "" as string,
  /** Replace before deploying to babykit.app. */
  supportEmail: rawCopy.chrome.supportEmail,
};

export const copy = rawCopy;
