/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Owns the list of tabs, which one is in front, and the policy that decides
 * which of them keep a live renderer.
 */
import { BrowserTab } from '../model/BrowserTab';
import { Settings, SettingsKeys } from '../model/Settings';
import { Logger } from '../common/Logger';

/** What the rest of the shell needs to hear about. */
export interface TabListener {
  /** Another tab is in front, or the front tab was replaced. */
  onActiveChanged: () => void;
  /** The set of tabs changed in a way worth saving. */
  onTabsChanged: () => void;
  /** The page of this tab is about to lose its renderer. */
  onPageGone: (tabId: number) => void;
  /** The last incognito tab was closed. */
  onIncognitoEnded: () => void;
}

@Observed
export class TabManager {
  // Replaced, never mutated in place: ArkUI observes the assignment only.
  @Track tabs: BrowserTab[] = [];
  @Track active: BrowserTab;
  private listener: TabListener = {
    onActiveChanged: (): void => {},
    onTabsChanged: (): void => {},
    onPageGone: (): void => {},
    onIncognitoEnded: (): void => {}
  };

  constructor() {
    const first: BrowserTab = new BrowserTab('');
    this.tabs = [first];
    this.active = first;
  }

  setListener(listener: TabListener): void {
    this.listener = listener;
  }

  open(url: string, foreground: boolean, incognito: boolean = false): BrowserTab {
    const tab: BrowserTab = new BrowserTab(url, incognito);
    this.tabs = this.tabs.concat([tab]);
    if (foreground) {
      this.select(tab.id);
    } else {
      this.enforceBudget();
      this.listener.onTabsChanged();
    }
    return tab;
  }

  /** A tab for a window the engine is opening; the engine loads its page itself. */
  openPopup(targetUrl: string, incognito: boolean): BrowserTab {
    const popup: BrowserTab = BrowserTab.popup(targetUrl, incognito);
    this.tabs = this.tabs.concat([popup]);
    this.select(popup.id);
    return popup;
  }

  select(id: number): void {
    const tab: BrowserTab | undefined = this.tabs.find((item: BrowserTab) => item.id === id);
    if (tab === undefined) {
      return;
    }
    tab.revive();
    tab.lastUsed = new Date().getTime();
    this.active = tab;
    this.enforceBudget();
    this.listener.onActiveChanged();
    this.listener.onTabsChanged();
  }

  close(id: number): void {
    const index: number = this.tabs.findIndex((item: BrowserTab) => item.id === id);
    if (index < 0) {
      return;
    }
    // Tearing down a Web component while its renderer is live blocks the UI
    // thread inside the engine, so the renderer goes first.
    this.listener.onPageGone(id);
    const incognito: boolean = this.tabs[index].incognito;
    this.tabs[index].prepareForClose();
    const rest: BrowserTab[] = this.tabs.filter((item: BrowserTab) => item.id !== id);
    if (rest.length === 0) {
      this.reset();
      this.checkIncognito(incognito);
      return;
    }
    this.tabs = rest;
    if (this.active.id === id) {
      this.select(rest[Math.min(index, rest.length - 1)].id);
    } else {
      this.listener.onTabsChanged();
    }
    this.checkIncognito(incognito);
  }

  private checkIncognito(before: boolean): void {
    if (before && !this.tabs.some((item: BrowserTab) => item.incognito)) {
      this.listener.onIncognitoEnded();
    }
  }

  closeAll(): void {
    const incognito: boolean = this.tabs.some((item: BrowserTab) => item.incognito);
    for (const tab of this.tabs) {
      this.listener.onPageGone(tab.id);
      tab.prepareForClose();
    }
    this.reset();
    this.checkIncognito(incognito);
  }

  /**
   * Put the tabs of the last run in front of whatever was opened since the
   * launch. A tab that a link opened meanwhile stays in front; the empty tab
   * the shell starts with gives way.
   */
  adoptRestored(restored: BrowserTab[], activeIndex: number): void {
    if (restored.length === 0) {
      return;
    }
    const opened: BrowserTab[] = this.tabs.filter((item: BrowserTab) => !item.isHome);
    const keepFront: boolean = !this.active.isHome;
    this.tabs = restored.concat(opened);
    if (keepFront) {
      this.listener.onTabsChanged();
    } else {
      this.select(restored[activeIndex >= 0 && activeIndex < restored.length ? activeIndex : 0].id);
    }
  }

  /** Keep at most `maxLiveTabs` renderers alive, oldest first to sleep. */
  enforceBudget(): void {
    const budget: number = Settings.number(SettingsKeys.MAX_LIVE_TABS, 6);
    const live: BrowserTab[] = this.liveBackgroundTabs();
    live.sort((a: BrowserTab, b: BrowserTab) => a.lastUsed - b.lastUsed);
    const excess: number = live.length + 1 - budget;
    for (let i = 0; i < excess; i++) {
      this.sleep(live[i]);
    }
  }

  /** The system is short on memory: only the front tab keeps its renderer. */
  sleepBackground(): void {
    const live: BrowserTab[] = this.liveBackgroundTabs();
    for (const tab of live) {
      this.sleep(tab);
    }
    if (live.length > 0) {
      Logger.info('memory pressure: put ' + live.length + ' tabs to sleep');
    }
  }

  private sleep(tab: BrowserTab): void {
    this.listener.onPageGone(tab.id);
    tab.discard();
  }

  private liveBackgroundTabs(): BrowserTab[] {
    return this.tabs.filter((tab: BrowserTab) =>
      tab.alive && !tab.sleeping && !tab.isHome && tab.id !== this.active.id);
  }

  private reset(): void {
    const fresh: BrowserTab = new BrowserTab('');
    this.tabs = [fresh];
    this.active = fresh;
    this.listener.onActiveChanged();
    this.listener.onTabsChanged();
  }
}
