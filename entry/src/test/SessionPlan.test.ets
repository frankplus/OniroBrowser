/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { describe, expect, it } from '@ohos/hypium';
import { SessionRecord } from '../main/ets/common/Types';
import { SessionPlan } from '../main/ets/model/SessionPlan';

function parsed(raw: string): SessionRecord {
  return SessionPlan.parse(raw) ?? { tabs: [], activeIndex: -1 };
}

export default function sessionPlanTest() {
  describe('SessionPlanTest', () => {
    it('readsWhatVersion101Saved', 0, () => {
      const record: SessionRecord =
        parsed('{"tabs":[{"url":"https://a.test/","title":"A"},{"url":"https://b.test/","title":"B"}],"activeIndex":1}');
      expect(record.tabs.length).assertEqual(2);
      expect(record.tabs[1].title).assertEqual('B');
      expect(record.activeIndex).assertEqual(1);
    });

    it('damageGivesNoSession', 0, () => {
      const damaged: string[] = ['', '{', 'null', '[]', '{}', '{"tabs":5}', '{"tabs":[],"activeIndex":0}'];
      for (const raw of damaged) {
        expect(SessionPlan.parse(raw)).assertUndefined();
      }
    });

    it('aBadEntryCostsOnlyItself', 0, () => {
      const record: SessionRecord = parsed('{"tabs":[null,{"title":"no url"},{"url":"about:blank","title":""},' +
        '{"url":"https://a.test/","title":7},{"url":"https://b.test/","title":"B"}],"activeIndex":4}');
      expect(record.tabs.length).assertEqual(2);
      expect(record.tabs[0].title).assertEqual('');
      expect(record.activeIndex).assertEqual(1);
    });
  });
}
