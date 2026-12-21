/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { HistoryEntry } from '../common/Types';
import { Format } from '../common/Format';

/** The pages last visited on one day. */
export class HistoryDay {
  label: string;
  entries: HistoryEntry[] = [];

  constructor(label: string) {
    this.label = label;
  }

  /** Changes with the rows, so the list redraws a day that lost one. */
  key(): string {
    return this.label + ':' + this.entries.map((entry: HistoryEntry) => entry.id).join(',');
  }

  /** Split entries that are already in order of time. */
  static group(entries: HistoryEntry[], now: number): HistoryDay[] {
    const out: HistoryDay[] = [];
    for (const entry of entries) {
      const label: string = Format.day(entry.visitTime, now);
      if (out.length === 0 || out[out.length - 1].label !== label) {
        out.push(new HistoryDay(label));
      }
      out[out.length - 1].entries.push(entry);
    }
    return out;
  }
}
