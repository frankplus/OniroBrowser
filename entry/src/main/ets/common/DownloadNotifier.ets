/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Download notifications, and the background task that lets a transfer go on
 * while another app is in front.
 */
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DownloadRecord, DownloadState } from '../model/DownloadRecord';
import { Logger } from './Logger';

/** Want parameter of a notification: which view to open. */
export const OPEN_VIEW: string = 'oniroOpenView';
export const OPEN_DOWNLOADS: string = 'downloads';

const PROGRESS_INTERVAL_MS: number = 1000;
/** Ids of our own notifications, far from those the system gives to background tasks. */
const PROGRESS_ID: number = 39999;
const FIRST_RESULT_ID: number = 40000;

export class DownloadNotifier {
  private static taskWanted: boolean = false;
  private static taskBusy: boolean = false;
  private static taskOn: boolean = false;
  /** Notification of the background task; 0 when the system refused the task. */
  private static taskNotification: number = 0;
  private static lastProgress: number = 0;
  private static nextResult: number = FIRST_RESULT_ID;
  private static asked: boolean = false;

  private static context(): common.UIAbilityContext | undefined {
    return AppStorage.get<common.UIAbilityContext>('abilityContext');
  }

  /** Something started, paused or ended: hold the background task exactly while data flows. */
  static runningChanged(items: DownloadRecord[]): void {
    DownloadNotifier.taskWanted = items.some((item: DownloadRecord) => item.state === DownloadState.RUNNING);
    if (DownloadNotifier.taskWanted) {
      DownloadNotifier.askOnce();
    }
    DownloadNotifier.settleTask();
  }

  private static async askOnce(): Promise<void> {
    const context: common.UIAbilityContext | undefined = DownloadNotifier.context();
    if (DownloadNotifier.asked || context === undefined) {
      return;
    }
    DownloadNotifier.asked = true;
    try {
      // The system shows its question only the first time.
      if (!notificationManager.isNotificationEnabledSync()) {
        await notificationManager.requestEnableNotification(context);
      }
    } catch (err) {
      Logger.info('notifications are off: ' + (err as BusinessError).code);
    }
  }

  /** Starting and stopping take a while; only one runs at a time and the last wish wins. */
  private static async settleTask(): Promise<void> {
    const context: common.UIAbilityContext | undefined = DownloadNotifier.context();
    if (DownloadNotifier.taskBusy || context === undefined) {
      return;
    }
    DownloadNotifier.taskBusy = true;
    while (DownloadNotifier.taskWanted !== DownloadNotifier.taskOn) {
      const wanted: boolean = DownloadNotifier.taskWanted;
      try {
        if (wanted) {
          const task: backgroundTaskManager.ContinuousTaskNotification =
            await backgroundTaskManager.startBackgroundRunning(context, ['dataTransfer'],
              await DownloadNotifier.agent(context));
          DownloadNotifier.taskNotification = task.notificationId;
        } else if (DownloadNotifier.taskNotification !== 0) {
          DownloadNotifier.taskNotification = 0;
          await backgroundTaskManager.stopBackgroundRunning(context);
        } else {
          await notificationManager.cancel(PROGRESS_ID);
        }
      } catch (err) {
        // Seen on images without the service's texts. The download goes on, as long as the system lets the app run.
        Logger.warn('download background task: ' + (err as BusinessError).message);
      }
      // Also after an error, or this would ask again without end.
      DownloadNotifier.taskOn = wanted;
    }
    DownloadNotifier.taskBusy = false;
  }

  private static agent(context: common.UIAbilityContext): Promise<WantAgent> {
    const info: wantAgent.WantAgentInfo = {
      wants: [{
        bundleName: context.abilityInfo.bundleName,
        abilityName: context.abilityInfo.name,
        parameters: { 'oniroOpenView': OPEN_DOWNLOADS }
      }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    return wantAgent.getWantAgent(info);
  }

  /** Update the notification of the background task; the system ends a transfer that shows no progress. */
  static progress(items: DownloadRecord[]): void {
    const now: number = Date.now();
    if (!DownloadNotifier.taskOn || now - DownloadNotifier.lastProgress < PROGRESS_INTERVAL_MS) {
      return;
    }
    DownloadNotifier.lastProgress = now;
    const running: DownloadRecord[] = items.filter((item: DownloadRecord) => item.state === DownloadState.RUNNING);
    if (running.length === 0) {
      return;
    }
    let received: number = 0;
    let total: number = 0;
    for (const item of running) {
      received += item.received;
      total += Math.max(item.total, item.received);
    }
    const hidden: boolean = running.some((item: DownloadRecord) => item.incognito);
    const label: string = running.length > 1 ? running.length + ' downloads' : (hidden ? 'Download' : running[0].name);
    const percent: number = total > 0 ? Math.floor(received * 100 / total) : 0;
    const held: boolean = DownloadNotifier.taskNotification !== 0;
    const content: notificationManager.NotificationContent = held ? {
      notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
      systemLiveView: { typeCode: 8, title: 'Downloading', text: label }
    } : {
      notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
      normal: { title: 'Downloading', text: percent + '%  ·  ' + label }
    };
    const request: notificationManager.NotificationRequest = {
      id: held ? DownloadNotifier.taskNotification : PROGRESS_ID,
      notificationSlotType: held ? notificationManager.SlotType.LIVE_VIEW :
        notificationManager.SlotType.CONTENT_INFORMATION,
      isAlertOnce: true,
      content: content,
      template: {
        name: 'downloadTemplate',
        data: {
          'title': 'Downloading',
          'fileName': label,
          'progressValue': percent
        }
      }
    };
    notificationManager.publish(request).catch((err: BusinessError) => {
      Logger.info('progress notification: ' + err.code);
    });
  }

  static finished(record: DownloadRecord): void {
    DownloadNotifier.result('Download complete', record);
  }

  static failed(record: DownloadRecord): void {
    DownloadNotifier.result('Download failed', record);
  }

  private static async result(title: string, record: DownloadRecord): Promise<void> {
    const context: common.UIAbilityContext | undefined = DownloadNotifier.context();
    // With the browser in front its own message says the same.
    if (context === undefined || AppStorage.get<boolean>('inForeground') === true) {
      return;
    }
    const request: notificationManager.NotificationRequest = {
      id: DownloadNotifier.nextResult++,
      notificationSlotType: notificationManager.SlotType.SERVICE_INFORMATION,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: { title: title, text: record.incognito ? 'Incognito tab' : record.name }
      },
      tapDismissed: true
    };
    try {
      request.wantAgent = await DownloadNotifier.agent(context);
      await notificationManager.publish(request);
    } catch (err) {
      Logger.info('result notification: ' + (err as BusinessError).code);
    }
  }
}
