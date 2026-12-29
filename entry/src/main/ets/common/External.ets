/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Everything that leaves the browser: the clipboard, sharing, links and files
 * for other apps, and the system's file picker.
 */
import { common, Want, wantConstant } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { call } from '@kit.TelephonyKit';
import { util } from '@kit.ArkTS';
import { Downloads } from './Downloads';
import { Logger } from './Logger';
import { UrlUtils } from './UrlUtils';

const MAX_IMPORT_BYTES: number = 20 * 1024 * 1024;

export class External {
  private static context(): common.UIAbilityContext | undefined {
    return AppStorage.get<common.UIAbilityContext>('abilityContext');
  }

  static async copy(text: string): Promise<boolean> {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text));
      return true;
    } catch (err) {
      Logger.warn('clipboard: ' + (err as BusinessError).message);
      return false;
    }
  }

  private static async start(want: Want): Promise<boolean> {
    try {
      await External.context()?.startAbility(want);
      return true;
    } catch (err) {
      Logger.info('no app took the request: ' + (err as BusinessError).code);
      return false;
    }
  }

  /** Offer text to other apps. Resolves to what to tell the user, or '' when an app took it. */
  static async shareText(text: string, title: string): Promise<string> {
    const taken: boolean = await External.start({
      action: 'ohos.want.action.sendData',
      type: 'text/plain',
      parameters: {
        'ohos.extra.param.key.contentTitle': title,
        'ohos.extra.param.key.shareAbstract': text,
        'ohos.extra.param.key.shareUrl': text
      }
    });
    if (taken) {
      return '';
    }
    return await External.copy(text) ? 'No app to share with, so it was copied instead' : 'No app to share with';
  }

  static async shareFile(path: string): Promise<boolean> {
    const uri: string = fileUri.getUriFromPath(path);
    return External.start({
      action: 'ohos.want.action.sendData',
      type: Downloads.mimeOf(path),
      uri: uri,
      flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION,
      parameters: { 'ability.params.stream': [uri] }
    });
  }

  static async openFile(path: string): Promise<boolean> {
    return External.start({
      action: 'ohos.want.action.viewData',
      type: Downloads.mimeOf(path),
      uri: fileUri.getUriFromPath(path),
      flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION
    });
  }

  private static async dial(context: common.UIAbilityContext, phoneNumber: string): Promise<void> {
    try {
      await call.makeCall(context, phoneNumber);
    } catch (err) {
      // On the OpenHarmony 7.0 image of the Plinius makeCall itself fails ("URL is not
      // defined"), so ask for the dialler the way it would have. That image's phone app
      // comes up, but refuses the number from apps it does not know.
      Logger.info('makeCall: ' + (err as Error).message);
      await context.startAbility({
        bundleName: 'com.ohos.contacts',
        abilityName: 'com.ohos.contacts.MainAbility',
        parameters: { 'phoneNumber': phoneNumber, 'pageFlag': 'page_call' }
      });
    }
  }

  /** Hand a link such as mailto: to the app that knows it. False when there is none. */
  static async openLink(url: string): Promise<boolean> {
    const context: common.UIAbilityContext | undefined = External.context();
    if (context === undefined) {
      return false;
    }
    try {
      if (UrlUtils.scheme(url) === 'tel') {
        // Opens the dialler with the number filled in; calling stays with the user.
        await External.dial(context, decodeURIComponent(url.substring(4)));
      } else {
        await context.openLink(url, { appLinkingOnly: false, hideFailureTipDialog: true });
      }
      return true;
    } catch (err) {
      Logger.info('no app for a ' + UrlUtils.scheme(url) + ' link: ' + (err as BusinessError).code);
      return false;
    }
  }

  /** Let the user pick a place and put a copy of the file there. Undefined when they changed their mind. */
  static async saveCopy(path: string, name: string): Promise<boolean | undefined> {
    const uri: string = await External.pickTarget(name);
    return uri.length > 0 ? Downloads.copyToUri(path, uri) : undefined;
  }

  static async saveText(text: string, name: string): Promise<boolean | undefined> {
    const uri: string = await External.pickTarget(name);
    if (uri.length === 0) {
      return undefined;
    }
    let file: fileIo.File | undefined = undefined;
    try {
      file = await fileIo.open(uri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      const bytes: ArrayBuffer = new util.TextEncoder().encodeInto(text).buffer as ArrayBuffer;
      let done: number = 0;
      while (done < bytes.byteLength) {
        done += await fileIo.write(file.fd, done === 0 ? bytes : bytes.slice(done));
      }
      return true;
    } catch (err) {
      Logger.warn('save text: ' + (err as BusinessError).message);
      return false;
    } finally {
      if (file !== undefined) {
        await fileIo.close(file);
      }
    }
  }

  private static async pickTarget(name: string): Promise<string> {
    try {
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [name];
      const uris: string[] = await new picker.DocumentViewPicker(External.context()!).save(options);
      return uris.length > 0 ? uris[0] : '';
    } catch (err) {
      Logger.warn('file picker: ' + (err as BusinessError).message);
      return '';
    }
  }

  /** The text of a file the user picks. Undefined when they pick none or it cannot be read. */
  static async readPickedText(suffixes: string[]): Promise<string | undefined> {
    let file: fileIo.File | undefined = undefined;
    try {
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = suffixes;
      const uris: string[] = await new picker.DocumentViewPicker(External.context()!).select(options);
      if (uris.length === 0) {
        return undefined;
      }
      file = fileIo.openSync(uris[0], fileIo.OpenMode.READ_ONLY);
      const size: number = Math.min(fileIo.statSync(file.fd).size, MAX_IMPORT_BYTES);
      const buffer: ArrayBuffer = new ArrayBuffer(size);
      const done: number = fileIo.readSync(file.fd, buffer, { offset: 0, length: size });
      return util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(new Uint8Array(buffer, 0, done));
    } catch (err) {
      Logger.warn('read picked file: ' + (err as BusinessError).message);
      return undefined;
    } finally {
      if (file !== undefined) {
        fileIo.closeSync(file);
      }
    }
  }
}
