/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * The list of downloads. Follows the engine's download callbacks, lets the user
 * pause, resume and cancel, and keeps the list across restarts together with
 * what the engine needs to continue an unfinished file.
 */
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { DownloadPlace, Downloads } from '../common/Downloads';
import { DownloadNotifier } from '../common/DownloadNotifier';
import { UrlUtils } from '../common/UrlUtils';
import { Logger } from '../common/Logger';
import { DownloadStore } from '../model/DownloadStore';
import { DownloadRecord, DownloadState } from '../model/DownloadRecord';
import { Settings } from '../model/Settings';

/** How often a running download is written to the database. */
const SAVE_INTERVAL_MS: number = 3000;
const ERROR_USER_CANCELED: number = 40;

export interface DownloadListener {
  onStarted: (record: DownloadRecord) => void;
  onFinished: (record: DownloadRecord) => void;
  onFailed: (record: DownloadRecord) => void;
  /** Fetch this address again from the start, in the same kind of tab. */
  onRestart: (url: string, incognito: boolean) => void;
}

/** What the engine holds for a download of this run. */
class LiveDownload {
  record: DownloadRecord;
  item: webview.WebDownloadItem;
  savedAt: number = 0;

  constructor(record: DownloadRecord, item: webview.WebDownloadItem) {
    this.record = record;
    this.item = item;
  }
}

@Observed
export class DownloadController {
  private static instance: DownloadController | undefined = undefined;
  @Track items: DownloadRecord[] = [];
  /** Counted here because a list does not notice changes inside its rows. */
  @Track running: number = 0;
  /**
   * The records as they were created, by key. A view may hand back an object
   * whose changes no other view hears about, so every change goes through here.
   */
  private records: Map<number, DownloadRecord> = new Map();
  private live: Map<string, LiveDownload> = new Map();
  /** Downloads of an earlier run that were told to continue, by file path. */
  private continued: Map<string, DownloadRecord> = new Map();
  /** What the user asked of a continued download before the engine reported it, by file path. */
  private pauseEarly: Set<string> = new Set();
  private cancelEarly: Set<string> = new Set();
  private loaded: boolean = false;
  private listener: DownloadListener | undefined = undefined;
  private delegate: webview.WebDownloadDelegate | undefined = undefined;
  private incognitoDelegate: webview.WebDownloadDelegate | undefined = undefined;

  static shared(): DownloadController {
    if (DownloadController.instance === undefined) {
      DownloadController.instance = new DownloadController();
    }
    return DownloadController.instance;
  }

  setListener(listener: DownloadListener): void {
    this.listener = listener;
  }

  /**
   * Made on demand, never in the constructor: `this` is the bare object there, and
   * an open list would not hear of what the engine's callbacks change through it.
   */
  delegateFor(incognito: boolean): webview.WebDownloadDelegate {
    if (this.delegate === undefined || this.incognitoDelegate === undefined) {
      this.delegate = this.createDelegate(false);
      this.incognitoDelegate = this.createDelegate(true);
    }
    return incognito ? this.incognitoDelegate : this.delegate;
  }

  /** True for the address of a file on its way, which is not a page. */
  isFetching(url: string): boolean {
    return this.items.some((item: DownloadRecord) => item.state === DownloadState.RUNNING && item.url === url);
  }

  /** Read the stored list. What was running when the app ended can be resumed. */
  async load(): Promise<void> {
    // The system may create the ability again in a process that still has the list.
    if (this.loaded) {
      return;
    }
    this.loaded = true;
    await Settings.whenReady();
    try {
      // Downloads continued from an earlier run have no tab to report to.
      webview.WebDownloadManager.setDownloadDelegate(this.delegateFor(false));
    } catch (err) {
      Logger.warn('download manager: ' + (err as BusinessError).message);
    }
    const stored: DownloadRecord[] = await DownloadStore.all();
    for (const record of stored) {
      if (record.state === DownloadState.RUNNING) {
        record.state = DownloadState.PAUSED;
      }
    }
    const unfinished: string[] = stored.filter((item: DownloadRecord) => item.state !== DownloadState.DONE)
      .map((item: DownloadRecord) => item.path);
    const moved: Map<string, string> = await Downloads.sweepPending(unfinished);
    for (const record of stored) {
      const target: string | undefined = moved.get(record.path);
      if (target !== undefined) {
        record.path = target;
        record.place = DownloadPlace.PUBLIC;
        DownloadStore.save(record, undefined);
      }
      this.checkFile(record);
    }
    for (const record of stored) {
      this.records.set(record.key, record);
    }
    this.items = this.items.concat(stored);
  }

  private createDelegate(incognito: boolean): webview.WebDownloadDelegate {
    const delegate: webview.WebDownloadDelegate = new webview.WebDownloadDelegate();
    delegate.onBeforeDownload((item: webview.WebDownloadItem) => {
      this.begin(item, incognito);
    });
    delegate.onDownloadUpdated((item: webview.WebDownloadItem) => {
      this.update(item);
    });
    delegate.onDownloadFinish((item: webview.WebDownloadItem) => {
      this.finish(item);
    });
    delegate.onDownloadFailed((item: webview.WebDownloadItem) => {
      this.fail(item);
    });
    return delegate;
  }

  // ----------------------------------------------------------- engine events

  private begin(item: webview.WebDownloadItem, incognito: boolean): void {
    const suggested: string = item.getSuggestedFileName();
    const url: string = item.getUrl();
    const name: string = Downloads.safeName(
      suggested.length > 0 ? suggested : UrlUtils.fileNameOf(url, 'download.bin'), 'download.bin');
    const dir: string = Downloads.targetDir(Downloads.kindOf(name));
    const record: DownloadRecord = new DownloadRecord(url, name, '', Date.now(), incognito);
    if (dir.length === 0) {
      item.cancel();
      record.state = DownloadState.FAILED;
      record.errorCode = 1;
      this.listener?.onFailed(record);
      return;
    }
    record.path = Downloads.uniquePath(dir, name, this.takenPaths());
    record.name = Downloads.nameOf(record.path);
    record.total = Math.max(0, item.getTotalBytes());
    this.live.set(item.getGuid(), new LiveDownload(record, item));
    this.records.set(record.key, record);
    this.items = [record].concat(this.items);
    item.start(record.path);
    this.save(record, undefined);
    this.countRunning();
    this.listener?.onStarted(record);
  }

  /** The row of an engine item, also for one continued from an earlier run. */
  private track(item: webview.WebDownloadItem): LiveDownload | undefined {
    const guid: string = item.getGuid();
    let live: LiveDownload | undefined = this.live.get(guid);
    if (live === undefined) {
      const path: string = item.getFullPath();
      const record: DownloadRecord | undefined = this.continued.get(path);
      if (record === undefined) {
        if (this.cancelEarly.delete(path)) {
          this.cancelItem(item);
          Downloads.discard(path);
        }
        return undefined;
      }
      live = new LiveDownload(record, item);
      this.live.set(guid, live);
      if (this.pauseEarly.delete(path)) {
        this.pause(record);
      }
    }
    live.item = item;
    return live;
  }

  private cancelItem(item: webview.WebDownloadItem): void {
    try {
      item.cancel();
    } catch (err) {
      Logger.warn('cancel download: ' + (err as BusinessError).message);
    }
  }

  /** Files that belong to a row, there or not: a second download must not share one. */
  private takenPaths(): string[] {
    return this.items.map((item: DownloadRecord) => item.path).concat(Array.from(this.cancelEarly));
  }

  private update(item: webview.WebDownloadItem): void {
    const live: LiveDownload | undefined = this.track(item);
    if (live === undefined) {
      return;
    }
    const record: DownloadRecord = live.record;
    record.received = item.getReceivedBytes();
    record.total = Math.max(0, item.getTotalBytes());
    const paused: boolean = item.getState() === webview.WebDownloadState.PAUSED;
    record.speed = paused ? 0 : item.getCurrentSpeed();
    const next: DownloadState = paused ? DownloadState.PAUSED : DownloadState.RUNNING;
    const changed: boolean = next !== record.state;
    record.state = next;
    if (changed) {
      this.countRunning();
    } else {
      DownloadNotifier.progress(this.items);
    }
    const now: number = Date.now();
    if (changed || now - live.savedAt > SAVE_INTERVAL_MS) {
      live.savedAt = now;
      this.save(record, item);
    }
  }

  private finish(item: webview.WebDownloadItem): void {
    const live: LiveDownload | undefined = this.track(item);
    if (live === undefined) {
      return;
    }
    const record: DownloadRecord = live.record;
    this.forget(item, record);
    const path: string = item.getFullPath();
    if (path.length > 0) {
      record.path = path;
    }
    record.received = item.getReceivedBytes();
    record.total = record.received;
    record.speed = 0;
    record.place = Downloads.placeOf(record.path);
    record.state = DownloadState.DONE;
    if (record.incognito && Downloads.onlyInBrowser(record.place)) {
      // The list is the only way to this file, so it has to outlive the incognito tabs.
      record.incognito = false;
      record.url = '';
    }
    this.save(record, undefined);
    this.countRunning();
    DownloadNotifier.finished(record);
    this.listener?.onFinished(record);
  }

  private fail(item: webview.WebDownloadItem): void {
    const live: LiveDownload | undefined = this.track(item);
    if (live === undefined) {
      return;
    }
    const record: DownloadRecord = live.record;
    record.errorCode = item.getLastErrorCode();
    if (record.errorCode === ERROR_USER_CANCELED) {
      this.forget(item, record);
      return;
    }
    Logger.info('download failed: ' + record.errorCode);
    record.speed = 0;
    record.state = DownloadState.FAILED;
    this.save(record, item);
    // The engine's item can only be paused and resumed; a failed one is continued from what was saved.
    this.forget(item, record);
    this.countRunning();
    DownloadNotifier.failed(record);
    this.listener?.onFailed(record);
  }

  private forget(item: webview.WebDownloadItem, record: DownloadRecord): void {
    this.live.delete(item.getGuid());
    this.continued.delete(record.path);
    this.pauseEarly.delete(record.path);
  }

  // ------------------------------------------------------------ user actions

  pause(shown: DownloadRecord): void {
    const record: DownloadRecord = this.own(shown);
    const live: LiveDownload | undefined = this.liveOf(record);
    if (live === undefined) {
      if (this.continued.has(record.path)) {
        this.pauseEarly.add(record.path);
        record.state = DownloadState.PAUSED;
        this.countRunning();
      }
      return;
    }
    try {
      live.item.pause();
      record.state = DownloadState.PAUSED;
      record.speed = 0;
      this.save(record, live.item);
      this.countRunning();
    } catch (err) {
      Logger.warn('pause download: ' + (err as BusinessError).message);
    }
  }

  /** Continue a paused, failed or interrupted download, or start over when the engine cannot. */
  async resume(shown: DownloadRecord): Promise<void> {
    const record: DownloadRecord = this.own(shown);
    const live: LiveDownload | undefined = this.liveOf(record);
    try {
      if (live !== undefined) {
        live.item.resume();
        this.markRunning(record);
        return;
      }
      if (this.pauseEarly.delete(record.path)) {
        this.markRunning(record);
        return;
      }
      const data: Uint8Array | undefined = record.canContinue() ? await DownloadStore.resumeData(record.id) : undefined;
      if (data !== undefined && data.length > 0) {
        this.continued.set(record.path, record);
        webview.WebDownloadManager.resumeDownload(webview.WebDownloadItem.deserialize(data));
        this.markRunning(record);
        return;
      }
    } catch (err) {
      Logger.warn('resume download: ' + (err as BusinessError).message);
      this.continued.delete(record.path);
    }
    this.restart(record);
  }

  private restart(record: DownloadRecord): void {
    const url: string = record.url;
    const incognito: boolean = record.incognito;
    this.remove(record);
    this.listener?.onRestart(url, incognito);
  }

  private markRunning(record: DownloadRecord): void {
    record.state = DownloadState.RUNNING;
    this.countRunning();
  }

  /** Take a download off the list, stopping it first. The file of a finished one stays. */
  remove(shown: DownloadRecord): void {
    const record: DownloadRecord = this.own(shown);
    const live: LiveDownload | undefined = this.liveOf(record);
    if (live !== undefined) {
      this.forget(live.item, record);
      this.cancelItem(live.item);
    } else if (this.continued.delete(record.path)) {
      this.pauseEarly.delete(record.path);
      this.cancelEarly.add(record.path);
    }
    if (record.state !== DownloadState.DONE) {
      Downloads.discard(record.path);
    }
    this.records.delete(record.key);
    this.items = this.items.filter((item: DownloadRecord) => item.key !== record.key);
    DownloadStore.remove(record.id);
    this.countRunning();
  }

  /** Delete the file as well as the entry. */
  deleteFile(shown: DownloadRecord): void {
    const record: DownloadRecord = this.own(shown);
    if (record.state === DownloadState.DONE) {
      Downloads.discard(record.path);
    }
    this.remove(record);
  }

  /** The user saved a staged picture or video to the gallery. */
  markInGallery(shown: DownloadRecord): void {
    const record: DownloadRecord = this.own(shown);
    record.place = DownloadPlace.GALLERY;
    this.save(record, undefined);
  }

  /** Forget what incognito tabs downloaded. Files stay, and so do entries that are not finished. */
  dropIncognito(): void {
    for (const record of this.items.filter((item: DownloadRecord) => item.incognito)) {
      if (record.state === DownloadState.DONE) {
        this.remove(record);
      }
    }
  }

  // ---------------------------------------------------------------- helpers

  private own(shown: DownloadRecord): DownloadRecord {
    return this.records.get(shown.key) ?? shown;
  }

  private liveOf(record: DownloadRecord): LiveDownload | undefined {
    for (const live of Array.from(this.live.values())) {
      if (live.record.key === record.key) {
        return live;
      }
    }
    return undefined;
  }

  private checkFile(record: DownloadRecord): void {
    record.missing = record.state === DownloadState.DONE && record.place !== DownloadPlace.GALLERY &&
      !Downloads.exists(record.path);
  }

  private countRunning(): void {
    this.running = this.items.filter((item: DownloadRecord) => item.state === DownloadState.RUNNING).length;
    DownloadNotifier.runningChanged(this.items);
  }

  private save(record: DownloadRecord, item: webview.WebDownloadItem | undefined): void {
    if (record.incognito) {
      return;
    }
    let data: Uint8Array | undefined = undefined;
    if (item !== undefined) {
      try {
        data = item.serialize();
      } catch (err) {
        Logger.warn('serialize download: ' + (err as BusinessError).message);
      }
    }
    DownloadStore.save(record, data);
  }
}
