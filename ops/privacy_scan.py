#!/usr/bin/env python3
"""Zero-dependency privacy & secret leak scanner for public starter-kit repos.

Usage:
    python ops/privacy_scan.py .
    python ops/privacy_scan.py . --extra-terms "PrivateName,MySchool"
"""

from __future__ import annotations

import argparse
import os
import re
import sys
from pathlib import Path

SKIP_DIRS = {".git", "__pycache__", "node_modules", ".venv", "venv"}
TEXT_EXTS = {
    ".md", ".txt", ".py", ".sh", ".ps1", ".json", ".yaml", ".yml",
    ".toml", ".ini", ".cfg", ".gitignore", "",
}

PATTERNS: list[tuple[str, re.Pattern[str]]] = [
    ("windows_user_path", re.compile(r"[A-Za-z]:\\Users\\(?!<|your|username|\{\{)[A-Za-z0-9._-]+", re.I)),
    ("macos_user_path", re.compile(r"/Users/(?!<|your|username|\{\{)[A-Za-z0-9._-]+")),
    ("linux_home_path", re.compile(r"/home/(?!<|your|username|\{\{)[A-Za-z0-9._-]+")),
    ("github_token", re.compile(r"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b")),
    ("openai_or_sk_key", re.compile(r"\bsk-[A-Za-z0-9_-]{20,}\b")),
    ("google_api_key", re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b")),
    ("private_key_block", re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----")),
    ("email_address", re.compile(r"\b[A-Za-z0-9._%+-]+@(?!example\.com\b)[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")),
    ("ipv4_address", re.compile(r"\b(?!127\.0\.0\.1\b|0\.0\.0\.0\b)(?:\d{1,3}\.){3}\d{1,3}\b")),
    ("local_proxy_port", re.compile(r"127\.0\.0\.1:\d{4,5}")),
]


def scan_root(root: Path, extra_terms: list[str]) -> list[str]:
    findings: list[str] = []
    self_path = Path(__file__).resolve()

    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for fname in filenames:
            fpath = Path(dirpath) / fname
            if fpath.resolve() == self_path:
                continue
            if fpath.suffix.lower() not in TEXT_EXTS:
                continue
            try:
                content = fpath.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue

            rel = fpath.relative_to(root)
            for lineno, line in enumerate(content.splitlines(), start=1):
                for label, rx in PATTERNS:
                    if rx.search(line):
                        findings.append(f"{rel}:{lineno} [{label}] {line.strip()[:120]}")
                for term in extra_terms:
                    if term and term.lower() in line.lower():
                        findings.append(f"{rel}:{lineno} [extra:{term}] {line.strip()[:120]}")
    return findings


def main() -> int:
    parser = argparse.ArgumentParser(description="Scan repository for accidental privacy/secret leaks.")
    parser.add_argument("target", nargs="?", default=".", help="Directory to scan (default: current dir)")
    parser.add_argument("--extra-terms", default="", help="Comma-separated custom sensitive terms to forbid")
    args = parser.parse_args()

    root = Path(args.target).resolve()
    extra = [t.strip() for t in args.extra_terms.split(",") if t.strip()]
    findings = scan_root(root, extra)

    if findings:
        print(f"FAIL ({len(findings)} findings):")
        for item in findings:
            print("  -", item)
        return 1

    print(f"PASS (0 findings) scanned: {root}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
