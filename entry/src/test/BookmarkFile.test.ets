/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import { describe, expect, it } from '@ohos/hypium';
import { BookmarkEntry, BookmarkFolder } from '../main/ets/common/Types';
import { BookmarkFile, BookmarkNode } from '../main/ets/model/BookmarkFile';

const NOW: number = 1700000000000;

export default function bookmarkFileTest() {
  describe('BookmarkFileTest', () => {
    it('readsFoldersDatesAndEntities', 0, () => {
      const nodes: BookmarkNode[] = BookmarkFile.parse('<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<H1>Bookmarks</H1>\n<DL><p>\n' +
        '<DT><H3 ADD_DATE="1600000000">Work &amp; play</H3>\n<DL><p>\n' +
        '<DT><A HREF="https://a.example/?x=1&amp;y=2" ADD_DATE="1500000000" ICON="data:x">A &#8211; <b>b</b></A>\n' +
        '<DT><H3>Inner</H3><DL><p><DT><A HREF=\'http://b.example/\'>B</A></DL><p></DL><p>\n' +
        '<DT><A HREF="https://c.example/">C</A>\n</DL><p>', NOW);
      expect(nodes.length).assertEqual(2);
      expect(nodes[0].title).assertEqual('Work & play');
      expect(nodes[0].children[0].url).assertEqual('https://a.example/?x=1&y=2');
      expect(nodes[0].children[0].title).assertEqual('A \u2013 b');
      expect(nodes[0].children[0].created).assertEqual(1500000000000);
      expect(nodes[0].children[1].children[0].url).assertEqual('http://b.example/');
      expect(nodes[1].title).assertEqual('C');
      expect(nodes[1].created).assertEqual(NOW);
    });
    it('skipsScriptsAndOtherBrowsersPages', 0, () => {
      expect(BookmarkFile.parse('<DL><DT><A HREF="javascript:alert(1)">x</A><DT><A HREF="place:sort=8">y</A></DL>', NOW)
        .length).assertEqual(0);
    });
    it('survivesTextThatIsNoBookmarkFileAndListsWithoutAnEnd', 0, () => {
      expect(BookmarkFile.parse('hello', NOW).length).assertEqual(0);
      expect(BookmarkFile.parse('<DL>'.repeat(5000) + '<A HREF="https://a.example">A</A>' + '</DL>'.repeat(9000), NOW)
        .length).assertEqual(1);
    });
    it('readsBackWhatItWrote', 0, () => {
      const html: string = BookmarkFile.write([new BookmarkFolder(1, 0, 'One <1>'), new BookmarkFolder(2, 1, 'Two')],
        [new BookmarkEntry(1, 'https://a.example/?q="x"&y', 'A & "b"', 1500000000000, 2),
          new BookmarkEntry(2, 'https://b.example/', 'B', NOW, 0)]);
      const nodes: BookmarkNode[] = BookmarkFile.parse(html, 1);
      expect(nodes.length).assertEqual(2);
      expect(nodes[0].title).assertEqual('One <1>');
      const inner: BookmarkNode = nodes[0].children[0].children[0];
      expect(inner.url).assertEqual('https://a.example/?q="x"&y');
      expect(inner.title).assertEqual('A & "b"');
      expect(inner.created).assertEqual(1500000000000);
    });
  });
}
