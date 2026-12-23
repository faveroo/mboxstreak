"""Create a tagged release, or verify an identical existing release without modifying it."""

import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from urllib.error import HTTPError, URLError
from urllib.parse import quote
from urllib.request import HTTPRedirectHandler, Request, build_opener


class RejectRedirects(HTTPRedirectHandler):
    """Never forward a release token to a redirected destination."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def lookup_release(repo, tag):
    url = f"https://api.github.com/repos/{repo}/releases/tags/{quote(tag, safe='')}"
    request = Request(
        url,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {os.environ['GH_TOKEN']}",
            "X-GitHub-Api-Version": "2022-11-28",
        },
    )
    try:
        with build_opener(RejectRedirects()).open(request, timeout=30) as response:
            body = response.read(1048577)
    except HTTPError as exc:
        if exc.code == 404:
            return None
        raise RuntimeError(f"release lookup failed (HTTP {exc.code}); no release changed") from None
    except URLError:
        raise RuntimeError("release lookup failed; no release changed") from None
    if len(body) > 1048576:
        raise RuntimeError("release metadata exceeds limit; no release changed")
    return json.loads(body)


def digests(files):
    result = {}
    for path in files:
        with path.open("rb") as stream:
            result[path.name] = "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest()
    return result


def verify_existing(release, tag, expected):
    if release.get("tag_name") != tag or release.get("draft") is not False:
        raise RuntimeError("unexpected or draft existing release; no release changed")
    assets = release.get("assets")
    if not isinstance(assets, list):
        raise RuntimeError("missing release asset metadata; no release changed")
    found = {}
    for asset in assets:
        name = asset.get("name")
        digest = asset.get("digest")
        if name in found or not isinstance(name, str) or not isinstance(digest, str):
            raise RuntimeError("invalid release asset metadata; no release changed")
        found[name] = digest
    if found != expected:
        raise RuntimeError(
            "existing release assets differ or lack digests; no release changed, inspect manually"
        )


def publish(repo, tag, files):
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repo):
        raise RuntimeError("invalid repository")
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?", tag):
        raise RuntimeError("invalid version tag")
    expected = digests(files)
    release = lookup_release(repo, tag)
    if release is not None:
        verify_existing(release, tag, expected)
        print("Existing release assets match; no changes made.")
        return
    subprocess.run(
        [
            "gh", "release", "create", tag, *(str(f) for f in files),
            "--repo", repo, "--verify-tag", "--title", f"mboxstreak {tag}",
            "--notes-file", "CHANGELOG.md",
        ],
        check=True,
        timeout=120,
    )


if __name__ == "__main__":
    try:
        repo = os.environ["GITHUB_REPOSITORY"]
        tag = os.environ["GITHUB_REF_NAME"]
        if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?", tag):
            raise RuntimeError("invalid version tag")
        assets = [Path("dist") / f"mboxstreak-{tag[1:]}.tar", Path("dist/SHA256SUMS")]
        publish(repo, tag, assets)
    except (KeyError, OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
        print(f"Release step failed: {exc}", file=sys.stderr)
        sys.exit(1)
