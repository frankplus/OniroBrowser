/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';
import { UrlUtils } from '../common/UrlUtils';

export class SiteData {
  /** Delete the cookies a page can see and what its origin stored. */
  static clear(url: string, incognito: boolean): void {
    const origin: string = UrlUtils.origin(url);
    if (origin.length === 0) {
      return;
    }
    try {
      webview.WebStorage.deleteOrigin(origin);
      const cookies: string = webview.WebCookieManager.fetchCookieSync(url, incognito);
      for (const name of SiteData.cookieNames(cookies)) {
        for (const scope of SiteData.cookieScopes(UrlUtils.host(url))) {
          webview.WebCookieManager.configCookieSync(url, name + '=; Path=/; Max-Age=0' + scope, incognito, true);
        }
      }
      webview.WebCookieManager.saveCookieSync();
    } catch (err) {
      Logger.warn('clear site data: ' + (err as BusinessError).message);
    }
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
