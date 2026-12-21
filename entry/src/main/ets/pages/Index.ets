/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * The browser shell: lays out the chrome, the pages and the overlays, and
 * connects them to the controllers that hold the state.
 */
import { webview } from '@kit.ArkWeb';
import { mediaquery } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { BrowserTab } from '../model/BrowserTab';
import { BrowserStore } from '../model/BrowserStore';
import { Settings, SettingsKeys } from '../model/Settings';
import { DialogRequest } from '../model/DialogRequest';
import { DownloadRecord } from '../model/DownloadRecord';
import { Incognito } from '../model/Incognito';
import { PageMenu } from '../model/PageMenu';
import { Notice, SheetAction, SheetModel } from '../model/Sheet';
import { OverlayKind, ROOT_FOLDER, Suggestion } from '../common/Types';
import { Theme } from '../common/Theme';
import { DownloadPlace } from '../common/Downloads';
import { External } from '../common/External';
import { WindowMode } from '../common/WindowMode';
import { UrlUtils } from '../common/UrlUtils';
import { Logger } from '../common/Logger';
import { DialogQueue } from '../controller/DialogQueue';
import { DownloadController } from '../controller/DownloadController';
import { NavigationController } from '../controller/NavigationController';
import { SessionController } from '../controller/SessionController';
import { TabManager } from '../controller/TabManager';
import { BottomBar, OMNIBOX_ID, TopBar } from '../components/Chrome';
import { WebTabView } from '../components/WebTabView';
import { HomeLayer } from '../components/HomeView';
import { TabSwitcher } from '../components/TabSwitcher';
import { BookmarksView } from '../components/BookmarksView';
import { DownloadsView } from '../components/DownloadsView';
import { HistoryView } from '../components/HistoryView';
import { SettingsView } from '../components/SettingsView';
import { DialogHost, FindBar, MenuSheet, SaveToGalleryBar, SuggestionList, Toast } from '../components/Overlays';
import { ActionSheet, NoticeBar } from '../components/Sheets';
import { SiteInfoSheet } from '../components/SiteInfo';

const NOTICE_MS: number = 8000;

@Entry
@Component
struct Index {
  @State tabs: TabManager = new TabManager();
  @State nav: NavigationController = new NavigationController(this.tabs);
  @State dialogs: DialogQueue = new DialogQueue();
  @State overlayKind: number = OverlayKind.NONE;
  @State toastMessage: string = '';
  @State downloads: DownloadController = DownloadController.shared();
  @State pendingGallerySave: DownloadRecord | undefined = undefined;
  @State findVisible: boolean = false;
  @State sheet: SheetModel | undefined = undefined;
  /** None or one, as a list so the view is rebuilt for each. */
  @State notices: Notice[] = [];
  @State siteInfo: boolean = false;
  @State fullscreen: boolean = false;
  @State bookmarkFolder: number = ROOT_FOLDER;
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @StorageLink('pendingUrl') @Watch('onPendingUrl') pendingUrl: string = '';
  @StorageLink('pendingView') @Watch('onPendingView') pendingView: string = '';
  @StorageLink('memoryPressure') @Watch('onMemoryPressure') memoryPressure: number = 0;
  private session: SessionController = new SessionController(this.tabs);
  private queryListener: mediaquery.MediaQueryListener | undefined = undefined;
  private toastTimer: number = -1;
  private noticeTimer: number = -1;

  // ------------------------------------------------------------- lifecycle

  aboutToAppear(): void {
    Settings.refreshDarkFlag();
    this.watchSystemTheme();
    this.tabs.setListener({
      onActiveChanged: (): void => {
        this.findVisible = false;
        this.closeSheet();
        this.siteInfo = false;
        this.leaveFullscreen();
        WindowMode.setHidden(this.tabs.active.incognito);
        this.dialogs.setActiveTab(this.tabs.active.id);
        this.nav.onActiveChanged();
      },
      onTabsChanged: (): void => {
        this.session.scheduleSave();
      },
      onPageGone: (tabId: number): void => {
        this.dialogs.cancelForTab(tabId);
      },
      onIncognitoEnded: (): void => {
        this.downloads.dropIncognito();
        Incognito.clear();
      }
    });
    this.downloads.setListener({
      onStarted: (record: DownloadRecord): void => {
        this.showToast('Downloading ' + record.name);
      },
      onFinished: (record: DownloadRecord): void => {
        if (record.place === DownloadPlace.STAGED) {
          // A normal app can only reach the media library through a SaveButton tap.
          this.pendingGallerySave = record;
        } else {
          this.showNotice(new Notice('Downloaded ' + record.name, 'Show', () => {
            this.overlayKind = OverlayKind.DOWNLOADS;
          }));
        }
      },
      onFailed: (record: DownloadRecord): void => {
        this.showNotice(new Notice('Download failed: ' + DownloadRecord.reason(record.errorCode), 'Show', () => {
          this.overlayKind = OverlayKind.DOWNLOADS;
        }));
      },
      onRestart: (url: string, incognito: boolean): void => {
        this.download(url, incognito);
      }
    });
    this.dialogs.setActiveTab(this.tabs.active.id);
    // A link that started the browser opens at once; the restored tabs join it.
    this.onPendingUrl();
    this.onPendingView();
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

  /** A download notification was tapped. */
  onPendingView(): void {
    if (this.pendingView.length > 0) {
      this.pendingView = '';
      this.leaveFullscreen();
      this.overlayKind = OverlayKind.DOWNLOADS;
    }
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
    if (this.sheet !== undefined) {
      this.closeSheet();
      return true;
    }
    if (this.siteInfo) {
      this.siteInfo = false;
      return true;
    }
    if (this.overlayKind === OverlayKind.BOOKMARKS && this.bookmarkFolder !== ROOT_FOLDER) {
      this.bookmarkFolder = ROOT_FOLDER;
      return true;
    }
    if (this.fullscreen) {
      this.leaveFullscreen();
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

  private openNewTab(incognito: boolean): void {
    this.overlayKind = OverlayKind.NONE;
    this.tabs.open('', true, incognito);
    this.focusOmnibox();
  }

  /** Dismiss the sheet as if the user had tapped beside it. */
  private closeSheet(): void {
    const sheet: SheetModel | undefined = this.sheet;
    this.sheet = undefined;
    sheet?.onDismiss();
  }

  private leaveFullscreen(): void {
    if (!this.fullscreen) {
      return;
    }
    for (const tab of this.tabs.tabs) {
      tab.leaveFullscreen?.();
    }
    this.setFullscreen(false, false);
  }

  private setFullscreen(on: boolean, landscape: boolean): void {
    this.fullscreen = on;
    WindowMode.setFullscreen(on, landscape);
  }

  /** A notice must not cover something the user is using. */
  private mayInterrupt(): boolean {
    return !this.fullscreen && !this.nav.editing && !this.siteInfo && this.sheet === undefined &&
      this.overlayKind === OverlayKind.NONE && this.dialogs.shown.length === 0 && this.pendingGallerySave === undefined;
  }

  private showNotice(notice: Notice): void {
    this.notices = [notice];
    clearTimeout(this.noticeTimer);
    this.noticeTimer = setTimeout(() => {
      this.notices = [];
    }, NOTICE_MS);
  }

  /** The engine downloads through a page, so an empty tab has to fetch the address by opening it. */
  private download(url: string, incognito: boolean): void {
    const front: BrowserTab = this.tabs.active;
    if (front.incognito === incognito && front.download(url)) {
      return;
    }
    // The kind of tab decides which cookies are sent and what is remembered.
    if (!this.tabs.tabs.some((tab: BrowserTab) => tab.incognito === incognito && !tab.sleeping && tab.download(url))) {
      this.tabs.open(url, true, incognito);
    }
  }

  private share(url: string, title: string): void {
    External.shareText(url, title).then((message: string) => {
      if (message.length > 0) {
        this.showToast(message);
      }
    });
  }

  private copyLink(url: string): void {
    External.copy(url).then((copied: boolean) => {
      this.showToast(copied ? 'Link copied' : 'The link could not be copied');
    });
  }

  private showPageMenu(menu: PageMenu): void {
    const incognito: boolean = this.tabs.active.incognito;
    const actions: SheetAction[] = [];
    const add = (icon: Resource, label: string, run: () => void): void => {
      actions.push(new SheetAction(icon, label, (): void => {
        menu.close();
        run();
      }));
    };
    if (menu.link.length > 0) {
      const link: string = menu.link;
      const isPage: boolean = UrlUtils.externalUrl(link).length > 0;
      if (isPage) {
        add($r('app.media.ic_add'), 'Open in new tab', (): void => {
          this.tabs.open(link, false, incognito);
          this.showToast('Opened in a new tab');
        });
        if (!incognito) {
          add($r('app.media.ic_incognito'), 'Open in incognito tab', (): void => {
            this.tabs.open(link, true, true);
          });
        }
      }
      add($r('app.media.ic_copy'), 'Copy link address', (): void => this.copyLink(link));
      add($r('app.media.ic_share'), 'Share link', (): void => this.share(link, ''));
      if (isPage) {
        add($r('app.media.ic_download'), 'Download linked file', (): void => this.download(link, incognito));
      }
    }
    if (menu.picture.length > 0) {
      const picture: string = menu.picture;
      add($r('app.media.ic_image'), 'Save picture', (): void => this.download(picture, incognito));
      actions.push(new SheetAction($r('app.media.ic_copy'), 'Copy picture', (): void => {
        menu.copyPicture();
        this.showToast('Picture copied');
      }));
      if (UrlUtils.externalUrl(picture).length > 0) {
        add($r('app.media.ic_open'), 'Open picture in new tab', (): void => {
          this.tabs.open(picture, true, incognito);
        });
      }
    }
    const title: string = menu.link.length > 0 ? menu.link : menu.picture;
    this.sheet = new SheetModel(title.substring(0, 300), actions, menu.close);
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
          onSiteInfo: (): void => {
            this.siteInfo = true;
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
          .visibility(this.fullscreen ? Visibility.None : Visibility.Visible)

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
                onAddress: (url: string): void => {
                  if (tab.id === this.tabs.active.id && !this.nav.editing) {
                    this.nav.text = UrlUtils.pretty(url);
                  }
                },
                onVisit: (url: string, title: string): void => {
                  if (!tab.incognito) {
                    BrowserStore.addVisit(url, title);
                  }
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
                onNotice: (notice: Notice): void => {
                  this.showNotice(notice);
                },
                onOpenTab: (url: string): void => {
                  this.tabs.open(url, true, tab.incognito);
                },
                onFullscreen: (on: boolean, landscape: boolean): void => {
                  if (tab.id === this.tabs.active.id) {
                    this.setFullscreen(on, landscape);
                  }
                },
                onNewWindow: (targetUrl: string): webview.WebviewController => {
                  return this.tabs.openPopup(targetUrl, tab.incognito).controller;
                },
                onWindowExit: (tabId: number): void => {
                  this.tabs.close(tabId);
                },
                onActivateRequest: (tabId: number): void => {
                  this.tabs.select(tabId);
                },
                onPageMenu: (menu: PageMenu): void => {
                  if (tab.id === this.tabs.active.id) {
                    this.showPageMenu(menu);
                  } else {
                    menu.close();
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
          .visibility(this.fullscreen ? Visibility.None : Visibility.Visible)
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
            this.openNewTab(false);
          },
          onNewIncognitoTab: (): void => {
            this.openNewTab(true);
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
          folderId: this.bookmarkFolder,
          onOpenNewTab: (url: string): void => {
            this.tabs.open(url, false, this.tabs.active.incognito);
            this.showToast('Opened in a new tab');
          },
          onSheet: (sheet: SheetModel): void => {
            this.sheet = sheet;
          },
          onDialog: (request: DialogRequest): void => {
            this.dialogs.enqueue(this.tabs.active.id, request);
          },
          onToast: (message: string): void => {
            this.showToast(message);
          },
          onChanged: (): void => {
            this.nav.refreshBookmark();
          },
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
          onSheet: (sheet: SheetModel): void => {
            this.sheet = sheet;
          },
          onOpen: (url: string): void => {
            this.overlayKind = OverlayKind.NONE;
            this.navigate(url);
          },
          onClose: (): void => {
            this.overlayKind = OverlayKind.NONE;
          }
        })
      }

      if (this.overlayKind === OverlayKind.DOWNLOADS) {
        DownloadsView({
          downloads: this.downloads,
          onSheet: (sheet: SheetModel): void => {
            this.sheet = sheet;
          },
          onGallery: (record: DownloadRecord): void => {
            this.pendingGallerySave = record;
          },
          onToast: (message: string): void => {
            this.showToast(message);
          },
          onClose: (): void => {
            this.overlayKind = OverlayKind.NONE;
          }
        })
      }

      if (this.overlayKind === OverlayKind.SETTINGS) {
        SettingsView({
          onDialog: (request: DialogRequest): void => {
            this.dialogs.enqueue(this.tabs.active.id, request);
          },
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
          hasPage: !this.tabs.active.isHome,
          downloading: this.downloads.running,
          onDismiss: (): void => {
            this.overlayKind = OverlayKind.NONE;
          },
          onNewTab: (): void => {
            this.openNewTab(false);
          },
          onNewIncognitoTab: (): void => {
            this.openNewTab(true);
          },
          onShare: (): void => {
            this.overlayKind = OverlayKind.NONE;
            this.share(this.tabs.active.url, this.tabs.active.label());
          },
          onDownloads: (): void => {
            this.overlayKind = OverlayKind.DOWNLOADS;
          },
          onToggleBookmark: (): void => {
            this.overlayKind = OverlayKind.NONE;
            this.nav.toggleBookmark().then((message: string) => {
              this.showToast(message);
            });
          },
          onBookmarks: (): void => {
            this.bookmarkFolder = ROOT_FOLDER;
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

      if (this.siteInfo) {
        SiteInfoSheet({
          tab: this.tabs.active,
          onToast: (message: string): void => {
            this.showToast(message);
          },
          onDismiss: (): void => {
            this.siteInfo = false;
          }
        })
      }

      if (this.sheet !== undefined) {
        ActionSheet({
          sheet: this.sheet,
          onClose: (): void => {
            this.sheet = undefined;
          }
        })
      }

      ForEach(this.dialogs.shown, (request: DialogRequest) => {
        DialogHost({
          request: request,
          onConfirm: (text: string, second: string): void => {
            this.dialogs.confirm(request, text, second);
          },
          onCancel: (): void => {
            this.dialogs.cancel(request);
          }
        })
      }, (request: DialogRequest) => request.id.toString())

      // Held back while a sheet, dialog or the omnibox is up, so it never sits on top of one.
      if (this.pendingGallerySave !== undefined && !this.fullscreen && !this.siteInfo && this.sheet === undefined &&
        (this.overlayKind === OverlayKind.NONE || this.overlayKind === OverlayKind.DOWNLOADS) &&
        this.dialogs.shown.length === 0 && !this.nav.editing) {
        Column() {
          SaveToGalleryBar({
            target: this.pendingGallerySave,
            onDone: (record: DownloadRecord, saved: boolean, message: string): void => {
              if (saved) {
                this.downloads.markInGallery(record);
              }
              if (this.pendingGallerySave?.key === record.key) {
                this.pendingGallerySave = undefined;
              }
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

      ForEach(this.mayInterrupt() ? this.notices : [],
        (notice: Notice) => {
          Column() {
            NoticeBar({
              notice: notice,
              onClose: (): void => {
                this.notices = [];
              }
            })
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.End)
          .padding({ left: 12, right: 12, bottom: 78 })
          .hitTestBehavior(HitTestMode.None)
        }, (notice: Notice) => notice.id.toString())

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
}
