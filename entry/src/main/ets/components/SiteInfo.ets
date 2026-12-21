/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * What the browser knows about the site in front: its connection, what the
 * user allowed it, and a way to forget it. Opened from the address bar.
 */
import { cert } from '@kit.DeviceCertificateKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { BrowserTab } from '../model/BrowserTab';
import { PageSecurity } from '../model/PageSecurity';
import { SettingsKeys } from '../model/Settings';
import { SiteData } from '../model/SiteData';
import { SiteDecision, SiteKind, SitePermissions, SiteRule } from '../model/SitePermissions';
import { Logger } from '../common/Logger';
import { Theme } from '../common/Theme';
import { UrlUtils } from '../common/UrlUtils';
import { ChromeStyles } from './Chrome';

@Component
export struct SiteInfoSheet {
  @ObjectLink tab: BrowserTab;
  @StorageProp(SettingsKeys.IS_DARK) isDark: boolean = false;
  @State rules: SiteRule[] = [];
  @State certificate: string = '';
  onDismiss: () => void = () => {};
  onToast: (message: string) => void = () => {};

  aboutToAppear(): void {
    this.refresh();
    this.readCertificate();
  }

  private origin(): string {
    return UrlUtils.origin(this.tab.url);
  }

  private refresh(): void {
    const known: SiteRule[] = SitePermissions.forOrigin(this.origin());
    if (!known.some((rule: SiteRule) => rule.kind === SiteKind.POPUPS)) {
      known.push(new SiteRule(this.origin(), SiteKind.POPUPS, SiteDecision.ASK));
    }
    this.rules = known;
  }

  private async readCertificate(): Promise<void> {
    if (!this.origin().startsWith('https://') || !this.tab.attached) {
      return;
    }
    try {
      const chain: Array<cert.X509Cert> = await this.tab.controller.getCertificate();
      if (chain.length > 0) {
        this.certificate = SiteInfoSheet.organisation(
          util.TextDecoder.create('utf-8').decodeToString(chain[0].getIssuerName().data));
      }
    } catch (err) {
      Logger.info('certificate: ' + (err as BusinessError).message);
    }
  }

  /** "/C=US/O=Let's Encrypt/CN=R3" -> "Let's Encrypt" */
  static organisation(name: string): string {
    for (const key of ['O', 'CN']) {
      const found: RegExpExecArray | null = new RegExp('(?:^|[/,]\\s*)' + key + '=([^/,\\u0000]+)').exec(name);
      if (found !== null) {
        return found[1].trim();
      }
    }
    return '';
  }

  private explanation(): string {
    switch (this.tab.shownSecurity()) {
      case PageSecurity.SECURE:
        return 'What you send to this site is private.' +
          (this.certificate.length > 0 ? ' Certificate issued by ' + this.certificate + '.' : '');
      case PageSecurity.INSECURE:
        return 'Others on the network can read and change what is sent to and from this site.';
      case PageSecurity.CERT_EXCEPTION:
        return 'You chose to continue although the certificate of this site is not valid. ' +
          'Somebody may be posing as the site. Do not enter passwords or card numbers.';
      default:
        return 'The connection has not been checked.';
    }
  }

  build() {
    Column() {
      Column()
        .layoutWeight(1)
        .width('100%')
        .onClick(() => {
          this.onDismiss();
        })

      Column() {
        Text(UrlUtils.shortHost(this.tab.url))
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.of(this.isDark).text)
          .width('100%')
          .padding({ top: 18, bottom: 10 })

        Row({ space: 12 }) {
          Image(ChromeStyles.securityIcon(this.tab.shownSecurity()))
            .width(20)
            .height(20)
            .fillColor(ChromeStyles.securityColor(this.tab.shownSecurity(), Theme.of(this.isDark)))
          Column({ space: 3 }) {
            Text(ChromeStyles.securityLabel(this.tab.shownSecurity()))
              .fontSize(15)
              .fontColor(ChromeStyles.securityColor(this.tab.shownSecurity(), Theme.of(this.isDark)))
              .width('100%')
            Text(this.explanation())
              .fontSize(12)
              .fontColor(Theme.of(this.isDark).textDim)
              .width('100%')
          }
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .padding({ bottom: 12 })

        if (this.tab.shownSecurity() === PageSecurity.CERT_EXCEPTION) {
          Text('Stop ignoring certificate errors')
            .fontSize(15)
            .fontColor(Theme.of(this.isDark).accent)
            .width('100%')
            .padding({ top: 10, bottom: 14 })
            .onClick(() => {
              this.onDismiss();
              this.tab.forgetCertificateExceptions();
              // A connection that is still open goes on being used, with the warning.
              this.onToast('You will be asked again at the next connection');
            })
        }

        Divider()
          .color(Theme.of(this.isDark).border)
          .strokeWidth(0.5)

        if (this.tab.incognito) {
          Text('Answers to permission requests are not remembered in incognito tabs.')
            .fontSize(12)
            .fontColor(Theme.of(this.isDark).textDim)
            .width('100%')
            .padding({ top: 14, bottom: 6 })
        } else if (this.origin().length > 0) {
          ForEach(this.rules, (rule: SiteRule) => {
            Row() {
              Text(SitePermissions.label(rule.kind))
                .fontSize(15)
                .fontColor(Theme.of(this.isDark).text)
                .layoutWeight(1)
              Select([{ value: rule.kind === SiteKind.POPUPS ? 'Default' : 'Ask' }, { value: 'Allow' },
                { value: 'Block' }])
                .id('site_' + rule.kind)
                .selected(rule.decision)
                .value(rule.decision === SiteDecision.ASK ? (rule.kind === SiteKind.POPUPS ? 'Default' : 'Ask') :
                  (rule.decision === SiteDecision.ALLOW ? 'Allow' : 'Block'))
                .font({ size: 14 })
                .fontColor(Theme.of(this.isDark).text)
                .backgroundColor(Theme.of(this.isDark).surfaceAlt)
                .optionBgColor(Theme.of(this.isDark).surface)
                .optionFontColor(Theme.of(this.isDark).text)
                .selectedOptionBgColor(Theme.of(this.isDark).accentDim)
                .selectedOptionFontColor(Theme.of(this.isDark).accent)
                .onSelect((index: number) => {
                  SitePermissions.set(rule.origin, rule.kind, index as SiteDecision);
                })
            }
            .width('100%')
            .padding({ top: 6, bottom: 6 })
          }, (rule: SiteRule) => rule.kind)
        }

        if (this.origin().length > 0) {
          Text('Delete cookies and data of this site')
            .fontSize(15)
            .fontColor(Theme.of(this.isDark).danger)
            .width('100%')
            .padding({ top: 13, bottom: 13 })
            .onClick(() => {
              this.onDismiss();
              SiteData.clear(this.tab).then((message: string) => {
                this.tab.reload();
                this.onToast(message);
              });
            })
        }
        Blank().height(14)
      }
      .width('100%')
      .padding({ left: 20, right: 20 })
      .backgroundColor(Theme.of(this.isDark).surface)
      .borderRadius({ topLeft: 20, topRight: 20 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.of(this.isDark).scrim)
  }
}
