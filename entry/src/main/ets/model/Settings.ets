/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Settings are mirrored into AppStorage so the UI reacts to them, and
 * written back to preferences so they survive a restart.
 */
import { CUSTOM_ENGINE, SEARCH_ENGINES, SearchEngine } from '../common/Types';
import { UrlUtils } from '../common/UrlUtils';
import { PermissionStore } from './PermissionStore';
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { BrowserStore } from './BrowserStore';
import { Logger } from '../common/Logger';

export class SettingsKeys {
  static readonly ENGINE: string = 'engineIndex';
  static readonly CUSTOM_ENGINE_NAME: string = 'customEngineName';
  static readonly CUSTOM_ENGINE_URL: string = 'customEngineUrl';
  static readonly SEARCH_SUGGESTIONS: string = 'searchSuggestions';
  static readonly DESKTOP: string = 'desktopMode';
  static readonly THEME: string = 'themeMode'; // 0 system, 1 light, 2 dark
  static readonly JS: string = 'jsEnabled';
  static readonly RESTORE: string = 'restoreSession';
  static readonly TEXT_ZOOM: string = 'textZoom';
  static readonly THIRD_PARTY_COOKIES: string = 'thirdPartyCookies';
  static readonly MAX_LIVE_TABS: string = 'maxLiveTabs';
  static readonly SYSTEM_DARK: string = 'systemDark';
  static readonly IS_DARK: string = 'isDark';
}

export class Settings {
  private static loading: Promise<void> | undefined = undefined;

  /** Open storage and load the settings. Call when the ability is created, before the page. */
  static start(context: common.Context): void {
    Settings.loading = BrowserStore.init(context)
      .catch((err: BusinessError) => {
        Logger.error('store init failed: ' + err.message);
      })
      .then(() => PermissionStore.load())
      .catch((err: BusinessError) => {
        Logger.error('site permissions load failed: ' + err.message);
      })
      .then(() => Settings.load())
      .catch((err: BusinessError) => {
        Logger.error('settings load failed: ' + err.message);
      });
  }

  /** Resolves when stored settings and the saved session can be read. Never rejects. */
  static whenReady(): Promise<void> {
    return Settings.loading ?? Promise.resolve();
  }

  private static async load(): Promise<void> {
    AppStorage.setOrCreate(SettingsKeys.ENGINE, await BrowserStore.getNumber(SettingsKeys.ENGINE, 0));
    AppStorage.setOrCreate(SettingsKeys.CUSTOM_ENGINE_NAME,
      await BrowserStore.getString(SettingsKeys.CUSTOM_ENGINE_NAME, ''));
    AppStorage.setOrCreate(SettingsKeys.CUSTOM_ENGINE_URL,
      await BrowserStore.getString(SettingsKeys.CUSTOM_ENGINE_URL, ''));
    AppStorage.setOrCreate(SettingsKeys.SEARCH_SUGGESTIONS,
      await BrowserStore.getBool(SettingsKeys.SEARCH_SUGGESTIONS, false));
    AppStorage.setOrCreate(SettingsKeys.DESKTOP, await BrowserStore.getBool(SettingsKeys.DESKTOP, false));
    AppStorage.setOrCreate(SettingsKeys.THEME, await BrowserStore.getNumber(SettingsKeys.THEME, 0));
    AppStorage.setOrCreate(SettingsKeys.JS, await BrowserStore.getBool(SettingsKeys.JS, true));
    AppStorage.setOrCreate(SettingsKeys.RESTORE, await BrowserStore.getBool(SettingsKeys.RESTORE, true));
    AppStorage.setOrCreate(SettingsKeys.TEXT_ZOOM, await BrowserStore.getNumber(SettingsKeys.TEXT_ZOOM, 100));
    AppStorage.setOrCreate(SettingsKeys.THIRD_PARTY_COOKIES,
      await BrowserStore.getBool(SettingsKeys.THIRD_PARTY_COOKIES, false));
    AppStorage.setOrCreate(SettingsKeys.MAX_LIVE_TABS, await BrowserStore.getNumber(SettingsKeys.MAX_LIVE_TABS, 6));
    Settings.refreshDarkFlag();
    Settings.applyCookiePolicy();
    Logger.info('browser data ready');
  }

  static setThirdPartyCookies(allowed: boolean): void {
    Settings.setBool(SettingsKeys.THIRD_PARTY_COOKIES, allowed);
    Settings.applyCookiePolicy();
  }

  /** The engine forgets this policy when the process ends, so it is set on every start. */
  private static applyCookiePolicy(): void {
    try {
      webview.WebCookieManager.putAcceptThirdPartyCookieEnabled(
        Settings.bool(SettingsKeys.THIRD_PARTY_COOKIES, false));
    } catch (err) {
      Logger.warn('cookie policy: ' + (err as BusinessError).message);
    }
  }

  static engine(): SearchEngine {
    const index: number = AppStorage.get<number>(SettingsKeys.ENGINE) ?? 0;
    if (index === CUSTOM_ENGINE) {
      const url: string = AppStorage.get<string>(SettingsKeys.CUSTOM_ENGINE_URL) ?? '';
      if (UrlUtils.isSearchTemplate(url)) {
        return new SearchEngine(AppStorage.get<string>(SettingsKeys.CUSTOM_ENGINE_NAME) ?? '', url, UrlUtils.host(url));
      }
    }
    if (index < 0 || index >= SEARCH_ENGINES.length) {
      return SEARCH_ENGINES[0];
    }
    return SEARCH_ENGINES[index];
  }

  /** Take a search engine of the user's own into use. False when the address cannot work. */
  static setCustomEngine(name: string, url: string): boolean {
    const template: string = url.trim();
    if (!UrlUtils.isSearchTemplate(template)) {
      return false;
    }
    const label: string = name.trim().length > 0 ? name.trim() : UrlUtils.shortHost(template);
    AppStorage.setOrCreate(SettingsKeys.CUSTOM_ENGINE_NAME, label);
    AppStorage.setOrCreate(SettingsKeys.CUSTOM_ENGINE_URL, template);
    BrowserStore.putString(SettingsKeys.CUSTOM_ENGINE_NAME, label);
    BrowserStore.putString(SettingsKeys.CUSTOM_ENGINE_URL, template);
    Settings.setEngineIndex(CUSTOM_ENGINE);
    return true;
  }

  static setEngineIndex(index: number): void {
    AppStorage.setOrCreate(SettingsKeys.ENGINE, index);
    BrowserStore.putNumber(SettingsKeys.ENGINE, index);
  }

  static bool(key: string, fallback: boolean): boolean {
    return AppStorage.get<boolean>(key) ?? fallback;
  }

  static number(key: string, fallback: number): number {
    return AppStorage.get<number>(key) ?? fallback;
  }

  static setBool(key: string, value: boolean): void {
    AppStorage.setOrCreate(key, value);
    BrowserStore.putBool(key, value);
    if (key === SettingsKeys.THEME) {
      Settings.refreshDarkFlag();
    }
  }

  static setNumber(key: string, value: number): void {
    AppStorage.setOrCreate(key, value);
    BrowserStore.putNumber(key, value);
    if (key === SettingsKeys.THEME) {
      Settings.refreshDarkFlag();
    }
  }

  /** Recompute the effective dark flag from the theme mode and the system setting. */
  static refreshDarkFlag(): void {
    const mode: number = Settings.number(SettingsKeys.THEME, 0);
    const systemDark: boolean = Settings.bool(SettingsKeys.SYSTEM_DARK, false);
    const isDark: boolean = mode === 0 ? systemDark : mode === 2;
    AppStorage.setOrCreate(SettingsKeys.IS_DARK, isDark);
  }

  static setSystemDark(systemDark: boolean): void {
    AppStorage.setOrCreate(SettingsKeys.SYSTEM_DARK, systemDark);
    Settings.refreshDarkFlag();
  }
}
