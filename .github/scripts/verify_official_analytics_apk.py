"""Verify packaged official Analytics configuration without printing Firebase IDs/keys."""
import json
import re
import subprocess
import sys
from pathlib import Path

RESOURCE_OPTIONS = {
    "google_app_id": "SOULSTREAM_FIREBASE_APP_ID",
    "project_id": "SOULSTREAM_FIREBASE_PROJECT_ID",
    "google_api_key": "SOULSTREAM_FIREBASE_API_KEY",
    "gcm_defaultSenderId": "SOULSTREAM_FIREBASE_MESSAGING_SENDER_ID",
}
PRIVACY_FLAGS = (
    "firebase_analytics_collection_enabled",
    "google_analytics_adid_collection_enabled",
    "google_analytics_default_allow_analytics_storage",
    "google_analytics_default_allow_ad_storage",
    "google_analytics_default_allow_ad_user_data",
    "google_analytics_default_allow_ad_personalization_signals",
    "google_analytics_automatic_screen_reporting_enabled",
)


def verify_manifest(manifest):
    if "FirebaseInitProvider" in manifest or "com.google.android.gms.permission.AD_ID" in manifest:
        raise ValueError("Forbidden automatic Firebase initialization or advertising ID permission")
    for flag in PRIVACY_FLAGS:
        # aapt2 xmltree emits the name and typed value on adjacent attribute lines.
        matches = re.findall(r'^\s*A:[^\n]*:name\([^\n]*\)="' + re.escape(flag) +
                             r'"[^\n]*\n([^\n]+)', manifest, re.M)
        if len(matches) != 1 or not re.search(r':value\([^\n]*\)=false\s*$', matches[0]):
            raise ValueError("Analytics privacy default missing or not false: " + flag)


def verify_resources(resources, defines):
    mode = defines.get("SOULSTREAM_OFFICIAL_ANALYTICS")
    if mode not in ("true", "false"):
        raise ValueError("No explicit official Analytics mode")
    # Capture resource blocks by their exact type/name, not arbitrary text.
    by_name = {}
    current = None
    for line in resources.splitlines():
        entry = re.match(r'^\s*resource\s+\S+\s+(\S+)', line)
        if entry:
            current = entry.group(1)
            by_name.setdefault(current, []).append([])
        elif current is not None:
            by_name[current][-1].append(line)
    for name, option in RESOURCE_OPTIONS.items():
        blocks = by_name.get("string/" + name, [])
        if mode == "false":
            if blocks:
                raise ValueError("Analytics disabled but native Firebase resource present: " + name)
            continue
        if len(blocks) != 1:
            raise ValueError("Official Analytics resource missing or duplicate: " + name)
        values = re.findall(r'^\s*\(\)\s+"([^"\n]+)"\s*$', '\n'.join(blocks[0]), re.M)
        if len(values) != 1 or not defines.get(option) or values[0] != defines[option]:
            raise ValueError("Official Analytics native/Dart option mismatch: " + name)
    if mode == "true" and defines.get("SOULSTREAM_FIREBASE_PROJECT_ID") != defines.get("SOULSTREAM_ANALYTICS_APPROVED_PROJECT_ID"):
        raise ValueError("Official Analytics project approval mismatch")
    return mode


def dump(aapt2, args):
    result = subprocess.run([aapt2, *args], check=False, capture_output=True, text=True)
    if result.returncode:
        # Do not forward tool output that could contain Firebase configuration values.
        raise ValueError("Unable to inspect packaged Android configuration")
    return result.stdout


def main():
    apk, defines_path, aapt2 = sys.argv[1:]
    defines = json.loads(Path(defines_path).read_text(encoding="utf-8"))
    verify_manifest(dump(aapt2, ["dump", "xmltree", "--file", "AndroidManifest.xml", apk]))
    mode = verify_resources(dump(aapt2, ["dump", "resources", apk]), defines)
    print("Official Analytics included: " + mode)
    print("Native resource parity and default consent/ad protections verified")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError):
        # Emit only a controlled reason; never print Firebase config.
        raise SystemExit("Official APK Analytics verification failed")
