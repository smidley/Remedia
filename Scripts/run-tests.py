#!/usr/bin/env python3
"""Run the Apple TV app's tests: the whole suite on three simulators at once, or named tests on one.

usage: python3 Scripts/run-tests.py                          the whole suite, about six minutes
       python3 Scripts/run-tests.py <Class> <Class/test> ... those alone, on one simulator

One run at a time on the Mac. The script waits for the lock /tmp/remedia-tests.lock, which a plain
`lockf -k /tmp/remedia-tests.lock xcodebuild test ...` takes too. It then builds once, wipes and boots
simulators of its own ("Remedia Suite 1", ...: never one somebody is signed in on), deals the tests out
one by one, runs them, says what failed, and shuts the simulators down. In a whole pass every test runs
once: the count is checked against xcodebuild's own list of the built tests. It exits 0 only when
nothing failed.

DD and PKG name the build folder and the package folder (build/test-dd and build/packages in this
checkout unless set; copy a filled package folder in with `cp -Rc`, or the first run fetches them all).
SIMS is how many simulators a whole pass uses (3 unless set). Logs and result bundles of the last five
runs are kept in build/tests/.
"""
import glob, json, os, shutil, subprocess, sys, threading, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOCK = "/tmp/remedia-tests.lock"
DD = os.environ.get("DD", f"{ROOT}/build/test-dd")
PKG = os.environ.get("PKG", f"{ROOT}/build/packages")
DEVICE = "com.apple.CoreSimulator.SimDeviceType.Apple-TV-4K-4th-generation-4K"   # some tests need 4K
KEPT = 5


def sh(*args):
    return subprocess.run(args, capture_output=True, text=True)


def dest(sim):
    return f"platform=tvOS Simulator,id={sim}"


def simulators(count):
    """The script's own simulators, by name, made when they are missing. Nobody signs in on these."""
    devices = json.loads(sh("xcrun", "simctl", "list", "-j", "devices").stdout)["devices"]
    have = {d["name"]: d["udid"] for group in devices.values() for d in group if d.get("isAvailable")}
    runtimes = [r for r in json.loads(sh("xcrun", "simctl", "list", "-j", "runtimes").stdout)["runtimes"]
                if r.get("isAvailable") and "tvOS" in r["identifier"]]
    if not runtimes:
        sys.exit("no tvOS simulator runtime is installed")
    newest = max(runtimes, key=lambda r: [int(n) for n in r["version"].split(".")])["identifier"]
    sims = []
    for i in range(1, count + 1):
        name = f"Remedia Suite {i}"
        sims.append(have.get(name) or sh("xcrun", "simctl", "create", name, DEVICE, newest).stdout.strip())
    return sims


def ready(sim):
    sh("xcrun", "simctl", "shutdown", sim)
    sh("xcrun", "simctl", "erase", sim)
    sh("xcrun", "simctl", "bootstatus", sim, "-b")


def together(work, items):
    threads = [threading.Thread(target=work, args=(item,)) for item in items]
    for t in threads: t.start()
    for t in threads: t.join()


def built(sim, out):
    with open(f"{out}/build.log", "w") as log:
        code = subprocess.run(
            ["xcodebuild", "build-for-testing", "-project", f"{ROOT}/Remedia.xcodeproj", "-scheme", "Remedia",
             "-destination", dest(sim), "-derivedDataPath", DD, "-clonedSourcePackagesDirPath", PKG,
             "-onlyUsePackageVersionsFromResolvedFile"], stdout=log, stderr=subprocess.STDOUT).returncode
    runs = sorted(glob.glob(f"{DD}/Build/Products/*.xctestrun"), key=os.path.getmtime)
    if code or not runs:
        errors = [line.strip() for line in open(f"{out}/build.log", errors="replace") if " error: " in line]
        sys.exit("the build failed (" + f"{out}/build.log" + "):\n" + "\n".join(errors[:12]))
    return runs[-1]


def listed(run, sim, out):
    """Every test of the built bundle, by xcodebuild's own count."""
    sh("xcodebuild", "test-without-building", "-xctestrun", run, "-destination", dest(sim), "-enumerate-tests",
       "-test-enumeration-style", "flat", "-test-enumeration-format", "json",
       "-test-enumeration-output-path", f"{out}/tests.json")
    try:
        values = json.load(open(f"{out}/tests.json"))["values"]
    except (OSError, ValueError, KeyError):
        sys.exit("xcodebuild did not list the tests")
    return sorted(t["identifier"] for v in values for t in v["enabledTests"])


def summary(bundle):
    try:
        return json.loads(sh("xcrun", "xcresulttool", "get", "test-results", "summary", "--path", bundle).stdout)
    except ValueError:
        return {}


def main(named):
    out = f"{ROOT}/build/tests/{time.strftime('%Y%m%d-%H%M%S')}"
    os.makedirs(out)
    for old in sorted(glob.glob(f"{ROOT}/build/tests/*"))[:-KEPT]:
        shutil.rmtree(old, ignore_errors=True)
    began = time.time()
    sims = simulators(1 if named else int(os.environ.get("SIMS", "3")))
    run = built(sims[0], out)
    print(f"built in {time.time() - began:.0f} s", flush=True)
    try:
        together(ready, sims)
        if named:
            lists = [[t if t.startswith("RemediaTests/") else f"RemediaTests/{t}" for t in named]]
        else:
            tests = listed(run, sims[0], out)
            lists = [tests[i::len(sims)] for i in range(len(sims))]     # dealt out one by one
        started = time.time()
        procs = []
        for i, (sim, mine) in enumerate(zip(sims, lists), 1):
            log = open(f"{out}/s{i}.log", "w")
            procs.append((log, subprocess.Popen(
                ["xcodebuild", "test-without-building", "-xctestrun", run, "-destination", dest(sim),
                 "-parallel-testing-enabled", "NO", "-resultBundlePath", f"{out}/s{i}.xcresult",
                 *[f"-only-testing:{t}" for t in mine]], stdout=log, stderr=subprocess.STDOUT)))
        for log, proc in procs:
            proc.wait()
            log.close()
    finally:
        for sim in sims:
            sh("xcrun", "simctl", "shutdown", sim)

    total = passed = failed = skipped = 0
    failures, silent = [], 0
    for i in range(1, len(sims) + 1):
        s = summary(f"{out}/s{i}.xcresult")
        silent += not s
        total += s.get("totalTestCount") or 0
        passed += s.get("passedTests") or 0
        failed += s.get("failedTests") or 0
        skipped += s.get("skippedTests") or 0
        failures += [f" - {f.get('testName')} :: {(f.get('failureText') or '')[:300]}".replace("\n", " ")
                     for f in s.get("testFailures", [])]
    print(f"tests: {total}  passed: {passed}  failed: {failed}  skipped: {skipped}  "
          f"in {time.time() - began:.0f} s (the tests themselves {time.time() - started:.0f} s)")
    print("\n".join(failures))
    wrong = []
    if silent:
        wrong.append(f"{silent} simulator(s) gave no result: read {out}/s*.log")
    if not total:
        wrong.append("no test ran: check the names")
    if not named and total != len(tests):
        wrong.append(f"{total} tests ran and the built bundle has {len(tests)}")
    if failed:
        wrong.append(f"{failed} failed")
    print(f"logs and results: {out}")
    sys.exit("NOT PASSED: " + "; ".join(wrong) if wrong else 0)


if __name__ == "__main__":
    if os.environ.get("REMEDIA_TESTS_LOCKED") != "1":
        print("waiting for the Mac's one test slot (another run may be going)...", flush=True)
        os.execvpe("lockf", ["lockf", "-k", LOCK, sys.executable, os.path.abspath(__file__), *sys.argv[1:]],
                   {**os.environ, "REMEDIA_TESTS_LOCKED": "1"})
    main(sys.argv[1:])
