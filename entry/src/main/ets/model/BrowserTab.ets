/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { webview } from '@kit.ArkWeb';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { UrlUtils } from '../common/UrlUtils';
import { PageSecurity } from './PageSecurity';
import { Logger } from '../common/Logger';

let nextTabId: number = 1;

/**
 * One browser tab. Holds its own WebviewController; the Web component that the
 * controller drives is created by WebTabView while `alive` is true. A discarded
 * tab (`alive === false`) keeps only its URL, title and serialized engine state,
 * and is rebuilt on demand.
 */
@Observed
export class BrowserTab {
  id: number = 0;
  controller: webview.WebviewController = new webview.WebviewController();
  /** URL the Web component is created with; also the restore target. */
  initialUrl: string = 'about:blank';
  url: string = '';
  title: string = 'New tab';
  progress: number = 0;
  loading: boolean = false;
  canBack: boolean = false;
  canForward: boolean = false;
  attached: boolean = false;
  alive: boolean = true;
  /** Renderer released to save memory; the component itself stays put. */
  sleeping: boolean = false;
  isHome: boolean = true;
  /** Leaves no trace: no history, no saved session, storage of its own. Fixed for the life of the tab. */
  incognito: boolean = false;
  /** Ends full screen; set while the page has the whole screen. */
  leaveFullscreen: (() => void) | undefined = undefined;
  /** The engine's verdict on the certificate, and the origin it is about. */
  verdict: PageSecurity = PageSecurity.NONE;
  verdictOrigin: string = '';
  errorText: string = '';
  pendingUrl: string = '';
  favicon: image.PixelMap | undefined = undefined;
  thumbnail: image.PixelMap | undefined = undefined;
  lastUsed: number = 0;
  matchCount: number = 0;
  matchIndex: number = 0;

  constructor(url: string, incognito: boolean = false) {
    this.id = nextTabId++;
    this.incognito = incognito;
    this.lastUsed = new Date().getTime();
    if (!UrlUtils.isHome(url)) {
      this.initialUrl = url;
      this.url = url;
      this.title = UrlUtils.shortHost(url);
      this.isHome = false;
    } else {
      // A brand-new tab shows the native start page; no renderer is spawned
      // until the user actually navigates.
      this.alive = false;
    }
  }

  /** A tab rebuilt from a saved session: known URL, no renderer until used. */
  static restored(url: string, title: string): BrowserTab {
    const tab: BrowserTab = new BrowserTab('');
    tab.url = url;
    tab.initialUrl = url;
    tab.title = title.length > 0 ? title : UrlUtils.shortHost(url);
    tab.isHome = false;
    tab.alive = false;
    return tab;
  }

  /** A window opened by a page: shown under its target address while the engine loads it. */
  static popup(targetUrl: string, incognito: boolean): BrowserTab {
    const tab: BrowserTab = new BrowserTab('', incognito);
    tab.isHome = false;
    tab.alive = true;
    tab.url = targetUrl;
    tab.title = UrlUtils.shortHost(targetUrl);
    return tab;
  }

  /**
   * What the address bar shows. An https address alone earns no lock: the page
   * may still be loading, or waiting for the user to judge a bad certificate.
   */
  shownSecurity(): PageSecurity {
    if (this.errorText.length > 0) {
      return PageSecurity.NONE;
    }
    const origin: string = UrlUtils.origin(this.url);
    if (origin.startsWith('http://')) {
      return PageSecurity.INSECURE;
    }
    return origin.length > 0 && origin === this.verdictOrigin ? this.verdict : PageSecurity.NONE;
  }

  /** Human label for the tab strip and the switcher. */
  label(): string {
    if (this.title.length > 0 && this.title !== 'about:blank' && !this.isHome) {
      return this.title;
    }
    const host: string = UrlUtils.shortHost(this.url);
    return host.length > 0 ? host : (this.incognito ? 'Incognito tab' : 'New tab');
  }

  /** Make the engine ask again about certificates the user let pass, on this page and all others. */
  forgetCertificateExceptions(): void {
    if (!this.attached) {
      return;
    }
    try {
      this.controller.clearSslCache();
    } catch (err) {
      Logger.warn('clear certificate exceptions: ' + (err as BusinessError).message);
    }
    this.reload();
  }

  /** What the user marked in the page, or ''. Text inside an embedded frame is out of reach. */
  async selectedText(): Promise<string> {
    try {
      const raw: string = await this.controller.runJavaScript('window.getSelection().toString()');
      return (JSON.parse(raw) as string).trim();
    } catch (err) {
      Logger.warn('selected text: ' + (err as Error).message);
      return '';
    }
  }

  /** Fetch an address as a file. The download list takes it from there. */
  download(url: string): boolean {
    if (!this.attached) {
      return false;
    }
    try {
      this.controller.startDownload(url);
      return true;
    } catch (err) {
      Logger.warn('download: ' + (err as BusinessError).message);
      return false;
    }
  }

  /** Load a URL, deferring it when the controller is not attached yet. */
  navigate(url: string): void {
    if (url.length === 0) {
      return;
    }
    this.errorText = '';
    this.isHome = UrlUtils.isHome(url);
    this.url = url;
    if (this.isHome) {
      return;
    }
    if (!this.alive) {
      // Never loaded yet (new or session-restored tab): build the component
      // straight onto this URL.
      this.initialUrl = url;
      this.alive = true;
      return;
    }
    if (!this.attached) {
      this.pendingUrl = url;
      return;
    }
    try {
      this.controller.loadUrl(url);
    } catch (err) {
      Logger.warn('loadUrl deferred: ' + (err as BusinessError).message);
      this.pendingUrl = url;
    }
  }

  reload(): void {
    if (!this.attached || this.isHome) {
      return;
    }
    try {
      this.controller.refresh();
    } catch (err) {
      Logger.warn('refresh failed: ' + (err as BusinessError).message);
    }
  }

  stop(): void {
    if (!this.attached) {
      return;
    }
    try {
      this.controller.stop();
      this.loading = false;
    } catch (err) {
      Logger.warn('stop failed: ' + (err as BusinessError).message);
    }
  }

  back(): boolean {
    if (!this.attached || this.isHome) {
      return false;
    }
    try {
      if (this.controller.accessBackward()) {
        this.controller.backward();
        return true;
      }
    } catch (err) {
      Logger.warn('backward failed: ' + (err as BusinessError).message);
    }
    return false;
  }

  forward(): void {
    if (!this.attached) {
      return;
    }
    try {
      if (this.controller.accessForward()) {
        this.controller.forward();
      }
    } catch (err) {
      Logger.warn('forward failed: ' + (err as BusinessError).message);
    }
  }

  /** The engine remembers an ignored certificate error, even across restarts, so only its verdict counts. */
  private judge(url: string, level: webview.SecurityLevel): void {
    this.verdictOrigin = UrlUtils.origin(url);
    if (level === webview.SecurityLevel.SECURE) {
      this.verdict = PageSecurity.SECURE;
    } else {
      this.verdict = level === webview.SecurityLevel.DANGEROUS ? PageSecurity.CERT_EXCEPTION : PageSecurity.NONE;
    }
  }

  /** Take over what the engine knows after a navigation: the way back and forward, and bad certificates. */
  syncNavState(): void {
    if (!this.attached) {
      return;
    }
    try {
      this.canBack = this.controller.accessBackward();
      this.canForward = this.controller.accessForward();
      this.judge(this.controller.getUrl(), this.controller.getSecurityLevel());
    } catch (err) {
      this.canBack = false;
      this.canForward = false;
    }
  }

  /**
   * Release the renderer of a background tab. The Web component is kept:
   * destroying one blocks the UI thread inside the engine long enough for
   * the ability watchdog to kill the app, so tabs sleep by killing their
   * render process instead.
   */
  discard(): void {
    if (!this.alive || this.sleeping || this.isHome || !this.attached) {
      return;
    }
    try {
      this.controller.terminateRenderProcess();
    } catch (err) {
      Logger.warn('terminateRenderProcess failed: ' + (err as BusinessError).message);
      return;
    }
    this.sleeping = true;
    this.loading = false;
    this.progress = 0;
    Logger.info('tab ' + this.id + ' sleeping');
  }

  /** Wake a sleeping tab, or build the component of a never-loaded one. */
  revive(): void {
    if (!this.alive) {
      this.alive = true;
      return;
    }
    if (!this.sleeping) {
      return;
    }
    this.sleeping = false;
    this.errorText = '';
    if (this.url.length === 0) {
      return;
    }
    Logger.info('tab ' + this.id + ' waking');
    try {
      // The engine keeps the back and forward list without the renderer.
      // Reloading the current entry preserves it; loading the URL again would
      // add an entry and drop everything ahead.
      this.controller.refresh();
    } catch (err) {
      Logger.warn('wake by reload failed: ' + (err as BusinessError).message);
      this.navigate(this.url);
    }
  }

  /** Kill the renderer before the component is torn down on close. */
  prepareForClose(): void {
    if (!this.alive || !this.attached || this.sleeping) {
      return;
    }
    try {
      this.controller.terminateRenderProcess();
    } catch (err) {
      Logger.warn('terminateRenderProcess on close: ' + (err as BusinessError).message);
    }
  }

  /** Search the page; an empty text clears the marks. */
  find(text: string): void {
    this.matchCount = 0;
    this.matchIndex = 0;
    if (!this.attached) {
      return;
    }
    try {
      if (text.length === 0) {
        this.controller.clearMatches();
      } else {
        this.controller.searchAllAsync(text);
      }
    } catch (err) {
      Logger.warn('find: ' + (err as BusinessError).message);
    }
  }

  findNext(forward: boolean): void {
    if (!this.attached) {
      return;
    }
    try {
      this.controller.searchNext(forward);
    } catch (err) {
      Logger.warn('find next: ' + (err as BusinessError).message);
      return;
    }
    if (this.matchCount === 0) {
      return;
    }
    if (forward) {
      this.matchIndex = this.matchIndex >= this.matchCount ? 1 : this.matchIndex + 1;
    } else {
      this.matchIndex = this.matchIndex <= 1 ? this.matchCount : this.matchIndex - 1;
    }
  }

  /** Take a preview of the page for the tab switcher. */
  captureThumbnail(): void {
    if (!this.alive || !this.attached || this.isHome || this.sleeping) {
      return;
    }
    try {
      this.controller.webPageSnapshot({ id: 'tab' + this.id, size: { width: 320, height: 420 } },
        (error: BusinessError, result: webview.SnapshotResult) => {
          if ((error === undefined || error === null) && result?.imagePixelMap !== undefined) {
            this.thumbnail = result.imagePixelMap;
          }
        });
    } catch (err) {
      Logger.warn('snapshot: ' + (err as BusinessError).message);
    }
  }

  goHome(): void {
    this.stop();
    this.isHome = true;
    this.url = '';
    this.title = 'New tab';
    this.errorText = '';
    this.progress = 0;
    this.loading = false;
  }
}
