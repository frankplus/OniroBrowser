/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Bottom sheets with a list of actions, and the bar that offers one.
 */
import { Notice, SheetAction, SheetModel } from '../model/Sheet';
import { SettingsKeys } from '../model/Settings';
import { Metrics, Theme } from '../common/Theme';

@Component
export struct ActionSheet {
  @ObjectLink sheet: SheetModel;
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  /** Called before the chosen action, or before onDismiss of the sheet. */
  onClose: () => void = () => {};

  build() {
    Column() {
      Column()
        .layoutWeight(1)
        .width('100%')
        .onClick(() => {
          const sheet: SheetModel = this.sheet;
          this.onClose();
          sheet.onDismiss();
        })

      Column() {
        Text(this.sheet.title)
          .fontSize(12)
          .fontColor(Theme.of(this.isDark).textDim)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: 20, right: 20, top: 16, bottom: 12 })

        Divider()
          .color(Theme.of(this.isDark).border)
          .strokeWidth(0.5)

        Scroll() {
          Column() {
            ForEach(this.sheet.actions, (action: SheetAction) => {
              Row({ space: 14 }) {
                Image(action.icon)
                  .width(20)
                  .height(20)
                  .fillColor(action.danger ? Theme.of(this.isDark).danger : Theme.of(this.isDark).text)
                Text(action.label)
                  .fontSize(15)
                  .fontColor(action.danger ? Theme.of(this.isDark).danger : Theme.of(this.isDark).text)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 20, right: 20, top: 13, bottom: 13 })
              .onClick(() => {
                this.onClose();
                action.run();
              })
            }, (action: SheetAction, index: number) => index + action.label)
          }
        }
        .constraintSize({ maxHeight: '70%' })
        .scrollBar(BarState.Off)

        Blank().height(14)
      }
      .width('100%')
      .backgroundColor(Theme.of(this.isDark).surface)
      .borderRadius({ topLeft: 20, topRight: 20 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.of(this.isDark).scrim)
  }
}

@Component
export struct NoticeBar {
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  notice: Notice = new Notice('', '', () => {});
  onClose: () => void = () => {};

  build() {
    Row({ space: 12 }) {
      Text(this.notice.message)
        .fontSize(13)
        .fontColor(Theme.of(this.isDark).text)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text(this.notice.actionLabel)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor(Theme.of(this.isDark).accent)
        .padding(8)
        .onClick(() => {
          this.onClose();
          this.notice.run();
        })
      Text('✕')
        .fontSize(16)
        .fontColor(Theme.of(this.isDark).textDim)
        .padding(6)
        .accessibilityText('Close')
        .onClick(() => {
          this.onClose();
        })
    }
    .width('100%')
    .padding({ left: 14, right: 10, top: 6, bottom: 6 })
    .backgroundColor(Theme.of(this.isDark).surface)
    .borderRadius(Metrics.RADIUS)
    .shadow({ radius: 12, color: '#33000000', offsetY: 2 })
  }
}
