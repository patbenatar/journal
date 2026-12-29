"""Prints the -only-testing arguments for one CI shard of the iOS tests.

    python3 scripts/test_shard.py <shard> <shards>

UI tests are read from JournalUITests/*.swift (every `func test…` in a
class), leaving out MotionTests and LayoutTests, which have jobs of their
own. They're dealt out longest first, each to the shard with the least
work so far, using the rough durations below (anything not listed counts as
the typical 30 s). Shard 0 also runs the unit tests.

Within a shard xcodebuild spreads the tests over several simulator clones
(-parallel-testing-worker-count), one class per clone at a time.
"""
import pathlib
import re
import sys

SKIP = {"MotionTests", "LayoutTests"}
TYPICAL = 30
# Seconds, from CI logs (with the sky held still). Only the slow ones.
SLOW = {
    "SettingsTests/testPausingAQuestionAndResumingIt": 90,
    "RenewalsTests/testThroughTheDay": 190,
    "HorizonTests/testThroughTheDayLight": 90,
    "HorizonTests/testThroughTheDayDark": 85,
    "RenewalsTests/testFinishingTheDay": 95,
    "RenewalsTests/testTheFullListStaysOpen": 85,
    "ScreenshotTests/testSignInAndSignOut": 80,
    "RenewalsTests/testNoRenewalsStillALineForTheQuestions": 75,
    "OfflineTests/testWritingOfflineIsKeptAndSentLater": 75,
    "RenewalsTests/testAnsweringAQuestionSendsItToTheLine": 70,
    "SettingsTests/testSettingsLightAndDark": 75,
    "DayTests/testALongAnswerKeepsTheWordsBeingWrittenInView": 70,
    "OfflineTests/testSettingsChangeOffline": 60,
    "OfflineTests/testANewDayOfflineIsLaidOutFromSettings": 60,
}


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
    loads = [0] * shards
    picks = [[] for _ in range(shards)]
    for test in sorted(tests(), key=lambda t: (-SLOW.get(t, TYPICAL), t)):
        i = loads.index(min(loads))
        loads[i] += SLOW.get(test, TYPICAL)
        picks[i].append(test)
    args = [f"-only-testing:JournalUITests/{t}" for t in sorted(picks[shard])]
    if shard == 0:
        args.append("-only-testing:JournalTests")
    print(f"shard {shard}: {len(picks[shard])} UI tests, about {loads[shard] // 60} min of work", file=sys.stderr)
    print(" ".join(args))


if __name__ == "__main__":
    main()
