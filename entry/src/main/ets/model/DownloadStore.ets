/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { DownloadPlace } from '../common/Downloads';
import { Logger } from '../common/Logger';
import { BrowserStore } from './BrowserStore';
import { DownloadRecord, DownloadState } from './DownloadRecord';

const LIST_LIMIT: number = 500;

export class DownloadStore {
  static async all(): Promise<DownloadRecord[]> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    const out: DownloadRecord[] = [];
    if (store === undefined) {
      return out;
    }
    try {
      const rs: relationalStore.ResultSet = await store.querySql('SELECT id, url, name, path, total, received, ' +
        'state, place, error, created FROM downloads ORDER BY id DESC LIMIT ?', [LIST_LIMIT]);
      while (rs.goToNextRow()) {
        const record: DownloadRecord =
          new DownloadRecord(rs.getString(1), rs.getString(2), rs.getString(3), rs.getLong(9), false);
        record.id = rs.getLong(0);
        record.total = rs.getLong(4);
        record.received = rs.getLong(5);
        record.state = rs.getLong(6) as DownloadState;
        record.place = rs.getLong(7) as DownloadPlace;
        record.errorCode = rs.getLong(8);
        out.push(record);
      }
      rs.close();
    } catch (err) {
      Logger.error('downloads query failed: ' + (err as BusinessError).message);
    }
    return out;
  }

  /** Write a row, adding it the first time. `resume` replaces what the engine needs to continue. */
  static save(record: DownloadRecord, resume: Uint8Array | undefined): void {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    if (store === undefined) {
      return;
    }
    const row: relationalStore.ValuesBucket = {
      'url': record.url,
      'name': record.name,
      'path': record.path,
      'total': record.total,
      'received': record.received,
      'state': record.state,
      'place': record.place,
      'error': record.errorCode,
      'created': record.created,
      'resume': resume ?? null
    };
    try {
      if (record.id === 0) {
        // Synchronous, so that a second save right after knows the row.
        record.id = store.insertSync('downloads', row);
        return;
      }
      const which: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('downloads');
      which.equalTo('id', record.id);
      store.updateSync(row, which);
    } catch (err) {
      Logger.error('save download failed: ' + (err as BusinessError).message);
    }
  }

  static async resumeData(id: number): Promise<Uint8Array | undefined> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    if (store === undefined || id === 0) {
      return undefined;
    }
    const rs: relationalStore.ResultSet = await store.querySql('SELECT resume FROM downloads WHERE id = ?', [id]);
    try {
      return rs.goToFirstRow() && !rs.isColumnNull(0) ? rs.getBlob(0) : undefined;
    } finally {
      rs.close();
    }
  }

  static async remove(id: number): Promise<void> {
    if (id !== 0) {
      await BrowserStore.database()?.executeSql('DELETE FROM downloads WHERE id = ?', [id]);
    }
  }
}
