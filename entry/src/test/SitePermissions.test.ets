/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { beforeEach, describe, expect, it } from '@ohos/hypium';
import { SiteDecision, SiteKind, SitePermissions, SiteRule } from '../main/ets/model/SitePermissions';
import { SiteData } from '../main/ets/model/SiteData';

const SITE: string = 'https://a.example';

export default function sitePermissionsTest() {
  describe('SitePermissionsTest', () => {
    let saved: SiteRule[] = [];
    beforeEach(() => {
      saved = [];
      SitePermissions.load([], (rule: SiteRule): void => {
        saved.push(rule);
      });
    });
    it('asksUntilToldThenRemembersPerSite', 0, () => {
      expect(SitePermissions.decide(SITE, [SiteKind.CAMERA], false)).assertEqual(SiteDecision.ASK);
      SitePermissions.set(SITE, SiteKind.CAMERA, SiteDecision.ALLOW);
      expect(SitePermissions.decide(SITE, [SiteKind.CAMERA], false)).assertEqual(SiteDecision.ALLOW);
      expect(SitePermissions.decide('http://a.example', [SiteKind.CAMERA], false)).assertEqual(SiteDecision.ASK);
      expect(saved.length).assertEqual(1);
    });
    it('needsEveryPartAllowedAndOnePartBlocked', 0, () => {
      SitePermissions.set(SITE, SiteKind.CAMERA, SiteDecision.ALLOW);
      const both: SiteKind[] = [SiteKind.CAMERA, SiteKind.MICROPHONE];
      expect(SitePermissions.decide(SITE, both, false)).assertEqual(SiteDecision.ASK);
      SitePermissions.set(SITE, SiteKind.MICROPHONE, SiteDecision.BLOCK);
      expect(SitePermissions.decide(SITE, both, false)).assertEqual(SiteDecision.BLOCK);
    });
    it('givesAnIncognitoTabBlocksButNoAllowances', 0, () => {
      SitePermissions.set(SITE, SiteKind.CAMERA, SiteDecision.ALLOW);
      SitePermissions.set(SITE, SiteKind.LOCATION, SiteDecision.BLOCK);
      expect(SitePermissions.decide(SITE, [SiteKind.CAMERA], true)).assertEqual(SiteDecision.ASK);
      expect(SitePermissions.decide(SITE, [SiteKind.LOCATION], true)).assertEqual(SiteDecision.BLOCK);
    });
    it('neverAllowsARequestItDoesNotKnow', 0, () => {
      expect(SitePermissions.decide(SITE, [], false)).assertEqual(SiteDecision.ASK);
    });
    it('remembersNothingForAnAddressWithoutAnOrigin', 0, () => {
      SitePermissions.set('', SiteKind.CAMERA, SiteDecision.ALLOW);
      expect(SitePermissions.count()).assertEqual(0);
    });
    it('forgets', 0, () => {
      SitePermissions.set(SITE, SiteKind.CAMERA, SiteDecision.ALLOW);
      SitePermissions.clearAll();
      expect(SitePermissions.count()).assertEqual(0);
      expect(saved[1].decision).assertEqual(SiteDecision.ASK);
    });
    it('findsCookieNamesAndTheDomainsTheyMayBelongTo', 0, () => {
      expect(SiteData.cookieNames('a=1; b=x=y; c').join()).assertEqual('a,b,c');
      expect(SiteData.cookieNames('').length).assertEqual(0);
      expect(SiteData.cookieScopes('www.a.example').join()).assertEqual(',; Domain=www.a.example,; Domain=a.example');
      expect(SiteData.cookieScopes('10.0.0.1').length).assertEqual(1);
      expect(SiteData.cookiePaths('https://a.example').join()).assertEqual('/');
      expect(SiteData.cookiePaths('https://a.example/x/y?z=/q').join()).assertEqual('/,/x,/x/,/x/y');
    });
  });
}
