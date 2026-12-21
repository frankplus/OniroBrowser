/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { UrlUtils } from '../common/UrlUtils';
import { BrowserTab } from './BrowserTab';

/**
 * Deletes what the page's origin stored, from inside the page. Reaches what the
 * engine offers apps no way to delete: the Cache Storage API, and anything of
 * one site in incognito mode.
 */
const CLEAR_SCRIPT: string = `(() => {
  const each = (list, drop) => list.then(items => Promise.all(items.map(drop)));
  const steps = [
    () => { localStorage.clear(); sessionStorage.clear(); },
    () => each(caches.keys(), name => caches.delete(name)),
    () => each(indexedDB.databases(), base => { indexedDB.deleteDatabase(base.name); })
  ];
  for (const step of steps) { try { Promise.resolve(step()).catch(() => {}); } catch (e) {} }
})()`;
/** How long the page gets for it before it is loaded again. */
const CLEAR_MS: number = 400;

export class SiteData {
  /** Delete the cookies a page can see and what its origin stored. Returns what to tell the user. */
  static async clear(tab: BrowserTab): Promise<string> {
    const url: string = tab.url;
    const origin: string = UrlUtils.origin(url);
    try {
      // Not waited for: a page that hangs would never answer.
      tab.controller.runJavaScript(CLEAR_SCRIPT).catch((err: BusinessError) => {
        Logger.info('clear from the page: ' + err.message);
      });
    } catch (err) {
      Logger.info('clear from the page: ' + (err as BusinessError).message);
    }
    await new Promise<void>((done: () => void) => {
      setTimeout(done, CLEAR_MS);
    });
    let left: boolean = true;
    try {
      if (!tab.incognito) {
        // Has no incognito variant: from there it would delete the data of the normal tabs.
        webview.WebStorage.deleteOrigin(origin);
      }
      left = SiteData.clearCookies(url, tab.incognito);
    } catch (err) {
      Logger.warn('clear site data: ' + (err as BusinessError).message);
    }
    if (left) {
      return 'Some cookies of this site could not be deleted';
    }
    return tab.incognito ? 'Deleted. Anything left goes when you close the incognito tabs' : 'Data of this site deleted';
  }

  /** True when some are left. */
  private static clearCookies(url: string, incognito: boolean): boolean {
    const secure: string = url.toLowerCase().startsWith('https:') ? '; Secure' : '';
    for (const path of SiteData.cookiePaths(url)) {
      // Most are gone after the first path, so ask again what is left.
      for (const name of SiteData.cookieNames(webview.WebCookieManager.fetchCookieSync(url, incognito))) {
        for (const scope of SiteData.cookieScopes(UrlUtils.host(url))) {
          try {
            webview.WebCookieManager.configCookieSync(url, name + '=; Path=' + path + '; Max-Age=0' + secure + scope,
              incognito, true);
          } catch (err) {
            // Not every combination is one this cookie could have been set with.
          }
        }
      }
    }
    webview.WebCookieManager.saveCookieSync();
    return webview.WebCookieManager.fetchCookieSync(url, incognito).length > 0;
  }

  /** The paths a cookie seen at this address can have been set for: "/a/b" gives "/", "/a", "/a/" and "/a/b". */
  static cookiePaths(url: string): string[] {
    const rest: string = url.split(new RegExp('[?#]'))[0];
    const start: number = rest.indexOf('/', rest.indexOf('://') + 3);
    const path: string = start < 0 ? '/' : rest.substring(start);
    const out: string[] = ['/'];
    for (let i = 1; i < path.length; i++) {
      if (path.charAt(i) === '/') {
        out.push(path.substring(0, i), path.substring(0, i + 1));
      }
    }
    if (path.length > 1 && !path.endsWith('/')) {
      out.push(path);
    }
    return out;
  }

  static cookieNames(header: string): string[] {
    return header.split(';').map((item: string) => item.split('=')[0].trim())
      .filter((name: string) => name.length > 0);
  }

  /**
   * The engine cannot delete by site, only overwrite one cookie with an expired
   * one, and that needs the domain it was set for. It does not tell, so try the
   * host itself and each parent domain.
   */
  static cookieScopes(host: string): string[] {
    const out: string[] = [''];
    const parts: string[] = host.split('.');
    if (Number.isNaN(Number(parts[parts.length - 1]))) {
      for (let i = 0; i < parts.length - 1; i++) {
        out.push('; Domain=' + parts.slice(i).join('.'));
      }
    }
    return out;
  }
}
