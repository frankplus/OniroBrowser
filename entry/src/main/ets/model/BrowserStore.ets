/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Persistence layer: opens the database and brings it up to date, and holds
 * the history. Settings and the restorable session live in preferences.
 * Bookmarks, downloads and site permissions have stores of their own.
 */
import { relationalStore, preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { HistoryEntry, SessionRecord } from '../common/Types';
import { SessionPlan } from './SessionPlan';
import { Logger } from '../common/Logger';

const CREATE_HISTORY: string = 'CREATE TABLE IF NOT EXISTS history (' +
  'id INTEGER PRIMARY KEY AUTOINCREMENT, url TEXT NOT NULL, title TEXT, ' +
  'visit_time INTEGER NOT NULL, visit_count INTEGER NOT NULL DEFAULT 1)';
const CREATE_HISTORY_INDEX: string = 'CREATE UNIQUE INDEX IF NOT EXISTS idx_history_url ON history(url)';
const CREATE_BOOKMARKS: string = 'CREATE TABLE IF NOT EXISTS bookmarks (' +
  'id INTEGER PRIMARY KEY AUTOINCREMENT, url TEXT NOT NULL UNIQUE, title TEXT, created INTEGER NOT NULL)';
/**
 * What to run to get from one version of the database to the next. Version 0
 * is the one 1.0.1 left behind, which never set a version. Only ever append.
 */
const UPGRADES: string[][] = [
  [
    'ALTER TABLE bookmarks ADD COLUMN folder_id INTEGER NOT NULL DEFAULT 0',
    'CREATE TABLE bookmark_folders (id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
      'parent_id INTEGER NOT NULL DEFAULT 0, title TEXT NOT NULL, created INTEGER NOT NULL)',
    'CREATE TABLE downloads (id INTEGER PRIMARY KEY AUTOINCREMENT, url TEXT NOT NULL, name TEXT NOT NULL, ' +
      'path TEXT NOT NULL, total INTEGER NOT NULL, received INTEGER NOT NULL, state INTEGER NOT NULL, ' +
      'place INTEGER NOT NULL, error INTEGER NOT NULL, created INTEGER NOT NULL, resume BLOB)',
    'CREATE TABLE site_permissions (origin TEXT NOT NULL, kind TEXT NOT NULL, decision INTEGER NOT NULL, ' +
      'PRIMARY KEY (origin, kind))',
    'CREATE INDEX idx_history_time ON history(visit_time)'
  ]
];

const PREF_STORE: string = 'browser_prefs';
const KEY_SESSION: string = 'session';

export class BrowserStore {
  private static rdb: relationalStore.RdbStore | undefined = undefined;
  private static prefs: preferences.Preferences | undefined = undefined;

  static async init(context: common.Context): Promise<void> {
    // Settings and the session come first and stand alone: a damaged history
    // database must not take the user's tabs with it.
    if (BrowserStore.prefs === undefined) {
      BrowserStore.prefs = await preferences.getPreferences(context, PREF_STORE);
    }
    if (BrowserStore.rdb !== undefined) {
      return;
    }
    BrowserStore.rdb = await BrowserStore.open(context, 'browser.db');
    Logger.info('store ready');
  }

  /** Open a database with the current tables, whatever version it was left in. */
  static async open(context: common.Context, name: string): Promise<relationalStore.RdbStore> {
    const config: relationalStore.StoreConfig = {
      name: name,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    const store: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
    await store.executeSql(CREATE_HISTORY);
    await store.executeSql(CREATE_HISTORY_INDEX);
    await store.executeSql(CREATE_BOOKMARKS);
    await BrowserStore.upgrade(store);
    return store;
  }

  /** Each step commits with its version number, so a crash half way starts that step again. */
  private static async upgrade(store: relationalStore.RdbStore): Promise<void> {
    for (let version = store.version; version < UPGRADES.length; version++) {
      store.beginTransaction();
      try {
        for (const sql of UPGRADES[version]) {
          await store.executeSql(sql);
        }
        store.version = version + 1;
        store.commit();
        Logger.info('database upgraded to version ' + (version + 1));
      } catch (err) {
        store.rollBack();
        throw err as Error;
      }
    }
  }

  /** The open database, for the other stores. Undefined until init is through. */
  static database(): relationalStore.RdbStore | undefined {
    return BrowserStore.rdb;
  }

  static isReady(): boolean {
    return BrowserStore.rdb !== undefined;
  }

  // ---------------------------------------------------------------- history

  static async addVisit(url: string, title: string): Promise<void> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.rdb;
    if (store === undefined || url.length === 0 || url.startsWith('about:')) {
      return;
    }
    try {
      const now: number = new Date().getTime();
      const existing: relationalStore.ResultSet =
        await store.querySql('SELECT id, visit_count FROM history WHERE url = ?', [url]);
      if (existing.goToFirstRow()) {
        const id: number = existing.getLong(existing.getColumnIndex('id'));
        const count: number = existing.getLong(existing.getColumnIndex('visit_count'));
        existing.close();
        await store.executeSql('UPDATE history SET visit_time = ?, visit_count = ?, title = ? WHERE id = ?',
          [now, count + 1, title, id]);
      } else {
        existing.close();
        const row: relationalStore.ValuesBucket = {
          'url': url,
          'title': title,
          'visit_time': now,
          'visit_count': 1
        };
        await store.insert('history', row);
      }
    } catch (err) {
      Logger.error('addVisit failed: ' + (err as BusinessError).message);
    }
  }

  private static async readHistory(sql: string, args: Array<relationalStore.ValueType>): Promise<HistoryEntry[]> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.rdb;
    const out: HistoryEntry[] = [];
    if (store === undefined) {
      return out;
    }
    try {
      const rs: relationalStore.ResultSet = await store.querySql(sql, args);
      const iId: number = rs.getColumnIndex('id');
      const iUrl: number = rs.getColumnIndex('url');
      const iTitle: number = rs.getColumnIndex('title');
      const iTime: number = rs.getColumnIndex('visit_time');
      const iCount: number = rs.getColumnIndex('visit_count');
      while (rs.goToNextRow()) {
        out.push(new HistoryEntry(rs.getLong(iId), rs.getString(iUrl), rs.getString(iTitle),
          rs.getLong(iTime), rs.getLong(iCount)));
      }
      rs.close();
    } catch (err) {
      Logger.error('history query failed: ' + (err as BusinessError).message);
    }
    return out;
  }

  static async recentHistory(limit: number): Promise<HistoryEntry[]> {
    return BrowserStore.readHistory('SELECT * FROM history ORDER BY visit_time DESC LIMIT ?', [limit]);
  }

  static async searchHistory(query: string, limit: number): Promise<HistoryEntry[]> {
    const like: string = BrowserStore.pattern(query);
    return BrowserStore.readHistory('SELECT * FROM history WHERE url LIKE ? ESCAPE \'!\' OR title LIKE ? ESCAPE \'!\' ' +
      'ORDER BY visit_count DESC, visit_time DESC LIMIT ?', [like, like, limit]);
  }

  /** Matches in the order they were visited, for the history view. */
  static async historyMatching(query: string, limit: number): Promise<HistoryEntry[]> {
    const like: string = BrowserStore.pattern(query);
    return BrowserStore.readHistory('SELECT * FROM history WHERE url LIKE ? ESCAPE \'!\' OR title LIKE ? ESCAPE \'!\' ' +
      'ORDER BY visit_time DESC LIMIT ?', [like, like, limit]);
  }

  /** Text to look for anywhere, with the wildcards of LIKE taken literally. */
  static pattern(query: string): string {
    return '%' + query.replace(new RegExp('[!%_]', 'g'), '!$&') + '%';
  }

  static async topSites(limit: number): Promise<HistoryEntry[]> {
    return BrowserStore.readHistory('SELECT * FROM history ORDER BY visit_count DESC, visit_time DESC LIMIT ?',
      [limit]);
  }

  static async deleteHistory(id: number): Promise<void> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.rdb;
    if (store === undefined) {
      return;
    }
    await store.executeSql('DELETE FROM history WHERE id = ?', [id]);
  }

  /** Forget the pages last visited at or after this time; 0 forgets everything. */
  static async clearHistory(since: number = 0): Promise<void> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.rdb;
    if (store === undefined) {
      return;
    }
    await store.executeSql('DELETE FROM history WHERE visit_time >= ?', [since]);
  }

  // ------------------------------------------------------- settings/session

  static async putString(key: string, value: string): Promise<void> {
    const prefs: preferences.Preferences | undefined = BrowserStore.prefs;
    if (prefs === undefined) {
      return;
    }
    await prefs.put(key, value);
    await prefs.flush();
  }

  static async getString(key: string, fallback: string): Promise<string> {
    const prefs: preferences.Preferences | undefined = BrowserStore.prefs;
    if (prefs === undefined) {
      return fallback;
    }
    const value: preferences.ValueType = await prefs.get(key, fallback);
    return value as string;
  }

  static async putNumber(key: string, value: number): Promise<void> {
    const prefs: preferences.Preferences | undefined = BrowserStore.prefs;
    if (prefs === undefined) {
      return;
    }
    await prefs.put(key, value);
    await prefs.flush();
  }

  static async getNumber(key: string, fallback: number): Promise<number> {
    const prefs: preferences.Preferences | undefined = BrowserStore.prefs;
    if (prefs === undefined) {
      return fallback;
    }
    const value: preferences.ValueType = await prefs.get(key, fallback);
    return value as number;
  }

  static async putBool(key: string, value: boolean): Promise<void> {
    const prefs: preferences.Preferences | undefined = BrowserStore.prefs;
    if (prefs === undefined) {
      return;
    }
    await prefs.put(key, value);
    await prefs.flush();
  }

  static async getBool(key: string, fallback: boolean): Promise<boolean> {
    const prefs: preferences.Preferences | undefined = BrowserStore.prefs;
    if (prefs === undefined) {
      return fallback;
    }
    const value: preferences.ValueType = await prefs.get(key, fallback);
    return value as boolean;
  }

  static async saveSession(record: SessionRecord): Promise<void> {
    await BrowserStore.putString(KEY_SESSION, JSON.stringify(record));
  }

  static async loadSession(): Promise<SessionRecord | undefined> {
    return SessionPlan.parse(await BrowserStore.getString(KEY_SESSION, ''));
  }
}
