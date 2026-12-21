/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Page dialogs waiting for the user. The engine blocks a page until its dialog
 * is answered, so every request that enters must leave by exactly one of
 * confirm or cancel.
 */
import { DialogRequest } from '../model/DialogRequest';
import { Logger } from '../common/Logger';

class QueuedDialog {
  tabId: number;
  request: DialogRequest;

  constructor(tabId: number, request: DialogRequest) {
    this.tabId = tabId;
    this.request = request;
  }
}

@Observed
export class DialogQueue {
  /** The dialog on screen: none or one, as a list so the view is rebuilt for each request. */
  @Track shown: DialogRequest[] = [];
  private waiting: QueuedDialog[] = [];
  private activeTabId: number = 0;

  /** Dialogs of background tabs wait here until their tab is in front. */
  enqueue(tabId: number, request: DialogRequest): void {
    this.waiting.push(new QueuedDialog(tabId, request));
    this.refresh();
  }

  setActiveTab(tabId: number): void {
    this.activeTabId = tabId;
    this.refresh();
  }

  isOpen(): boolean {
    return this.shown.length > 0;
  }

  confirm(request: DialogRequest, text: string, second: string = ''): void {
    if (this.take(request)) {
      DialogQueue.answer((): void => request.confirm(text, second));
    }
    this.refresh();
  }

  cancel(request: DialogRequest): void {
    if (this.take(request)) {
      DialogQueue.answer((): void => request.cancel());
    }
    this.refresh();
  }

  /** Back gesture: dismiss what is on screen. */
  cancelShown(): void {
    if (this.shown.length > 0) {
      const request: DialogRequest = this.shown[0];
      if (this.take(request)) {
        DialogQueue.dismiss(request);
      }
      this.refresh();
    }
  }

  /** The tab is closing or going to sleep; its page must not stay blocked. */
  cancelForTab(tabId: number): void {
    const gone: QueuedDialog[] = this.waiting.filter((item: QueuedDialog) => item.tabId === tabId);
    this.waiting = this.waiting.filter((item: QueuedDialog) => item.tabId !== tabId);
    for (const item of gone) {
      DialogQueue.dismiss(item.request);
    }
    this.refresh();
  }

  private static dismiss(request: DialogRequest): void {
    const action: () => void = request.dismiss ?? request.cancel;
    DialogQueue.answer((): void => action());
  }

  private take(request: DialogRequest): boolean {
    const before: number = this.waiting.length;
    this.waiting = this.waiting.filter((item: QueuedDialog) => item.request.id !== request.id);
    return this.waiting.length < before;
  }

  private refresh(): void {
    const next: QueuedDialog | undefined =
      this.waiting.find((item: QueuedDialog) => item.tabId === this.activeTabId);
    if (next === undefined) {
      if (this.shown.length > 0) {
        this.shown = [];
      }
    } else if (this.shown.length === 0 || this.shown[0].id !== next.request.id) {
      this.shown = [next.request];
    }
  }

  /** A handler of a page that is already gone may throw; the queue must move on. */
  private static answer(action: () => void): void {
    try {
      action();
    } catch (err) {
      Logger.warn('dialog answer failed: ' + (err as Error).message);
    }
  }
}
