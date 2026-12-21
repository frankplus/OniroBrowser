/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */

const MONTHS: string[] = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

export class Format {
  private static pad(value: number): string {
    return value < 10 ? '0' + value : value.toString();
  }

  /** 1536 -> "1.5 KB". */
  static bytes(count: number): string {
    const units: string[] = ['B', 'KB', 'MB', 'GB', 'TB'];
    let value: number = Math.max(0, count);
    let unit: number = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    const digits: number = unit === 0 || value >= 100 ? 0 : 1;
    return value.toFixed(digits) + ' ' + units[unit];
  }

  static clock(millis: number): string {
    const then: Date = new Date(millis);
    return Format.pad(then.getHours()) + ':' + Format.pad(then.getMinutes());
  }

  /** Midnight, local time, `back` days before the day of `now`. */
  static dayStart(now: number, back: number): number {
    const day: Date = new Date(now);
    // Counting in days, not in 24 hours, keeps this right when the clocks change.
    return new Date(day.getFullYear(), day.getMonth(), day.getDate() - back).getTime();
  }

  /** "Today", "Yesterday" or a date, with the year when it is not this one. */
  static day(millis: number, now: number): string {
    if (millis >= Format.dayStart(now, 0)) {
      return 'Today';
    }
    if (millis >= Format.dayStart(now, 1)) {
      return 'Yesterday';
    }
    const then: Date = new Date(millis);
    const label: string = then.getDate() + ' ' + MONTHS[then.getMonth()];
    return then.getFullYear() === new Date(now).getFullYear() ? label : label + ' ' + then.getFullYear();
  }

  /** Compact, human timestamp for history rows. */
  static timestamp(millis: number): string {
    const then: Date = new Date(millis);
    const now: Date = new Date();
    const clock: string = Format.pad(then.getHours()) + ':' + Format.pad(then.getMinutes());
    const sameDay: boolean = then.getFullYear() === now.getFullYear() && then.getMonth() === now.getMonth() &&
      then.getDate() === now.getDate();
    if (sameDay) {
      return clock;
    }
    const yesterday: Date = new Date(now.getTime() - 86400000);
    const wasYesterday: boolean = then.getFullYear() === yesterday.getFullYear() &&
      then.getMonth() === yesterday.getMonth() && then.getDate() === yesterday.getDate();
    if (wasYesterday) {
      return 'Yesterday ' + clock;
    }
    return then.getDate() + ' ' + MONTHS[then.getMonth()] + ' ' + clock;
  }
}
