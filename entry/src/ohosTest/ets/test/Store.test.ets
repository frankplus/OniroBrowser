/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Storage on a real device. The suite runs inside the app's own sandbox, so
 * each case puts back what it found.
 */
import { common } from '@kit.AbilityKit';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { beforeAll, describe, expect, it } from '@ohos/hypium';
import { HistoryEntry, SessionRecord } from '../../../main/ets/common/Types';
import { BrowserStore } from '../../../main/ets/model/BrowserStore';

const PAGE: string = 'https://store-test.invalid/page';

export default function storeTest() {
  describe('StoreTest', () => {
    beforeAll(async () => {
      const context: common.Context = 
        abilityDelegatorRegistry.getAbilityDelegator().getAppContext().getApplicationContext();
      await BrowserStore.init(context);
    });

    it('sessionSurvivesARoundTrip', 0, async () => {
      const before: SessionRecord = await BrowserStore.loadSession() ?? { tabs: [], activeIndex: 0 };
      await BrowserStore.saveSession({ tabs: [{ url: PAGE, title: 'Käse "1"' }], activeIndex: 0 });
      const read: SessionRecord = await BrowserStore.loadSession() ?? { tabs: [], activeIndex: 0 };
      await BrowserStore.saveSession(before);
      expect(read.tabs.length).assertEqual(1);
      expect(read.tabs[0].title).assertEqual('Käse "1"');
    });

    it('repeatedVisitsShareOneRow', 0, async () => {
      await BrowserStore.addVisit(PAGE, 'First');
      await BrowserStore.addVisit(PAGE, 'Second');
      const rows: HistoryEntry[] = await BrowserStore.searchHistory('store-test.invalid', 5);
      for (const row of rows) {
        await BrowserStore.deleteHistory(row.id);
      }
      expect(rows.length).assertEqual(1);
      expect(rows[0].title).assertEqual('Second');
      expect(rows[0].visitCount).assertEqual(2);
      expect((await BrowserStore.searchHistory('store-test.invalid', 5)).length).assertEqual(0);
    });

    it('bookmarksAreAddedOnceAndRemoved', 0, async () => {
      await BrowserStore.addBookmark(PAGE, '');
      await BrowserStore.addBookmark(PAGE, 'Again');
      expect(await BrowserStore.isBookmarked(PAGE)).assertTrue();
      await BrowserStore.removeBookmark(PAGE);
      expect(await BrowserStore.isBookmarked(PAGE)).assertFalse();
    });
  });
}
