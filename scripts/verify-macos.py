#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Validate the authenticated release inputs on the selected native macOS runner."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

# The existing signed irrresolve checkout provides runner and signature checks.
# Use only its reusable functions, never its three-package workflow or metadata.
HELPER = "fbff48d2f50612e594b2524fe69391dac71c47c4"
TAGGED = "1febb379d05665d7483dcad25be30b221682dcf7"


def check(ok, message):
    if not ok:
        raise SystemExit("FAIL: " + message)


def revision(directory):
    return subprocess.check_output(["git", "-C", directory, "rev-parse", "HEAD"],
                                   text=True, timeout=15).strip()


def verify(inputs, source, helper, cpu):
    check("PACKET_KEY" not in os.environ and "GH_TOKEN" not in os.environ, "unexpected credentials")
    check(cpu in ("arm64", "x86_64"), "invalid CPU")
    check(revision(source) == TAGGED and revision(helper) == HELPER, "wrong checkout")
    sys.path.insert(0, str(helper / "scripts/macos"))
    import validate
    os_version = validate.check_host(cpu)
    arch = "aarch64" if cpu == "arm64" else "x86_64"
    data = json.loads((inputs / "candidates.json").read_bytes())
    check(data["version"] == "0.1.0" and data["commit"] == TAGGED, "tag mismatch")
    check(re.fullmatch("[A-Z0-9]{10}", data["teamID"]), "invalid signing team")
    check(set(data["archives"]) == {"aarch64", "x86_64"}, "incomplete architecture pair")
    item = data["archives"][arch]
    archive = inputs / f"routefilter-0.1.0-darwin-{arch}.tar.gz"
    policy = {"teamID": data["teamID"], "identifiers": {"routefilter": "com.routeobjects.routefilter"},
              "sha256": {"routefilter": {arch: item["binarySha256"]}}}
    with tempfile.TemporaryDirectory() as temporary:
        stage = Path(temporary)
        binary = validate.unpack(archive, item["sha256"], "routefilter", stage, False)
        print(f"{archive.name} sha256={item['sha256']} commit={TAGGED}", flush=True)
        for name in ["LICENSE", "THIRD_PARTY_NOTICES.txt"]:
            check((stage / name).read_bytes() == (source / name).read_bytes(), name + " differs from tag")
        check(validate.digest(binary) == item["binarySha256"], "wrong signed executable")
        detail = validate.output("codesign", "-dvvv", binary, stderr=subprocess.STDOUT)
        check("CDHash=" + item["cdhash"] in detail.splitlines(), "Apple ticket CDHash mismatch")
        print("CDHash=" + item["cdhash"], flush=True)
        validate.check_binary(binary, cpu, "0.1.0", None, policy)
        subprocess.run([sys.executable, "-IB", source / "scripts/check-release.py", binary],
                       check=True, timeout=180)
        check(validate.digest(binary) == item["binarySha256"], "binary changed during test")
    print(f"PASS: routefilter 0.1.0 native macOS {os_version} {cpu}; signed, notarized, six AS-LAB checks")


if __name__ == "__main__":
    verify(*(Path(p).resolve(strict=True) for p in sys.argv[1:4]), sys.argv[4])
