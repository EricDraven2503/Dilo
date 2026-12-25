"""Validate an Ad Hoc provisioning profile and prepare manual Xcode export settings."""
import datetime
import pathlib
import plistlib
import re
import sys

def export(profile, directory):
    attributes = profile["Entitlements"]
    team = profile["TeamIdentifier"][0]
    uuid = profile["UUID"]
    bundle = attributes["application-identifier"].split(".", 1)[-1]
    if not re.fullmatch(r"[A-Z0-9]{10}", team) or not re.fullmatch(r"[\dA-Fa-f-]{36}", uuid):
        raise ValueError("Invalid Apple team or profile identifier")
    if not re.fullmatch(r"[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+", bundle):
        raise ValueError("An explicit iOS application identifier is required")
    if profile["ExpirationDate"] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
        raise ValueError("The provisioning profile has expired")
    if (not profile.get("ProvisionedDevices") or "iOS" not in profile.get("Platform", [])
            or attributes.get("get-task-allow") or profile.get("ProvisionsAllDevices")):
        raise ValueError("Use an iOS Ad Hoc distribution profile for registered devices")
    for key, value in [("uuid", uuid), ("team", team), ("bundle", bundle)]:
        (directory / key).write_text(value, encoding="ascii")
    options = dict(method="release-testing", destination="export", signingStyle="manual",
                   signingCertificate="Apple Distribution", teamID=team,
                   provisioningProfiles={bundle: uuid}, stripSwiftSymbols=True)
    (directory / "exportOptions.plist").write_bytes(plistlib.dumps(options))

if __name__ == "__main__":
    folder = pathlib.Path(sys.argv[1])
    export(plistlib.loads((folder / "profile.plist").read_bytes()), folder)
