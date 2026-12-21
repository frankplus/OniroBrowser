/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { DownloadController } from '../controller/DownloadController';
import { OPEN_DOWNLOADS, OPEN_VIEW } from '../common/DownloadNotifier';
import { WindowMode } from '../common/WindowMode';
import { UrlUtils } from '../common/UrlUtils';
import { Settings } from '../model/Settings';
import { Logger } from '../common/Logger';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    AppStorage.setOrCreate('abilityContext', this.context);
    AppStorage.setOrCreate('pendingUrl', '');
    AppStorage.setOrCreate('pendingView', '');
    AppStorage.setOrCreate('memoryPressure', 0);

    // Warm the engine while the shell is still building its first frame.
    try {
      webview.WebviewController.initializeWebEngine();
    } catch (err) {
      Logger.warn('initializeWebEngine: ' + (err as BusinessError).message);
    }

    // The page waits for this before it restores or saves the session.
    Settings.start(this.context);

    DownloadController.shared().load().catch((err: BusinessError) => {
      Logger.warn('download list failed: ' + err.message);
    });

    this.takeUrlFromWant(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.takeUrlFromWant(want);
  }

  /** Accept http(s) links handed over by other applications. */
  private takeUrlFromWant(want: Want): void {
    if (want.parameters?.[OPEN_VIEW] === OPEN_DOWNLOADS) {
      AppStorage.setOrCreate('pendingView', OPEN_DOWNLOADS);
      return;
    }
    const uri: string | undefined = want.uri;
    if (uri === undefined || uri.length === 0) {
      return;
    }
    const url: string = UrlUtils.externalUrl(uri);
    if (url.length === 0) {
      Logger.warn('refused an external link that is not a web address');
      return;
    }
    AppStorage.setOrCreate('pendingUrl', url);
    Logger.info('opening external link');
  }

  onMemoryLevel(level: AbilityConstant.MemoryLevel): void {
    if (level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_MODERATE ||
      level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_LOW ||
      level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL) {
      const current: number = AppStorage.get<number>('memoryPressure') ?? 0;
      AppStorage.setOrCreate('memoryPressure', current + 1);
      Logger.info('memory level ' + level);
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        Logger.error('loadContent failed: ' + JSON.stringify(err));
        return;
      }
      try {
        const mainWindow: window.Window = windowStage.getMainWindowSync();
        mainWindow.setWindowLayoutFullScreen(false);
        WindowMode.attach(mainWindow);
      } catch (error) {
        Logger.warn('window setup: ' + (error as BusinessError).message);
      }
    });
  }

  onForeground(): void {
    AppStorage.setOrCreate('inForeground', true);
  }

  onBackground(): void {
    AppStorage.setOrCreate('inForeground', false);
    try {
      webview.WebCookieManager.saveCookieSync();
    } catch (err) {
      Logger.warn('saveCookie: ' + (err as BusinessError).message);
    }
  }
}
