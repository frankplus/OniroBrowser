/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * The browser shell: lays out the chrome, the pages and the overlays, and
 * connects them to the controllers that hold the state.
 */
import { webview } from '@kit.ArkWeb';
import { pasteboard } from '@kit.BasicServicesKit';
import { mediaquery } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { BrowserTab } from '../model/BrowserTab';
import { BrowserStore } from '../model/BrowserStore';
import { Settings, SettingsKeys } from '../model/Settings';
import { DialogRequest } from '../model/DialogRequest';
import { OverlayKind, Suggestion } from '../common/Types';
import { Theme } from '../common/Theme';
import { DownloadTarget } from '../common/Downloads';
import { UrlUtils } from '../common/UrlUtils';
import { Logger } from '../common/Logger';
import { DialogQueue } from '../controller/DialogQueue';
import { NavigationController } from '../controller/NavigationController';
import { SessionController } from '../controller/SessionController';
import { TabManager } from '../controller/TabManager';
import { BottomBar, OMNIBOX_ID, TopBar } from '../components/Chrome';
import { WebTabView } from '../components/WebTabView';
import { HomeLayer } from '../components/HomeView';
import { TabSwitcher } from '../components/TabSwitcher';
import { BookmarksView, HistoryView } from '../components/ListViews';
import { SettingsView } from '../components/SettingsView';
import { DialogHost, FindBar, LinkMenu, MenuSheet, SaveToGalleryBar, SuggestionList, Toast } from '../components/Overlays';

@Entry
@Component
struct Index {
  @State tabs: TabManager = new TabManager();
  @State nav: NavigationController = new NavigationController(this.tabs);
  @State dialogs: DialogQueue = new DialogQueue();
  @State overlayKind: number = OverlayKind.NONE;
  @State toastMessage: string = '';
  @State pendingGallerySave: DownloadTarget | undefined = undefined;
  @State findVisible: boolean = false;
  @State linkMenuUrl: string = '';
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @StorageLink('pendingUrl') @Watch('onPendingUrl') pendingUrl: string = '';
  @StorageLink('memoryPressure') @Watch('onMemoryPressure') memoryPressure: number = 0;
  private session: SessionController = new SessionController(this.tabs);
  private queryListener: mediaquery.MediaQueryListener | undefined = undefined;
  private toastTimer: number = -1;

  // ------------------------------------------------------------- lifecycle

  aboutToAppear(): void {
    Settings.refreshDarkFlag();
    this.watchSystemTheme();
    this.tabs.setListener({
      onActiveChanged: (): void => {
        this.findVisible = false;
        this.linkMenuUrl = '';
        this.dialogs.setActiveTab(this.tabs.active.id);
        this.nav.onActiveChanged();
      },
      onTabsChanged: (): void => {
        this.session.scheduleSave();
      },
      onPageGone: (tabId: number): void => {
        this.dialogs.cancelForTab(tabId);
      }
    });
    this.dialogs.setActiveTab(this.tabs.active.id);
    // A link that started the browser opens at once; the restored tabs join it.
    this.onPendingUrl();
    this.session.restore();
  }

  onPageHide(): void {
    // The system may end the app in the background without another word.
    this.session.saveNow();
  }

  aboutToDisappear(): void {
    this.session.saveNow();
    if (this.queryListener !== undefined) {
      this.queryListener.off('change');
    }
  }

  private watchSystemTheme(): void {
    try {
      const listener: mediaquery.MediaQueryListener =
        this.getUIContext().getMediaQuery().matchMediaSync('(dark-mode: true)');
      Settings.setSystemDark(listener.matches);
      listener.on('change', (result: mediaquery.MediaQueryResult) => {
        Settings.setSystemDark(result.matches);
      });
      this.queryListener = listener;
    } catch (err) {
      Logger.warn('media query unavailable: ' + (err as BusinessError).message);
    }
  }

  onPendingUrl(): void {
    const url: string = this.pendingUrl;
    if (url.length === 0) {
      return;
    }
    this.pendingUrl = '';
    this.overlayKind = OverlayKind.NONE;
    this.tabs.open(url, true);
  }

  onMemoryPressure(): void {
    if (this.memoryPressure > 0) {
      this.tabs.sleepBackground();
    }
  }

  onBackPress(): boolean {
    if (this.dialogs.isOpen()) {
      this.dialogs.cancelShown();
      return true;
    }
    if (this.linkMenuUrl.length > 0) {
      this.linkMenuUrl = '';
      return true;
    }
    if (this.overlayKind !== OverlayKind.NONE) {
      this.overlayKind = OverlayKind.NONE;
      return true;
    }
    if (this.nav.editing) {
      this.nav.cancelEditing();
      return true;
    }
    if (this.findVisible) {
      this.closeFind();
      return true;
    }
    const tab: BrowserTab = this.tabs.active;
    if (tab.back()) {
      return true;
    }
    if (!tab.isHome) {
      this.goHome();
      return true;
    }
    if (this.tabs.tabs.length > 1) {
      this.tabs.close(tab.id);
      return true;
    }
    return false;
  }

  // --------------------------------------------------------------- actions

  private navigate(text: string): void {
    if (this.nav.go(text)) {
      this.session.scheduleSave();
    }
  }

  private goHome(): void {
    this.nav.goHome();
    this.session.scheduleSave();
  }

  private focusOmnibox(): void {
    this.nav.editing = true;
    this.nav.suggest('');
    try {
      this.getUIContext().getFocusController().requestFocus(OMNIBOX_ID);
    } catch (err) {
      Logger.warn('focus omnibox: ' + (err as BusinessError).message);
    }
  }

  private closeFind(): void {
    this.findVisible = false;
    this.tabs.active.find('');
  }

  private showToast(message: string): void {
    this.toastMessage = message;
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
    }
    this.toastTimer = setTimeout(() => {
      this.toastMessage = '';
      this.toastTimer = -1;
    }, 2200);
  }

  // ------------------------------------------------------------------ view

  build() {
    Stack() {
      Column() {
        TopBar({
          tab: this.tabs.active,
          nav: this.nav,
          editing: this.nav.editing,
          onGo: (text: string): void => {
            this.navigate(text);
          },
          onTextChanged: (text: string): void => {
            this.nav.suggest(text);
          },
          onEditingStart: (): void => {
            this.nav.beginEditing();
          },
          onCancelEdit: (): void => {
            this.nav.cancelEditing();
          },
          onStopOrReload: (): void => {
            const tab: BrowserTab = this.tabs.active;
            if (tab.loading) {
              tab.stop();
            } else if (tab.isHome) {
              this.focusOmnibox();
            } else {
              tab.reload();
            }
          }
        })

        if (this.findVisible) {
          FindBar({
            tab: this.tabs.active,
            onSearch: (text: string): void => {
              this.tabs.active.find(text);
            },
            onNext: (forward: boolean): void => {
              this.tabs.active.findNext(forward);
            },
            onClose: (): void => {
              this.closeFind();
            }
          })
        }

        Stack() {
          ForEach(this.tabs.tabs, (tab: BrowserTab) => {
            Column() {
              WebTabView({
                tab: tab,
                active: tab.id === this.tabs.active.id,
                onVisit: (url: string, title: string): void => {
                  BrowserStore.addVisit(url, title);
                  if (tab.id === this.tabs.active.id && !this.nav.editing) {
                    this.nav.text = UrlUtils.pretty(url);
                    this.nav.refreshBookmark();
                  }
                  this.session.scheduleSave();
                },
                onDialog: (request: DialogRequest): void => {
                  this.dialogs.enqueue(tab.id, request);
                },
                onToast: (message: string): void => {
                  this.showToast(message);
                },
                onOfferGallerySave: (target: DownloadTarget): void => {
                  this.pendingGallerySave = target;
                },
                onNewWindow: (targetUrl: string): webview.WebviewController => {
                  return this.tabs.openPopup(targetUrl).controller;
                },
                onWindowExit: (tabId: number): void => {
                  this.tabs.close(tabId);
                },
                onActivateRequest: (tabId: number): void => {
                  this.tabs.select(tabId);
                },
                onLinkMenu: (linkUrl: string): void => {
                  if (tab.id === this.tabs.active.id) {
                    this.linkMenuUrl = linkUrl;
                  }
                }
              })
            }
            .width('100%')
            .height('100%')
            .visibility(tab.id === this.tabs.active.id ? Visibility.Visible : Visibility.Hidden)
          }, (tab: BrowserTab) => tab.id.toString())

          HomeLayer({
            tab: this.tabs.active,
            onOpen: (url: string): void => {
              this.navigate(url);
            },
            onFocusOmnibox: (): void => {
              this.focusOmnibox();
            }
          })

          if (this.nav.editing) {
            SuggestionList({
              suggestions: this.nav.suggestions,
              onPick: (suggestion: Suggestion): void => {
                this.navigate(suggestion.target);
              }
            })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .alignContent(Alignment.TopStart)

        BottomBar({
          tab: this.tabs.active,
          tabCount: this.tabs.tabs.length,
          onBack: (): void => {
            const tab: BrowserTab = this.tabs.active;
            if (!tab.back() && !tab.isHome) {
              this.goHome();
            }
          },
          onForward: (): void => {
            this.tabs.active.forward();
          },
          onHome: (): void => {
            this.goHome();
          },
          onTabs: (): void => {
            this.tabs.active.captureThumbnail();
            this.overlayKind = OverlayKind.TABS;
          },
          onMenu: (): void => {
            this.nav.refreshBookmark();
            this.overlayKind = OverlayKind.MENU;
          }
        })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Theme.of(this.isDark).bg)

      if (this.overlayKind === OverlayKind.TABS) {
        TabSwitcher({
          manager: this.tabs,
          activeId: this.tabs.active.id,
          onSelect: (id: number): void => {
            this.tabs.select(id);
            this.overlayKind = OverlayKind.NONE;
          },
          onCloseTab: (id: number): void => {
            this.tabs.close(id);
          },
          onNewTab: (): void => {
            this.tabs.open('', true);
            this.overlayKind = OverlayKind.NONE;
            this.focusOmnibox();
          },
          onCloseAll: (): void => {
            this.tabs.closeAll();
            this.overlayKind = OverlayKind.NONE;
          },
          onDismiss: (): void => {
            this.overlayKind = OverlayKind.NONE;
          }
        })
      }

      if (this.overlayKind === OverlayKind.BOOKMARKS) {
        BookmarksView({
          onOpen: (url: string): void => {
            this.overlayKind = OverlayKind.NONE;
            this.navigate(url);
          },
          onClose: (): void => {
            this.overlayKind = OverlayKind.NONE;
          }
        })
      }

      if (this.overlayKind === OverlayKind.HISTORY) {
        HistoryView({
          onOpen: (url: string): void => {
            this.overlayKind = OverlayKind.NONE;
            this.navigate(url);
          },
          onClose: (): void => {
            this.overlayKind = OverlayKind.NONE;
          }
        })
      }

      if (this.overlayKind === OverlayKind.SETTINGS) {
        SettingsView({
          onClose: (): void => {
            this.overlayKind = OverlayKind.NONE;
          },
          onToast: (message: string): void => {
            this.showToast(message);
          }
        })
      }

      if (this.overlayKind === OverlayKind.MENU) {
        MenuSheet({
          bookmarked: this.nav.bookmarked,
          canClose: this.tabs.tabs.length > 1,
          onDismiss: (): void => {
            this.overlayKind = OverlayKind.NONE;
          },
          onNewTab: (): void => {
            this.overlayKind = OverlayKind.NONE;
            this.tabs.open('', true);
            this.focusOmnibox();
          },
          onToggleBookmark: (): void => {
            this.overlayKind = OverlayKind.NONE;
            this.nav.toggleBookmark().then((message: string) => {
              this.showToast(message);
            });
          },
          onBookmarks: (): void => {
            this.overlayKind = OverlayKind.BOOKMARKS;
          },
          onHistory: (): void => {
            this.overlayKind = OverlayKind.HISTORY;
          },
          onFind: (): void => {
            this.overlayKind = OverlayKind.NONE;
            this.findVisible = true;
          },
          onToggleDesktop: (): void => {
            this.overlayKind = OverlayKind.NONE;
            const next: boolean = !Settings.bool(SettingsKeys.DESKTOP, false);
            Settings.setBool(SettingsKeys.DESKTOP, next);
            this.showToast(next ? 'Desktop site' : 'Mobile site');
          },
          onSettings: (): void => {
            this.overlayKind = OverlayKind.SETTINGS;
          },
          onCloseTab: (): void => {
            this.overlayKind = OverlayKind.NONE;
            this.tabs.close(this.tabs.active.id);
          }
        })
      }

      if (this.linkMenuUrl.length > 0) {
        LinkMenu({
          url: this.linkMenuUrl,
          onOpen: (): void => {
            const target: string = this.linkMenuUrl;
            this.linkMenuUrl = '';
            this.navigate(target);
          },
          onOpenNewTab: (): void => {
            const target: string = this.linkMenuUrl;
            this.linkMenuUrl = '';
            this.tabs.open(target, false);
            this.showToast('Opened in a new tab');
          },
          onCopy: (): void => {
            const target: string = this.linkMenuUrl;
            this.linkMenuUrl = '';
            this.copyToClipboard(target);
          },
          onDismiss: (): void => {
            this.linkMenuUrl = '';
          }
        })
      }

      ForEach(this.dialogs.shown, (request: DialogRequest) => {
        DialogHost({
          request: request,
          onConfirm: (text: string): void => {
            this.dialogs.confirm(request, text);
          },
          onCancel: (): void => {
            this.dialogs.cancel(request);
          }
        })
      }, (request: DialogRequest) => request.id.toString())

      // Held back while a sheet, dialog or the omnibox is up, so it never sits on top of one.
      if (this.pendingGallerySave !== undefined && this.overlayKind === OverlayKind.NONE &&
        this.dialogs.shown.length === 0 && !this.nav.editing) {
        Column() {
          SaveToGalleryBar({
            target: this.pendingGallerySave,
            onDone: (message: string): void => {
              this.pendingGallerySave = undefined;
              this.showToast(message);
            },
            onDismiss: (): void => {
              this.pendingGallerySave = undefined;
            }
          })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.End)
        .padding({ left: 12, right: 12, bottom: 78 })
        // Only the bar itself should take taps; the page stays usable behind it.
        .hitTestBehavior(HitTestMode.None)
      }

      if (this.toastMessage.length > 0) {
        Column() {
          Toast({ message: this.toastMessage })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.End)
        .padding({ bottom: 90 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
  }

  private copyToClipboard(text: string): void {
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.showToast('Link copied');
      }).catch((err: BusinessError) => {
        Logger.warn('clipboard: ' + err.message);
      });
    } catch (err) {
      Logger.warn('clipboard: ' + (err as BusinessError).message);
    }
  }
}
