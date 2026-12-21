/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Saves the open tabs and brings them back on the next launch.
 */
import { BusinessError } from '@kit.BasicServicesKit';
import { BrowserStore } from '../model/BrowserStore';
import { BrowserTab } from '../model/BrowserTab';
import { Settings, SettingsKeys } from '../model/Settings';
import { SessionRecord, SessionTabRecord } from '../common/Types';
import { Logger } from '../common/Logger';
import { TabManager } from './TabManager';

const SAVE_DELAY_MS: number = 1200;

export class SessionController {
  private tabs: TabManager;
  private timer: number = -1;
  /** Until the last session was read, saving would overwrite it. */
  private restored: boolean = false;

  constructor(tabs: TabManager) {
    this.tabs = tabs;
  }

  async restore(): Promise<void> {
    await Settings.whenReady();
    try {
      if (Settings.bool(SettingsKeys.RESTORE, true)) {
        const record: SessionRecord | undefined = await BrowserStore.loadSession();
        if (record !== undefined) {
          const back: BrowserTab[] =
            record.tabs.map((item: SessionTabRecord) => BrowserTab.restored(item.url, item.title));
          this.tabs.adoptRestored(back, record.activeIndex);
          Logger.info('restored ' + back.length + ' tabs');
        }
      }
    } catch (err) {
      Logger.error('session restore failed: ' + (err as BusinessError).message);
    }
    this.restored = true;
    this.scheduleSave();
  }

  scheduleSave(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
    }
    this.timer = setTimeout(() => {
      this.timer = -1;
      this.saveNow();
    }, SAVE_DELAY_MS);
  }

  saveNow(): void {
    if (!this.restored) {
      return;
    }
    BrowserStore.saveSession(SessionController.snapshot(this.tabs)).catch((err: BusinessError) => {
      Logger.error('session save failed: ' + err.message);
    });
  }

  static snapshot(tabs: TabManager): SessionRecord {
    const items: SessionTabRecord[] = [];
    let activeIndex: number = 0;
    for (const tab of tabs.tabs) {
      if (tab.isHome || tab.url.length === 0 || tab.incognito) {
        continue;
      }
      if (tab.id === tabs.active.id) {
        activeIndex = items.length;
      }
      items.push({ url: tab.url, title: tab.label() });
    }
    return { tabs: items, activeIndex: activeIndex };
  }
}
