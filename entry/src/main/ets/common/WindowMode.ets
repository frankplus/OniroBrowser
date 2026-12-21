/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * The browser's window: full screen for videos, and hidden from screenshots
 * and the list of recent apps while an incognito tab is in front.
 */
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Logger } from './Logger';

export class WindowMode {
  private static main: window.Window | undefined = undefined;
  private static hide: boolean = false;
  /** What the current window was last told, once it agreed. */
  private static hidden: boolean = false;

  static attach(main: window.Window): void {
    WindowMode.main = main;
    WindowMode.hidden = false;
    WindowMode.applyHidden();
  }

  static async setFullscreen(on: boolean, landscape: boolean): Promise<void> {
    const main: window.Window | undefined = WindowMode.main;
    if (main === undefined) {
      return;
    }
    try {
      await main.setPreferredOrientation(on && landscape ? window.Orientation.AUTO_ROTATION_LANDSCAPE :
        window.Orientation.UNSPECIFIED);
      await main.setWindowLayoutFullScreen(on);
      await main.setWindowSystemBarEnable(on ? [] : ['status', 'navigation']);
      await main.setWindowKeepScreenOn(on);
    } catch (err) {
      Logger.warn('full screen: ' + (err as BusinessError).message);
    }
  }

  static setHidden(on: boolean): void {
    WindowMode.hide = on;
    WindowMode.applyHidden();
  }

  private static applyHidden(): void {
    const main: window.Window | undefined = WindowMode.main;
    const hide: boolean = WindowMode.hide;
    if (main === undefined || WindowMode.hidden === hide) {
      return;
    }
    main.setWindowPrivacyMode(hide).then(() => {
      if (main === WindowMode.main) {
        WindowMode.hidden = hide;
        WindowMode.applyHidden();
      }
    }).catch((err: BusinessError) => {
      Logger.warn('window privacy: ' + err.message);
    });
  }
}
