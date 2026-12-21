/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { beforeEach, describe, expect, it } from '@ohos/hypium';
import { CUSTOM_ENGINE, HistoryEntry, SearchEngine } from '../main/ets/common/Types';
import { SearchSuggest } from '../main/ets/common/SearchSuggest';
import { Format } from '../main/ets/common/Format';
import { UrlUtils } from '../main/ets/common/UrlUtils';
import { NavigationController } from '../main/ets/controller/NavigationController';
import { HistoryDay } from '../main/ets/model/HistoryDay';
import { Settings, SettingsKeys } from '../main/ets/model/Settings';

export default function searchTest() {
  describe('SearchTest', () => {
    beforeEach(() => {
      AppStorage.setOrCreate(SettingsKeys.SEARCH_SUGGESTIONS, true);
    });
    it('putsTheQueryWhereTheEngineWantsIt', 0, () => {
      expect(new SearchEngine('x', 'https://x.example/?q=', '').searchUrl('a b&c')).assertEqual('https://x.example/?q=a%20b%26c');
      expect(new SearchEngine('x', 'https://x.example/%s/all', '').searchUrl('$& 1')).assertEqual('https://x.example/%24%26%201/all');
    });
    it('acceptsOnlyUsableTemplates', 0, () => {
      expect(UrlUtils.isSearchTemplate('https://x.example/?q=%s')).assertTrue();
      expect(UrlUtils.isSearchTemplate('https://x.example/?q=')).assertFalse();
      expect(UrlUtils.isSearchTemplate('https://%s.example/')).assertFalse();
      expect(UrlUtils.isSearchTemplate('javascript:alert(%s)')).assertFalse();
    });
    it('fallsBackWhenTheCustomEngineIsBroken', 0, () => {
      AppStorage.setOrCreate(SettingsKeys.ENGINE, CUSTOM_ENGINE);
      AppStorage.setOrCreate(SettingsKeys.CUSTOM_ENGINE_URL, 'nonsense');
      expect(Settings.engine().name).assertEqual('DuckDuckGo');
      AppStorage.setOrCreate(SettingsKeys.CUSTOM_ENGINE_URL, 'https://x.example/?q=%s');
      expect(Settings.engine().host).assertEqual('x.example');
      AppStorage.setOrCreate(SettingsKeys.ENGINE, 0);
    });
    it('readsSuggestionsAndRejectsAnythingElse', 0, () => {
      expect(SearchSuggest.parse('["on",["on","oniro","one"],[]]', 'on').join()).assertEqual('oniro,one');
      expect(SearchSuggest.parse('<html>', 'on').length).assertEqual(0);
      expect(SearchSuggest.parse('{"a":1}', 'on').length).assertEqual(0);
      expect(SearchSuggest.parse('["on",[1,null]]', 'on').length).assertEqual(0);
    });
    it('sendsNothingFromIncognitoForAddressesOrWhenSwitchedOff', 0, () => {
      expect(NavigationController.mayAskEngine('oniro phone', false)).assertTrue();
      expect(NavigationController.mayAskEngine('oniro phone', true)).assertFalse();
      expect(NavigationController.mayAskEngine('intranet.example/secret', false)).assertFalse();
      expect(NavigationController.mayAskEngine('mailto:me', false)).assertFalse();
      AppStorage.setOrCreate(SettingsKeys.SEARCH_SUGGESTIONS, false);
      expect(NavigationController.mayAskEngine('oniro phone', false)).assertFalse();
    });
  });

  describe('OtherAppLinksTest', () => {
    it('tellsThemFromWhatTheEngineOpens', 0, () => {
      expect(UrlUtils.isForOtherApp('mailto:a@b.example')).assertTrue();
      expect(UrlUtils.isForOtherApp('TEL:+123')).assertTrue();
      expect(UrlUtils.isForOtherApp('https://a.example')).assertFalse();
      expect(UrlUtils.isForOtherApp('blob:https://a.example/1')).assertFalse();
      expect(UrlUtils.isForOtherApp('about:blank')).assertFalse();
    });
    it('takesOnlyAWebPageFromAnIntentLink', 0, () => {
      expect(UrlUtils.intentFallback('intent://x#Intent;scheme=y;S.browser_fallback_url=https%3A%2F%2Fa.example%2F;end'))
        .assertEqual('https://a.example/');
      expect(UrlUtils.intentFallback('intent://x#Intent;S.browser_fallback_url=javascript%3Aalert(1);end')).assertEqual('');
      expect(UrlUtils.intentFallback('mailto:x')).assertEqual('');
    });
  });

  describe('HistoryDayTest', () => {
    it('groupsByCalendarDay', 0, () => {
      const now: number = new Date(2026, 2, 29, 12, 0).getTime();
      const at = (month: number, day: number, hour: number, year: number = 2026): HistoryEntry =>
        new HistoryEntry(day, 'https://a.example', '', new Date(year, month, day, hour).getTime(), 1);
      const days: HistoryDay[] = HistoryDay.group([at(2, 29, 11), at(2, 29, 0), at(2, 28, 23), at(2, 3, 5), at(11, 31, 5, 2025)], now);
      expect(days.map((day: HistoryDay) => day.label + day.entries.length).join())
        .assertEqual('Today2,Yesterday1,3 Mar1,31 Dec 20251');
    });
    it('writesSizes', 0, () => {
      expect(Format.bytes(0)).assertEqual('0 B');
      expect(Format.bytes(1536)).assertEqual('1.5 KB');
      expect(Format.bytes(250 * 1024 * 1024)).assertEqual('250 MB');
    });
  });
}
