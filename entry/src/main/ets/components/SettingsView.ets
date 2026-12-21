/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { bundleManager } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { CUSTOM_ENGINE, SEARCH_ENGINES, SearchEngine } from '../common/Types';
import { BrowserStore } from '../model/BrowserStore';
import { DialogRequest } from '../model/DialogRequest';
import { Settings, SettingsKeys } from '../model/Settings';
import { SitePermissions } from '../model/SitePermissions';
import { Theme } from '../common/Theme';
import { Logger } from '../common/Logger';
import { UserAgent } from '../common/UserAgent';
import { OverlayHeader } from './Chrome';

@Component
export struct SettingsView {
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @StorageLink(SettingsKeys.ENGINE) engineIndex: number = 0;
  @StorageProp(SettingsKeys.CUSTOM_ENGINE_NAME) customName: string = '';
  @StorageProp(SettingsKeys.CUSTOM_ENGINE_URL) customUrl: string = '';
  @StorageProp(SettingsKeys.SEARCH_SUGGESTIONS) suggestions: boolean = false;
  @State siteRules: number = SitePermissions.count();
  @StorageLink(SettingsKeys.THEME) themeMode: number = 0;
  @StorageLink(SettingsKeys.JS) jsEnabled: boolean = true;
  @StorageLink(SettingsKeys.DESKTOP) desktopMode: boolean = false;
  @StorageLink(SettingsKeys.RESTORE) restoreSession: boolean = true;
  @StorageLink(SettingsKeys.THIRD_PARTY_COOKIES) thirdPartyCookies: boolean = false;
  @StorageLink(SettingsKeys.TEXT_ZOOM) textZoom: number = 100;
  @StorageLink(SettingsKeys.MAX_LIVE_TABS) maxLiveTabs: number = 6;
  @State userAgent: string = '';
  @State version: string = '';
  onClose: () => void = () => {};
  onToast: (message: string) => void = () => {};
  onDialog: (request: DialogRequest) => void = () => {};

  private editCustomEngine(): void {
    this.onDialog(DialogRequest.form('Your search engine',
      'Put %s in the address where the search text goes, for example https://example.org/search?q=%s', 'Use',
      'Name', this.customName, 'Address with %s', this.customUrl, (name: string, url: string) => {
        if (!Settings.setCustomEngine(name, url)) {
          this.onToast('The address must start with https:// and contain %s after the site name');
        }
      }));
  }

  aboutToAppear(): void {
    this.userAgent = UserAgent.current(this.desktopMode);
    this.version = SettingsView.appVersion();
  }

  private static canSuggest(index: number): boolean {
    return index >= 0 && index < SEARCH_ENGINES.length && SEARCH_ENGINES[index].suggestUrl.length > 0;
  }

  private static appVersion(): string {
    try {
      return bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
    } catch (err) {
      Logger.warn('version: ' + (err as BusinessError).message);
      return '';
    }
  }

  build() {
    Column() {
      OverlayHeader({
        title: 'Settings',
        onClose: (): void => {
          this.onClose();
        }
      })

      Scroll() {
        Column() {
          Text('Search engine')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.of(this.isDark).textDim)
            .width('100%')
            .padding({ left: 4, top: 18, bottom: 8 })
          Column() {
            ForEach(SEARCH_ENGINES, (engine: SearchEngine, index: number) => {
              Row() {
                Text(engine.name)
                  .fontSize(15)
                  .fontColor(Theme.of(this.isDark).text)
                  .layoutWeight(1)
                Radio({ value: engine.name, group: 'engine' })
                  .checked(this.engineIndex === index)
                  .radioStyle({ checkedBackgroundColor: Theme.of(this.isDark).accent })
                  .onClick(() => {
                    Settings.setEngineIndex(index);
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .onClick(() => {
                Settings.setEngineIndex(index);
              })
            }, (engine: SearchEngine) => engine.name)
            Row() {
              Column({ space: 2 }) {
                Text(this.customUrl.length > 0 ? this.customName : 'Add your own')
                  .fontSize(15)
                  .fontColor(Theme.of(this.isDark).text)
                  .width('100%')
                if (this.customUrl.length > 0) {
                  Text(this.customUrl)
                    .fontSize(12)
                    .fontColor(Theme.of(this.isDark).textDim)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .layoutWeight(1)
              if (this.customUrl.length > 0) {
                Image($r('app.media.ic_edit'))
                  .width(18)
                  .height(18)
                  .margin({ right: 14 })
                  .fillColor(Theme.of(this.isDark).textDim)
                  .accessibilityText('Edit your search engine')
                  .onClick(() => {
                    this.editCustomEngine();
                  })
                Radio({ value: 'custom', group: 'engine' })
                  .checked(this.engineIndex === CUSTOM_ENGINE)
                  .radioStyle({ checkedBackgroundColor: Theme.of(this.isDark).accent })
                  .onClick(() => {
                    Settings.setEngineIndex(CUSTOM_ENGINE);
                  })
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .onClick(() => {
              if (this.customUrl.length > 0) {
                Settings.setEngineIndex(CUSTOM_ENGINE);
              } else {
                this.editCustomEngine();
              }
            })

            Row() {
              Column({ space: 2 }) {
                Text('Search suggestions')
                  .fontSize(15)
                  .fontColor(Theme.of(this.isDark).text)
                  .width('100%')
                Text(!SettingsView.canSuggest(this.engineIndex) ?
                  'Not offered by this search engine' : 'Sends what you type to the search engine')
                  .fontSize(12)
                  .fontColor(Theme.of(this.isDark).textDim)
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.suggestions })
                .id('searchSuggestions')
                .selectedColor(Theme.of(this.isDark).accent)
                .onChange((on: boolean) => {
                  Settings.setBool(SettingsKeys.SEARCH_SUGGESTIONS, on);
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          }
          .width('100%')
          .backgroundColor(Theme.of(this.isDark).surface)
          .borderRadius(14)

          Text('Appearance')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.of(this.isDark).textDim)
            .width('100%')
            .padding({ left: 4, top: 18, bottom: 8 })
          Column() {
            Row() {
              Text('Theme')
                .fontSize(15)
                .fontColor(Theme.of(this.isDark).text)
                .layoutWeight(1)
              Select([{ value: 'System' }, { value: 'Light' }, { value: 'Dark' }])
                .selected(this.themeMode)
                .value(this.themeMode === 0 ? 'System' : (this.themeMode === 1 ? 'Light' : 'Dark'))
                .font({ size: 14 })
                .fontColor(Theme.of(this.isDark).text)
                .backgroundColor(Theme.of(this.isDark).surfaceAlt)
                .optionBgColor(Theme.of(this.isDark).surface)
                .optionFontColor(Theme.of(this.isDark).text)
                .selectedOptionBgColor(Theme.of(this.isDark).accentDim)
                .selectedOptionFontColor(Theme.of(this.isDark).accent)
                .onSelect((index: number) => {
                  Settings.setNumber(SettingsKeys.THEME, index);
                  Settings.refreshDarkFlag();
                })
            }
            .width('100%')
            .padding({ left: 14, right: 6, top: 6, bottom: 6 })

            Row() {
              Column({ space: 2 }) {
                Text('Text size')
                  .fontSize(15)
                  .fontColor(Theme.of(this.isDark).text)
                  .width('100%')
                Text(this.textZoom + '%')
                  .fontSize(12)
                  .fontColor(Theme.of(this.isDark).textDim)
                  .width('100%')
              }
              .width(110)
              .alignItems(HorizontalAlign.Start)

              Slider({ value: this.textZoom, min: 70, max: 200, step: 10, style: SliderStyle.OutSet })
                .layoutWeight(1)
                .selectedColor(Theme.of(this.isDark).accent)
                .onChange((value: number) => {
                  Settings.setNumber(SettingsKeys.TEXT_ZOOM, Math.round(value));
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 6, bottom: 10 })
          }
          .width('100%')
          .backgroundColor(Theme.of(this.isDark).surface)
          .borderRadius(14)

          Text('Browsing')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.of(this.isDark).textDim)
            .width('100%')
            .padding({ left: 4, top: 18, bottom: 8 })
          Column() {
            // Written out inline: a @Builder taking the value would keep
            // showing the switch position captured at first build.
            Row() {
              Column({ space: 2 }) {
                Text('JavaScript')
                  .fontSize(15)
                  .fontColor(Theme.of(this.isDark).text)
                  .width('100%')
                Text('Disable to load pages without scripts')
                  .fontSize(12)
                  .fontColor(Theme.of(this.isDark).textDim)
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.jsEnabled })
                .selectedColor(Theme.of(this.isDark).accent)
                .onChange((on: boolean) => {
                  Settings.setBool(SettingsKeys.JS, on);
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })

            Row() {
              Column({ space: 2 }) {
                Text('Desktop site')
                  .fontSize(15)
                  .fontColor(Theme.of(this.isDark).text)
                  .width('100%')
                Text('Send a desktop user agent')
                  .fontSize(12)
                  .fontColor(Theme.of(this.isDark).textDim)
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.desktopMode })
                .selectedColor(Theme.of(this.isDark).accent)
                .onChange((on: boolean) => {
                  Settings.setBool(SettingsKeys.DESKTOP, on);
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })

            Row() {
              Text('Restore tabs on launch')
                .fontSize(15)
                .fontColor(Theme.of(this.isDark).text)
                .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.restoreSession })
                .selectedColor(Theme.of(this.isDark).accent)
                .onChange((on: boolean) => {
                  Settings.setBool(SettingsKeys.RESTORE, on);
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })

            Row() {
              Column({ space: 2 }) {
                Text('Allow third-party cookies')
                  .fontSize(15)
                  .fontColor(Theme.of(this.isDark).text)
                  .width('100%')
                Text('Off keeps cross-site trackers out')
                  .fontSize(12)
                  .fontColor(Theme.of(this.isDark).textDim)
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.thirdPartyCookies })
                .id('thirdPartyCookies')
                .selectedColor(Theme.of(this.isDark).accent)
                .onChange((on: boolean) => {
                  Settings.setThirdPartyCookies(on);
                })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            Row() {
              Column({ space: 2 }) {
                Text('Tabs kept in memory')
                  .fontSize(15)
                  .fontColor(Theme.of(this.isDark).text)
                  .width('100%')
                Text('Older tabs sleep and reload when reopened')
                  .fontSize(12)
                  .fontColor(Theme.of(this.isDark).textDim)
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Counter() {
                Text(this.maxLiveTabs.toString())
                  .fontSize(14)
                  .fontColor(Theme.of(this.isDark).text)
              }
              .onInc(() => {
                if (this.maxLiveTabs < 12) {
                  Settings.setNumber(SettingsKeys.MAX_LIVE_TABS, this.maxLiveTabs + 1);
                }
              })
              .onDec(() => {
                if (this.maxLiveTabs > 2) {
                  Settings.setNumber(SettingsKeys.MAX_LIVE_TABS, this.maxLiveTabs - 1);
                }
              })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 12 })
          }
          .width('100%')
          .backgroundColor(Theme.of(this.isDark).surface)
          .borderRadius(14)

          Text('Privacy')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.of(this.isDark).textDim)
            .width('100%')
            .padding({ left: 4, top: 18, bottom: 8 })
          Column() {
            if (this.siteRules > 0) {
              Row() {
                Text('Reset site permissions (' + this.siteRules + ')')
                  .fontSize(15)
                  .fontColor(Theme.of(this.isDark).text)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 13, bottom: 13 })
              .onClick(() => {
                SitePermissions.clearAll();
                this.siteRules = 0;
                this.onToast('Sites will ask again');
              })
            }
            Row() {
              Text('Clear browsing history')
                .fontSize(15)
                .fontColor(Theme.of(this.isDark).text)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 13, bottom: 13 })
            .onClick(() => {
              BrowserStore.clearHistory().then(() => {
                this.onToast('History cleared');
              });
            })
            Row() {
              Text('Clear cookies')
                .fontSize(15)
                .fontColor(Theme.of(this.isDark).text)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 13, bottom: 13 })
            .onClick(() => {
              try {
                webview.WebCookieManager.clearAllCookiesSync();
                this.onToast('Cookies cleared');
              } catch (err) {
                Logger.warn('clear cookies: ' + (err as BusinessError).message);
              }
            })
            Row() {
              Text('Clear cache and site data')
                .fontSize(15)
                .fontColor(Theme.of(this.isDark).danger)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 13, bottom: 13 })
            .onClick(() => {
              try {
                webview.WebviewController.removeAllCache(true);
                webview.WebStorage.deleteAllData();
                this.onToast('Cache cleared');
              } catch (err) {
                Logger.warn('clear cache: ' + (err as BusinessError).message);
              }
            })
          }
          .width('100%')
          .backgroundColor(Theme.of(this.isDark).surface)
          .borderRadius(14)

          Text('About')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.of(this.isDark).textDim)
            .width('100%')
            .padding({ left: 4, top: 18, bottom: 8 })
          Column({ space: 6 }) {
            Text('Oniro Browser ' + this.version)
              .fontSize(14)
              .fontColor(Theme.of(this.isDark).text)
              .width('100%')
            Text('ArkWeb engine')
              .fontSize(12)
              .fontColor(Theme.of(this.isDark).textDim)
              .width('100%')
            Text(this.userAgent)
              .fontSize(11)
              .fontColor(Theme.of(this.isDark).textDim)
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor(Theme.of(this.isDark).surface)
          .borderRadius(14)

          Blank().height(28)
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.of(this.isDark).bg)
  }
}
