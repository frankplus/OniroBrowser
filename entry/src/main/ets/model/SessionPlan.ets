/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Reads a saved session defensively: it may come from an older version or be
 * damaged, and a bad entry must cost one tab, not the whole session.
 */
import { SessionRecord, SessionTabRecord } from '../common/Types';
import { UrlUtils } from '../common/UrlUtils';

export class SessionPlan {
  /** The usable part of a stored session, or undefined when nothing is left to restore. */
  static parse(raw: string): SessionRecord | undefined {
    if (raw.length === 0) {
      return undefined;
    }
    let stored: SessionRecord;
    try {
      stored = JSON.parse(raw) as SessionRecord;
    } catch (err) {
      return undefined;
    }
    if (stored === null || stored === undefined || !Array.isArray(stored.tabs)) {
      return undefined;
    }
    const kept: SessionTabRecord[] = [];
    let activeIndex: number = 0;
    for (let i = 0; i < stored.tabs.length; i++) {
      const item: SessionTabRecord = stored.tabs[i];
      if (item === null || typeof item.url !== 'string' || UrlUtils.isHome(item.url)) {
        continue;
      }
      if (i === stored.activeIndex) {
        activeIndex = kept.length;
      }
      kept.push({ url: item.url, title: typeof item.title === 'string' ? item.title : '' });
    }
    if (kept.length === 0) {
      return undefined;
    }
    return { tabs: kept, activeIndex: activeIndex };
  }
}
