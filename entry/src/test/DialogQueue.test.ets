/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { describe, expect, it } from '@ohos/hypium';
import { DialogQueue } from '../main/ets/controller/DialogQueue';
import { DialogKind, DialogRequest } from '../main/ets/model/DialogRequest';

function ask(name: string, log: string[]): DialogRequest {
  return new DialogRequest(DialogKind.CONFIRM, name, '', (text: string) => {
    log.push(name + ':ok' + text);
  }, () => {
    log.push(name + ':cancel');
  });
}

function front(queue: DialogQueue): string {
  return queue.shown.length > 0 ? queue.shown[0].title : '';
}

export default function dialogQueueTest() {
  describe('DialogQueueTest', () => {
    it('secondDialogWaitsForTheFirst', 0, () => {
      const log: string[] = [];
      const queue: DialogQueue = new DialogQueue();
      queue.setActiveTab(1);
      const a: DialogRequest = ask('a', log);
      queue.enqueue(1, a);
      queue.enqueue(1, ask('b', log));
      expect(front(queue)).assertEqual('a');
      queue.confirm(a, '!');
      expect(front(queue)).assertEqual('b');
      queue.cancelShown();
      expect(queue.isOpen()).assertFalse();
      expect(log.join(' ')).assertEqual('a:ok! b:cancel');
    });

    it('aDialogIsAnsweredOnce', 0, () => {
      const log: string[] = [];
      const queue: DialogQueue = new DialogQueue();
      queue.setActiveTab(1);
      const a: DialogRequest = ask('a', log);
      queue.enqueue(1, a);
      queue.confirm(a, '');
      queue.cancel(a);
      expect(log.join(' ')).assertEqual('a:ok');
    });

    it('backgroundTabsWaitTheirTurn', 0, () => {
      const log: string[] = [];
      const queue: DialogQueue = new DialogQueue();
      queue.setActiveTab(1);
      queue.enqueue(2, ask('background', log));
      expect(queue.isOpen()).assertFalse();
      queue.setActiveTab(2);
      expect(front(queue)).assertEqual('background');
      queue.setActiveTab(1);
      expect(queue.isOpen()).assertFalse();
      expect(log.length).assertEqual(0);
    });

    it('closingATabAnswersAllItsDialogs', 0, () => {
      const log: string[] = [];
      const queue: DialogQueue = new DialogQueue();
      queue.setActiveTab(1);
      queue.enqueue(1, ask('a', log));
      queue.enqueue(2, ask('other', log));
      queue.enqueue(1, ask('b', log));
      queue.cancelForTab(1);
      expect(log.join(' ')).assertEqual('a:cancel b:cancel');
      queue.setActiveTab(2);
      expect(front(queue)).assertEqual('other');
    });

    it('backAndAClosedTabAreNoAnswer', 0, () => {
      const log: string[] = [];
      const queue: DialogQueue = new DialogQueue();
      queue.setActiveTab(1);
      for (const name of ['a', 'b', 'c']) {
        const request: DialogRequest = ask(name, log);
        request.dismiss = (): void => {
          log.push(name + ':dismissed');
        };
        queue.enqueue(1, request);
      }
      queue.cancel(queue.shown[0]);
      queue.cancelShown();
      queue.cancelForTab(1);
      expect(log.join(' ')).assertEqual('a:cancel b:dismissed c:dismissed');
    });

    it('aFailingHandlerDoesNotJamTheQueue', 0, () => {
      const log: string[] = [];
      const queue: DialogQueue = new DialogQueue();
      queue.setActiveTab(1);
      queue.enqueue(1, new DialogRequest(DialogKind.MESSAGE, 'broken', '', () => {}, () => {
        throw new Error('page is gone');
      }));
      queue.enqueue(1, ask('next', log));
      queue.cancelShown();
      expect(front(queue)).assertEqual('next');
    });
  });
}
