"""Test release decisions without access to credentials or GitHub."""

import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch, Mock
from urllib.error import HTTPError

from publish_release import digests, lookup_release, publish, verify_existing


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.tag = "v0.1.0"
        self.repo = "example/mboxstreak"
        self.tmp = TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.files = [Path(self.tmp.name) / "mboxstreak-0.1.0.tar",
                      Path(self.tmp.name) / "SHA256SUMS"]
        for path in self.files:
            path.write_bytes(path.name.encode())
        self.expected = digests(self.files)
        self.release = dict(
            tag_name=self.tag, draft=False,
            assets=[dict(name=name, digest=digest) for name, digest in self.expected.items()],
        )

    @patch("publish_release.subprocess.run")
    @patch("publish_release.lookup_release")
    def test_existing_identical_release_does_not_publish(self, lookup, run):
        lookup.return_value = self.release
        publish(self.repo, self.tag, self.files)
        run.assert_not_called()

    @patch("publish_release.subprocess.run")
    @patch("publish_release.lookup_release")
    def test_no_release_creates_once_without_overwrite(self, lookup, run):
        lookup.return_value = None
        publish(self.repo, self.tag, self.files)
        args = run.call_args.args[0]
        self.assertEqual(args[:4], ["gh", "release", "create", self.tag])
        self.assertIn("--verify-tag", args)
        self.assertNotIn("--clobber", args)
        run.assert_called_once()

    @patch("publish_release.subprocess.run")
    @patch("publish_release.lookup_release")
    def test_mismatched_release_does_not_publish(self, lookup, run):
        self.release["assets"][0]["digest"] = "sha256:" + "0" * 64
        lookup.return_value = self.release
        with self.assertRaises(RuntimeError):
            publish(self.repo, self.tag, self.files)
        run.assert_not_called()

    def test_invalid_existing_assets_rejected(self):
        for assets in [[], self.release["assets"] + self.release["assets"][:1],
                       [{"name": "other", "digest": None}]]:
            with self.subTest(assets=assets), self.assertRaises(RuntimeError):
                verify_existing(dict(tag_name=self.tag, draft=False, assets=assets),
                                self.tag, self.expected)
        with self.assertRaises(RuntimeError):
            verify_existing(dict(self.release, draft=True), self.tag, self.expected)

    @patch.dict("publish_release.os.environ", {"GH_TOKEN": "fixture-token"})
    @patch("publish_release.build_opener")
    def test_lookup_only_404_is_absent(self, opener):
        for status in (404, 401, 403, 500):
            opener.return_value.open.side_effect = HTTPError(
                "https://api.github.com", status, "fixture", {}, None
            )
            if status == 404:
                self.assertIsNone(lookup_release(self.repo, self.tag))
            else:
                with self.assertRaises(RuntimeError):
                    lookup_release(self.repo, self.tag)


if __name__ == "__main__":
    unittest.main()
