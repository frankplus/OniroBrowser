/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { describe, expect, it } from '@ohos/hypium';
import { UserAgent } from '../main/ets/common/UserAgent';

const STOCK: string = 'Mozilla/5.0 (Phone; OpenHarmony 7.0) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/144.0.0.0 Safari/537.36 ArkWeb/7.0.0.39 Mobile';

export default function userAgentTest() {
  describe('UserAgentTest', () => {
    it('mobileReadsLikeChrome', 0, () => {
      expect(UserAgent.reshape(STOCK)).assertEqual(
        'Mozilla/5.0 (Linux; OpenHarmony 7.0; Phone) AppleWebKit/537.36 (KHTML, like Gecko) ' +
          'Chrome/144.0.0.0 Mobile Safari/537.36 ArkWeb/7.0.0.39');
    });

    it('reshapeIsStable', 0, () => {
      expect(UserAgent.reshape(UserAgent.reshape(STOCK))).assertEqual(UserAgent.reshape(STOCK));
    });

    it('desktopKeepsTheRealVersion', 0, () => {
      expect(UserAgent.desktopFrom(STOCK)).assertEqual(
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/144.0.0.0 Safari/537.36');
    });

    it('unknownEngineFallsBack', 0, () => {
      expect(UserAgent.chromeVersion('something else')).assertEqual('132.0.0.0');
    });
  });
}
