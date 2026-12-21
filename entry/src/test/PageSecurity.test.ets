/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { describe, expect, it } from '@ohos/hypium';
import { BrowserTab } from '../main/ets/model/BrowserTab';
import { PageSecurity } from '../main/ets/model/PageSecurity';

export default function securityTest() {
  describe('PageSecurityTest', () => {
    it('anAddressAloneEarnsNoLock', 0, () => {
      expect(new BrowserTab('https://a.test/').shownSecurity()).assertEqual(PageSecurity.NONE);
      expect(BrowserTab.restored('https://a.test/', 'A').shownSecurity()).assertEqual(PageSecurity.NONE);
      expect(BrowserTab.popup('https://a.test/', false).shownSecurity()).assertEqual(PageSecurity.NONE);
      expect(new BrowserTab('').shownSecurity()).assertEqual(PageSecurity.NONE);
    });

    it('plainHttpIsNeverSecure', 0, () => {
      const tab: BrowserTab = new BrowserTab('http://a.test/');
      tab.verdict = PageSecurity.SECURE;
      tab.verdictOrigin = 'http://a.test';
      expect(tab.shownSecurity()).assertEqual(PageSecurity.INSECURE);
    });

    it('aVerdictHoldsForItsOriginOnly', 0, () => {
      const tab: BrowserTab = new BrowserTab('https://a.test/');
      tab.verdict = PageSecurity.SECURE;
      tab.verdictOrigin = 'https://a.test';
      expect(tab.shownSecurity()).assertEqual(PageSecurity.SECURE);
      tab.url = 'https://a.test/other#part';
      expect(tab.shownSecurity()).assertEqual(PageSecurity.SECURE);
      tab.url = 'https://a.test:8443/';
      expect(tab.shownSecurity()).assertEqual(PageSecurity.NONE);
    });

    it('anErrorPageShowsNoVerdict', 0, () => {
      const tab: BrowserTab = new BrowserTab('https://a.test/');
      tab.verdict = PageSecurity.CERT_EXCEPTION;
      tab.verdictOrigin = 'https://a.test';
      expect(tab.shownSecurity()).assertEqual(PageSecurity.CERT_EXCEPTION);
      tab.errorText = 'failed';
      expect(tab.shownSecurity()).assertEqual(PageSecurity.NONE);
    });
  });
}
