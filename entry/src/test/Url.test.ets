/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { describe, expect, it } from '@ohos/hypium';
import { SearchEngine } from '../main/ets/common/Types';
import { UrlUtils } from '../main/ets/common/UrlUtils';

const ENGINE: SearchEngine = new SearchEngine('Test', 'https://search.test/?q=', 'search.test');

export default function urlTest() {
  describe('UrlTest', () => {
    it('typedAddressesAreOpened', 0, () => {
      expect(UrlUtils.toNavigationUrl('example.org/a?b=1', ENGINE)).assertEqual('https://example.org/a?b=1');
      expect(UrlUtils.toNavigationUrl(' http://example.org ', ENGINE)).assertEqual('http://example.org');
      expect(UrlUtils.toNavigationUrl('localhost:8080/x', ENGINE)).assertEqual('https://localhost:8080/x');
      expect(UrlUtils.toNavigationUrl('example.org:8443/x', ENGINE)).assertEqual('https://example.org:8443/x');
      expect(UrlUtils.toNavigationUrl('10.0.0.1:81', ENGINE)).assertEqual('https://10.0.0.1:81');
    });

    it('otherTextIsSearched', 0, () => {
      expect(UrlUtils.toNavigationUrl('two words', ENGINE)).assertEqual('https://search.test/?q=two%20words');
      expect(UrlUtils.toNavigationUrl('oniro', ENGINE)).assertEqual('https://search.test/?q=oniro');
      expect(UrlUtils.toNavigationUrl('javascript:alert(1)', ENGINE))
        .assertEqual('https://search.test/?q=javascript%3Aalert(1)');
      expect(UrlUtils.toNavigationUrl('   ', ENGINE)).assertEqual('');
    });

    it('externalLinksAreWebAddressesOnly', 0, () => {
      expect(UrlUtils.externalUrl('https://example.org/a')).assertEqual('https://example.org/a');
      expect(UrlUtils.externalUrl('HTTP://Example.org')).assertEqual('HTTP://Example.org');
      const refused: string[] = ['', 'file:///data/storage/el2/base/preferences/browser_prefs',
        'data:text/html,<h1>Bank</h1>', 'javascript:alert(1)', 'about:blank', 'resource://rawfile/x',
        'example.org', 'https://', 'https:///path', 'https://a.test/\nfile:///x', 'https://a.test/a b'];
      for (const uri of refused) {
        expect(UrlUtils.externalUrl(uri)).assertEqual('');
      }
    });

    it('originIgnoresCasePathAndDefaultPort', 0, () => {
      expect(UrlUtils.origin('https://User@Example.org:443/a#b')).assertEqual('https://example.org');
      expect(UrlUtils.origin('http://example.org:80?x')).assertEqual('http://example.org');
      expect(UrlUtils.origin('https://example.org:8443/a')).assertEqual('https://example.org:8443');
      expect(UrlUtils.origin('data:text/html,x')).assertEqual('');
    });

    it('hostSkipsCredentialsAndPort', 0, () => {
      expect(UrlUtils.host('https://bank.test@evil.test:8443/login')).assertEqual('evil.test');
      expect(UrlUtils.shortHost('https://www.example.org/')).assertEqual('example.org');
      expect(UrlUtils.host('about:blank')).assertEqual('');
    });

    it('prettyDropsOnlyNoise', 0, () => {
      expect(UrlUtils.pretty('https://www.example.org/')).assertEqual('example.org');
      expect(UrlUtils.pretty('http://example.org/a/')).assertEqual('example.org/a/');
    });

    it('downloadNameComesFromThePath', 0, () => {
      expect(UrlUtils.fileNameOf('https://a.test/x/file.zip?token=1', 'f')).assertEqual('file.zip');
      expect(UrlUtils.fileNameOf('https://a.test/x/', 'f')).assertEqual('f');
    });
  });
}
