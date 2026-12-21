#!/usr/bin/env python3
# Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
# SPDX-License-Identifier: Apache-2.0
"""Open the fixed list of popular sites on a device, one screenshot each.

    sites.py --bundle org.oniroproject.browser.dev --device <serial> --out <folder>

For each site it prints the lock the address bar shows (1 is secure), how many
texts and links the page offered, and whether the browser is still running.
Whether a page looks and works right is for a person to judge: see the
pictures. Signing in needs an account, so that is done by hand.
"""
import argparse
import os
import re
import subprocess
import time

SITES = """
https://www.google.com/search?q=openharmony
https://www.youtube.com/watch?v=aqz-KE-bpKQ
https://www.wikipedia.org/
https://www.facebook.com/
https://www.instagram.com/
https://x.com/
https://www.reddit.com/
https://www.amazon.com/
https://www.ebay.com/
https://www.linkedin.com/
https://github.com/eclipse-oniro4openharmony
https://stackoverflow.com/questions
https://outlook.live.com/
https://mail.google.com/
https://www.office.com/
https://www.netflix.com/
https://open.spotify.com/
https://www.twitch.tv/
https://vimeo.com/76979871
https://www.tiktok.com/
https://www.booking.com/
https://www.google.com/maps
https://www.openstreetmap.org/
https://www.bbc.com/news
https://www.nytimes.com/
https://www.theguardian.com/
https://www.paypal.com/
https://web.telegram.org/
https://meet.jit.si/
https://archive.org/
""".split()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--bundle", required=True)
    parser.add_argument("--device", required=True, help="hdc serial")
    parser.add_argument("--out", required=True, help="folder for the screenshots")
    parser.add_argument("--wait", type=float, default=7, help="seconds given to each page")
    parser.add_argument("--only", help="part of an address")
    parser.add_argument("--start", type=int, default=1, help="number of the first site")
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)

    def run(*command):
        return subprocess.run(command, capture_output=True, text=True).stdout

    def shell(command):
        return run("hdc", "-t", args.device, "shell", command)

    if args.bundle not in shell(f"bm dump -n {args.bundle}"):
        raise SystemExit(f"{args.bundle} is not installed on {args.device}, or the device is not connected")
    shell(f"aa force-stop {args.bundle}")
    # Nobody touches the screen meanwhile, so it would go dark.
    shell("power-shell wakeup; power-shell timeout -o 1800000")
    try:
        visit(args, run, shell)
    finally:
        shell("power-shell timeout -r")


def visit(args, run, shell):
    pid = None
    for number, url in enumerate(SITES, 1):
        if number < args.start or (args.only and args.only not in url):
            continue
        shell(f"aa start -b {args.bundle} -a EntryAbility -A ohos.want.action.viewData -U '{url}'")
        time.sleep(args.wait)
        layout = run("oniro-app", "dump", "layout", "--flat", "--device", args.device)
        name = re.sub(r"\W+", "-", url.split("//")[1]).strip("-")[:30]
        run("oniro-app", "screenshot", "--max-dim", "900", "--device", args.device,
            "-o", os.path.join(args.out, f"{number:02}-{name}.jpg"))
        lock = re.search(r"#security(\d)", layout)
        content = len(re.findall(r"^(?:staticText|link|heading|button|image)", layout, re.M))
        now = shell(f"pidof {args.bundle}").strip()
        ended = "  THE BROWSER ENDED" if not now or (pid and now != pid) else ""
        pid = now
        print(f"{number:2}  lock {lock.group(1) if lock else '-'}  {content:4} items  {url}{ended}", flush=True)


if __name__ == "__main__":
    main()
