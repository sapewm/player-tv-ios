#!/usr/bin/env python3
"""Prints `iphone=<udid>` and `ipad=<udid>` for the newest available iOS runtime (for $GITHUB_OUTPUT)."""
import json
import subprocess

data = json.loads(subprocess.run(["xcrun", "simctl", "list", "devices", "available", "-j"],
                                 capture_output=True, check=True, text=True).stdout)


def version(runtime):
    tail = runtime.split("iOS-")[-1]
    return tuple(int(x) for x in tail.split("-") if x.isdigit())


runtimes = sorted((r for r in data["devices"] if "iOS" in r and data["devices"][r]), key=version, reverse=True)
pick = {}
for r in runtimes:
    for d in data["devices"][r]:
        name = d["name"]
        if "iphone" not in pick and name.startswith("iPhone") and "SE" not in name and "Plus" not in name:
            pick["iphone"] = (d["udid"], name, r)
        if "ipad" not in pick and name.startswith("iPad Pro") and "11" in name:
            pick["ipad"] = (d["udid"], name, r)
    if len(pick) == 2:
        break
if "ipad" not in pick:  # any iPad will do
    for r in runtimes:
        for d in data["devices"][r]:
            if d["name"].startswith("iPad"):
                pick["ipad"] = (d["udid"], d["name"], r)
                break
        if "ipad" in pick:
            break
for k, (udid, name, r) in pick.items():
    print(f"{k}={udid}")
    print(f"{k}_name={name}")
