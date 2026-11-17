"""Check the exported IPA, not just the source entitlements, before publishing."""
import argparse
import plistlib
import subprocess
import tempfile
import zipfile
from pathlib import Path


def validate(info, firebase, entitlements, profile, bundle_id):
    checks = {
        "Unexpected app bundle identifier": info.get("CFBundleIdentifier") == bundle_id,
        "Firebase bundle identifier mismatch": firebase.get("BUNDLE_ID") == bundle_id,
        "Unexpected Firebase project": firebase.get("PROJECT_ID") == "nexus-90e55",
        "Signed app lacks production push entitlement": entitlements.get("aps-environment") == "production",
        "Provisioning profile lacks production push entitlement": profile.get("Entitlements", {}).get("aps-environment") == "production",
        "Firebase app delegate proxy is disabled": info.get("FirebaseAppDelegateProxyEnabled", True) is not False,
    }
    errors = [message for message, passed in checks.items() if not passed]
    if errors:
        raise ValueError("; ".join(errors))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("--bundle-id", required=True)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        with zipfile.ZipFile(args.ipa) as archive:
            archive.extractall(directory)
        apps = list((Path(directory) / "Payload").glob("*.app"))
        if len(apps) != 1:
            raise ValueError("Expected one app in exported IPA")
        app = apps[0]
        info = plistlib.loads((app / "Info.plist").read_bytes())
        firebase = plistlib.loads((app / "GoogleService-Info.plist").read_bytes())
        entitlements = plistlib.loads(subprocess.check_output([
            "codesign", "-d", "--entitlements", ":-", str(app),
        ]))
        profile = plistlib.loads(subprocess.check_output([
            "security", "cms", "-D", "-i", str(app / "embedded.mobileprovision"),
        ]))
        validate(info, firebase, entitlements, profile, args.bundle_id)
        print(f"iOS push signing verified: {info['CFBundleShortVersionString']} ({info['CFBundleVersion']})")
        print("Device registration, Firebase APNs credentials and delivery still require a real-device test.")


if __name__ == "__main__":
    main()
