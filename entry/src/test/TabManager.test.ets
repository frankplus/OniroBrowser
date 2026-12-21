/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { describe, expect, it } from '@ohos/hypium';
import { SessionRecord, SessionTabRecord } from '../main/ets/common/Types';
import { SessionController } from '../main/ets/controller/SessionController';
import { TabManager } from '../main/ets/controller/TabManager';
import { BrowserTab } from '../main/ets/model/BrowserTab';

function urls(tabs: TabManager): string {
  return tabs.tabs.map((tab: BrowserTab) => tab.url).join(' ');
}

function restored(): BrowserTab[] {
  return [BrowserTab.restored('https://a.test/', 'A'), BrowserTab.restored('https://b.test/', 'B')];
}

export default function tabManagerTest() {
  describe('TabManagerTest', () => {
    it('startsWithOneEmptyTab', 0, () => {
      const tabs: TabManager = new TabManager();
      expect(tabs.tabs.length).assertEqual(1);
      expect(tabs.active.isHome).assertTrue();
      expect(tabs.active.alive).assertFalse();
    });

    it('restoreReplacesTheEmptyTab', 0, () => {
      const tabs: TabManager = new TabManager();
      tabs.adoptRestored(restored(), 1);
      expect(urls(tabs)).assertEqual('https://a.test/ https://b.test/');
      expect(tabs.active.url).assertEqual('https://b.test/');
      expect(tabs.tabs[0].alive).assertFalse();
    });

    it('restoreKeepsTheLinkThatStartedTheBrowser', 0, () => {
      const tabs: TabManager = new TabManager();
      tabs.open('https://link.test/', true);
      tabs.adoptRestored(restored(), 0);
      expect(urls(tabs)).assertEqual('https://a.test/ https://b.test/ https://link.test/');
      expect(tabs.active.url).assertEqual('https://link.test/');
      const saved: SessionRecord = SessionController.snapshot(tabs);
      expect(saved.tabs.length).assertEqual(3);
      expect(saved.activeIndex).assertEqual(2);
    });

    it('restoreToleratesABadIndex', 0, () => {
      const tabs: TabManager = new TabManager();
      tabs.adoptRestored(restored(), 9);
      expect(tabs.active.url).assertEqual('https://a.test/');
    });

    it('snapshotSkipsStartPages', 0, () => {
      const tabs: TabManager = new TabManager();
      tabs.open('https://a.test/', true);
      tabs.open('', false);
      const saved: SessionRecord = SessionController.snapshot(tabs);
      expect(saved.tabs.length).assertEqual(1);
      expect(saved.activeIndex).assertEqual(0);
    });

    it('closingTheFrontTabSelectsItsNeighbour', 0, () => {
      const tabs: TabManager = new TabManager();
      tabs.adoptRestored(restored(), 0);
      tabs.close(tabs.active.id);
      expect(tabs.active.url).assertEqual('https://b.test/');
      tabs.close(tabs.active.id);
      expect(tabs.tabs.length).assertEqual(1);
      expect(tabs.active.isHome).assertTrue();
    });

    it('listenerHearsAboutPagesThatGoAway', 0, () => {
      const tabs: TabManager = new TabManager();
      const gone: number[] = [];
      let fronts: number = 0;
      tabs.setListener({
        onActiveChanged: (): void => {
          fronts++;
        },
        onTabsChanged: (): void => {},
        onPageGone: (id: number): void => {
          gone.push(id);
        },
        onIncognitoEnded: (): void => {}
      });
      const opened: BrowserTab = tabs.open('https://a.test/', true);
      tabs.close(opened.id);
      expect(gone.join(' ')).assertEqual(opened.id.toString());
      expect(fronts).assertEqual(2);
    });

    it('incognitoTabsAreNotSaved', 0, () => {
      const tabs: TabManager = new TabManager();
      tabs.open('https://a.test/', true);
      tabs.open('https://secret.test/', true, true);
      const record: SessionRecord = SessionController.snapshot(tabs);
      expect(record.tabs.map((item: SessionTabRecord) => item.url).join()).assertEqual('https://a.test/');
      expect(record.activeIndex).assertEqual(0);
    });

    it('incognitoEndsWithItsLastTab', 0, () => {
      let ended: number = 0;
      const tabs: TabManager = new TabManager();
      tabs.setListener({
        onActiveChanged: (): void => {},
        onTabsChanged: (): void => {},
        onPageGone: (): void => {},
        onIncognitoEnded: (): void => {
          ended++;
        }
      });
      const first: BrowserTab = tabs.open('https://a.test/', true, true);
      const popup: BrowserTab = tabs.openPopup('https://b.test/', first.incognito);
      expect(popup.incognito).assertTrue();
      tabs.close(first.id);
      expect(ended).assertEqual(0);
      tabs.close(popup.id);
      expect(ended).assertEqual(1);
      tabs.open('https://c.test/', true);
      tabs.closeAll();
      expect(ended).assertEqual(1);
      tabs.open('https://d.test/', true, true);
      tabs.closeAll();
      expect(ended).assertEqual(2);
    });
  });
}
