/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Storage on a real device. The suite runs inside the app's own sandbox, so
 * each case puts back what it found.
 */
import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { beforeAll, describe, expect, it } from '@ohos/hypium';
import { BookmarkEntry, BookmarkFolder, HistoryEntry, SessionRecord } from '../../../main/ets/common/Types';
import { BookmarkFile } from '../../../main/ets/model/BookmarkFile';
import { BookmarkStore } from '../../../main/ets/model/BookmarkStore';
import { BrowserStore } from '../../../main/ets/model/BrowserStore';
import { DownloadRecord, DownloadState } from '../../../main/ets/model/DownloadRecord';
import { DownloadStore } from '../../../main/ets/model/DownloadStore';

const PAGE: string = 'https://store-test.invalid/page';

export default function storeTest() {
  describe('StoreTest', () => {
    let context: common.Context;
    beforeAll(async () => {
      context =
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
      expect(await BookmarkStore.add(PAGE, '')).assertTrue();
      expect(await BookmarkStore.add(PAGE, 'Again')).assertFalse();
      expect(await BookmarkStore.contains(PAGE)).assertTrue();
      await BookmarkStore.remove(PAGE);
      expect(await BookmarkStore.contains(PAGE)).assertFalse();
    });

    it('importJoinsFoldersAndDeletingOneKeepsItsBookmarks', 0, async () => {
      const html: string = '<DL><DT><H3>Store test</H3><DL><DT><A HREF="' + PAGE + '">Page</A></DL></DL>';
      expect(await BookmarkStore.importTree(BookmarkFile.parse(html, 1))).assertEqual(1);
      expect(await BookmarkStore.importTree(BookmarkFile.parse(html, 1))).assertEqual(0);
      const made: BookmarkFolder[] =
        (await BookmarkStore.folders()).filter((item: BookmarkFolder) => item.title === 'Store test');
      expect(made.length).assertEqual(1);
      await BookmarkStore.removeFolder(made[0]);
      const entry: BookmarkEntry | undefined =
        (await BookmarkStore.all()).find((item: BookmarkEntry) => item.url === PAGE);
      await BookmarkStore.remove(PAGE);
      expect(entry?.folderId).assertEqual(0);
    });

    it('historyTakesWildcardsLiterally', 0, async () => {
      await BrowserStore.addVisit(PAGE + '?100%25_x', 'Rate 100% sure');
      const exact: HistoryEntry[] = await BrowserStore.historyMatching('100% sure', 5);
      const wild: HistoryEntry[] = await BrowserStore.historyMatching('R%sure', 5);
      for (const row of exact) {
        await BrowserStore.deleteHistory(row.id);
      }
      expect(exact.length).assertEqual(1);
      expect(wild.length).assertEqual(0);
    });

    it('clearingARangeKeepsOlderVisits', 0, async () => {
      // In the future, so that the history already on the device is out of the range.
      const day: number = 24 * 60 * 60 * 1000;
      const now: number = Date.now();
      for (const back of [1, 3]) {
        await BrowserStore.database()?.executeSql(
          'INSERT INTO history (url, title, visit_time, visit_count) VALUES (?, ?, ?, 1)',
          [PAGE + back, 'Range ' + back, now + back * day]);
      }
      const before: number = (await BrowserStore.recentHistory(10000)).length;
      await BrowserStore.clearHistory(now + 2 * day);
      const after: number = (await BrowserStore.recentHistory(10000)).length;
      const left: HistoryEntry[] = await BrowserStore.historyMatching('Range ', 5);
      for (const row of left.filter((item: HistoryEntry) => item.url.startsWith(PAGE))) {
        await BrowserStore.deleteHistory(row.id);
      }
      expect(before - after).assertEqual(1);
      expect(left.some((item: HistoryEntry) => item.url === PAGE + '1')).assertTrue();
    });

    it('downloadsKeepWhatIsNeededToResume', 0, async () => {
      const record: DownloadRecord = new DownloadRecord(PAGE, 'a.bin', '/nowhere/a.bin', 5, false);
      record.state = DownloadState.PAUSED;
      DownloadStore.save(record, new Uint8Array([1, 2, 3]));
      record.received = 7;
      DownloadStore.save(record, new Uint8Array([4, 5]));
      const read: DownloadRecord | undefined =
        (await DownloadStore.all()).find((item: DownloadRecord) => item.id === record.id);
      const data: Uint8Array | undefined = await DownloadStore.resumeData(record.id);
      await DownloadStore.remove(record.id);
      expect(read?.received).assertEqual(7);
      expect(read?.state).assertEqual(DownloadState.PAUSED);
      expect(data?.join()).assertEqual('4,5');
    });

    it('aDatabaseOf101IsUpgradedInPlace', 0, async () => {
      const name: string = 'upgrade_test.db';
      const old: relationalStore.RdbStore = await relationalStore.getRdbStore(context,
        { name: name, securityLevel: relationalStore.SecurityLevel.S1 });
      await old.executeSql('CREATE TABLE bookmarks (id INTEGER PRIMARY KEY AUTOINCREMENT, url TEXT NOT NULL UNIQUE, ' +
        'title TEXT, created INTEGER NOT NULL)');
      await old.executeSql('INSERT INTO bookmarks (url, title, created) VALUES (?, ?, ?)', [PAGE, 'Kept', 1]);
      await BrowserStore.open(context, name);
      const store: relationalStore.RdbStore = await BrowserStore.open(context, name);
      const rs: relationalStore.ResultSet = await store.querySql('SELECT title, folder_id FROM bookmarks', []);
      rs.goToFirstRow();
      const title: string = rs.getString(0);
      const folder: number = rs.getLong(1);
      rs.close();
      const version: number = store.version;
      await relationalStore.deleteRdbStore(context, name);
      expect(title).assertEqual('Kept');
      expect(folder).assertEqual(0);
      expect(version).assertEqual(1);
    });
  });
}
