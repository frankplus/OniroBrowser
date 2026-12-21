/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Reads and writes the bookmark file every browser can exchange: the Netscape
 * HTML format, nested lists of links.
 */
import { BookmarkEntry, BookmarkFolder, ROOT_FOLDER } from '../common/Types';
import { UrlUtils } from '../common/UrlUtils';

/** A bookmark, or a folder when it has no address. */
export class BookmarkNode {
  title: string;
  url: string;
  created: number;
  children: BookmarkNode[] = [];

  constructor(title: string, url: string, created: number) {
    this.title = title;
    this.url = url;
    this.created = created;
  }
}

/** The tags that carry structure. Everything between them is ignored. */
const TOKEN: string = '<h3([^>]*)>([\\s\\S]*?)</h3>|<a\\s([^>]*)>([\\s\\S]*?)</a>|<dl[^>]*>|</dl>';
/** A hostile file must not make the import recurse without end. */
const MAX_DEPTH: number = 50;

export class BookmarkFile {
  static parse(html: string, now: number): BookmarkNode[] {
    const root: BookmarkNode = new BookmarkNode('', '', now);
    const open: BookmarkNode[] = [root];
    let heading: BookmarkNode | undefined = undefined;
    let skipped: number = 0;
    const tokens: RegExp = new RegExp(TOKEN, 'gi');
    let match: RegExpExecArray | null = tokens.exec(html);
    while (match !== null) {
      const tag: string = match[0].substring(0, 4).toLowerCase();
      const parent: BookmarkNode = open[open.length - 1];
      if (tag.startsWith('<h3')) {
        heading = new BookmarkNode(BookmarkFile.text(match[2]), '', BookmarkFile.date(match[1], now));
        parent.children.push(heading);
      } else if (tag.startsWith('<a')) {
        const url: string = BookmarkFile.attribute(match[3], 'href');
        // Scripts, and the internal pages of other browsers, are of no use here.
        if (UrlUtils.origin(url).length > 0) {
          parent.children.push(new BookmarkNode(BookmarkFile.text(match[4]), url, BookmarkFile.date(match[3], now)));
        }
      } else if (tag.startsWith('<dl')) {
        // The outermost list has no heading and stands for the top level.
        if (open.length <= MAX_DEPTH) {
          open.push(heading ?? parent);
        } else {
          skipped++;
        }
        heading = undefined;
      } else if (skipped > 0) {
        skipped--;
      } else if (open.length > 1) {
        open.pop();
      }
      match = tokens.exec(html);
    }
    return root.children;
  }

  static write(folders: BookmarkFolder[], entries: BookmarkEntry[]): string {
    return '<!DOCTYPE NETSCAPE-Bookmark-file-1>\n' +
      '<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">\n' +
      '<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n' +
      BookmarkFile.writeFolder(ROOT_FOLDER, folders, entries, '');
  }

  private static writeFolder(id: number, folders: BookmarkFolder[], entries: BookmarkEntry[], indent: string): string {
    let out: string = indent + '<DL><p>\n';
    for (const folder of folders) {
      if (folder.parentId === id) {
        out += indent + '    <DT><H3>' + BookmarkFile.escape(folder.title) + '</H3>\n' +
          BookmarkFile.writeFolder(folder.id, folders, entries, indent + '    ');
      }
    }
    for (const entry of entries) {
      if (entry.folderId === id) {
        out += indent + '    <DT><A HREF="' + BookmarkFile.escape(entry.url) + '" ADD_DATE="' +
          Math.floor(entry.created / 1000) + '">' + BookmarkFile.escape(entry.title) + '</A>\n';
      }
    }
    return out + indent + '</DL><p>\n';
  }

  private static attribute(attributes: string, name: string): string {
    const found: RegExpExecArray | null =
      new RegExp('(?:^|\\s)' + name + '\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))', 'i').exec(attributes);
    if (found === null) {
      return '';
    }
    return BookmarkFile.unescape(found[1] ?? found[2] ?? found[3] ?? '').trim();
  }

  private static date(attributes: string, now: number): number {
    const seconds: number = Number.parseInt(BookmarkFile.attribute(attributes, 'add_date'));
    return seconds > 0 ? seconds * 1000 : now;
  }

  private static text(html: string): string {
    return BookmarkFile.unescape(html.replace(new RegExp('<[^>]*>', 'g'), '')).trim();
  }

  private static escape(text: string): string {
    return text.replace(new RegExp('&', 'g'), '&amp;').replace(new RegExp('<', 'g'), '&lt;')
      .replace(new RegExp('>', 'g'), '&gt;').replace(new RegExp('"', 'g'), '&quot;');
  }

  private static unescape(text: string): string {
    return text.replace(new RegExp('&(#x?[0-9a-f]+|amp|lt|gt|quot|apos|nbsp);', 'gi'), (whole: string, name: string) => {
      const lower: string = name.toLowerCase();
      if (lower.startsWith('#')) {
        const code: number = lower.startsWith('#x') ? Number.parseInt(lower.substring(2), 16) :
          Number.parseInt(lower.substring(1));
        return code > 0 && code <= 0x10FFFF ? String.fromCodePoint(code) : whole;
      }
      switch (lower) {
        case 'amp':
          return '&';
        case 'lt':
          return '<';
        case 'gt':
          return '>';
        case 'quot':
          return '"';
        case 'apos':
          return '\'';
        default:
          return ' ';
      }
    });
  }
}
