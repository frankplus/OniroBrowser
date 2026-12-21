/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { BrowserStore } from './BrowserStore';
import { SiteDecision, SiteKind, SitePermissions, SiteRule } from './SitePermissions';

/** Keeps the answers of SitePermissions in the database. */
export class PermissionStore {
  static async load(): Promise<void> {
    const store: relationalStore.RdbStore | undefined = BrowserStore.database();
    if (store === undefined) {
      return;
    }
    const rules: SiteRule[] = [];
    const rs: relationalStore.ResultSet = await store.querySql('SELECT origin, kind, decision FROM site_permissions', []);
    while (rs.goToNextRow()) {
      rules.push(new SiteRule(rs.getString(0), rs.getString(1) as SiteKind, rs.getLong(2) as SiteDecision));
    }
    rs.close();
    SitePermissions.load(rules, (rule: SiteRule): void => {
      PermissionStore.save(store, rule);
    });
  }

  private static save(store: relationalStore.RdbStore, rule: SiteRule): void {
    const done: Promise<void> = rule.decision === SiteDecision.ASK ?
      store.executeSql('DELETE FROM site_permissions WHERE origin = ? AND kind = ?', [rule.origin, rule.kind]) :
      store.executeSql('INSERT OR REPLACE INTO site_permissions (origin, kind, decision) VALUES (?, ?, ?)',
        [rule.origin, rule.kind, rule.decision]);
    done.catch((err: BusinessError) => {
      Logger.error('save site permission failed: ' + err.message);
    });
  }
}
