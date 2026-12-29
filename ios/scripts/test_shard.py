"""Prints the -only-testing arguments for one CI shard of the iOS tests.

    python3 scripts/test_shard.py <shard> <shards>

UI tests are read from JournalUITests/*.swift (every `func test…` in a
class), leaving out MotionTests and LayoutTests, which have jobs of their
own. They're dealt out longest first, each to the shard with the least
work so far, using the durations below (anything not listed counts as the
typical 30 s). Shard 0 also runs the unit tests.

Each shard runs on one simulator: parallel simulator clones on the CI VMs
boot so slowly that they made things slower, not faster.
"""
import pathlib
import re
import sys

SKIP = {"MotionTests", "LayoutTests"}
TYPICAL = 30
# Seconds each test took on CI (run 52452415943, 2026-12-29). Refresh them
# from a run's logs when shards come out uneven: the slowest shard sets the
# time to results.
SECONDS = {
    "RenewalsTests/testThroughTheDay": 141,
    "DayTests/testALongAnswerKeepsTheWordsBeingWrittenInView": 110,
    "RenewalsTests/testFinishingTheDay": 101,
    "HorizonTests/testThroughTheDayDark": 98,
    "HorizonTests/testThroughTheDayLight": 95,
    "SettingsTests/testPausingARenewal": 95,
    "OfflineTests/testSettingsChangeOffline": 89,
    "SettingsTests/testChoosingChatGPTShowsSetup": 85,
    "OfflineTests/testWritingOfflineIsKeptAndSentLater": 71,
    "SettingsTests/testPausingAQuestionAndResumingIt": 67,
    "DayTests/testOpeningACardBelowALongAnswerGlidesItToTheTop": 65,
    "OfflineTests/testANewDayOfflineIsLaidOutFromSettings": 62,
    "ScreenshotTests/testSignInAndSignOut": 61,
    "SettingsTests/testSettingsLightAndDark": 61,
    "SettingsTests/testARenewalsIdeas": 54,
    "SettingsTests/testARenewalsMessage": 53,
    "SettingsTests/testDeletingFromItsPage": 49,
    "RenewalsTests/testAnsweringAQuestionSendsItToTheLine": 47,
    "DayTests/testAddingYourOwnQuestion": 46,
    "DayTests/testPausingAQuestionFromItsCard": 46,
    "SettingsTests/testAddingARenewalThatComesNowAndThen": 46,
    "RenewalsTests/testAMessageOpensInASheetAndFinishesFromThere": 45,
    "SettingsTests/testANewQuestionJoinsTodaysPage": 44,
    "SettingsTests/testAQuestionsMessage": 44,
    "RenewalsTests/testTheFullListStaysOpen": 41,
    "DayTests/testOnlyASaveThatKeepsFailingIsShown": 40,
    "DayTests/testTappingAnOpenQuestionFoldsItsCard": 40,
    "SettingsTests/testSwipingARowPausesIt": 39,
    "SettingsTests/testDisconnectingChatGPT": 36,
    "DayTests/testOpeningACardFocusesItAndSaves": 35,
    "DayTests/testOpeningAnAnsweredCardLandsOnItsTopWithoutTheKeyboard": 32,
    "DayTests/testAQuestionsMessageOpensInASheet": 31,
    "ScreenshotTests/testAWrongPasswordSaysSo": 31,
    "SettingsTests/testAddingADailyQuestion": 30,
    "DayTests/testPausingAnAnsweredQuestionKeepsItToday": 29,
    "PastDaysTests/testPastDaysFromTheMenu": 29,
    "DayTests/testOpensOnTheFirstUnansweredQuestion": 28,
    "DayTests/testShowAllAndBack": 27,
    "SettingsTests/testReorderingAndRemovingARenewal": 27,
    "DayTests/testRemovingAQuestion": 25,
    "DayTests/testAQuestionBeingWritten": 24,
    "DayTests/testWaitingForChatGPT": 24,
    "DayTests/testOpeningTheLastCardOnAShortPageGlidesItToTheTop": 21,
    "RenewalsTests/testFinishingOneSendsItToTheLine": 18,
    "RenewalsTests/testNoRenewalsStillALineForTheQuestions": 18,
    "DayTests/testScrollingDownStopsAtTheLastCard": 17,
    "RenewalsTests/testARenewalBringsItsIdea": 17,
    "PastDaysTests/testADayWithoutAPageCanBeStarted": 16,
    "PastDaysTests/testPastDaysDark": 13,
    "RenewalsTests/testAPastDayKeepsItsRenewals": 13,
}
# The unit tests, which ride with shard 0, and their host app's launch.
UNIT_TESTS = 80


def tests():
    root = pathlib.Path(__file__).resolve().parent.parent / "JournalUITests"
    found = []
    for path in sorted(root.glob("*.swift")):
        source = path.read_text()
        for match in re.finditer(r"class (\w+)\s*:\s*JournalUITestCase\s*\{", source):
            name = match.group(1)
            if name in SKIP:
                continue
            # The class body runs to the next top-level class (or the end).
            end = source.find("\nclass ", match.end())
            body = source[match.end(): end if end != -1 else len(source)]
            found += [f"{name}/{t}" for t in re.findall(r"^\s*func (test\w*)\(\)", body, re.M)]
    return found


def main():
    shard, shards = int(sys.argv[1]), int(sys.argv[2])
    loads = [UNIT_TESTS] + [0] * (shards - 1)
    picks = [[] for _ in range(shards)]
    for test in sorted(tests(), key=lambda t: (-SECONDS.get(t, TYPICAL), t)):
        i = loads.index(min(loads))
        loads[i] += SECONDS.get(test, TYPICAL)
        picks[i].append(test)
    args = [f"-only-testing:JournalUITests/{t}" for t in sorted(picks[shard])]
    if shard == 0:
        args.append("-only-testing:JournalTests")
    print(f"shard {shard}: {len(picks[shard])} UI tests, about {loads[shard] // 60} min of work", file=sys.stderr)
    print(" ".join(args))


if __name__ == "__main__":
    main()
