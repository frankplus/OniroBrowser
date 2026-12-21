/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { BusinessError } from '@kit.BasicServicesKit';
import { DownloadController } from '../controller/DownloadController';
import { DownloadRecord, DownloadState } from '../model/DownloadRecord';
import { SettingsKeys } from '../model/Settings';
import { SheetAction, SheetModel } from '../model/Sheet';
import { DownloadPlace, Downloads } from '../common/Downloads';
import { External } from '../common/External';
import { Logger } from '../common/Logger';
import { Theme } from '../common/Theme';
import { OverlayHeader } from './Chrome';

@Component
struct DownloadRow {
  @ObjectLink record: DownloadRecord;
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  onPause: (record: DownloadRecord) => void = () => {};
  onResume: (record: DownloadRecord) => void = () => {};
  onOpen: (record: DownloadRecord) => void = () => {};
  onMenu: (record: DownloadRecord) => void = () => {};

  build() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text(this.record.name)
          .fontSize(15)
          .fontColor(Theme.of(this.isDark).text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .ellipsisMode(EllipsisMode.CENTER)
          .width('100%')
        if (this.record.isActive()) {
          Progress({ value: Math.max(0, this.record.percent()), total: 100, type: ProgressType.Linear })
            .color(this.record.state === DownloadState.PAUSED ? Theme.of(this.isDark).textDim :
              Theme.of(this.isDark).accent)
            .width('100%')
        }
        Text(this.record.status())
          .fontSize(12)
          .fontColor(this.record.state === DownloadState.FAILED ? Theme.of(this.isDark).danger :
            Theme.of(this.isDark).textDim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.record.state === DownloadState.RUNNING) {
        Image($r('app.media.ic_pause'))
          .width(24)
          .height(24)
          .fillColor(Theme.of(this.isDark).text)
          .accessibilityText('Pause')
          .id('downloadPause')
          .onClick(() => {
            this.onPause(this.record);
          })
      } else if (this.record.state !== DownloadState.DONE) {
        Image(this.record.state === DownloadState.PAUSED ? $r('app.media.ic_play') : $r('app.media.ic_reload'))
          .width(24)
          .height(24)
          .fillColor(Theme.of(this.isDark).text)
          .accessibilityText(this.record.state === DownloadState.PAUSED ? 'Resume' : 'Try again')
          .id('downloadResume')
          .onClick(() => {
            this.onResume(this.record);
          })
      }
      Image($r('app.media.ic_more'))
        .width(22)
        .height(22)
        .fillColor(Theme.of(this.isDark).textDim)
        .accessibilityText('More')
        .id('downloadMore')
        .onClick(() => {
          this.onMenu(this.record);
        })
    }
    .width('100%')
    .padding({ left: 16, right: 12, top: 12, bottom: 12 })
    .onClick(() => {
      this.onOpen(this.record);
    })
  }
}

@Component
export struct DownloadsView {
  @ObjectLink downloads: DownloadController;
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  onSheet: (sheet: SheetModel) => void = () => {};
  onGallery: (record: DownloadRecord) => void = () => {};
  onToast: (message: string) => void = () => {};
  onClose: () => void = () => {};

  private open(record: DownloadRecord): void {
    if (record.state !== DownloadState.DONE || record.missing) {
      return;
    }
    if (record.place === DownloadPlace.STAGED) {
      this.onGallery(record);
      return;
    }
    if (record.place === DownloadPlace.GALLERY) {
      this.onToast('This one is in your Gallery');
      return;
    }
    External.openFile(record.path).then((opened: boolean) => {
      if (!opened) {
        this.onToast('No app can open this file');
      }
    });
  }

  private menu(record: DownloadRecord): void {
    const actions: SheetAction[] = [];
    const hasFile: boolean = record.state === DownloadState.DONE && !record.missing &&
      record.place !== DownloadPlace.GALLERY;
    if (hasFile) {
      if (record.place === DownloadPlace.STAGED) {
        actions.push(new SheetAction($r('app.media.ic_image'), 'Save to Gallery', (): void => this.onGallery(record)));
      }
      actions.push(new SheetAction($r('app.media.ic_open'), 'Open with another app', (): void => {
        External.openFile(record.path).then((opened: boolean) => {
          if (!opened) {
            this.onToast('No app can open this file');
          }
        });
      }));
      actions.push(new SheetAction($r('app.media.ic_download'), 'Save a copy to…', (): void => {
        External.saveCopy(record.path, record.name).then((saved: boolean | undefined) => {
          if (saved !== undefined) {
            this.onToast(saved ? 'Copy saved' : 'The copy could not be saved');
          }
        });
      }));
      actions.push(new SheetAction($r('app.media.ic_share'), 'Share', (): void => {
        External.shareFile(record.path).then((shared: boolean) => {
          if (!shared) {
            this.onToast('No app to share with');
          }
        });
      }));
    }
    if (record.url.length > 0) {
      actions.push(new SheetAction($r('app.media.ic_copy'), 'Copy download link', (): void => {
        External.copy(record.url).then(() => {
          this.onToast('Link copied');
        }).catch((err: BusinessError) => {
          Logger.warn('copy: ' + err.message);
        });
      }));
    }
    if (record.state !== DownloadState.DONE) {
      actions.push(new SheetAction($r('app.media.ic_close'), 'Cancel download', (): void => {
        this.downloads.remove(record);
      }, true));
    } else {
      if (!hasFile || !Downloads.onlyInBrowser(record.place)) {
        actions.push(new SheetAction($r('app.media.ic_close'), 'Remove from list', (): void => {
          this.downloads.remove(record);
        }));
      }
      if (hasFile) {
        actions.push(new SheetAction($r('app.media.ic_delete'), 'Delete file', (): void => {
          this.downloads.deleteFile(record);
        }, true));
      }
    }
    this.onSheet(new SheetModel(record.name, actions));
  }

  build() {
    Column() {
      OverlayHeader({
        title: 'Downloads',
        onClose: (): void => {
          this.onClose();
        }
      })

      if (this.downloads.items.length === 0) {
        Column({ space: 8 }) {
          Image($r('app.media.ic_download'))
            .width(32)
            .height(32)
            .fillColor(Theme.of(this.isDark).border)
          Text('No downloads yet')
            .fontSize(14)
            .fontColor(Theme.of(this.isDark).textDim)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.downloads.items, (record: DownloadRecord) => {
            ListItem() {
              DownloadRow({
                record: record,
                onPause: (item: DownloadRecord): void => this.downloads.pause(item),
                onResume: (item: DownloadRecord): void => {
                  this.downloads.resume(item);
                },
                onOpen: (item: DownloadRecord): void => this.open(item),
                onMenu: (item: DownloadRecord): void => this.menu(item)
              })
            }
          }, (record: DownloadRecord) => record.key.toString())
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.of(this.isDark).bg)
  }
}
