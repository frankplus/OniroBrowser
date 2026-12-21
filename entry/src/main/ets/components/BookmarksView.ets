/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { BookmarkEntry, BookmarkFolder, ROOT_FOLDER } from '../common/Types';
import { BookmarkFile, BookmarkNode } from '../model/BookmarkFile';
import { BookmarkStore } from '../model/BookmarkStore';
import { DialogKind, DialogRequest } from '../model/DialogRequest';
import { SettingsKeys } from '../model/Settings';
import { SheetAction, SheetModel } from '../model/Sheet';
import { External } from '../common/External';
import { Theme } from '../common/Theme';
import { UrlUtils } from '../common/UrlUtils';
import { OverlayHeader, SiteRow } from './Chrome';

@Component
export struct BookmarksView {
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @State entries: BookmarkEntry[] = [];
  @State folders: BookmarkFolder[] = [];
  /** Folder on screen. The shell owns it, because Back goes up a level first. */
  @Link folderId: number;
  onOpen: (url: string) => void = () => {};
  onOpenNewTab: (url: string) => void = () => {};
  onSheet: (sheet: SheetModel) => void = () => {};
  onDialog: (request: DialogRequest) => void = () => {};
  onToast: (message: string) => void = () => {};
  onChanged: () => void = () => {};
  onClose: () => void = () => {};

  aboutToAppear(): void {
    this.reload();
  }

  private async reload(): Promise<void> {
    this.folders = await BookmarkStore.folders();
    this.entries = await BookmarkStore.all();
    this.onChanged();
  }

  private folder(id: number): BookmarkFolder | undefined {
    return this.folders.find((item: BookmarkFolder) => item.id === id);
  }

  private count(id: number): string {
    const inside: number = this.entries.filter((item: BookmarkEntry) => item.folderId === id).length +
      this.folders.filter((item: BookmarkFolder) => item.parentId === id).length;
    return inside === 1 ? '1 item' : inside + ' items';
  }

  private askForFolder(title: string, start: string, label: string, done: (name: string) => Promise<void>): void {
    this.onDialog(new DialogRequest(DialogKind.PROMPT, title, 'Folder name', (text: string) => {
      if (text.trim().length > 0) {
        done(text.trim()).then(() => this.reload());
      }
    }, () => {}, start, label));
  }

  private newFolder(): void {
    this.askForFolder('New folder', '', 'Create', async (name: string): Promise<void> => {
      await BookmarkStore.addFolder(name, this.folderId);
    });
  }

  private headerMenu(): void {
    this.onSheet(new SheetModel('Bookmarks', [
      new SheetAction($r('app.media.ic_folder'), 'New folder', (): void => this.newFolder()),
      new SheetAction($r('app.media.ic_download'), 'Import from a file', (): void => {
        this.importFile();
      }),
      new SheetAction($r('app.media.ic_upload'), 'Export to a file', (): void => {
        this.exportFile();
      })
    ]));
  }

  private async importFile(): Promise<void> {
    const html: string | undefined = await External.readPickedText(['.html,.htm']);
    if (html === undefined) {
      return;
    }
    const nodes: BookmarkNode[] = BookmarkFile.parse(html, Date.now());
    if (nodes.length === 0) {
      this.onToast('No bookmarks found in this file');
      return;
    }
    const added: number = await BookmarkStore.importTree(nodes);
    await this.reload();
    if (added === 0) {
      this.onToast('You already have these bookmarks');
    } else {
      this.onToast(added === 1 ? '1 bookmark imported' : added + ' bookmarks imported');
    }
  }

  private async exportFile(): Promise<void> {
    const saved: boolean | undefined =
      await External.saveText(BookmarkFile.write(this.folders, this.entries), 'bookmarks.html');
    if (saved !== undefined) {
      this.onToast(saved ? 'Bookmarks exported' : 'The bookmarks could not be saved');
    }
  }

  private folderMenu(folder: BookmarkFolder): void {
    this.onSheet(new SheetModel(folder.title, [
      new SheetAction($r('app.media.ic_edit'), 'Rename', (): void => {
        this.askForFolder('Rename folder', folder.title, 'Rename', (name: string) =>
          BookmarkStore.renameFolder(folder.id, name));
      }),
      new SheetAction($r('app.media.ic_delete'), 'Delete folder, keep its bookmarks', (): void => {
        BookmarkStore.removeFolder(folder).then(() => this.reload());
      }, true)
    ]));
  }

  private entryMenu(entry: BookmarkEntry): void {
    this.onSheet(new SheetModel(entry.title, [
      new SheetAction($r('app.media.ic_add'), 'Open in new tab', (): void => this.onOpenNewTab(entry.url)),
      new SheetAction($r('app.media.ic_edit'), 'Edit', (): void => this.edit(entry)),
      new SheetAction($r('app.media.ic_folder'), 'Move to folder', (): void => this.move(entry)),
      new SheetAction($r('app.media.ic_share'), 'Share', (): void => {
        External.shareText(entry.url, entry.title).then((message: string) => {
          if (message.length > 0) {
            this.onToast(message);
          }
        });
      }),
      new SheetAction($r('app.media.ic_delete'), 'Delete', (): void => {
        BookmarkStore.remove(entry.url).then(() => this.reload());
      }, true)
    ]));
  }

  private edit(entry: BookmarkEntry): void {
    this.onDialog(DialogRequest.form('Edit bookmark', '', 'Save', 'Name', entry.title, 'Address', entry.url,
      (title: string, url: string) => {
        if (UrlUtils.externalUrl(url).length === 0) {
          this.onToast('This is not a web address');
          return;
        }
        BookmarkStore.edit(entry.id, title.trim(), url.trim()).then((done: boolean) => {
          if (!done) {
            this.onToast('This address is already bookmarked');
          }
          this.reload();
        });
      }));
  }

  private move(entry: BookmarkEntry): void {
    const targets: SheetAction[] = [];
    if (entry.folderId !== ROOT_FOLDER) {
      targets.push(new SheetAction($r('app.media.ic_bookmarks'), 'Bookmarks', (): void => {
        BookmarkStore.move(entry.id, ROOT_FOLDER).then(() => this.reload());
      }));
    }
    for (const folder of this.folders) {
      if (folder.id !== entry.folderId) {
        targets.push(new SheetAction($r('app.media.ic_folder'), this.path(folder), (): void => {
          BookmarkStore.move(entry.id, folder.id).then(() => this.reload());
        }));
      }
    }
    if (targets.length === 0) {
      this.onToast('Create a folder first');
      return;
    }
    this.onSheet(new SheetModel('Move "' + entry.title + '" to', targets));
  }

  /** "Work / Projects" */
  private path(folder: BookmarkFolder): string {
    let out: string = folder.title;
    let parent: BookmarkFolder | undefined = this.folder(folder.parentId);
    for (let depth = 0; parent !== undefined && depth < 50; depth++) {
      out = parent.title + ' / ' + out;
      parent = this.folder(parent.parentId);
    }
    return out;
  }

  build() {
    Column() {
      OverlayHeader({
        title: this.folder(this.folderId)?.title ?? 'Bookmarks',
        actionIcon: $r('app.media.ic_more'),
        actionLabel: 'More',
        onClose: (): void => {
          this.onClose();
        },
        onAction: (): void => {
          this.headerMenu();
        }
      })

      List() {
        if (this.folderId !== ROOT_FOLDER) {
          ListItem() {
            Row({ space: 12 }) {
              Image($r('app.media.ic_up'))
                .width(20)
                .height(20)
                .fillColor(Theme.of(this.isDark).textDim)
              Text('Up one level')
                .fontSize(14)
                .fontColor(Theme.of(this.isDark).textDim)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 23, right: 16, top: 10, bottom: 10 })
            .onClick(() => {
              this.folderId = this.folder(this.folderId)?.parentId ?? ROOT_FOLDER;
            })
          }
        }
        ForEach(this.folders.filter((item: BookmarkFolder) => item.parentId === this.folderId),
          (folder: BookmarkFolder) => {
            ListItem() {
              Row({ space: 12 }) {
                Image($r('app.media.ic_folder'))
                  .width(26)
                  .height(26)
                  .margin({ left: 4, right: 4 })
                  .fillColor(Theme.of(this.isDark).accent)
                Column({ space: 2 }) {
                  Text(folder.title)
                    .fontSize(15)
                    .fontColor(Theme.of(this.isDark).text)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(this.count(folder.id))
                    .fontSize(12)
                    .fontColor(Theme.of(this.isDark).textDim)
                    .width('100%')
                }
                .layoutWeight(1)
                Image($r('app.media.ic_more'))
                  .width(18)
                  .height(18)
                  .fillColor(Theme.of(this.isDark).textDim)
                  .accessibilityText('More')
                  .onClick(() => {
                    this.folderMenu(folder);
                  })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              .onClick(() => {
                this.folderId = folder.id;
              })
            }
          }, (folder: BookmarkFolder) => folder.id + folder.title + this.count(folder.id))
        ForEach(this.entries.filter((item: BookmarkEntry) => item.folderId === this.folderId),
          (entry: BookmarkEntry) => {
            ListItem() {
              SiteRow({
                title: entry.title,
                subtitle: UrlUtils.pretty(entry.url),
                url: entry.url,
                icon: $r('app.media.ic_bookmarks'),
                trailingIcon: $r('app.media.ic_more'),
                onTap: (): void => {
                  this.onOpen(entry.url);
                },
                onTrailing: (): void => {
                  this.entryMenu(entry);
                }
              })
            }
          }, (entry: BookmarkEntry) => entry.id + entry.title + entry.url)
        if (this.entries.length + this.folders.length === 0) {
          ListItem() {
            Column({ space: 8 }) {
              Image($r('app.media.ic_star_outline'))
                .width(32)
                .height(32)
                .fillColor(Theme.of(this.isDark).border)
              Text('No bookmarks yet')
                .fontSize(14)
                .fontColor(Theme.of(this.isDark).textDim)
              Text('Star a page from the menu to keep it here')
                .fontSize(12)
                .fontColor(Theme.of(this.isDark).textDim)
            }
            .width('100%')
            .margin({ top: 160 })
          }
        }
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.of(this.isDark).bg)
  }
}
