/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { BookmarkEntry, BookmarkFolder, ROOT_FOLDER } from '../common/Types';
import { Logger } from '../common/Logger';
import { BookmarkNode } from './BookmarkFile';
import { BrowserStore } from './BrowserStore';

export class BookmarkStore {
  /** Every bookmark, newest first. */
  static async all(): Promise<BookmarkEntry[]> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    const out: BookmarkEntry[] = [];
    if (store === undefined) {
      return out;
    }
    try {
      const rs: relationalStore.ResultSet =
        await store.querySql('SELECT id, url, title, created, folder_id FROM bookmarks ORDER BY created DESC, id DESC', []);
      while (rs.goToNextRow()) {
        out.push(new BookmarkEntry(rs.getLong(0), rs.getString(1), rs.getString(2), rs.getLong(3), rs.getLong(4)));
      }
      rs.close();
    } catch (err) {
      Logger.error('bookmarks query failed: ' + (err as BusinessError).message);
    }
    return out;
  }

  static async folders(): Promise<BookmarkFolder[]> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    const out: BookmarkFolder[] = [];
    if (store === undefined) {
      return out;
    }
    try {
      const rs: relationalStore.ResultSet =
        await store.querySql('SELECT id, parent_id, title FROM bookmark_folders ORDER BY title COLLATE NOCASE', []);
      while (rs.goToNextRow()) {
        out.push(new BookmarkFolder(rs.getLong(0), rs.getLong(1), rs.getString(2)));
      }
      rs.close();
    } catch (err) {
      Logger.error('bookmark folders query failed: ' + (err as BusinessError).message);
    }
    return out;
  }

  static async contains(url: string): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    if (store === undefined || url.length === 0) {
      return false;
    }
    const rs: relationalStore.ResultSet = await store.querySql('SELECT id FROM bookmarks WHERE url = ?', [url]);
    const found: boolean = rs.goToFirstRow();
    rs.close();
    return found;
  }

  /** False when the address is empty or already bookmarked. */
  static async add(url: string, title: string, folderId: number = ROOT_FOLDER,
    created: number = Date.now()): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    if (store === undefined || url.length === 0) {
      return false;
    }
    const row: relationalStore.ValuesBucket = {
      'url': url,
      'title': title.length > 0 ? title : url,
      'created': created,
      'folder_id': folderId
    };
    // -1 stands for a row the UNIQUE address kept out.
    return await store.insert('bookmarks', row, relationalStore.ConflictResolution.ON_CONFLICT_IGNORE) > 0;
  }

  static async remove(url: string): Promise<void> {
    await BrowserStore.database()?.executeSql('DELETE FROM bookmarks WHERE url = ?', [url]);
  }

  /** False when another bookmark already has the new address. */
  static async edit(id: number, title: string, url: string): Promise<boolean> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    if (store === undefined || url.length === 0) {
      return false;
    }
    try {
      await store.executeSql('UPDATE bookmarks SET title = ?, url = ? WHERE id = ?',
        [title.length > 0 ? title : url, url, id]);
      return true;
    } catch (err) {
      Logger.info('edit bookmark: ' + (err as BusinessError).message);
      return false;
    }
  }

  static async move(id: number, folderId: number): Promise<void> {
    await BrowserStore.database()?.executeSql('UPDATE bookmarks SET folder_id = ? WHERE id = ?', [folderId, id]);
  }

  static async addFolder(title: string, parentId: number): Promise<number> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    if (store === undefined) {
      return ROOT_FOLDER;
    }
    const row: relationalStore.ValuesBucket = { 'title': title, 'parent_id': parentId, 'created': Date.now() };
    return await store.insert('bookmark_folders', row);
  }

  static async renameFolder(id: number, title: string): Promise<void> {
    await BrowserStore.database()?.executeSql('UPDATE bookmark_folders SET title = ? WHERE id = ?', [title, id]);
  }

  /** Delete a folder; what is in it moves one level up, so nothing is lost by a slip. */
  static async removeFolder(folder: BookmarkFolder): Promise<void> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    if (store === undefined) {
      return;
    }
    store.beginTransaction();
    try {
      await store.executeSql('UPDATE bookmarks SET folder_id = ? WHERE folder_id = ?', [folder.parentId, folder.id]);
      await store.executeSql('UPDATE bookmark_folders SET parent_id = ? WHERE parent_id = ?',
        [folder.parentId, folder.id]);
      await store.executeSql('DELETE FROM bookmark_folders WHERE id = ?', [folder.id]);
      store.commit();
    } catch (err) {
      store.rollBack();
      throw err as Error;
    }
  }

  /** Add an imported tree, joining folders of the same name. Returns how many bookmarks were new. */
  static async importTree(nodes: BookmarkNode[]): Promise<number> {
    const folders: BookmarkFolder[] = await BookmarkStore.folders();
    return BookmarkStore.importInto(nodes, ROOT_FOLDER, folders);
  }

  private static async importInto(nodes: BookmarkNode[], parentId: number, folders: BookmarkFolder[]): Promise<number> {
    let added: number = 0;
    for (const node of nodes) {
      if (node.url.length > 0) {
        added += await BookmarkStore.add(node.url, node.title, parentId, node.created) ? 1 : 0;
        continue;
      }
      let id: number = folders.find((item: BookmarkFolder) =>
        item.parentId === parentId && item.title === node.title)?.id ?? 0;
      if (id === 0) {
        id = await BookmarkStore.addFolder(node.title, parentId);
        folders.push(new BookmarkFolder(id, parentId, node.title));
      }
      added += await BookmarkStore.importInto(node.children, id, folders);
    }
    return added;
  }
}
