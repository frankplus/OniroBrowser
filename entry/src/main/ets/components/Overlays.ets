/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * In-page overlays: the menu, engine dialogs, find-in-page, omnibox
 * suggestions and toasts. Everything is drawn inside the browser window so
 * the shell never depends on system sub-windows.
 */
import { Suggestion, SuggestionKind } from '../common/Types';
import { DialogKind, DialogRequest } from '../model/DialogRequest';
import { SettingsKeys } from '../model/Settings';
import { Metrics, Theme } from '../common/Theme';
import { BrowserTab } from '../model/BrowserTab';
import { DownloadKind, Downloads } from '../common/Downloads';
import { DownloadRecord } from '../model/DownloadRecord';

@Component
export struct MenuSheet {
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @StorageProp(SettingsKeys.DESKTOP) desktopMode: boolean = false;
  @Prop bookmarked: boolean;
  @Prop canClose: boolean;
  @Prop hasPage: boolean;
  @Prop downloading: number;
  onDismiss: () => void = () => {};
  onNewTab: () => void = () => {};
  onToggleBookmark: () => void = () => {};
  onNewIncognitoTab: () => void = () => {};
  onShare: () => void = () => {};
  onDownloads: () => void = () => {};
  onBookmarks: () => void = () => {};
  onHistory: () => void = () => {};
  onFind: () => void = () => {};
  onToggleDesktop: () => void = () => {};
  onSettings: () => void = () => {};
  onCloseTab: () => void = () => {};

  @Builder
  quickAction(icon: Resource, label: string, tint: string, action: () => void) {
    Column({ space: 6 }) {
      Image(icon)
        .width(22)
        .height(22)
        .fillColor(tint)
      Text(label)
        .fontSize(11)
        .fontColor(Theme.of(this.isDark).textDim)
    }
    .layoutWeight(1)
    .onClick(() => {
      action();
    })
  }

  @Builder
  menuRow(id: string, icon: Resource, label: string, tint: string, action: () => void) {
    Row({ space: 14 }) {
      Image(icon)
        .width(20)
        .height(20)
        .fillColor(tint)
      Text(label)
        .fontSize(15)
        .fontColor(tint)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 13, bottom: 13 })
    .id(id)
    .onClick(() => {
      action();
    })
  }

  build() {
    Column() {
      Column()
        .layoutWeight(1)
        .width('100%')
        .backgroundColor(Theme.of(this.isDark).scrim)
        .onClick(() => {
          this.onDismiss();
        })

      Column() {
        Row()
          .width(38)
          .height(4)
          .borderRadius(2)
          .backgroundColor(Theme.of(this.isDark).border)
          .margin({ top: 8, bottom: 10 })

        Row() {
          this.quickAction(this.bookmarked ? $r('app.media.ic_star') : $r('app.media.ic_star_outline'),
            this.bookmarked ? 'Saved' : 'Bookmark',
            this.bookmarked ? '#F5A524' : Theme.of(this.isDark).text, (): void => {
              this.onToggleBookmark();
            })
          this.quickAction($r('app.media.ic_search'), 'Find', Theme.of(this.isDark).text, (): void => {
            this.onFind();
          })
          this.quickAction($r('app.media.ic_desktop'), this.desktopMode ? 'Mobile' : 'Desktop',
            this.desktopMode ? Theme.of(this.isDark).accent : Theme.of(this.isDark).text, (): void => {
              this.onToggleDesktop();
            })
          this.quickAction($r('app.media.ic_add'), 'New tab', Theme.of(this.isDark).text, (): void => {
            this.onNewTab();
          })
        }
        .width('100%')
        .padding({ top: 6, bottom: 14, left: 10, right: 10 })

        Divider()
          .color(Theme.of(this.isDark).border)
          .strokeWidth(0.5)

        this.menuRow('menuIncognito', $r('app.media.ic_incognito'), 'New incognito tab', Theme.of(this.isDark).text, (): void => {
          this.onNewIncognitoTab();
        })
        if (this.hasPage) {
          this.menuRow('menuShare', $r('app.media.ic_share'), 'Share page', Theme.of(this.isDark).text, (): void => {
            this.onShare();
          })
        }
        this.menuRow('menuBookmarks', $r('app.media.ic_bookmarks'), 'Bookmarks', Theme.of(this.isDark).text, (): void => {
          this.onBookmarks();
        })
        this.menuRow('menuHistory', $r('app.media.ic_history'), 'History', Theme.of(this.isDark).text, (): void => {
          this.onHistory();
        })
        this.menuRow('menuDownloads', $r('app.media.ic_download'),
          this.downloading > 0 ? 'Downloads (' + this.downloading + ' running)' : 'Downloads',
          Theme.of(this.isDark).text, (): void => {
            this.onDownloads();
          })
        this.menuRow('menuSettings', $r('app.media.ic_settings'), 'Settings', Theme.of(this.isDark).text, (): void => {
          this.onSettings();
        })
        if (this.canClose) {
          this.menuRow('menuCloseTab', $r('app.media.ic_close'), 'Close tab', Theme.of(this.isDark).danger, (): void => {
            this.onCloseTab();
          })
        }
        Blank().height(12)
      }
      .width('100%')
      .backgroundColor(Theme.of(this.isDark).surface)
      .borderRadius({ topLeft: 20, topRight: 20 })
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct DialogHost {
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  request: DialogRequest = new DialogRequest(DialogKind.MESSAGE, '', '', () => {}, () => {});
  @State promptText: string = '';
  @State secondText: string = '';
  onConfirm: (text: string, second: string) => void = () => {};
  onCancel: () => void = () => {};

  aboutToAppear(): void {
    this.promptText = this.request.defaultValue;
    this.secondText = this.request.secondValue;
  }

  build() {
    Column() {
      Column({ space: 12 }) {
        Text(this.request.title.length > 0 ? this.request.title : 'This page says')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.of(this.isDark).text)
          .width('100%')
        Text(this.request.message)
          .fontSize(14)
          .fontColor(Theme.of(this.isDark).textDim)
          .width('100%')
          .maxLines(8)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.request.kind === DialogKind.PROMPT) {
          TextInput({ text: this.promptText })
            .id('promptText')
            .height(38)
            .backgroundColor(Theme.of(this.isDark).surfaceAlt)
            .fontColor(Theme.of(this.isDark).text)
            .borderRadius(8)
            .onChange((value: string) => {
              this.promptText = value;
            })
        }

        if (this.request.kind === DialogKind.FORM) {
          TextInput({ text: this.promptText, placeholder: this.request.firstLabel })
            .id('formFirst')
            .height(42)
            .backgroundColor(Theme.of(this.isDark).surfaceAlt)
            .fontColor(Theme.of(this.isDark).text)
            .placeholderColor(Theme.of(this.isDark).textDim)
            .borderRadius(8)
            .onChange((value: string) => {
              this.promptText = value;
            })
          TextInput({ text: this.secondText, placeholder: this.request.secondLabel })
            .id('formSecond')
            .type(this.request.secret ? InputType.Password : InputType.Normal)
            .height(42)
            .backgroundColor(Theme.of(this.isDark).surfaceAlt)
            .fontColor(Theme.of(this.isDark).text)
            .placeholderColor(Theme.of(this.isDark).textDim)
            .borderRadius(8)
            .onChange((value: string) => {
              this.secondText = value;
            })
        }

        Row({ space: 10 }) {
          if (this.request.kind !== DialogKind.MESSAGE) {
            Text(this.request.cancelLabel)
              .fontSize(15)
              .fontColor(Theme.of(this.isDark).textDim)
              .padding(10)
              .onClick(() => {
                this.onCancel();
              })
          }
          Text(this.request.confirmLabel)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.of(this.isDark).accent)
            .padding(10)
            .onClick(() => {
              this.onConfirm(this.promptText, this.secondText);
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
      }
      .width('86%')
      .padding(20)
      .backgroundColor(Theme.of(this.isDark).surface)
      .borderRadius(18)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(Theme.of(this.isDark).scrim)
  }
}

@Component
export struct FindBar {
  @ObjectLink tab: BrowserTab;
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @State query: string = '';
  onSearch: (text: string) => void = () => {};
  onNext: (forward: boolean) => void = () => {};
  onClose: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      TextInput({ text: this.query, placeholder: 'Find in page' })
        .layoutWeight(1)
        .height(36)
        .backgroundColor(Theme.of(this.isDark).surfaceAlt)
        .fontColor(Theme.of(this.isDark).text)
        .placeholderColor(Theme.of(this.isDark).textDim)
        .borderRadius(18)
        .onChange((value: string) => {
          this.query = value;
          this.onSearch(value);
        })

      Text(this.tab.matchCount > 0 ? this.tab.matchIndex + '/' + this.tab.matchCount : '0/0')
        .fontSize(12)
        .fontColor(Theme.of(this.isDark).textDim)

      Image($r('app.media.ic_up'))
        .width(20)
        .height(20)
        .fillColor(Theme.of(this.isDark).text)
        .onClick(() => {
          this.onNext(false);
        })
      Image($r('app.media.ic_down'))
        .width(20)
        .height(20)
        .fillColor(Theme.of(this.isDark).text)
        .onClick(() => {
          this.onNext(true);
        })
      Image($r('app.media.ic_close'))
        .width(18)
        .height(18)
        .fillColor(Theme.of(this.isDark).textDim)
        .onClick(() => {
          this.onClose();
        })
    }
    .width('100%')
    .height(48)
    .padding({ left: 14, right: 14 })
    .backgroundColor(Theme.of(this.isDark).chrome)
    .border({ width: { bottom: 0.5 }, color: Theme.of(this.isDark).border })
  }
}

@Component
export struct SuggestionList {
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @Prop suggestions: Suggestion[];
  onPick: (suggestion: Suggestion) => void = () => {};

  private iconFor(kind: SuggestionKind): Resource {
    if (kind === SuggestionKind.HISTORY) {
      return $r('app.media.ic_history');
    }
    if (kind === SuggestionKind.BOOKMARK) {
      return $r('app.media.ic_bookmarks');
    }
    if (kind === SuggestionKind.DIRECT) {
      return $r('app.media.ic_globe');
    }
    return $r('app.media.ic_search');
  }

  build() {
    List() {
      ForEach(this.suggestions, (item: Suggestion) => {
        ListItem() {
          Row({ space: 12 }) {
            Image(this.iconFor(item.kind))
              .width(18)
              .height(18)
              .fillColor(Theme.of(this.isDark).textDim)
            Column({ space: 2 }) {
              Text(item.title)
                .fontSize(15)
                .fontColor(Theme.of(this.isDark).text)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
              if (item.subtitle.length > 0) {
                Text(item.subtitle)
                  .fontSize(12)
                  .fontColor(Theme.of(this.isDark).textDim)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 11, bottom: 11 })
          .onClick(() => {
            this.onPick(item);
          })
        }
      }, (item: Suggestion, index: number) => item.kind.toString() + '-' + item.target + '-' + index)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.of(this.isDark).bg)
    .scrollBar(BarState.Off)
  }
}

@Component
export struct Toast {
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @Prop message: string;

  build() {
    Column() {
      Text(this.message)
        .fontSize(13)
        .fontColor('#FFFFFF')
        .padding({ left: 16, right: 16, top: 10, bottom: 10 })
        .backgroundColor('#CC1F2329')
        .borderRadius(Metrics.RADIUS)
        .maxLines(2)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}

/**
 * Offers a freshly downloaded picture or video to the gallery. The SaveButton
 * is a security component: the system draws it and only a real tap on it grants
 * the app the short-lived permission that lets the media library accept the
 * file, so this cannot be replaced with an ordinary Button.
 */
@Component
export struct SaveToGalleryBar {
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @ObjectLink target: DownloadRecord;
  @State private busy: boolean = false;
  /** Told which file, whether it is in the gallery now, and what to say. */
  onDone: (record: DownloadRecord, saved: boolean, message: string) => void = () => {};
  onDismiss: () => void = () => {};

  build() {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(Downloads.kindOf(this.target.name) === DownloadKind.VIDEO ? 'Video downloaded' : 'Picture downloaded')
          .fontSize(13)
          .fontColor(Theme.of(this.isDark).text)
        Text(this.target.name)
          .fontSize(11)
          .fontColor(Theme.of(this.isDark).textDim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SaveButton({ icon: SaveIconStyle.FULL_FILLED, text: SaveDescription.SAVE_TO_GALLERY,
        buttonType: ButtonType.Capsule })
        .enabled(!this.busy)
        .onClick((event: ClickEvent, result: SaveButtonOnClickResult) => {
          if (this.busy) {
            return;
          }
          if (result !== SaveButtonOnClickResult.SUCCESS) {
            this.onDone(this.target, false, 'Could not get permission to save');
            return;
          }
          this.busy = true;
          // The next picture may take over the bar before this one is saved.
          const record: DownloadRecord = this.target;
          Downloads.saveToGallery(record.path).then((saved: boolean) => {
            this.busy = false;
            this.onDone(record, saved, saved ? 'Saved to Gallery' : 'Could not save to Gallery');
          }).catch(() => {
            this.busy = false;
            this.onDone(record, false, 'Could not save to Gallery');
          });
        })

      Text('✕')
        .fontSize(16)
        .fontColor(Theme.of(this.isDark).textDim)
        .padding(6)
        .onClick(() => this.onDismiss())
    }
    .width('100%')
    .padding({ left: 14, right: 10, top: 10, bottom: 10 })
    .backgroundColor(Theme.of(this.isDark).surface)
    .borderRadius(Metrics.RADIUS)
    .shadow({ radius: 12, color: '#33000000', offsetY: 2 })
  }
}
