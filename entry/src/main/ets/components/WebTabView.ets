/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Renders the Web component of one tab and maps every engine callback onto
 * shell state (title, progress, history, dialogs, downloads, permissions).
 */
import { webview } from '@kit.ArkWeb';
import { abilityAccessCtrl, common, PermissionRequestResult, Permissions } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { BrowserTab } from '../model/BrowserTab';
import { DialogKind, DialogRequest } from '../model/DialogRequest';
import { PageMenu } from '../model/PageMenu';
import { PageSecurity } from '../model/PageSecurity';
import { Settings, SettingsKeys } from '../model/Settings';
import { Notice } from '../model/Sheet';
import { SiteDecision, SiteKind, SitePermissions } from '../model/SitePermissions';
import { DownloadController } from '../controller/DownloadController';
import { Theme } from '../common/Theme';
import { External } from '../common/External';
import { UrlUtils } from '../common/UrlUtils';
import { UserAgent } from '../common/UserAgent';
import { Logger } from '../common/Logger';

@Component
export struct WebTabView {
  @ObjectLink tab: BrowserTab;
  @Prop @Watch('onActiveChanged') active: boolean;
  @StorageProp(SettingsKeys.JS) jsEnabled: boolean = true;
  @StorageProp(SettingsKeys.DESKTOP) @Watch('onDesktopChanged') desktopMode: boolean = false;
  @StorageProp(SettingsKeys.TEXT_ZOOM) textZoom: number = 100;
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  onVisit: (url: string, title: string) => void = () => {};
  onAddress: (url: string) => void = () => {};
  onDialog: (request: DialogRequest) => void = () => {};
  onToast: (message: string) => void = () => {};
  onNewWindow: (targetUrl: string) => webview.WebviewController = () => new webview.WebviewController();
  onWindowExit: (tabId: number) => void = () => {};
  onActivateRequest: (tabId: number) => void = () => {};
  onPageMenu: (menu: PageMenu) => void = () => {};
  /** Open an address in a new tab of the same kind, in front. */
  onOpenTab: (url: string) => void = () => {};
  onNotice: (notice: Notice) => void = () => {};
  onFullscreen: (on: boolean, landscape: boolean) => void = () => {};
  private askingOtherApp: boolean = false;

  onActiveChanged(): void {
    if (!this.tab.attached) {
      return;
    }
    try {
      if (this.active) {
        this.tab.controller.onActive();
      } else {
        this.tab.controller.onInactive();
      }
    } catch (err) {
      Logger.warn('onActive toggle failed: ' + (err as BusinessError).message);
    }
  }

  onDesktopChanged(): void {
    if (!this.tab.attached) {
      return;
    }
    try {
      this.tab.controller.setCustomUserAgent(UserAgent.current(this.desktopMode));
      this.tab.reload();
    } catch (err) {
      Logger.warn('user agent switch failed: ' + (err as BusinessError).message);
    }
  }

  private applyControllerSettings(): void {
    const tab: BrowserTab = this.tab;
    tab.attached = true;
    try {
      tab.controller.setCustomUserAgent(UserAgent.current(this.desktopMode));
      tab.controller.setDownloadDelegate(DownloadController.shared().delegateFor(tab.incognito));
    } catch (err) {
      Logger.warn('controller setup: ' + (err as BusinessError).message);
    }
    if (tab.pendingUrl.length > 0) {
      const pending: string = tab.pendingUrl;
      tab.pendingUrl = '';
      tab.navigate(pending);
    }
  }

  /** Answer a site's request from what the user decided before, or ask and remember the answer. */
  private askSite(origin: string, kinds: SiteKind[], question: string, grant: () => void, deny: () => void): void {
    const site: string = UrlUtils.origin(origin);
    const known: SiteDecision = SitePermissions.decide(site, kinds, this.tab.incognito);
    if (known === SiteDecision.BLOCK) {
      deny();
      return;
    }
    const allow: () => void = (): void => this.requestSystemPermissions(kinds, grant, deny);
    if (known === SiteDecision.ALLOW) {
      allow();
      return;
    }
    const remember: (decision: SiteDecision) => void = (decision: SiteDecision): void => {
      if (this.tab.incognito) {
        return;
      }
      for (const kind of kinds) {
        SitePermissions.set(site, kind, decision);
      }
    };
    if (kinds.length > 0 && kinds.every((kind: SiteKind) => kind === SiteKind.SENSORS)) {
      // Asked for on arrival, mostly to recognise the device. The site panel can allow it.
      remember(SiteDecision.BLOCK);
      deny();
      return;
    }
    const request: DialogRequest = new DialogRequest(DialogKind.PERMISSION, UrlUtils.shortHost(origin), question,
      () => {
        remember(SiteDecision.ALLOW);
        allow();
      },
      () => {
        remember(SiteDecision.BLOCK);
        deny();
      }, '', 'Allow', 'Block');
    request.dismiss = deny;
    this.onDialog(request);
  }

  /** A site can only use what the system lets the browser use. */
  private requestSystemPermissions(kinds: SiteKind[], granted: () => void, denied: () => void): void {
    const needed: Permissions[] = [];
    for (const kind of kinds) {
      if (kind === SiteKind.CAMERA) {
        needed.push('ohos.permission.CAMERA');
      } else if (kind === SiteKind.MICROPHONE) {
        needed.push('ohos.permission.MICROPHONE');
      } else if (kind === SiteKind.LOCATION) {
        needed.push('ohos.permission.APPROXIMATELY_LOCATION', 'ohos.permission.LOCATION');
      }
    }
    if (needed.length === 0) {
      granted();
      return;
    }
    const context = AppStorage.get<common.UIAbilityContext>('abilityContext');
    if (context === undefined) {
      denied();
      return;
    }
    const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
    atManager.requestPermissionsFromUser(context, needed).then((result: PermissionRequestResult) => {
      // Approximate location without the precise one is an answer sites can use.
      const refused: boolean = kinds.includes(SiteKind.LOCATION) ? result.authResults[0] !== 0 :
        result.authResults.some((code: number) => code !== 0);
      if (refused) {
        this.onToast('The browser has no permission for this. You can change that in the system settings.');
        denied();
      } else {
        granted();
      }
    }).catch((err: BusinessError) => {
      Logger.warn('permission request failed: ' + err.message);
      denied();
    });
  }

  /** A link the engine cannot open. The user decides, and one question at a time is enough. */
  private offerOtherApp(url: string): void {
    if (this.askingOtherApp) {
      return;
    }
    this.askingOtherApp = true;
    const site: string = UrlUtils.shortHost(this.tab.url);
    this.onDialog(new DialogRequest(DialogKind.CONFIRM, 'Open another app?',
      (site.length > 0 ? site : 'This page') + ' wants to open this link in another app:\n' +
        (url.length > 200 ? url.substring(0, 200) + '…' : url),
      () => {
        this.askingOtherApp = false;
        External.openLink(url).then((opened: boolean) => {
          const fallback: string = opened ? '' : UrlUtils.intentFallback(url);
          if (fallback.length > 0) {
            this.tab.navigate(fallback);
          } else if (!opened) {
            this.onToast('No app can open this link');
          }
        });
      },
      () => {
        this.askingOtherApp = false;
      }, '', 'Open', 'Cancel'));
  }

  private signIn(host: string, realm: string, handler: HttpAuthHandler): void {
    const warning: string = UrlUtils.scheme(this.tab.url) === 'http' ?
      '\nThe connection is not secure, so others on the network can read the password.' : '';
    const request: DialogRequest = DialogRequest.form('Sign in to ' + host,
      (realm.length > 0 ? 'The site says: "' + realm + '"' : 'This site asks for a user name and password.') + warning,
      'Sign in', 'User name', '', 'Password', '',
      (user: string, password: string) => {
        handler.confirm(user, password);
      },
      () => handler.cancel());
    request.secret = true;
    this.onDialog(request);
  }

  private popupBlocked(targetUrl: string): void {
    const site: string = UrlUtils.origin(this.tab.url);
    Logger.info('blocked a pop-up the user did not ask for');
    if (SitePermissions.get(site, SiteKind.POPUPS) === SiteDecision.BLOCK) {
      return;
    }
    const incognito: boolean = this.tab.incognito;
    this.onNotice(new Notice('Pop-up blocked on ' + UrlUtils.shortHost(site),
      incognito || site.length === 0 ? 'Open' : 'Always allow', () => {
        if (!incognito) {
          SitePermissions.set(site, SiteKind.POPUPS, SiteDecision.ALLOW);
        }
        if (UrlUtils.externalUrl(targetUrl).length > 0) {
          this.onOpenTab(targetUrl);
        }
      }));
  }

  /** Copy and paste stay with the system; these two know what the browser is. */
  private textMenu: EditMenuOptions = {
    onCreateMenu: (items: Array<TextMenuItem>): Array<TextMenuItem> => {
      // No translation service comes with the system, so its entry would do nothing.
      const kept: Array<TextMenuItem> = items.filter((item: TextMenuItem) =>
        !item.id.equals(TextMenuItemId.SEARCH) && !item.id.equals(TextMenuItemId.SHARE) &&
          !item.id.equals(TextMenuItemId.TRANSLATE));
      const own: Array<TextMenuItem> = [
        { content: 'Search', id: TextMenuItemId.of('oniro_search') },
        { content: 'Share', id: TextMenuItemId.of('oniro_share') }
      ];
      const copy: number = kept.findIndex((item: TextMenuItem) => item.id.equals(TextMenuItemId.COPY));
      return kept.slice(0, copy + 1).concat(own, kept.slice(copy + 1));
    },
    onMenuItemClick: (item: TextMenuItem): boolean => {
      const search: boolean = item.id.equals(TextMenuItemId.of('oniro_search'));
      if (!search && !item.id.equals(TextMenuItemId.of('oniro_share'))) {
        return false;
      }
      this.tab.selectedText().then((text: string) => {
        if (text.length === 0) {
          this.onToast('The selected text could not be read');
        } else if (search) {
          this.onOpenTab(Settings.engine().searchUrl(text));
        } else {
          External.shareText(text, this.tab.label()).then((message: string) => {
            if (message.length > 0) {
              this.onToast(message);
            }
          });
        }
      });
      return true;
    }
  };

  private static certificateProblem(error: SslError): string {
    switch (error) {
      case SslError.HostMismatch:
        return 'was issued for a different site';
      case SslError.DateInvalid:
        return 'has expired or is not valid yet';
      case SslError.Untrusted:
        return 'was issued by an authority this device does not trust';
      default:
        return 'is not valid';
    }
  }

  build() {
    Stack() {
      if (this.tab.alive) {
        // In the default mode the page has a surface of its own, and the system's
        // render_service never frees its buffers: some 30 MB per tab until a reboot.
        Web({
          src: this.tab.initialUrl,
          controller: this.tab.controller,
          renderMode: RenderMode.SYNC_RENDER,
          incognitoMode: this.tab.incognito
        })
          .width('100%')
          .height('100%')
          .javaScriptAccess(this.jsEnabled)
          .domStorageAccess(true)
          .databaseAccess(true)
          // Web pages and links have no business in the browser's own files.
          .fileAccess(false)
          .imageAccess(true)
          .onlineImageAccess(true)
          .geolocationAccess(true)
          .zoomAccess(true)
          .metaViewport(true)
          .mediaPlayGestureAccess(true)
          .multiWindowAccess(true)
          .allowWindowOpenMethod(true)
          .horizontalScrollBarAccess(false)
          .verticalScrollBarAccess(true)
          .mixedMode(MixedMode.Compatible)
          .cacheMode(CacheMode.Default)
          .textZoomRatio(this.textZoom)
          .darkMode(this.isDark ? WebDarkMode.On : WebDarkMode.Off)
          .forceDarkAccess(this.isDark)
          .editMenuOptions(this.textMenu)
          .onControllerAttached(() => {
            this.applyControllerSettings();
          })
          .onPageBegin((event) => {
            if (this.tab.isHome) {
              // Left behind by the start page, which has no address.
              return;
            }
            if (DownloadController.shared().isFetching(event.url)) {
              // A download that breaks off is reported as a page that failed; the page is still there.
              return;
            }
            this.tab.loading = true;
            this.tab.verdict = PageSecurity.NONE;
            this.tab.errorText = '';
            if (UrlUtils.isHome(event.url)) {
              return;
            }
            this.tab.url = event.url;
            this.tab.isHome = false;
          })
          .onPageVisible((event) => {
            // The engine has settled on the page; a heavy one takes long to end.
            if (!UrlUtils.isHome(event.url)) {
              this.tab.syncNavState();
            }
          })
          .onProgressChange((event) => {
            this.tab.progress = event.newProgress;
          })
          .onPageEnd((event) => {
            this.tab.loading = false;
            this.tab.progress = 100;
            if (UrlUtils.isHome(event.url) || this.tab.isHome) {
              return;
            }
            this.tab.url = event.url;
            this.tab.syncNavState();
            try {
              const title: string = this.tab.controller.getTitle();
              if (title.length > 0) {
                this.tab.title = title;
              }
            } catch (err) {
              Logger.warn('getTitle: ' + (err as BusinessError).message);
            }
            if (this.tab.errorText.length === 0) {
              this.onVisit(event.url, this.tab.title);
            }
          })
          .onTitleReceive((event) => {
            if (event.title.length > 0) {
              this.tab.title = event.title;
            }
          })
          .onFaviconReceived((event) => {
            this.tab.favicon = event.favicon;
          })
          .onNavigationEntryCommitted((details) => {
            // Raised for frames too, and an advertisement must not name the page. Covers an
            // address the page changes without loading, which onPageBegin does not report.
            if (details.isMainFrame && !this.tab.isHome && !UrlUtils.isHome(details.url)) {
              this.tab.url = details.url;
              this.onAddress(details.url);
            }
            this.tab.syncNavState();
          })
          .onErrorReceive((event) => {
            if (event.request.isMainFrame() && !DownloadController.shared().isFetching(event.request.getRequestUrl())) {
              this.tab.errorText = event.error.getErrorInfo() + ' (' + event.error.getErrorCode() + ')';
              this.tab.loading = false;
            }
          })
          .onLoadIntercept((event) => {
            const url: string = event.data.getRequestUrl();
            if (!UrlUtils.isForOtherApp(url)) {
              return false;
            }
            // Frames inside a page, often advertisements, may only ask after a tap.
            if (event.data.isMainFrame() || event.data.isRequestGesture()) {
              this.offerOtherApp(url);
            }
            return true;
          })
          .onHttpAuthRequest((event) => {
            this.signIn(event.host, event.realm, event.handler);
            return true;
          })
          .onFullScreenEnter((event) => {
            this.tab.leaveFullscreen = (): void => event.handler.exitFullScreen();
            // Without a size it is not a video; then the page keeps the way the phone is held.
            const width: number = event.videoWidth ?? 0;
            this.onFullscreen(true, width > 0 && width > (event.videoHeight ?? 0));
          })
          .onFullScreenExit(() => {
            this.tab.leaveFullscreen = undefined;
            this.onFullscreen(false, false);
          })
          .onRenderExited(() => {
            this.tab.loading = false;
            if (this.tab.sleeping) {
              // Expected: the shell released this background tab's renderer.
              return;
            }
            this.tab.errorText = 'The page stopped responding and was closed.';
          })
          .onAlert((event) => {
            this.onDialog(new DialogRequest(DialogKind.MESSAGE, UrlUtils.shortHost(event.url), event.message,
              () => event.result.handleConfirm(), () => event.result.handleConfirm()));
            return true;
          })
          .onConfirm((event) => {
            this.onDialog(new DialogRequest(DialogKind.CONFIRM, UrlUtils.shortHost(event.url), event.message,
              () => event.result.handleConfirm(), () => event.result.handleCancel()));
            return true;
          })
          .onPrompt((event) => {
            this.onDialog(new DialogRequest(DialogKind.PROMPT, UrlUtils.shortHost(event.url), event.message,
              (text: string) => event.result.handlePromptConfirm(text), () => event.result.handleCancel(),
              event.value));
            return true;
          })
          .onBeforeUnload((event) => {
            this.onDialog(new DialogRequest(DialogKind.CONFIRM, 'Leave this page?', event.message,
              () => event.result.handleConfirm(), () => event.result.handleCancel(), '', 'Leave', 'Stay'));
            return true;
          })
          .onSslErrorEvent((event) => {
            if (!event.isMainFrame) {
              // The user can only judge the site in the address bar.
              event.handler.handleCancel();
              return;
            }
            const url: string = event.url;
            this.onDialog(new DialogRequest(DialogKind.SSL, 'Connection is not private',
              'The certificate of ' + UrlUtils.shortHost(url) + ' ' + WebTabView.certificateProblem(event.error) +
                '. Somebody may be posing as the site to read what you send. Continue only if you know why.',
              () => event.handler.handleConfirm(), () => event.handler.handleCancel(), '', 'Continue', 'Go back'));
          })
          .onDataResubmitted((event) => {
            // Raised when a page that came from a form is loaded again, also when its tab wakes.
            this.onDialog(new DialogRequest(DialogKind.CONFIRM, 'Send the form again?',
              'This page is the result of a form. Loading it again repeats what the form did.',
              () => event.handler.resend(), () => event.handler.cancel(), '', 'Send again', 'Cancel'));
          })
          .onPermissionRequest((event) => {
            const origin: string = event.request.getOrigin();
            const resources: Array<string> = event.request.getAccessibleResource();
            const kinds: SiteKind[] = [];
            for (const resource of resources) {
              const kind: SiteKind | undefined = SitePermissions.kindOf(resource);
              if (kind !== undefined) {
                kinds.push(kind);
              }
            }
            this.askSite(origin, kinds, 'Allow access to ' + WebTabView.describeResources(resources) + '?',
              () => event.request.grant(resources), () => event.request.deny());
          })
          .onGeolocationShow((event) => {
            this.askSite(event.origin, [SiteKind.LOCATION], 'Share your location with this site?',
              () => event.geolocation.invoke(event.origin, true, false),
              () => event.geolocation.invoke(event.origin, false, false));
          })
          .onDownloadStart((event) => {
            Logger.info('legacy download start: ' + event.url);
          })
          .onSearchResultReceive((event) => {
            // The engine reports a 0-based ordinal only for the initial
            // search, so the shell keeps the visible position itself.
            this.tab.matchCount = event.numberOfMatches;
            if (event.numberOfMatches === 0) {
              this.tab.matchIndex = 0;
            } else if (this.tab.matchIndex === 0 || this.tab.matchIndex > event.numberOfMatches) {
              this.tab.matchIndex = 1;
            }
          })
          .onContextMenuShow((event) => {
            const link: string = event.param.getLinkUrl();
            const picture: string = event.param.getMediaType() === ContextMenuMediaType.Image ?
              event.param.getSourceUrl() : '';
            if (link.length === 0 && picture.length === 0) {
              // Selected text and input fields stay with the engine.
              return false;
            }
            this.onPageMenu(new PageMenu(link, picture, () => event.result.copyImage(),
              () => event.result.closeContextMenu()));
            return true;
          })
          .onWindowNew((event) => {
            if (!event.isUserTrigger &&
              SitePermissions.get(UrlUtils.origin(this.tab.url), SiteKind.POPUPS) !== SiteDecision.ALLOW) {
              // The page stays blocked until it gets an answer; null means no window.
              event.handler.setWebController(null);
              this.popupBlocked(event.targetUrl);
              return;
            }
            if (UrlUtils.isForOtherApp(event.targetUrl)) {
              // There will be no page to show in that window.
              event.handler.setWebController(null);
              this.offerOtherApp(event.targetUrl);
              return;
            }
            event.handler.setWebController(this.onNewWindow(event.targetUrl));
          })
          .onWindowExit(() => {
            this.onWindowExit(this.tab.id);
          })
          .onActivateContent(() => {
            this.onActivateRequest(this.tab.id);
          })
      }

      if (this.tab.errorText.length > 0) {
        this.errorCard()
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  errorCard() {
    Column({ space: 14 }) {
      Text('⚠')
        .fontSize(40)
        .fontColor(Theme.of(this.isDark).textDim)
      Text('This page could not be loaded')
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.of(this.isDark).text)
      Text(UrlUtils.pretty(this.tab.url))
        .fontSize(13)
        .fontColor(Theme.of(this.isDark).textDim)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.tab.errorText)
        .fontSize(12)
        .fontColor(Theme.of(this.isDark).textDim)
        .maxLines(3)
        .textAlign(TextAlign.Center)
      Button('Try again')
        .backgroundColor(Theme.of(this.isDark).accent)
        .fontColor('#FFFFFF')
        .height(38)
        .onClick(() => {
          this.tab.errorText = '';
          this.tab.reload();
        })
    }
    .width('100%')
    .height('100%')
    .padding(28)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(Theme.of(this.isDark).bg)
  }

  static describeResources(resources: Array<string>): string {
    const names: string[] = [];
    for (const resource of resources) {
      if (resource === 'TYPE_VIDEO_CAPTURE') {
        names.push('the camera');
      } else if (resource === 'TYPE_AUDIO_CAPTURE') {
        names.push('the microphone');
      } else if (resource === 'TYPE_SENSOR') {
        names.push('motion sensors');
      } else if (resource === 'TYPE_MIDI_SYSEX') {
        names.push('MIDI devices');
      }
    }
    return names.length > 0 ? names.join(' and ') : 'a device capability';
  }
}
