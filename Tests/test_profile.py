import datetime
import pathlib
import plistlib
import tempfile
import unittest
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "Scripts"))
from profile import export

class ProfileTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = pathlib.Path(temp.name)
        self.profile = {
            "Entitlements": {"application-identifier": "TEAM123456.org.example.dilo", "get-task-allow": False},
            "Platform": ["iOS"], "TeamIdentifier": ["TEAM123456"], "ProvisionedDevices": ["EXAMPLE"],
            "UUID": "00000000-0000-0000-0000-000000000000", "ExpirationDate": datetime.datetime(2099,1,1)
        }

    def test_ad_hoc(self):
        export(self.profile, self.dir)
        options = plistlib.loads((self.dir/"exportOptions.plist").read_bytes())
        self.assertEqual(options["method"], "release-testing")
        self.assertEqual(options["provisioningProfiles"]["org.example.dilo"], self.profile["UUID"])
        self.assertEqual((self.dir/"team").read_text(), "TEAM123456")

    def test_non_ad_hoc(self):
        for invalid in ({"ProvisionedDevices":[]}, {"Platform":["tvOS"]},
                        {"ProvisionsAllDevices":True}, {"ExpirationDate":datetime.datetime(2001,1,1)},
                        {"Entitlements":{"application-identifier":"TEAM123456.*"}},
                        {"Entitlements":{"application-identifier":"TEAM123456.org.example.dilo","get-task-allow":True}}):
            with self.subTest(case=invalid):
                with self.assertRaises(ValueError):
                    export({**self.profile,**invalid},self.dir)
                self.assertFalse((self.dir/"exportOptions.plist").exists())

if __name__ == "__main__":
    unittest.main()
