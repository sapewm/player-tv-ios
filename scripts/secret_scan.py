#!/usr/bin/env python3
"""Public-repo guard: fails if a tracked file contains a URL, IP address or credential that is not on the allow list.

Run before every push (and as the first CI step): python3 scripts/secret_scan.py
Allowed: documentation hosts, Apple's public test streams, loopback / invalid demo hosts used by the fake server.
"""
import re
import subprocess
import sys

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

ALLOWED_HOSTS = {
    "localhost", "127.0.0.1", "0.0.0.0", "demo.invalid", "example.com", "example.org", "example.net",
    "github.com", "api.github.com", "sideloadly.io", "www.w3.org", "apple.com", "www.apple.com",
    "devstreaming-cdn.apple.com", "developer.apple.com", "videolan.org", "www.videolan.org",
    "download.videolan.org", "code.videolan.org", "cdn.cocoapods.org", "adresse", "address", "server",
    "host", "serveur", "xn--mgbcm3a", "العنوان",
    # v1.4, tools/relay (copies of the relay and its reference code): the Durable Object's internal URL
    # (https://box/<id>) and the Android emulator's alias of the PC (10.0.2.2) in the test vectors.
    "box", "10.0.2.2",
}
# Interface texts: "password: \"Mot de passe\"" is a label, not a credential.
LABEL_FILES = {"App/Sources/Strings.swift"}
ALLOWED_IPS = {"127.0.0.1", "0.0.0.0", "255.255.255.255"}
ALLOWED_SECRET_VALUES = {"", "demo", "test", "secret-demo", "user", "pass", "password", "username", "***"}

URL_RE = re.compile(r"\b[a-zA-Z][a-zA-Z0-9+.-]*://([^/\s\"'<>)\]:]+)")
IP_RE = re.compile(r"(?<![\d.])(\d{1,3}(?:\.\d{1,3}){3})(?![\d.])")
CRED_RE = re.compile(r"\b(password|passwd|username|xt_pass|xt_user)\b\s*[:=]\s*[\"']([^\"']*)[\"']", re.IGNORECASE)
SKIP_SUFFIXES = (".png", ".jpg", ".jpeg", ".ipa", ".ico", ".ttf", ".mp4", ".ts", ".mkv", ".xcassets")


def tracked_files():
    out = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                         capture_output=True, check=True).stdout
    return [f for f in out.decode("utf-8").split("\0") if f]


def host_ok(host):
    host = host.lower().strip(".")
    if host in ALLOWED_HOSTS or host.endswith(".invalid") or host.endswith(".example") or host.endswith(".local"):
        return True
    return host.endswith(".apple.com") or host.endswith(".videolan.org") or host.endswith(".github.com")


def main():
    problems = []
    for path in tracked_files():
        if path.lower().endswith(SKIP_SUFFIXES):
            continue
        try:
            text = open(path, encoding="utf-8").read()
        except (UnicodeDecodeError, FileNotFoundError, IsADirectoryError):
            continue
        for n, line in enumerate(text.splitlines(), 1):
            for m in URL_RE.finditer(line):
                host = m.group(1)
                if "$" in host or "{" in host or "%" in host or "\\(" in host:
                    continue  # built from variables, not a literal server
                if not host_ok(host):
                    problems.append(f"{path}:{n}: URL host not allowed: {host}")
            for m in IP_RE.finditer(line):
                ip = m.group(1)
                parts = [int(p) for p in ip.split(".")]
                if max(parts) > 255 or ip in ALLOWED_IPS:
                    continue
                if parts[0] == 10 and parts[1] == 0 and parts[2] == 2:  # Android emulator host alias
                    continue
                if ip.startswith(("192.0.2.", "198.51.100.", "203.0.113.")):  # RFC 5737 documentation ranges
                    continue
                problems.append(f"{path}:{n}: IP address: {ip}")
            for m in ([] if path in LABEL_FILES else CRED_RE.finditer(line)):
                if m.group(2).strip().lower() not in ALLOWED_SECRET_VALUES:
                    problems.append(f"{path}:{n}: literal credential for '{m.group(1)}'")
    if problems:
        print("Secret scan FAILED:")
        print("\n".join(problems[:50]))
        sys.exit(1)
    print("Secret scan OK")


if __name__ == "__main__":
    main()
