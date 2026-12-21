#!/usr/bin/env python3
# Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
# SPDX-License-Identifier: Apache-2.0
"""Regression checks on a device, for behaviour that depends on the web engine.

Starts its own test site, connects the device to it, drives the installed
browser through oniro-app and reads results from the pages' reports and the
screen. It leaves tabs, history and settings changed, so point it at a
development install, not at the browser somebody uses.

  python3 tools/testsite/check.py --bundle org.oniroproject.browser.dev
  python3 tools/testsite/check.py --bundle … --device <serial> --only dialogs,popups
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
SITE = "http://localhost:8080"
SECURE = "https://localhost:8443"


class Device:
    def __init__(self, serial, bundle, port):
        self.serial, self.bundle, self.port = serial, bundle, port

    def cli(self, *args):
        return subprocess.run(["oniro-app", *args, "--device", self.serial], capture_output=True, text=True)

    def hdc(self, *args):
        return subprocess.run(["hdc", "-t", self.serial, *args], capture_output=True, text=True).stdout

    # ------------------------------------------------------------- browser

    def stop(self):
        self.hdc("shell", f"aa force-stop {self.bundle}")
        time.sleep(0.5)

    def start(self):
        self.hdc("shell", f"aa start -b {self.bundle} -a EntryAbility")
        time.sleep(3)

    def link(self, url, wait=2.5):
        self.hdc("shell", f"aa start -b {self.bundle} -a EntryAbility -A ohos.want.action.viewData -U '{url}'")
        time.sleep(wait)

    def fresh(self):
        """Start with no saved tabs: close all, and let the empty session be saved."""
        self.stop()
        self.start()
        if self.shows("Go back", tries=1):  # a restored tab with a bad certificate
            self.tap("Go back")
        self.tap_bar(0.7)
        self.tap("Close all")
        time.sleep(1.8)

    # -------------------------------------------------------------- screen

    def layout(self):
        return self.cli("dump", "layout", "--flat").stdout

    def shows(self, text, tries=4):
        for _ in range(tries):
            if f'"{text}"' in self.layout():
                return True
            time.sleep(0.5)
        return False

    def icon(self):
        """The PageSecurity value the address bar shows, or None."""
        found = re.search(r'"security(\d)"', self.cli("dump", "layout").stdout)
        return int(found.group(1)) if found else None

    def warns(self):
        """The icon of PageSecurity.CERT_EXCEPTION is in the address bar."""
        return self.icon() == 3

    def tap(self, text):
        done = self.cli("input", "--type", "click", "--target", text)
        if done.returncode:
            raise AssertionError(f"cannot tap {text!r}: {done.stderr.strip()[:200]}")
        time.sleep(0.8)

    def tap_id(self, name):
        done = self.cli("input", "--type", "click", "--target-id", name)
        if done.returncode:
            raise AssertionError(f"cannot tap #{name}")
        time.sleep(0.8)

    def tap_bar(self, fx):
        """A button of the bottom bar: back 0.1, forward 0.3, home 0.5, tabs 0.7, menu 0.9."""
        self.cli("input", "--type", "click", "--fx", str(fx), "--fy", str(self.bar_y))
        time.sleep(1)

    def find_bar(self):
        self.start()
        found = re.search(r'^Text "\d+" (?:#tabCount )?c=0\.70\d,(\d\.\d+)', self.layout(), re.M)
        if not found:
            raise SystemExit("the browser is not on screen; is the device unlocked?")
        self.bar_y = float(found.group(1))

    def tab_count(self):
        found = re.search(r'^Text "(\d+)" (?:#tabCount )?c=0\.70\d,', self.layout(), re.M)
        return int(found.group(1)) if found else -1

    # ---------------------------------------------------------------- site

    def site(self, path):
        with urllib.request.urlopen(f"http://127.0.0.1:{self.port}/{path}", timeout=5) as answer:
            return answer.read().decode()

    def reports(self):
        return {item["name"]: item["value"] for item in json.loads(self.site("reports"))}

    def requests(self, path):
        return [item for item in json.loads(self.site("requests")) if item["path"] == path]


def equal(actual, wanted, what):
    if actual != wanted:
        raise AssertionError(f"{what}: {actual!r}, expected {wanted!r}")


def check_session(d):
    """Saved tabs survive a start by link, and a plain start brings them all back."""
    d.fresh()
    d.link(SITE + "/page/1")
    d.link(SITE + "/page/2", wait=4)
    saved = d.tab_count()
    d.stop()
    d.link(SITE + "/page/3", wait=5)
    equal(d.shows("Page 3"), True, "the link is in front")
    d.stop()
    d.start()
    time.sleep(1)
    # The empty tab the shell started with is not saved.
    equal(d.tab_count(), 3, f"tabs after both restarts (had {saved} before)")


def check_home(d):
    """The start page shows in a new tab, gives way to a page and comes back."""
    d.fresh()
    equal(d.shows("OpenStreetMap"), True, "start page in an empty tab")
    d.link(SITE + "/page/1")
    equal(d.shows("OpenStreetMap", tries=1), False, "start page over a page")
    d.tap_bar(0.5)
    equal(d.shows("OpenStreetMap"), True, "start page after Home")
    time.sleep(1.5)
    d.stop()
    d.start()
    equal(d.shows("Frequently visited"), True, "visited sites after a cold start")


def check_links(d):
    """Only web addresses are taken from other apps."""
    d.fresh()
    d.link("data:text/html,<h1>Imitation</h1>")
    equal(d.shows("Imitation"), False, "a data: link was shown")
    before = d.tab_count()
    d.link("file:///data/storage/el2/base/preferences/browser_prefs")
    equal(d.tab_count(), before, "tabs after a file: link")


def check_certificate(d):
    """A page behind an ignored certificate error never shows as secure."""
    d.fresh()
    d.link(SECURE + "/page/1", wait=4)
    # The site makes a new certificate on every start, so the engine must ask.
    equal(d.shows("Continue"), True, "the browser asks about the certificate")
    equal(d.icon(), 0, "address bar icon while asking")
    d.tap("Continue")
    time.sleep(2)
    equal(d.shows("Page 1"), True, "the page opened after Continue")
    equal(d.warns(), True, "the address bar warns")
    d.tap("Next page")
    time.sleep(1)
    equal(d.warns(), True, "the address bar warns on the next page")
    # Whether the engine asks again after a restart or not, the lock stays away.
    d.stop()
    d.start()
    if d.shows("Continue", tries=6):
        d.tap("Continue")
        time.sleep(2)
    equal(d.shows("Page 2"), True, "the page came back after a restart")
    equal(d.warns(), True, "the address bar warns after a restart")


def check_dialogs(d):
    """Two requests at once are both shown and both answered."""
    d.stop()
    d.link(SITE + "/dialogs", wait=4)
    d.site("clear")
    d.tap("Two permissions")
    for _ in range(2):
        if d.shows("Block"):
            d.tap("Block")
    time.sleep(1)
    equal(sorted(d.reports()), ["cam", "geo"], "answered requests")
    d.tap("Two alerts")
    for _ in range(2):
        d.tap("OK")
    time.sleep(0.5)
    equal({"pair1", "pair2"} <= set(d.reports()), True, "both alerts answered")


def check_popups(d):
    """A window opens on a tap and is refused without one."""
    d.fresh()
    d.site("clear")
    d.link(SITE + "/popups", wait=4)
    equal(d.tab_count(), 2, "tabs after an unasked pop-up")
    equal(d.reports().get("unasked"), "false", "window.open result")
    d.tap("Open on tap")
    time.sleep(2)
    equal(d.shows("Page 1"), True, "the pop-up after a tap opened")


def check_history(d):
    """A tab that slept still goes back and forward."""
    d.fresh()
    d.link(SITE + "/page/1")
    d.tap("Next page")
    d.tap("Next page")
    equal(d.shows("Page 3"), True, "went to page 3")
    d.tap_bar(0.1)
    equal(d.shows("Page 2"), True, "went back to page 2")
    d.hdc("shell", "hilog -r")
    for n in range(20, 27):
        d.link(f"{SITE}/page/{n}", wait=1.5)
    slept = "sleeping" in d.hdc("shell", "hilog -x -T OniroBrowser")
    equal(slept, True, "a background tab went to sleep")
    slept = d.hdc("shell", "hilog -x -T OniroBrowser")
    equal(" sleeping" in slept, True, "a tab went to sleep")
    d.tap_bar(0.7)
    d.tap("Page 2")
    time.sleep(2)
    equal(d.shows("Page 2"), True, "the woken tab shows its page")
    d.tap_bar(0.3)
    equal(d.shows("Page 3"), True, "forward after waking")
    d.tap_bar(0.1)
    d.tap_bar(0.1)
    equal(d.shows("Page 1"), True, "back after waking")


def check_cookies(d):
    """The third-party cookie setting holds after a restart."""

    def allowed():
        d.stop()
        d.link(SITE + "/cookies", wait=4)
        d.site("clear")
        d.link(SITE + "/cookies", wait=3)
        return any("third=1" in (item["cookie"] or "") for item in d.requests("/third"))

    def toggle():
        d.tap_bar(0.9)
        d.tap("Settings")
        for _ in range(4):
            if "#thirdPartyCookies" in d.layout():
                break
            d.cli("input", "--type", "swipe", "--fx", "0.5", "--fy", "0.7", "--fx2", "0.5", "--fy2", "0.45")
            time.sleep(1)
        d.tap_id("thirdPartyCookies")

    d.stop()
    d.link(SECURE + "/page/1", wait=4)
    if d.shows("Continue"):
        d.tap("Continue")
    toggle()
    try:
        equal(allowed(), True, "cookie sent while allowed, after a restart")
    finally:
        d.stop()
        d.start()
        toggle()


def check_desktop(d):
    """The desktop user agent carries the engine's version."""
    d.stop()
    d.site("clear")
    d.link(SITE + "/page/1", wait=4)
    d.tap_bar(0.9)
    d.tap("Desktop")
    time.sleep(2)
    agents = [item["ua"] for item in d.requests("/page/1")]
    d.tap_bar(0.9)
    d.tap("Mobile")
    versions = {re.search(r"Chrome/(\d+)", ua).group(1) for ua in agents}
    equal(any("X11" in ua for ua in agents), True, "a desktop user agent was sent")
    equal(len(versions), 1, f"engine versions claimed {sorted(versions)}")


CHECKS = {name[6:]: run for name, run in list(globals().items()) if name.startswith("check_")}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--bundle", required=True)
    parser.add_argument("--device", default=os.environ.get("ONIRO_DEVICE_SERIAL"), help="hdc serial")
    parser.add_argument("--port", type=int, default=9080, help="first of two free ports on this machine")
    parser.add_argument("--shots", default=".", help="where to put a screenshot of a failed check")
    parser.add_argument("--only", help="comma-separated: " + ", ".join(CHECKS))
    args = parser.parse_args()
    if not args.device:
        args.device = subprocess.run(["hdc", "list", "targets"], capture_output=True, text=True).stdout.split()[0]
    server = subprocess.Popen([sys.executable, os.path.join(HERE, "server.py"), "--http", str(args.port),
                               "--https", str(args.port + 1)], stdout=subprocess.DEVNULL)
    device = Device(args.device, args.bundle, args.port)
    failed = 0
    try:
        time.sleep(1.5)
        if server.poll() is not None:
            raise SystemExit(f"the test site did not start; is port {args.port} in use?")
        for on_device, here in ((8080, args.port), (8443, args.port + 1)):
            device.hdc("rport", f"tcp:{on_device}", f"tcp:{here}")
        device.find_bar()
        for name in args.only.split(",") if args.only else CHECKS:
            try:
                CHECKS[name](device)
                print(f"ok    {name}", flush=True)
            except AssertionError as error:
                failed += 1
                print(f"FAIL  {name}: {error}", flush=True)
                device.cli("screenshot", "--max-dim", "800", "-o", f"{args.shots}/check-{name}.jpg")
    finally:
        device.stop()
        for on_device, here in ((8080, args.port), (8443, args.port + 1)):
            device.hdc("fport", "rm", f"tcp:{on_device}", f"tcp:{here}")
        server.terminate()
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
