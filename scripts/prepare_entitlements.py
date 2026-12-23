"""Generate SnowSubwayMod entitlements for a given bundle id / team id / sign mode."""

import argparse
import os
import plistlib
import sys


def main():
    ap = argparse.ArgumentParser(description="Write entitlements plist for SnowSubwayMod")
    ap.add_argument("--bundle-id", default="com.kiloo.subwaysurf")
    ap.add_argument("--team-id", default="TEAMID12345")
    ap.add_argument("--mode", choices=["sideloadly", "trollstore", "ldid", "codesign"],
                    default="sideloadly")
    ap.add_argument("--output", default="SnowSubwayMod.plist")
    args = ap.parse_args()

    team = args.team_id or "TEAMID12345"
    entitlements = {
        "application-identifier": f"{team}.{args.bundle_id}",
        "com.apple.developer.team-identifier": team,
        "get-task-allow": True,
        "keychain-access-groups": [f"{team}.*"],
    }
    if args.mode in ("trollstore", "ldid"):
        entitlements["platform-application"] = True

    os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
    with open(args.output, "wb") as f:
        plistlib.dump(entitlements, f)
    print(f"[snow] wrote {args.output} ({args.mode}, {entitlements['application-identifier']})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
