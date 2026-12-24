#!/bin/bash
# Runs the XCUITest suite against babylog-dev on slot-scoped simulators, iPhone and iPad side by side in one slot.
# The slot's workers (scripts/sim.sh with-e2e-slot --workers auto, or BABYLOG_E2E_WORKERS) are split between them.
# At most BABYLOG_E2E_SLOTS heavy jobs (default 2) go at once on this Mac; the rest wait their turn.
#   scripts/e2e-test.sh                                       run every test (iPhone + iPad)
#   scripts/e2e-test.sh --smoke                               run critical journeys on iPhone
#   scripts/e2e-test.sh --extended                            run the daily journeys, including smoke
#   scripts/e2e-test.sh EditorCrudTests/testEditExistingEntry run one class or test
#   scripts/e2e-test.sh --test-without-building [...]         reuse products from `xcodebuild build-for-testing`
#   scripts/e2e-test.sh --changed-since <ref>                 skip unless App/ or Sources/ changed since <ref>; full when <ref> is empty
#   scripts/e2e-test.sh --affected-since <ref>                run PR-blocking UI-risk/smoke tests and report deferred post-merge tests
#   scripts/e2e-test.sh --deferred-since <ref> [--strict-base] run deferred post-merge UI tests across commits since <ref>
#   scripts/e2e-test.sh --dry-run --affected-since <ref>      print PR classification, blocking tests, and deferred tests without booting a simulator
#   scripts/e2e-test.sh --dry-run --deferred-since <ref>      print deferred post-merge tests without booting a simulator
#   scripts/e2e-test.sh --check-table                         verify every App/ and Sources/ file is mapped, tiers are valid, and targets exist
# Results: build/e2e/E2E.xcresult and build/e2e/E2E-iPad.xcresult (open in Xcode for failure screenshots and logs).
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/ios-runtime.sh
source scripts/ci-paths.sh

smoke_targets=(
  EditorColdLaunchTests/testEditorsStayOpenAfterColdLaunch
  EditorColdLaunchTests/testFirstEntryFromWelcome
  LoggingTests/testLogBottleFeed
  TimerTests/testBreastfeedTimerLifecycle
  TimerTests/testSleepTimer
  EditorCrudTests/testEditExistingEntry
  TrashTests/testDeleteThenRestoreFromTrash
  BabyTests/testSwitchingBabiesScopesEveryTab
  LoggingTests/testLogDose
  LinkTests/testDeepLinksOpenTheRightEditor
)

extended_targets=(
  "${smoke_targets[@]}"
  EditorCrudTests/testTappingTheAmountUnitOpensTheNumberPad
  LoggingTests/testLogMeasurementWithDecimalComma
  TimerTests/testTimerBarStacksTwoTimers
  TimerTests/testPumpingOnBoth
  RolesAndEditHistoryTests/testCaregiverGatingInSettingsEditorAndTrash
  RolesAndEditHistoryTests/testEditHistoryAndUndo
  HomeTests/testEditQuickActions
  ImportExportTests/testImportingAnotherFamilysExportAddsItsBaby
  GoalTests/testNewbornDiaperChartLifecycle
  DataChartsTests/testPressAndHoldScrubsAChart
  DataChartsTests/testGrowthPercentiles
  InsightsTests/testAskSheetAndAskAboutThis
  LayoutContinuityTests/testRotationKeepsRunningTimerAndOpenEditor
  LayoutContinuityTests/testRotationKeepsHomeScrollPosition
  LayoutDataRotationTests/testDataStaysOpenAcrossRotation
  LayoutDataRotationTests/testRotationKeepsArchivedGoalDetail
  LayoutDataRotationTests/testRotationKeepsEditGoalSheet
)

dry_run=""
test_without_building=""
smoke_mode=""
changed_since_set=""
changed_since_base=""
policy=""
policy_base=""
strict_base=""
check_table=""
positional=()

while (($#)); do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    --test-without-building) test_without_building=1; shift ;;
    --smoke|--extended) smoke_mode=$1; shift ;;
    --check-table) check_table=1; shift ;;
    --strict-base) strict_base=1; shift ;;
    --changed-since)
      changed_since_set=1
      changed_since_base="${2:-}"
      shift $(( $# < 2 ? $# : 2 ))
      ;;
    --affected-since|--deferred-since)
      if [ -n "$policy" ]; then
        echo "Choose either --affected-since or --deferred-since" >&2
        exit 2
      fi
      policy="${1#--}"
      policy="${policy%-since}"
      policy_base="${2:-}"
      shift $(( $# < 2 ? $# : 2 ))
      ;;
    *) positional+=("$1"); shift ;;
  esac
done

if [ -n "$changed_since_set" ]; then
  if [ -n "$changed_since_base" ] && git diff --quiet "$changed_since_base"...HEAD -- App Sources Tests/BabylogCoreTests/Fixtures/mango-synthetic.zip; then
    echo "E2E tests skipped: nothing in App/, Sources/, or E2E fixtures changed since $changed_since_base"
    exit 0
  fi
fi

affected_table='
pr App/UITests/AppearanceTests.swift AppearanceTests
pr App/UITests/BabyTests.swift BabyTests
pr App/UITests/DataChartsTests.swift DataChartsTests
pr App/UITests/EditorColdLaunchTests.swift EditorColdLaunchTests
pr App/UITests/EditorCrudTests.swift EditorCrudTests
pr App/UITests/EditorTimingTests.swift EditorTimingTests
pr App/UITests/GoalTests.swift GoalTests
pr App/UITests/HomeTests.swift HomeTests
pr App/UITests/ImportExportTests.swift ImportExportTests
pr App/UITests/InsightsTests.swift InsightsTests
pr App/UITests/LayoutContinuityTests.swift LayoutContinuityTests
pr App/UITests/LayoutDataRotationTests.swift LayoutDataRotationTests
pr App/UITests/LinkTests.swift LinkTests
pr App/UITests/LoggingTests.swift LoggingTests
pr App/UITests/MedicationTests.swift MedicationTests
pr App/UITests/OnboardingPadTests.swift OnboardingPadTests
pr App/UITests/RolesAndEditHistoryTests.swift RolesAndEditHistoryTests
pr App/UITests/TimerTests.swift TimerTests
pr App/UITests/TrashTests.swift TrashTests
pr App/UITests/UnitsTests.swift UnitsTests
pr App/UITests/WatchSettingsTests.swift WatchSettingsTests
pr App/UITests/BabylogUITestCase.swift SMOKE
pr App/UITests/Info.plist SMOKE
defer App/iOS/Home/AppDesign.swift SMOKE
defer App/iOS/Home/Outfits.swift AppearanceTests
defer App/iOS/Home/OutfitMotion.swift AppearanceTests
defer App/iOS/Home/OutfitPrintLayout.swift AppearanceTests
defer App/iOS/Home/OutfitEffects.swift AppearanceTests
pr App/iOS/Home/HomeStyle.swift AppearanceTests/testLogListStyles TrashTests/testDeleteThenRestoreFromTrash
defer App/iOS/Home/HomeChapters.swift AppearanceTests
defer App/iOS/Home/HomeTopSlot.swift HomeTests
pr App/iOS/Home/QuickActionsSection.swift HomeTests LoggingTests/testLogBottleFeed TimerTests/testBreastfeedTimerLifecycle
pr App/iOS/Home/EntryEditor EditorCrudTests EditorTimingTests/testPickedTimesAreSaved LoggingTests/testLogBottleFeed TimerTests/testBreastfeedTimerLifecycle TimerTests/testTimerBarDragRoundTrip
defer App/Shared/AnimatedGlyphs.swift EditorTimingTests/testTimedKindsOpenOnTheirTimer TimerTests/testTimerBarStacksTwoTimers
defer App/iOS/Home/EntryRow.swift SMOKE
pr App/iOS/Home/HomeScreen.swift SMOKE
defer App/iOS/EditHistory/EditHistoryFormatting.swift RolesAndEditHistoryTests
pr App/iOS/EditHistory/EditHistoryScreen.swift RolesAndEditHistoryTests
pr App/iOS/Timers/ TimerTests/testBreastfeedTimerLifecycle TimerTests/testSleepTimer TimerTests/testTimerBarStacksTwoTimers TimerTests/testTimerBarDragRoundTrip EditorTimingTests/testPickedTimesAreSaved TimerTests/testShortReverseScrollRevealsTimerBar
pr App/iOS/Home/TimerConflictPrompt.swift TimerTests/testContinueLastFeedOrNewFeed
defer App/iOS/Kinds/BottleKind.swift LoggingTests/testLogBottleFeed EditorCrudTests/testEditExistingEntry EditorCrudTests/testTappingTheAmountUnitOpensTheNumberPad
defer App/iOS/Kinds/BreastfeedKind.swift TimerTests/testBreastfeedTimerLifecycle TimerTests/testContinueLastFeedOrNewFeed LoggingTests/testLogBreastfeedMoment
pr App/iOS/Kinds/CustomKind.swift LoggingTests/testLogCustomCategoryEntry LoggingTests/testCustomNumberKeepsThousandths
defer App/iOS/Kinds/DiaperKind.swift LoggingTests/testLogDiaperChange LinkTests
defer App/iOS/Kinds/DoseKind.swift LoggingTests/testLogDose BabyTests/testPerBabyDefaultDoseNeedsTwoBabies
defer App/iOS/Kinds/MeasurementKind.swift LoggingTests/testLogMeasurement LoggingTests/testLogMeasurementWithDecimalComma
defer App/iOS/Kinds/NoteKind.swift LoggingTests/testLogNote
defer App/iOS/Kinds/PumpingKind.swift TimerTests/testPumpingOnBoth
defer App/iOS/Kinds/SleepKind.swift TimerTests/testSleepTimer LoggingTests/testLogSleepEarlier
defer App/iOS/Kinds/EntryKindDescriptor.swift SMOKE
defer App/iOS/Kinds/TimedEntryViews.swift TimerTests/testSleepTimer TimerTests/testBreastfeedTimerLifecycle EditorTimingTests/testPickedTimesAreSaved
pr App/iOS/MainTabView.swift SMOKE
pr App/iOS/Layout/ LayoutContinuityTests LayoutDataRotationTests TimerTests/testTimerBarStacksTwoTimers
pr Sources/BabylogCore/Layout/ LayoutContinuityTests LayoutDataRotationTests
defer App/iOS/Settings/ActionsSettings.swift HomeTests EditorTimingTests/testTimedKindsOpenOnTheirTimer
defer App/iOS/Settings/AppearanceSettings.swift AppearanceTests
pr App/iOS/Settings/BabiesSettings.swift BabyTests/testAddSecondBaby BabyTests/testEmojiAvatar UnitsTests/testCorrectedAgeForBabyBornEarly GoalTests/testOvernightSettingsAndBabyBirthTime
pr App/iOS/Settings/DataSettings.swift ImportExportTests RolesAndEditHistoryTests/testCaregiverGatingInSettingsEditorAndTrash LoggingTests/testLogCustomCategoryEntry MedicationTests/testAddMedicationWithDefaultDose
pr App/iOS/Settings/ImportScreen.swift ImportExportTests
defer App/iOS/Settings/GrowthSettings.swift DataChartsTests/testGrowthPercentiles UnitsTests/testCorrectedAgeForBabyBornEarly
defer App/iOS/Settings/MedicationIconPicker.swift MedicationTests LoggingTests/testLogDose BabyTests/testPerBabyDefaultDoseNeedsTwoBabies
pr App/iOS/Settings/MedicationsSettings.swift MedicationTests LoggingTests/testLogDose BabyTests/testPerBabyDefaultDoseNeedsTwoBabies
defer App/iOS/Settings/SFSymbols.txt MedicationTests
pr App/iOS/Settings/SharingSettings.swift RolesAndEditHistoryTests BabyTests/testAddSecondBaby
defer App/iOS/Settings/TimerSettings.swift TimerTests/testTimerLimitStaysRunningPastLimit RolesAndEditHistoryTests/testCaregiverGatingInSettingsEditorAndTrash
defer App/iOS/Settings/OvernightSettings.swift GoalTests/testOvernightSettingsAndBabyBirthTime
pr App/iOS/Settings/SettingsScreen.swift SMOKE
skip App/iOS/Babies/AvatarCropperView.swift
defer App/iOS/Babies/BabyAvatarView.swift BabyTests/testEmojiAvatar
pr App/iOS/Babies/BabyEditorScreen.swift EditorColdLaunchTests/testFirstEntryFromWelcome BabyTests/testEmojiAvatar GoalTests/testOvernightSettingsAndBabyBirthTime UnitsTests/testCorrectedAgeForBabyBornEarly
pr App/iOS/Babies/BabyHeaderCarousel.swift BabyTests/testSwitchingBabiesScopesEveryTab BabyTests/testSwipingAndTappingSwitchesBabies BabyTests/testBabyHeaderShowsAgeAndOpensTheBabyMenuOnEveryTab TimerTests/testShortReverseScrollRevealsTimerBar
pr App/iOS/Babies/BabySideRail.swift LayoutContinuityTests/testRotationKeepsRunningTimerAndOpenEditor
skip App/iOS/Babies/CameraPickerView.swift
pr App/iOS/Babies/EmojiPickerSheet.swift BabyTests/testEmojiAvatar
defer App/iOS/Babies/Emojis.tsv BabyTests/testEmojiAvatar
pr App/iOS/Data/AskSheet.swift InsightsTests/testAskSheetAndAskAboutThis InsightsTests/testAskWithoutAHighlight
pr App/iOS/Data/DailyChartsSection.swift DataChartsTests/testPressAndHoldScrubsAChart DataChartsTests/testFeedingDetailPages
defer App/iOS/Data/DailyPatternsSection.swift DataChartsTests
pr App/iOS/Data/DataScreen.swift DataChartsTests/testDataCardsComeInFeedingFirstOrder InsightsTests/testHighlightCardEvidenceAndDismiss GoalTests/testCustomGoalLivesOnDataOnly LayoutDataRotationTests/testDataStaysOpenAcrossRotation
pr App/iOS/Data/DesignLayout.swift DataChartsTests/testDataCardsComeInFeedingFirstOrder InsightsTests/testHighlightCardEvidenceAndDismiss GoalTests/testCustomGoalLivesOnDataOnly LayoutDataRotationTests/testDataStaysOpenAcrossRotation
pr App/iOS/Data/FeedingDetailScreen.swift DataChartsTests/testFeedingDetailPages
pr App/iOS/Data/HighlightDetailSheet.swift InsightsTests/testHighlightCardEvidenceAndDismiss
pr App/iOS/Data/HighlightSection.swift InsightsTests/testHighlightCardEvidenceAndDismiss InsightsTests/testAskSheetAndAskAboutThis
pr App/iOS/Data/IntelligenceAcknowledgmentSheet.swift InsightsTests/testAppleIntelligenceAcknowledgmentAndOnDeviceOnly
pr App/iOS/Data/Last24HoursSection.swift DataChartsTests/testLast24HoursShowsOnlyLoggedActivities LayoutContinuityTests/testWideHomeShowsTodaySummaryWithLast24Hours
defer App/iOS/Data/MilkFlowScreen.swift DataChartsTests
defer App/iOS/Data/MilkFlowSection.swift DataChartsTests
pr App/iOS/Goals/DataGoalsSection.swift GoalTests LayoutDataRotationTests/testRotationKeepsNewGoalSheet LayoutDataRotationTests/testRotationKeepsEditGoalSheet LayoutDataRotationTests/testRotationKeepsArchivedGoalDetail
pr App/iOS/Goals/GoalDetailScreen.swift GoalTests LayoutDataRotationTests/testRotationKeepsArchivedGoalDetail LayoutDataRotationTests/testRotationKeepsEditGoalSheet
pr App/iOS/Goals/GoalEditorSheet.swift GoalTests LayoutDataRotationTests/testRotationKeepsNewGoalSheet LayoutDataRotationTests/testRotationKeepsEditGoalSheet
defer App/iOS/Goals/GoalFormatting.swift GoalTests
defer App/iOS/Goals/GoalRowViews.swift GoalTests
defer App/iOS/Goals/GoalTrendChart.swift GoalTests
defer App/iOS/Intelligence/ InsightsTests
pr App/iOS/Growth/ DataChartsTests/testGrowthPercentiles UnitsTests/testCorrectedAgeForBabyBornEarly LoggingTests/testLogMeasurement
pr App/iOS/Trash/ TrashTests RolesAndEditHistoryTests
pr App/iOS/AppModel.swift SMOKE
pr App/iOS/BabylogApp.swift SMOKE
pr App/iOS/DateField.swift SMOKE
defer App/iOS/FlowLayout.swift SMOKE
defer App/iOS/Haptic.swift SMOKE
pr App/iOS/Info.plist SMOKE
skip App/iOS/PrivacyInfo.xcprivacy
pr App/iOS/Localizable.xcstrings SMOKE
pr App/iOS/Onboarding/ OnboardingPadTests LinkTests/testDeepLinkWaitsForAgreement EditorColdLaunchTests/testBackFromFeatureTourReturnsToWelcome EditorColdLaunchTests/testFirstEntryFromWelcome
pr App/iOS/SampleData/ SMOKE
defer App/iOS/StoreTimeText.swift SMOKE
pr App/iOS/babylog.entitlements SMOKE
skip App/iOS/AppIcon.icon/
skip App/iOS/AppIconDev.icon/
skip App/iOS/AppIconR2.icon/
skip App/iOS/Assets.xcassets/
skip App/iOS/Shortcuts/
skip App/iOS/Sync/
skip App/iOS/Watch/
defer App/iOS/Settings/WatchPreviewCards.swift WatchSettingsTests
pr App/iOS/Settings/WatchSettingsScreen.swift WatchSettingsTests
pr App/Shared/AppConfig.swift SMOKE
pr App/Shared/AppGroup.swift SMOKE
pr App/Shared/AppLink.swift LinkTests
skip App/Shared/BackgroundSync.swift
skip App/Shared/KindIcons.xcassets/
defer App/Shared/OutfitCloset.swift AppearanceTests
skip App/Shared/Outfits.xcassets/
defer App/Shared/KindStyle.swift SMOKE
skip App/Shared/ShortcutsActions.swift
defer App/Shared/TimerActivity.swift TimerTests/testBreastfeedTimerLifecycle TimerTests/testSleepTimer TimerTests/testTimerBarStacksTwoTimers
defer App/Shared/TimerCoordinator.swift TimerTests/testBreastfeedTimerLifecycle TimerTests/testSleepTimer TimerTests/testTimerBarStacksTwoTimers
defer App/Shared/UnitFormatting.swift UnitsTests LoggingTests/testLogMeasurementWithDecimalComma
pr App/Config/Base.xcconfig SMOKE
skip App/Config/Signing.xcconfig
pr App/Config/Channels/Dev.xcconfig SMOKE
skip App/Config/Channels/Prod.xcconfig
skip App/Config/Channels/R2.xcconfig
pr App/project.yml SMOKE
skip App/Widgets/
skip App/Watch/
skip App/WatchWidgets/
skip App/CloudKit/
skip App/AppTests/
skip App/SnapshotTests/
defer Sources/BabylogCore/Domain/ClockTime.swift SMOKE
defer Sources/BabylogCore/Domain/DateInterval+Editing.swift SMOKE
defer Sources/BabylogCore/Domain/Duplicates.swift SMOKE
defer Sources/BabylogCore/Domain/Duration+TimeInterval.swift SMOKE
defer Sources/BabylogCore/Domain/EditHistory.swift RolesAndEditHistoryTests
defer Sources/BabylogCore/Domain/Entry.swift SMOKE
defer Sources/BabylogCore/Domain/EntryEditMerge.swift SMOKE
defer Sources/BabylogCore/Domain/Family.swift SMOKE
defer Sources/BabylogCore/Domain/Goal.swift GoalTests/testCustomBottleLimitsSurviveRelaunch GoalTests/testNewbornDiaperChartLifecycle ImportExportTests/testExportAllData
defer Sources/BabylogCore/Domain/Identifiers.swift SMOKE
defer Sources/BabylogCore/Domain/LiveActivityPlan.swift TimerTests/testBreastfeedTimerLifecycle TimerTests/testSleepTimer TimerTests/testTimerBarStacksTwoTimers
defer Sources/BabylogCore/Domain/Medication.swift MedicationTests LoggingTests/testLogDose BabyTests/testPerBabyDefaultDoseNeedsTwoBabies
defer Sources/BabylogCore/Domain/Moment.swift SMOKE
defer Sources/BabylogCore/Domain/NewEntryTiming.swift SMOKE
defer Sources/BabylogCore/Domain/Permissions.swift RolesAndEditHistoryTests
skip Sources/BabylogCore/Domain/SleepOverlap.swift
defer Sources/BabylogCore/Domain/StoppedTimerShelf.swift TimerTests/testBreastfeedTimerLifecycle TimerTests/testSleepTimer TimerTests/testTimerBarStacksTwoTimers
defer Sources/BabylogCore/Domain/TimerReading.swift TimerTests/testBreastfeedTimerLifecycle TimerTests/testSleepTimer TimerTests/testTimerBarStacksTwoTimers
defer Sources/BabylogCore/Domain/Timers.swift TimerTests/testBreastfeedTimerLifecycle TimerTests/testSleepTimer TimerTests/testTimerBarStacksTwoTimers
defer Sources/BabylogCore/Export/ ImportExportTests
defer Sources/BabylogCore/FieldMap/ SMOKE
defer Sources/BabylogCore/Files/ ImportExportTests
defer Sources/BabylogCore/Goals/ GoalTests
defer Sources/BabylogCore/Growth/ DataChartsTests/testGrowthPercentiles UnitsTests/testCorrectedAgeForBabyBornEarly LoggingTests/testLogMeasurement
defer Sources/BabylogCore/Import/ ImportExportTests
defer Sources/BabylogCore/Insights/ InsightsTests
skip Sources/BabylogCore/QuickActions/ActivityWidget.swift
skip Sources/BabylogCore/QuickActions/GlanceItems.swift
defer Sources/BabylogCore/QuickActions/QuickActions.swift HomeTests EditorColdLaunchTests/testEditorsStayOpenAfterColdLaunch
defer Sources/BabylogCore/QuickActions/QuickLog.swift SMOKE
pr Sources/BabylogCore/SampleData/ SMOKE
defer Sources/BabylogCore/Store/BabyLog.swift SMOKE
defer Sources/BabylogCore/Store/BabyLog+Bottle.swift LoggingTests/testLogBottleFeed EditorCrudTests/testEditExistingEntry EditorCrudTests/testTappingTheAmountUnitOpensTheNumberPad
defer Sources/BabylogCore/Store/BabyLog+CustomCategories.swift LoggingTests/testLogCustomCategoryEntry LoggingTests/testCustomNumberKeepsThousandths
defer Sources/BabylogCore/Store/BabyLog+Diaper.swift LoggingTests/testLogDiaperChange LinkTests
defer Sources/BabylogCore/Store/BabyLog+EditHistory.swift RolesAndEditHistoryTests
defer Sources/BabylogCore/Store/BabyLog+Entries.swift SMOKE
defer Sources/BabylogCore/Store/BabyLog+Family.swift SMOKE
defer Sources/BabylogCore/Store/BabyLog+Goals.swift GoalTests/testCustomBottleLimitsSurviveRelaunch GoalTests/testNewbornDiaperChartLifecycle ImportExportTests/testExportAllData
skip Sources/BabylogCore/Store/BabyLog+HandsFree.swift
defer Sources/BabylogCore/Store/BabyLog+MedicationSettings.swift MedicationTests LoggingTests/testLogDose BabyTests/testPerBabyDefaultDoseNeedsTwoBabies
defer Sources/BabylogCore/Store/BabyLog+Medications.swift MedicationTests LoggingTests/testLogDose BabyTests/testPerBabyDefaultDoseNeedsTwoBabies
defer Sources/BabylogCore/Store/BabyLog+Roles.swift RolesAndEditHistoryTests
defer Sources/BabylogCore/Store/BabyLog+Sharing.swift RolesAndEditHistoryTests
skip Sources/BabylogCore/Store/BabyLog+SleepOverlaps.swift
defer Sources/BabylogCore/Store/BabyLog+Timers.swift TimerTests/testBreastfeedTimerLifecycle TimerTests/testSleepTimer TimerTests/testTimerBarStacksTwoTimers
defer Sources/BabylogCore/Store/BabyLog+Trash.swift TrashTests RolesAndEditHistoryTests
defer Sources/BabylogCore/Store/Chapters.swift AppearanceTests
defer Sources/BabylogCore/Store/DailyCharts.swift DataChartsTests/testPressAndHoldScrubsAChart DataChartsTests/testFeedingDetailPages
defer Sources/BabylogCore/Store/DailyPatterns.swift DataChartsTests
defer Sources/BabylogCore/Store/DaySummary.swift SMOKE
defer Sources/BabylogCore/Store/FeedLog.swift DataChartsTests/testFeedingDetailPages InsightsTests/testHighlightCardEvidenceAndDismiss
defer Sources/BabylogCore/Store/MilkFlow.swift DataChartsTests
defer Sources/BabylogCore/Store/RollingSummary.swift DataChartsTests/testLast24HoursShowsOnlyLoggedActivities BabyTests/testSwitchingBabiesScopesEveryTab
defer Sources/BabylogCore/Store/Rows.swift SMOKE
defer Sources/BabylogCore/Store/RunningTimer.swift TimerTests/testBreastfeedTimerLifecycle TimerTests/testSleepTimer TimerTests/testTimerBarStacksTwoTimers
defer Sources/BabylogCore/Store/WallClock.swift SMOKE
defer Sources/BabylogCore/Units/ UnitsTests LoggingTests/testLogMeasurementWithDecimalComma
skip Sources/BabylogSync/
skip Sources/BabylogWatchCore/
defer Tests/BabylogCoreTests/Fixtures/mango-synthetic.zip ImportExportTests
'

ipad_classes=(LayoutContinuityTests LayoutDataRotationTests OnboardingPadTests)
is_ipad_target() { [[ " ${ipad_classes[*]} " == *" ${1%%/*} "* ]]; }

select_journeys() {
  AFFECTED_TABLE="$affected_table" SMOKE_TARGETS="${smoke_targets[*]}" \
    EXTENDED_TARGETS="${extended_targets[*]}" IPAD_CLASSES="${ipad_classes[*]}" \
    python3 scripts/e2e-select.py "$@"
}

if [ -n "$check_table" ]; then
  select_journeys check-table
  exit 0
fi

selected=()
if [ "$smoke_mode" = --extended ]; then
  selected=("${extended_targets[@]}")
elif [ "$smoke_mode" = --smoke ]; then
  selected=("${smoke_targets[@]}")
  echo "E2E: running critical journeys (${#smoke_targets[@]} tests)"
elif [ -n "$policy" ]; then
  output="$(select_journeys "$policy" "$policy_base" "${strict_base:-0}")"
  while IFS= read -r line; do
    case "$line" in
      selected\ *) selected+=("${line#selected }") ;;
      *) echo "$line" ;;
    esac
  done <<<"$output"
  if [ ${#selected[@]} -eq 0 ]; then
    echo "E2E tests skipped: no $policy UI tests for what changed since $policy_base"
    exit 0
  fi
fi

iphone_targets=() ipad_targets=()
full_suite=0
if [ ${#selected[@]} -eq 0 ] && [ ${#positional[@]} -gt 0 ]; then
  selected=("${positional[@]}")
fi
if [ ${#selected[@]} -gt 0 ]; then
  for target in "${selected[@]}"; do
    if [[ "$target" == */* && " ${selected[*]} " == *" ${target%%/*} "* ]]; then continue; fi
    if is_ipad_target "$target"; then ipad_targets+=("$target"); else iphone_targets+=("$target"); fi
  done
  if ((${#iphone_targets[@]})); then echo "E2E: iPhone ${iphone_targets[*]}"; fi
  if ((${#ipad_targets[@]})); then echo "E2E: iPad ${ipad_targets[*]}"; fi
else
  full_suite=1
  iphone_targets+=("") ipad_targets+=("${ipad_classes[@]}")
  echo "E2E: running the full iPhone and iPad suite"
fi
if [ -n "$dry_run" ]; then exit 0; fi

scripts/sim.sh reap --quiet || true

if [ -z "$test_without_building" ] || [ ! -d App/babylog.xcodeproj ]; then
  (cd App && xcodegen generate --quiet)
fi
mkdir -p build/e2e

# Use test-without-building when requested and build-for-testing products already exist.
xcode_action="test"
if [ -n "$test_without_building" ]; then
  if compgen -G "$BABYLOG_RESOLVED_DERIVED_DATA/Build/Products/babylog-dev_iphonesimulator*.xctestrun" >/dev/null 2>&1; then
    xcode_action=test-without-building
  else
    echo "E2E: no .xctestrun found in $BABYLOG_RESOLVED_DERIVED_DATA/Build/Products; falling back to xcodebuild test" >&2
  fi
fi

iterations="${BABYLOG_E2E_ITERATIONS:-2}"

# XCTest parallelizes across classes, so a family never needs more workers than it has classes.
iphone_needed=0 ipad_needed=0
iphone_args=() ipad_args=()
if [ ${#iphone_targets[@]} -gt 0 ]; then
  iphone_classes=()
  for target in "${iphone_targets[@]}"; do
    iphone_args+=("-only-testing:BabylogUITests${target:+/$target}")
    if [ -n "$target" ]; then
      iphone_classes+=("${target%%/*}")
    else
      for file in App/UITests/*Tests.swift; do
        is_ipad_target "$(basename "$file" .swift)" || iphone_classes+=("$(basename "$file" .swift)")
      done
    fi
  done
  for cls in "${ipad_classes[@]}"; do iphone_args+=("-skip-testing:BabylogUITests/$cls"); done
  iphone_needed=$(printf '%s\n' "${iphone_classes[@]}" | sort -u | wc -l | tr -d ' ')
fi
if [ ${#ipad_targets[@]} -gt 0 ]; then
  for target in "${ipad_targets[@]}"; do ipad_args+=("-only-testing:BabylogUITests/$target"); done
  ipad_needed=$(printf '%s\n' "${ipad_targets[@]%%/*}" | sort -u | wc -l | tr -d ' ')
fi

if ((iphone_needed && ipad_needed)); then
  requested_max=$((iphone_needed + ipad_needed < 5 ? iphone_needed + ipad_needed : 5))
elif ((iphone_needed)); then
  requested_max=$((iphone_needed < 4 ? iphone_needed : 4))
else
  requested_max=$((ipad_needed < 2 ? ipad_needed : 2))
fi
if [ -n "${BABYLOG_E2E_WORKERS:-}" ]; then
  slot_flags=(--workers "$BABYLOG_E2E_WORKERS")
else
  slot_flags=(--workers auto --max-workers "$requested_max")
fi

# Runs one family's xcodebuild in place of the calling (background) shell, so a TERM reaches xcodebuild itself.
run_family() {
  local role=$1 family=$2 results=$3 parallel_workers=$4 simulator
  shift 4
  local flags=()
  if [ "$parallel_workers" -gt 1 ]; then
    # A preinstalled app can launch at clone boot and report crashes to unrelated XCTest workers.
    role="$role-template"
    flags+=(-parallel-testing-enabled YES -parallel-testing-worker-count "$parallel_workers")
  else
    flags+=(-parallel-testing-enabled NO)
  fi
  if [ "$iterations" -gt 1 ]; then
    flags+=(-test-iterations "$iterations" -retry-tests-on-failure)
    # XCTest exits the runner on a fail-fast assertion with async setup or teardown. A same-process retry is lost.
    if [ "$family" = iPad ]; then flags+=(-test-repetition-relaunch-enabled YES); fi
  fi
  simulator=$(babylog_test_simulator "$role" "$family")
  if [ "$parallel_workers" -eq 1 ]; then babylog_slim_simulator "$simulator"; fi
  exec ${nice_cmd[@]+"${nice_cmd[@]}"} xcodebuild "$xcode_action" \
    -project App/babylog.xcodeproj \
    -scheme babylog-dev \
    -destination "id=$simulator" \
    -derivedDataPath "$BABYLOG_RESOLVED_DERIVED_DATA" \
    -collect-test-diagnostics never \
    -resultBundlePath "$results" \
    -quiet \
    "${flags[@]}" \
    "$@"
}

# A trapped signal ends wait early, so wait again until each process has exited. Returns the last failing status.
await() {
  local pid result status=0
  for pid in "$@"; do
    while :; do
      result=0
      wait "$pid" || result=$?
      kill -0 "$pid" 2>/dev/null || break
    done
    ((result == 0)) || status=$result
  done
  return "$status"
}

# Runs inside the slot. Splits its BABYLOG_SLOT_WORKERS between iPhone and iPad and runs them side by side, or one
# after the other when the slot has a single worker.
run_in_slot() {
  source scripts/ios-runtime.sh
  source scripts/ci-paths.sh
  if [ "$xcode_action" = test ]; then babylog_prepare_dev_cache; fi
  local allocated="${BABYLOG_SLOT_WORKERS:-1}" iphone_workers=0 ipad_workers=0 status=0 ipad_log simulator
  local iphone_pid="" ipad_pid="" cancelled=0
  nice_cmd=()
  [ "${GITHUB_ACTIONS:-}" = true ] || nice_cmd=(nice -n "${BABYLOG_E2E_NICE:-10}")
  ((allocated >= 1)) || allocated=1
  trap 'cancelled=1; kill -TERM $iphone_pid $ipad_pid 2>/dev/null || true' INT TERM HUP
  if ((iphone_needed && ipad_needed)); then
    if [ "$xcode_action" = test ]; then
      # Two concurrent xcodebuild test runs would race on DerivedData's build database, so build once first.
      simulator=$(babylog_test_simulator e2e iPhone)
      ${nice_cmd[@]+"${nice_cmd[@]}"} xcodebuild build-for-testing \
        -project App/babylog.xcodeproj \
        -scheme babylog-dev \
        -destination "id=$simulator" \
        -derivedDataPath "$BABYLOG_RESOLVED_DERIVED_DATA" \
        -quiet &
      iphone_pid=$!
      await "$iphone_pid" || return $?
      iphone_pid=""
      ((cancelled == 0)) || return 143
      xcode_action=test-without-building
    fi
    if ((allocated >= 2)); then
      # The full iPhone suite takes much longer than the two iPad classes.
      local second_ipad_threshold=$((full_suite ? 6 : 5))
      ipad_workers=$((allocated >= second_ipad_threshold && ipad_needed >= 2 ? 2 : 1))
      iphone_workers=$((allocated - ipad_workers < iphone_needed ? allocated - ipad_workers : iphone_needed))
      if ((iphone_workers + ipad_workers < allocated && ipad_workers < ipad_needed)); then
        ipad_workers=$((allocated - iphone_workers < ipad_needed ? allocated - iphone_workers : ipad_needed))
      fi
    else
      iphone_workers=1 ipad_workers=1
    fi
  elif ((iphone_needed)); then
    iphone_workers=$((allocated < iphone_needed ? allocated : iphone_needed))
  else
    ipad_workers=$((allocated < ipad_needed ? allocated : ipad_needed))
  fi
  echo "E2E: slot ${BABYLOG_SLOT_ID:-?} using $allocated worker(s) (iPhone: $iphone_workers, iPad: $ipad_workers)"

  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "- E2E workers by device · iPhone $iphone_workers · iPad $ipad_workers" >>"$GITHUB_STEP_SUMMARY" || true
  fi

  if ((iphone_workers && ipad_workers && allocated >= 2)); then
    ipad_log=$(mktemp -t babylog-e2e-ipad)
    run_family e2e iPhone build/e2e/E2E.xcresult "$iphone_workers" "${iphone_args[@]}" &
    iphone_pid=$!
    run_family e2e-ipad iPad build/e2e/E2E-iPad.xcresult "$ipad_workers" "${ipad_args[@]}" >"$ipad_log" 2>&1 &
    ipad_pid=$!
    await "$iphone_pid" "$ipad_pid" || status=$?
    if [ -s "$ipad_log" ]; then
      echo "E2E: iPad output"
      cat "$ipad_log"
    fi
    rm -f "$ipad_log"
    return "$status"
  fi
  if ((iphone_workers)); then
    run_family e2e iPhone build/e2e/E2E.xcresult "$iphone_workers" "${iphone_args[@]}" &
    iphone_pid=$!
    await "$iphone_pid" || status=$?
    iphone_pid=""
  fi
  if ((ipad_workers && cancelled == 0)); then
    run_family e2e-ipad iPad build/e2e/E2E-iPad.xcresult "$ipad_workers" "${ipad_args[@]}" &
    ipad_pid=$!
    await "$ipad_pid" || status=$?
  fi
  return "$status"
}

rm -rf build/e2e/E2E.xcresult build/e2e/E2E-iPad.xcresult
status=0
BABYLOG_STAGE="E2E" scripts/sim.sh with-e2e-slot "${slot_flags[@]}" bash -euo pipefail -c "
  $(declare -p xcode_action iterations full_suite iphone_needed ipad_needed iphone_args ipad_args)
  $(declare -f run_family await run_in_slot)
  run_in_slot
" || status=$?
report=()
if ((iphone_needed)); then report+=(--bundle build/e2e/E2E.xcresult); fi
if ((ipad_needed)); then report+=(--bundle build/e2e/E2E-iPad.xcresult); fi
if ((full_suite)); then
  report+=(--smoke "${smoke_targets[@]}" --extended "${extended_targets[@]}")
else
  report+=(--selected "${selected[@]}")
fi
python3 scripts/e2e-results.py "${report[@]}" || { ((status)) || status=1; }
exit "$status"
