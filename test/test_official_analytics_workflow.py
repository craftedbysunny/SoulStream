"""Synthetic tests for the official dispatch's actual config and APK verifier."""
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import textwrap
import unittest

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
SPEC = importlib.util.spec_from_file_location(
    "verify_analytics", ROOT / ".github/scripts/verify_official_analytics_apk.py"
)
VERIFY = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(VERIFY)

PROJECT = "fixture-analytics"
SENDER = "123"
APP_ID = "1:123:android:abcdef"
KEY = "synthetic-fixture-key-1234567890"
CONFIG = {
    "project_info": {
        "project_id": PROJECT, "project_number": SENDER,
        "firebase_url": f"https://{PROJECT}-default-rtdb.asia-southeast1.firebasedatabase.app",
    },
    "client": [
        {
            "client_info": {
                "android_client_info": {"package_name": "com.soulstream.app.preview.analytics"},
                "mobilesdk_app_id": "1:123:android:fedcba",
            },
            "api_key": [{"current_key": "preview-fixture-key-1234567890"}],
        },
        {
            "client_info": {
                "android_client_info": {"package_name": "com.soulstream.app"},
                "mobilesdk_app_id": APP_ID,
            },
            "api_key": [{"current_key": KEY}],
        },
    ],
}


class OfficialAnalyticsWorkflowTest(unittest.TestCase):
    def setUp(self):
        match = re.search(r"^          python - <<'PY'\n(.*?)^          PY$", WORKFLOW, re.M | re.S)
        self.assertIsNotNone(match, "Official config script missing")
        self.config_code = textwrap.dedent(match.group(1))

    def run_config(self, mode, approved=PROJECT, config=CONFIG):
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "defines.json"
            env = {
                "FIREBASE_CONFIG": json.dumps(config),
                "DEFINES_FILE": str(output),
                "SOULSTREAM_TRACK_LINKS_HOST": "example.invalid",
            }
            if mode is not None:
                env["ENABLE_ANALYTICS"] = mode
            if approved is not None:
                env["APPROVED_ANALYTICS_PROJECT"] = approved
            if "SYSTEMROOT" in os.environ:
                env["SYSTEMROOT"] = os.environ["SYSTEMROOT"]
            result = subprocess.run(
                [sys.executable, "-c", self.config_code], env=env,
                capture_output=True, text=True, check=False,
            )
            return result, json.loads(output.read_text()) if output.exists() else None

    def test_manual_dispatch_defaults_on(self):
        self.assertRegex(WORKFLOW, r'(?m)^      enable_analytics:\n(?:        [^\n]+\n)*?        default: true\n        type: boolean$')
        self.assertRegex(WORKFLOW, r'(?m)^on:\n  workflow_dispatch:')
        self.assertIn("github.event_name == 'workflow_dispatch'", WORKFLOW)
        self.assertIn("ENABLE_ANALYTICS: ${{ inputs.enable_analytics }}", WORKFLOW)
        result, defines = self.run_config("true")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(defines["SOULSTREAM_OFFICIAL_ANALYTICS"], "true")
        self.assertEqual(defines["SOULSTREAM_FIREBASE_APP_ID"], APP_ID)
        self.assertEqual(defines["SOULSTREAM_FIREBASE_PROJECT_ID"], PROJECT)
        self.assertEqual(defines["SOULSTREAM_FIREBASE_API_KEY"], KEY)
        self.assertEqual(defines["SOULSTREAM_FIREBASE_MESSAGING_SENDER_ID"], SENDER)
        self.assertEqual(defines["SOULSTREAM_ANALYTICS_APPROVED_PROJECT_ID"], PROJECT)
        self.assertNotIn("SOULSTREAM_ANALYTICS_PREVIEW", defines)

    def test_missing_invalid_or_incorrect_approval_fails_closed(self):
        for mode, approved in [(None, PROJECT), ("", PROJECT), ("yes", PROJECT),
                               ("true", None), ("true", ""), ("true", "wrong-project")]:
            with self.subTest(mode=mode, approved=approved):
                result, defines = self.run_config(mode, approved)
                self.assertNotEqual(result.returncode, 0)
                self.assertIsNone(defines)
        wrong_config = {**CONFIG, "client": CONFIG["client"][:1]}
        result, defines = self.run_config("true", config=wrong_config)
        self.assertNotEqual(result.returncode, 0)
        self.assertIsNone(defines)

    def test_explicit_disabled_build_omits_analytics_options_only(self):
        result, defines = self.run_config("false", approved=None)
        self.assertEqual(result.returncode, 0)
        self.assertEqual(defines["SOULSTREAM_OFFICIAL_ANALYTICS"], "false")
        self.assertFalse(any(key.startswith("SOULSTREAM_FIREBASE_") for key in defines))
        self.assertEqual(defines["SOULSTREAM_SOULMATE_APP_ID"], APP_ID)

    def test_packaged_native_resources_require_exact_parity(self):
        result, defines = self.run_config("true")
        self.assertEqual(result.returncode, 0)
        resource_text = "".join(
            f'    resource 0x{i:08x} string/{name}\n      () "{defines[option]}"\n'
            for i, (name, option) in enumerate(VERIFY.RESOURCE_OPTIONS.items())
        )
        self.assertEqual(VERIFY.verify_resources(resource_text, defines), "true")
        for wrong in [resource_text.replace(APP_ID, "1:123:android:fedcba"),
                      resource_text.replace("string/google_app_id", "string/other"),
                      resource_text + resource_text]:
            with self.assertRaises(ValueError):
                VERIFY.verify_resources(wrong, defines)
        with self.assertRaises(ValueError):
            VERIFY.verify_resources(resource_text, {**defines, "SOULSTREAM_OFFICIAL_ANALYTICS": "false"})

    def test_compiled_manifest_privacy_flags_fail_closed(self):
        manifest = "".join(
            f' E: meta-data\n  A: http://schemas.android.com/apk/res/android:name(0x01010003)="{flag}" (Raw: "{flag}")\n'
            '  A: http://schemas.android.com/apk/res/android:value(0x01010024)=false\n'
            for flag in VERIFY.PRIVACY_FLAGS
        )
        VERIFY.verify_manifest(manifest)
        for wrong in (manifest.replace("=false", "=true", 1),
                      manifest + "FirebaseInitProvider",
                      manifest + "com.google.android.gms.permission.AD_ID",
                      manifest + manifest):
            with self.assertRaises(ValueError):
                VERIFY.verify_manifest(wrong)


if __name__ == "__main__":
    unittest.main()
