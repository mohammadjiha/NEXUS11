"""Check the exported IPA, not just the source entitlements, before publishing."""
import argparse
import plistlib
import re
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


def firebase_options_ios(source):
    """BUNDLE_ID/PROJECT_ID of the iOS block in lib/firebase_options.dart.

    The app starts Firebase with DefaultFirebaseOptions, not from a bundled
    GoogleService-Info.plist (the plist is not in the Xcode target), so the
    Dart options are what the shipped app actually uses.
    """
    block = re.search(r"FirebaseOptions\s+ios\s*=\s*FirebaseOptions\((.*?)\);", source, re.S)
    if not block:
        raise ValueError("No iOS FirebaseOptions in firebase_options.dart")
    fields = dict(re.findall(r"(\w+):\s*'([^']*)'", block.group(1)))
    return {"BUNDLE_ID": fields.get("iosBundleId"), "PROJECT_ID": fields.get("projectId")}


def signed_entitlements(app):
    """The entitlements the app's executable is signed with, as a dict.

    `--entitlements :-` is deprecated and its output format has changed
    between macOS releases; `--xml` asks for the plist explicitly. Fall back
    to the old spelling on a codesign that does not know `--xml`.
    """
    for command in (["codesign", "-d", "--entitlements", "-", "--xml", str(app)],
                    ["codesign", "-d", "--entitlements", ":-", str(app)]):
        result = subprocess.run(command, capture_output=True)
        out = result.stdout.strip()
        if result.returncode == 0 and out:
            try:
                return plistlib.loads(out)
            except Exception:  # not a plist on this codesign: try the next form
                continue
    raise ValueError("Could not read the signed app's entitlements with codesign")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("--bundle-id", required=True)
    parser.add_argument("--firebase-options", type=Path,
                        default=Path(__file__).resolve().parents[2] / "lib" / "firebase_options.dart")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        with zipfile.ZipFile(args.ipa) as archive:
            archive.extractall(directory)
        apps = list((Path(directory) / "Payload").glob("*.app"))
        if len(apps) != 1:
            raise ValueError("Expected one app in exported IPA")
        app = apps[0]
        info = plistlib.loads((app / "Info.plist").read_bytes())
        bundled = app / "GoogleService-Info.plist"
        if bundled.exists():
            firebase = plistlib.loads(bundled.read_bytes())
        else:
            firebase = firebase_options_ios(args.firebase_options.read_text())
        entitlements = signed_entitlements(app)
        profile = plistlib.loads(subprocess.check_output([
            "security", "cms", "-D", "-i", str(app / "embedded.mobileprovision"),
        ]))
        # Print what was actually found, so a failure says WHICH value is wrong
        # (missing, or "development") instead of only that one is.
        print("Signed app entitlements:", ", ".join(sorted(entitlements)) or "(none)")
        print("  aps-environment (signed app):", entitlements.get("aps-environment"))
        print("  aps-environment (profile):   ", profile.get("Entitlements", {}).get("aps-environment"))
        print("  profile name:", profile.get("Name"), "| team:", profile.get("TeamIdentifier"))
        validate(info, firebase, entitlements, profile, args.bundle_id)
        print(f"iOS push signing verified: {info['CFBundleShortVersionString']} ({info['CFBundleVersion']})")
        print("Device registration, Firebase APNs credentials and delivery still require a real-device test.")


if __name__ == "__main__":
    main()
