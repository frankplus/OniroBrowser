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
        for answer in ("Go back", "Cancel"):  # a restored tab with a bad certificate or a sign-in
            if self.shows(answer, tries=1):
                self.tap(answer)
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
        done = self.cli("input", "--type", "click", "--target-id", name,
                        "--target-index", "0")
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

    def hold(self, text):
        done = self.cli("input", "--type", "longClick", "--target", text)
        if done.returncode:
            raise AssertionError(f"cannot hold {text!r}")
        time.sleep(1.2)

    def type(self, name, text):
        done = self.cli("input", "--type", "inputText", "--target-id", name, "--text", text, "--clear",
                        "--hide-keyboard")
        if done.returncode:
            raise AssertionError(f"cannot type into #{name}: {done.stderr.strip()[:200]}")
        time.sleep(0.8)

    def back(self):
        self.cli("input", "--type", "keyEvent", "--key", "Back")
        time.sleep(1)

    def tap_near(self, text, name):
        """Tap the element with this id in the row that shows the text."""
        shown = self.layout()
        row = re.search(rf'"{text}[^"]*".*? c=[\d.]+,([\d.]+)', shown)
        if row:
            for found in re.finditer(rf"#{name} c=([\d.]+),([\d.]+)", shown):
                if abs(float(found.group(2)) - float(row.group(1))) < 0.03:
                    self.cli("input", "--type", "click", "--fx", found.group(1), "--fy", found.group(2))
                    time.sleep(0.8)
                    return True
        return False

    def menu(self, entry):
        self.tap_bar(0.9)
        self.tap_id("menu" + entry)

    def has(self, name):
        """An element with this id is on screen; the short layout leaves out plain images."""
        return f'"{name}"' in self.cli("dump", "layout").stdout

    def status(self, pattern, tries=20):
        """Wait for a text on screen that matches, and return it."""
        for _ in range(tries):
            found = re.search(pattern, self.layout())
            if found:
                return found.group(0)
            time.sleep(0.5)
        raise AssertionError(f"nothing on screen matches {pattern!r}")

    # ---------------------------------------------------------------- site

    def site(self, path):
        with urllib.request.urlopen(f"http://127.0.0.1:{self.port}/{path}", timeout=5) as answer:
            return answer.read().decode()

    def reports(self):
        return {item["name"]: item["value"] for item in json.loads(self.site("reports"))}

    def report(self, name, tries=20):
        """Wait for a page to report something."""
        for _ in range(tries):
            value = self.reports().get(name)
            if value is not None:
                return value
            time.sleep(0.5)
        raise AssertionError(f"the page never reported {name!r}")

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


def check_frame(d):
    """A frame inside a page does not change whose page it is."""
    d.fresh()
    d.link(SITE + "/frame", wait=4)
    equal(d.shows("Page 5"), True, "the frame is there")
    d.tap_id("security2")
    text = d.layout()
    equal(('Text "localhost"' in text, 'Text "127.0.0.1"' in text), (True, False), "site named in the panel")
    d.back()
    d.tap("Change the address")
    equal(d.shows("localhost:8080/frame?moved"), True, "an address changed by the page shows")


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


def check_popuprule(d):
    """A site may be allowed to open pop-ups by itself, and the panel shows it."""
    d.fresh()
    d.link(SITE + "/popups", wait=2)
    d.tap("Always allow")
    time.sleep(2)
    d.tap_bar(0.7)
    d.tap("Close all")
    d.link(SITE + "/popups", wait=4)
    allowed = d.tab_count()
    # Put the rule back whatever came out.
    d.fresh()
    d.link(SITE + "/page/1")
    d.tap_id("security2")
    shown = '"Allow" #site_popups' in d.layout()
    d.tap_id("site_popups")
    d.tap("Default")
    d.back()
    equal(allowed, 3, "tabs after a pop-up the site opened by itself")
    equal(shown, True, "the panel shows the rule")


def check_certreset(d):
    """Ignored certificate errors can be taken back."""
    d.fresh()
    d.link(SECURE + "/page/1", wait=4)
    if d.shows("Continue"):
        d.tap("Continue")
        time.sleep(2)
    equal(d.warns(), True, "the address bar warns")
    d.tap_id("security3")
    d.tap("Stop ignoring certificate errors")
    # An open connection goes on being used, so end the browser. It remembers
    # an ignored error across restarts, unless told to forget.
    time.sleep(1)
    d.stop()
    d.start()
    equal(d.shows("Continue", tries=8), True, "the browser asks again")
    d.tap("Go back")


def check_sitedata(d):
    """The site panel deletes what the site stored."""
    d.fresh()
    d.link(SITE + "/storage?mark=mine&write", wait=3)
    equal(d.report("wrote"), "yes", "the page stored its marks")
    d.site("clear")
    d.link(SITE + "/storage?mark=mine", wait=3)
    seen = json.loads(d.report("seen"))
    equal(all(seen.values()), True, f"the marks are there first ({seen})")
    d.tap_id("security2")
    d.site("clear")
    d.tap("Delete cookies and data of this site")
    time.sleep(2)
    seen = json.loads(d.report("seen"))
    equal([key for key, found in seen.items() if found], [], "left after deleting")


def check_securecookie(d):
    """Cookies that only a secure page may set are deleted too."""
    d.fresh()
    d.link(SECURE + "/storage?mark=safe&write", wait=4)
    if d.shows("Continue", tries=2):
        d.tap("Continue")
    equal(d.report("wrote"), "yes", "the page stored its marks")
    d.tap_id("security" + str(d.icon()))
    d.site("clear")
    d.tap("Delete cookies and data of this site")
    equal(d.shows("Data of this site deleted"), True, "no cookie was left")
    seen = json.loads(d.report("seen"))
    equal([key for key, found in seen.items() if found], [], "left after deleting")


def check_incognitodata(d):
    """Deleting a site's data in an incognito tab leaves the normal tabs alone."""
    d.fresh()
    d.link(SITE + "/storage?mark=both&write", wait=3)
    equal(d.report("wrote"), "yes", "the normal tab stored its marks")
    d.menu("Incognito")
    d.site("clear")
    d.type("omniboxInput", "http://localhost:8080/storage?mark=both&write")
    d.tap("Open this address")
    equal(d.report("wrote"), "yes", "the incognito tab stored its marks")
    d.tap_id("security2")
    d.site("clear")
    d.tap("Delete cookies and data of this site")
    time.sleep(2)
    seen = json.loads(d.report("seen"))
    equal([key for key, found in seen.items() if found], [], "left in the incognito tab")
    d.site("clear")
    d.link(SITE + "/storage?mark=both", wait=3)
    seen = json.loads(d.report("seen"))
    equal([key for key, found in seen.items() if not found], [], "lost in the normal tab")


def check_homeaddress(d):
    """A page left for the start page does not write its address there."""
    d.fresh()
    d.link(SITE + "/moving", wait=3)
    # The field itself; the page behind the start page is in the layout too.
    field = r'^TextInput "localhost:8080/moving[^"]*".*#omniboxInput'
    equal(bool(re.search(field, d.layout(), re.M)), True, "the address shows on the page")
    d.tap_bar(0.5)
    time.sleep(1.5)
    equal(bool(re.search(field, d.layout(), re.M)), False, "the address shows on the start page")


def check_twopopups(d):
    """The notice about a second blocked pop-up opens the second one."""
    d.fresh()
    d.menu("Incognito")  # where the notice only opens the window and remembers nothing
    d.site("clear")
    d.type("omniboxInput", "http://localhost:8080/twopopups")
    d.tap("Open this address")
    d.report("both")
    d.tap("Open")
    equal(d.shows("Page 9"), True, "the last pop-up opened")


def check_engine(d):
    """A search engine of the user's own is used."""
    d.fresh()
    d.menu("Settings")
    if d.shows("Test engine", tries=1):  # kept from an earlier run
        d.tap("Test engine")
    else:
        d.tap("Add your own")
        d.type("formFirst", "Test engine")
        d.type("formSecond", "http://localhost:8080/page/%s")
        d.tap("Use")
    d.back()
    try:
        d.type("omniboxInput", "77")
        d.tap("Search with Test engine")
        equal(d.shows("Page 77"), True, "the search went to the engine")
    finally:
        d.stop()
        d.start()
        d.menu("Settings")
        d.tap("DuckDuckGo")


def check_days(d):
    """History is grouped by day, can be searched, and a part of it can be deleted."""
    d.fresh()
    d.link(SITE + "/page/4001")
    d.link(SITE + "/page/4002")
    d.menu("History")
    equal(d.shows("Today"), True, "a heading for today")
    d.type("historySearch", "4001")
    text = d.layout()
    # Quoted as a row; the page behind the list is in the layout too.
    equal(('Text "Page 4001"' in text, 'Text "Page 4002"' in text), (True, False), "pages found by the search")
    d.type("historySearch", "Page 400")
    equal(d.shows("Page 4002"), True, "both pages found")
    d.tap_id("overlayAction")
    d.tap("Last hour")
    text = d.layout()
    equal(('Text "Page 4001"' in text, 'Text "Page 4002"' in text), (False, False), "the last hour is gone")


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


def drop_downloads(d):
    """Empty the download list."""
    d.menu("Downloads")
    drop_downloads_here(d)
    d.back()


def drop_downloads_here(d):
    """The same with the list open. Files that only the list can reach are deleted."""
    for _ in range(12):
        if "#downloadMore" not in d.layout():
            break
        d.tap_id("downloadMore")
        shown = d.layout()
        d.tap(next(text for text in ("Remove from list", "Delete file", "Cancel download") if text in shown))


def check_downloads(d):
    """A download can be paused and resumed, also after the browser was ended."""
    d.fresh()
    drop_downloads(d)
    d.site("clear")
    d.link(SITE + "/downloads", wait=3)
    d.tap("5 MB, slowly")
    if d.shows("Allow", tries=2):  # the system asks once about notifications
        d.tap("Allow")
    d.menu("Downloads")
    d.status(r"B of 4\.8 MB")
    d.tap_id("downloadPause")
    held = d.status(r"Paused[^\"]*")
    time.sleep(2)
    equal(d.status(r"Paused[^\"]*"), held, "a paused download stands still")
    d.tap_id("downloadResume")
    d.status(r"/s\"")
    time.sleep(3)
    d.stop()
    d.start()
    d.menu("Downloads")
    d.status(r"Paused[^\"]*")
    before = int(d.site("sent"))
    d.tap_id("downloadResume")
    d.status(r"4\.8 MB  ·  In ", tries=80)
    # The engine fetches parts side by side, so count bytes instead of reading ranges.
    again = int(d.site("sent")) - before
    equal(again < 4500000, True, f"it continued instead of starting over ({before} bytes, then {again})")


def check_brokendownloads(d):
    """A failed download goes on where it stopped, and clearing it leaves other files alone."""
    d.fresh()
    drop_downloads(d)
    d.site("clear")
    d.link(SITE + "/downloads", wait=3)
    d.tap("Connection lost until mended")
    if d.shows("Allow", tries=2):
        d.tap("Allow")
    d.menu("Downloads")
    d.status(r"Failed[^\"]*", tries=60)  # the engine tries again a few times by itself
    d.site("mend")
    d.tap_id("downloadResume")
    d.status(r"97\.7 KB  ·  In ")
    sent = int(d.site("sent"))
    equal(sent < 130000, True, f"it continued instead of starting over ({sent} bytes sent)")
    drop_downloads_here(d)
    d.back()
    d.site("clear")
    equal(d.shows("This page could not be loaded", tries=1), False, "the failed download took the page away")
    time.sleep(8)  # until the notice no longer covers the link
    d.tap("Connection lost until mended")
    d.menu("Downloads")
    d.status(r"Failed[^\"]*", tries=60)
    d.back()
    d.site("mend")
    time.sleep(8)
    d.tap("Connection lost until mended")
    d.menu("Downloads")
    d.status(r"97\.7 KB  ·  In ")
    equal(d.tap_near("Failed", "downloadMore"), True, "the failed row has a menu")
    d.tap("Cancel download")
    equal("Failed" in d.layout(), False, "the failed row is gone")
    d.stop()
    d.start()
    d.menu("Downloads")
    d.status(r"97\.7 KB  ·  In ")
    equal(d.shows("File no longer available", tries=1), False, "the finished file is gone")


def check_incognitodownload(d):
    """A file from an incognito tab can still be reached when the tab is closed."""
    d.fresh()
    drop_downloads(d)
    d.menu("Incognito")
    d.type("omniboxInput", "http://localhost:8080/downloads")
    d.tap("Open this address")
    time.sleep(2)
    d.tap("Small text")
    if d.shows("Allow", tries=2):
        d.tap("Allow")
    time.sleep(1)
    d.tap_bar(0.7)
    d.tap("Close all")
    d.menu("Downloads")
    if d.shows("No downloads yet", tries=2):  # it went to the public folder
        return
    d.stop()
    d.start()
    d.menu("Downloads")
    d.status(r"In the browser")
    d.tap_id("downloadMore")
    equal(d.shows("Copy download link", tries=1), False, "the list kept the address")
    equal(d.shows("Remove from list", tries=1), False, "the only way to the file can be removed")


def check_incognito(d):
    """An incognito tab keeps its storage to itself and leaves nothing behind."""
    d.fresh()
    d.menu("Incognito")
    d.type("omniboxInput", "http://localhost:8080/storage?mark=secret&write")
    d.tap("Open this address")
    equal(d.report("wrote"), "yes", "the page stored its marks")
    equal(d.has("incognitoBadge"), True, "the badge shows")
    d.site("clear")
    d.link(SITE + "/storage?mark=secret", wait=3)
    equal("true" in d.report("seen"), False, f"a normal tab sees {d.report('seen')}")
    d.menu("History")
    equal("mark=secret&write" in d.layout(), False, "history shows the page")
    d.back()
    # Closing the last incognito tab clears what the engine still holds.
    d.tap_bar(0.7)
    d.tap("Close all")
    d.menu("Incognito")
    d.site("clear")
    d.type("omniboxInput", "http://localhost:8080/storage?mark=secret")
    d.tap("Open this address")
    seen = json.loads(d.report("seen"))
    # The Cache Storage API cannot be cleared by an app.
    equal([key for key, found in seen.items() if found and key != "cache"], [], "left in the next incognito tab")
    d.stop()
    d.start()
    equal(d.has("incognitoBadge"), False, "an incognito tab came back after a restart")


def check_permissions(d):
    """An answer is remembered for the site and can be changed in the site panel."""
    d.fresh()
    d.link(SITE + "/permission", wait=3)
    d.tap_id("security2")
    if "#site_camera" in d.layout():  # an answer from an earlier run
        d.tap_id("site_camera")
        d.tap("Ask")
    d.back()
    d.tap("Ask for the camera")
    if d.shows("Block", tries=2):
        d.tap("Block")
    d.site("clear")
    d.tap("Ask for the camera")
    time.sleep(1)
    equal(d.reports().get("cam"), "NotAllowedError", "blocked without asking")
    d.stop()
    d.start()
    d.site("clear")
    d.tap("Ask for the camera")
    time.sleep(1)
    equal(d.reports().get("cam"), "NotAllowedError", "still blocked after a restart")
    d.tap_id("security2")
    d.tap_id("site_camera")
    d.tap("Ask")
    d.back()
    d.tap("Ask for the camera")
    equal(d.shows("Block"), True, "asks again after the change")
    d.back()  # no answer: refused now, but not remembered
    d.tap("Ask for the camera")
    equal(d.shows("Block"), True, "asks again after Back")
    d.back()


def check_signin(d):
    """A site can ask for a user name and password."""
    d.fresh()
    d.link(SITE + "/auth", wait=3)
    equal(d.shows("Sign in"), True, "the browser asks")
    d.type("formFirst", "user")
    d.type("formSecond", "secret")
    d.tap("Sign in")
    equal(d.shows("Signed in"), True, "the page opened")


def check_otherapps(d):
    """Links for other apps are opened only after a question."""
    d.fresh()
    d.link(SITE + "/links", wait=3)
    equal(d.shows("Open another app?", tries=2), False, "a frame asked by itself")
    d.tap("Unknown app")
    equal(d.shows("Open another app?"), True, "the browser asks")
    d.tap("Open")
    equal(d.shows("No app can open this link"), True, "it says when there is no app")
    tabs = d.tab_count()
    d.tap("Mail in a new window")
    equal(d.shows("Open another app?"), True, "the browser asks for a new window too")
    d.tap("Cancel")
    equal(d.tab_count(), tabs, "tabs after a link that has no page")


def check_menus(d):
    """Holding a link or a picture offers what can be done with it."""
    d.fresh()
    d.link(SITE + "/links", wait=3)
    d.hold("Plain link")
    equal(d.shows("Copy link address"), True, "link menu")
    d.tap("Open in new tab")
    equal(d.tab_count(), 3, "tabs after opening in a new one")
    d.link(SITE + "/picture", wait=3)
    d.cli("input", "--type", "longClick", "--fx", "0.5", "--fy", "0.4")
    time.sleep(1.2)
    equal(d.shows("Save picture"), True, "picture menu")
    d.tap("Save picture")
    equal(d.shows("Picture downloaded"), True, "the picture was downloaded")


def check_fullscreen(d):
    """A video fills the screen, and Back returns to the page."""
    d.fresh()
    d.link(SITE + "/media", wait=3)
    d.tap("Fullscreen")
    time.sleep(1.5)
    equal(d.reports().get("fullscreen"), "ok", "the page got the screen")
    equal("#omniboxInput" in d.layout(), False, "the address bar shows")
    d.back()
    equal("#omniboxInput" in d.layout(), True, "the address bar is back")
    equal(d.reports().get("fullscreenchange"), "false", "the page left full screen")
    equal(d.shows("Loopback call"), True, "the page is still there")


def check_bookmarks(d):
    """Bookmarks can be put in folders."""
    name = "Folder %d" % (time.time() % 10000)
    d.fresh()
    d.link(f"{SITE}/page/{int(time.time()) % 100000}", wait=3)
    title = d.status(r"Page \d+")
    d.tap_bar(0.9)
    d.tap("Bookmark")
    d.menu("Bookmarks")
    d.tap_id("overlayAction")
    d.tap("New folder")
    d.type("promptText", name)
    d.tap("Create")
    equal(d.shows(name), True, "the folder shows")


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
