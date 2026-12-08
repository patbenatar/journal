"""Waits for an uploaded build to finish processing in App Store Connect,
then makes sure every internal TestFlight group has it (groups without
automatic distribution otherwise never see new builds).

    python3 asc_build_status.py <build number> [--timeout 1500]

Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (the .p8). Exits non-zero if
the build ends up INVALID/FAILED or never shows up, so a silent rejection
can't go unnoticed. Prints the recent builds either way.
"""
import os, sys, time, json, urllib.request, urllib.parse, urllib.error
import jwt  # pyjwt[crypto]

BUNDLE_ID = "com.giantcola.journal"
API = "https://api.appstoreconnect.apple.com/v1"


def token():
    key = open(os.environ["ASC_KEY_PATH"]).read()
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"]})


def get(path, **params):
    url = f"{API}/{path}?{urllib.parse.urlencode(params)}"
    # App Store Connect has passing outages (500s, dropped connections); a
    # wait for processing shouldn't fail the build over one.
    for attempt in range(6):
        req = urllib.request.Request(url, headers={"Authorization": f"Bearer {token()}"})
        try:
            with urllib.request.urlopen(req) as res:
                return json.load(res)
        except urllib.error.HTTPError as e:
            if e.code < 500 or attempt == 5:
                raise
            print(f"App Store Connect answered {e.code}; trying again", flush=True)
        except urllib.error.URLError as e:
            if attempt == 5:
                raise
            print(f"App Store Connect unreachable ({e.reason}); trying again", flush=True)
        time.sleep(15 * (attempt + 1))


def post(path, body):
    req = urllib.request.Request(f"{API}/{path}", data=json.dumps(body).encode(), method="POST",
                                 headers={"Authorization": f"Bearer {token()}", "Content-Type": "application/json"})
    with urllib.request.urlopen(req) as res:
        return res.status


def main():
    number = sys.argv[1]
    timeout = int(sys.argv[sys.argv.index("--timeout") + 1]) if "--timeout" in sys.argv else 1500
    app = get("apps", **{"filter[bundleId]": BUNDLE_ID})["data"][0]["id"]

    deadline = time.time() + timeout
    state = None
    while time.time() < deadline:
        builds = get("builds", **{"filter[app]": app, "filter[version]": number,
                                   "fields[builds]": "version,processingState,uploadedDate"})["data"]
        state = builds[0]["attributes"]["processingState"] if builds else "NOT_YET_VISIBLE"
        print(f"build {number}: {state}", flush=True)
        if state in ("VALID", "INVALID", "FAILED"):
            break
        time.sleep(30)

    print("\nRecent builds:")
    for b in get("builds", **{"filter[app]": app, "sort": "-uploadedDate", "limit": 8,
                               "fields[builds]": "version,processingState,uploadedDate"})["data"]:
        a = b["attributes"]
        print(f"  {a['version']:>4}  {a['processingState']:<12} {a['uploadedDate']}")

    if state != "VALID":
        sys.exit(f"build {number} did not become VALID (last state: {state})")

    build_id = builds[0]["id"]
    groups = get(f"apps/{app}/betaGroups",
                 **{"fields[betaGroups]": "name,isInternalGroup,hasAccessToAllBuilds"})["data"]
    internal = [g for g in groups if g["attributes"].get("isInternalGroup")]
    if not internal:
        sys.exit("No internal TestFlight group — create one in App Store Connect (TestFlight → Internal Testing).")
    reached = 0
    for g in internal:
        name, attrs = g["attributes"]["name"], g["attributes"]
        if attrs.get("hasAccessToAllBuilds"):
            print(f'Internal group "{name}" gets every build automatically.')
            reached += 1
            continue
        try:
            post(f"betaGroups/{g['id']}/relationships/builds", {"data": [{"type": "builds", "id": build_id}]})
            print(f'Added build {number} to internal group "{name}".')
            reached += 1
        except urllib.error.HTTPError as e:
            print(f'Could not add build {number} to "{name}": {e.code} {e.read().decode()[:500]}')
    if not reached:
        sys.exit(f"build {number} is not available to any internal tester group")


if __name__ == "__main__":
    main()
