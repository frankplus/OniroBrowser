/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { DownloadPlace, Downloads } from '../common/Downloads';
import { Format } from '../common/Format';

/** Stored in the database, so the numbers must not change. */
export enum DownloadState {
  RUNNING = 0,
  PAUSED = 1,
  DONE = 2,
  FAILED = 3
}

let nextKey: number = 1;

/** One row of the download list. */
@Observed
export class DownloadRecord {
  /** Tells records apart. Views hold wrapped objects, so === does not. */
  readonly key: number = nextKey++;
  /** Database row; 0 while it is not stored. */
  id: number = 0;
  url: string = '';
  name: string = '';
  path: string = '';
  total: number = 0;
  received: number = 0;
  /** Bytes per second, only while running. */
  speed: number = 0;
  state: DownloadState = DownloadState.RUNNING;
  place: DownloadPlace = DownloadPlace.PRIVATE;
  errorCode: number = 0;
  created: number = 0;
  /** Started from an incognito tab: not stored, unless the file ends up where only the list can reach it. */
  incognito: boolean = false;
  /** The finished file is gone from where it was put. */
  missing: boolean = false;

  constructor(url: string, name: string, path: string, created: number, incognito: boolean) {
    this.url = url;
    this.name = name;
    this.path = path;
    this.created = created;
    this.incognito = incognito;
  }

  isActive(): boolean {
    return this.state === DownloadState.RUNNING || this.state === DownloadState.PAUSED;
  }

  /** The engine can go on from the partial file. After a refusal by the site it would only wait. */
  canContinue(): boolean {
    return !this.incognito && (this.state === DownloadState.PAUSED ||
      this.state === DownloadState.FAILED && DownloadRecord.connectionLost(this.errorCode));
  }

  /** 0 to 100, or -1 when the server did not say how much there is. */
  percent(): number {
    if (this.total <= 0) {
      return -1;
    }
    return Math.min(100, Math.floor(this.received * 100 / this.total));
  }

  status(): string {
    const size: string = this.total > 0 ? Format.bytes(this.received) + ' of ' + Format.bytes(this.total) :
      Format.bytes(this.received);
    switch (this.state) {
      case DownloadState.RUNNING:
        return this.speed > 0 ? size + '  ·  ' + Format.bytes(this.speed) + '/s' : size;
      case DownloadState.PAUSED:
        return 'Paused  ·  ' + size;
      case DownloadState.FAILED:
        return 'Failed  ·  ' + DownloadRecord.reason(this.errorCode);
      default:
        break;
    }
    if (this.missing) {
      return 'File no longer available';
    }
    return Format.bytes(this.received) + '  ·  ' + Downloads.placeLabel(this.place);
  }

  /** 38 is a file that ended early, which is how a connection cut half way shows. */
  private static connectionLost(code: number): boolean {
    return code >= 20 && code < 30 || code === 38;
  }

  /** The numbers are the engine's WebDownloadErrorCode. */
  static reason(code: number): string {
    if (code === 3) {
      return 'not enough space';
    }
    if (code > 0 && code < 20) {
      return 'the file could not be written';
    }
    if (DownloadRecord.connectionLost(code)) {
      return 'the connection was lost';
    }
    if (code === 34 || code === 36) {
      return 'the site refused access';
    }
    if (code >= 30 && code < 40) {
      return 'the site had a problem';
    }
    return 'it was interrupted';
  }
}
