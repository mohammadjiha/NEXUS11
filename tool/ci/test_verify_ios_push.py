import copy
import unittest

from verify_ios_push import validate


class PushArchiveValidationTest(unittest.TestCase):
    def setUp(self):
        self.bundle = "com.veltrionnexus.core"
        self.values = [
            {"CFBundleIdentifier": self.bundle},
            {"BUNDLE_ID": self.bundle, "PROJECT_ID": "nexus-90e55"},
            {"aps-environment": "production"},
            {"Entitlements": {"aps-environment": "production"}},
        ]

    def test_distribution_configuration_passes(self):
        validate(*self.values, self.bundle)

    def test_missing_or_development_signed_entitlement_fails(self):
        for environment in [None, "development"]:
            with self.subTest(environment=environment):
                self.values[2] = {"aps-environment": environment}
                with self.assertRaisesRegex(ValueError, "Signed app"):
                    validate(*self.values, self.bundle)

    def test_stale_profile_fails_even_with_correct_app_entitlement(self):
        self.values[3] = {"Entitlements": {}}
        with self.assertRaisesRegex(ValueError, "Provisioning profile"):
            validate(*self.values, self.bundle)

    def test_mismatched_project_bundle_or_disabled_proxy_fails(self):
        for index, key, value in [(0, "CFBundleIdentifier", "wrong"),
                                  (1, "BUNDLE_ID", "wrong"),
                                  (1, "PROJECT_ID", "wrong"),
                                  (0, "FirebaseAppDelegateProxyEnabled", False)]:
            with self.subTest(key=key):
                values = copy.deepcopy(self.values)
                values[index][key] = value
                with self.assertRaises(ValueError):
                    validate(*values, self.bundle)


if __name__ == "__main__":
    unittest.main()
