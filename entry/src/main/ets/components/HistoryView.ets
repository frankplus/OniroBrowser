/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * The history overlay.
 */
import { HistoryEntry } from '../common/Types';
import { BrowserStore } from '../model/BrowserStore';
import { HistoryDay } from '../model/HistoryDay';
import { SettingsKeys } from '../model/Settings';
import { SheetAction, SheetModel } from '../model/Sheet';
import { Theme } from '../common/Theme';
import { Format } from '../common/Format';
import { UrlUtils } from '../common/UrlUtils';
import { OverlayHeader, SiteRow } from './Chrome';

const LIMIT: number = 1000;
const HOUR_MS: number = 3600000;

@Component
export struct HistoryView {
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @State days: HistoryDay[] = [];
  @State query: string = '';
  private lookup: number = 0;
  onOpen: (url: string) => void = () => {};
  onSheet: (sheet: SheetModel) => void = () => {};
  onClose: () => void = () => {};

  aboutToAppear(): void {
    this.reload();
  }

  reload(): void {
    const ticket: number = ++this.lookup;
    const query: string = this.query.trim();
    const found: Promise<HistoryEntry[]> = query.length > 0 ? BrowserStore.historyMatching(query, LIMIT) :
      BrowserStore.recentHistory(LIMIT);
    found.then((rows: HistoryEntry[]) => {
      if (ticket === this.lookup) {
        this.days = HistoryDay.group(rows, Date.now());
      }
    });
  }

  private clearSince(since: number): void {
    BrowserStore.clearHistory(since).then(() => {
      this.reload();
    });
  }

  private askToClear(): void {
    this.onSheet(new SheetModel('Delete history from the', [
      new SheetAction($r('app.media.ic_history'), 'Last hour', (): void => this.clearSince(Date.now() - HOUR_MS)),
      new SheetAction($r('app.media.ic_history'), 'Today', (): void => this.clearSince(Format.dayStart(Date.now(), 0))),
      new SheetAction($r('app.media.ic_history'), 'Last 7 days',
        (): void => this.clearSince(Format.dayStart(Date.now(), 6))),
      new SheetAction($r('app.media.ic_delete'), 'All history', (): void => this.clearSince(0), true)
    ]));
  }

  @Builder
  dayHeader(label: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(Theme.of(this.isDark).textDim)
      .width('100%')
      .padding({ left: 16, top: 12, bottom: 6 })
      .backgroundColor(Theme.of(this.isDark).bg)
  }

  build() {
    Column() {
      OverlayHeader({
        title: 'History',
        actionIcon: $r('app.media.ic_delete'),
        actionLabel: 'Delete history',
        onClose: (): void => {
          this.onClose();
        },
        onAction: (): void => {
          this.askToClear();
        }
      })

      TextInput({ text: this.query, placeholder: 'Search history' })
        .id('historySearch')
        .height(38)
        .margin({ left: 16, right: 16, top: 10, bottom: 8 })
        .backgroundColor(Theme.of(this.isDark).surfaceAlt)
        .fontColor(Theme.of(this.isDark).text)
        .placeholderColor(Theme.of(this.isDark).textDim)
        .borderRadius(19)
        .onChange((value: string) => {
          this.query = value;
          this.reload();
        })

      if (this.days.length === 0) {
        Column() {
          Text(this.query.length > 0 ? 'Nothing found' : 'Nothing here yet')
            .fontSize(14)
            .fontColor(Theme.of(this.isDark).textDim)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.days, (day: HistoryDay) => {
            ListItemGroup({ header: this.dayHeader(day.label) }) {
              ForEach(day.entries, (entry: HistoryEntry) => {
                ListItem() {
                  SiteRow({
                    title: entry.title.length > 0 ? entry.title : UrlUtils.shortHost(entry.url),
                    subtitle: Format.clock(entry.visitTime) + '  ·  ' + UrlUtils.shortHost(entry.url),
                    url: entry.url,
                    icon: $r('app.media.ic_history'),
                    trailingIcon: $r('app.media.ic_close'),
                    onTap: (): void => {
                      this.onOpen(entry.url);
                    },
                    onTrailing: (): void => {
                      BrowserStore.deleteHistory(entry.id).then(() => {
                        this.reload();
                      });
                    }
                  })
                }
              }, (entry: HistoryEntry) => entry.id.toString())
            }
          }, (day: HistoryDay) => day.key())
        }
        .layoutWeight(1)
        .width('100%')
        .sticky(StickyStyle.Header)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.of(this.isDark).bg)
  }
}
