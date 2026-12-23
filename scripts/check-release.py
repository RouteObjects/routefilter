"""Check a built routefilter executable offline against the AS-LAB recordings."""

import argparse
import json
from pathlib import Path
import re
import subprocess


ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "IntegrationTests/ASLabRouteFilterParity/Tests/ASLabRouteFilterParityTests/Fixtures"


def recording(name):
    return json.loads((FIXTURES / name).read_text(encoding="utf-8"))


def paired_policy(lines, family):
    # The CLI emits only PAIRED. The next policy tests a library-only exception.
    start = next(i for i, line in enumerate(lines) if f"PAIRED{family}-P1 " in line)
    end = next(i for i, line in enumerate(lines) if f"EXCEPTION{family}-P1 " in line)
    if end <= start:
        raise ValueError(f"Unexpected policy order in IPv{family} recording")
    return ("\n".join(lines[start:end]) + "\n").encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    binary = parser.parse_args().binary.resolve(strict=True)

    def run(*args, data=b""):
        return subprocess.run([binary, *args], input=data, capture_output=True, timeout=15)

    version = run("--version")
    version.check_returncode()
    number = version.stdout.decode().strip()
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", number):
        raise SystemExit("Expected a numeric release version")
    if not (ROOT / "Documentation/ReleaseNotes" / f"{number}.md").is_file():
        raise SystemExit(f"Missing release notes for {number}")
    help_result = run("--help")
    help_result.check_returncode()
    if b"--vendor" not in help_result.stdout or b"--as-path-start" not in help_result.stdout:
        raise SystemExit("Incomplete command help")

    frr = recording("swift-binding-2026-12-14.json")
    junos = recording("junos-binding-2026-12-23.json")
    ios_xe = recording("ios-xe-binding-2026-12-23.json")
    for family, start in [(4, "101"), (6, "201")]:
        key = f"ipv{family}"
        snapshot = json.dumps(frr["registry"]["attribution"][key]).encode()
        for vendor, lines, options in [
            ("frr", frr["policy"], []),
            ("junos", junos[key]["policy"], []),
            ("ios-xe", ios_xe[key]["policy"], ["--as-path-start", start]),
        ]:
            result = run("--vendor", vendor, "--name", f"PAIRED{family}", *options, data=snapshot)
            result.check_returncode()
            if result.stdout != paired_policy(lines, family) or result.stderr:
                raise SystemExit(f"Unexpected {vendor} IPv{family} output")
            print(f"{vendor} IPv{family}: exact AS-LAB match")

        # Removing the closing bracket leaves two valid rows in a broken document.
        invalid = run("--vendor", "frr", "--name", "LAB", data=snapshot[:-1])
        if invalid.returncode <= 0 or invalid.stdout or not invalid.stderr:
            raise SystemExit(f"Truncated IPv{family} input must fail with a diagnostic and empty stdout")


if __name__ == "__main__":
    main()
