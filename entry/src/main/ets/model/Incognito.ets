/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from '../common/Logger';

export class Incognito {
  /**
   * The last incognito tab closed: drop what its pages stored. The engine never
   * wrote it to disk, but would hold it until the app ends. The Cache Storage
   * API has no way to be cleared and is what stays until then.
   */
  static clear(): void {
    try {
      webview.WebStorage.deleteAllData(true);
      webview.WebCookieManager.clearAllCookiesSync(true);
      webview.GeolocationPermissions.deleteAllGeolocation(true);
      Logger.info('incognito data cleared');
    } catch (err) {
      Logger.warn('clear incognito data: ' + (err as BusinessError).message);
    }
  }
}
