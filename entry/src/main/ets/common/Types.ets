/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */

/** A row of the `history` table. */
export class HistoryEntry {
  id: number = 0;
  url: string = '';
  title: string = '';
  visitTime: number = 0;
  visitCount: number = 1;

  constructor(id: number, url: string, title: string, visitTime: number, visitCount: number) {
    this.id = id;
    this.url = url;
    this.title = title;
    this.visitTime = visitTime;
    this.visitCount = visitCount;
  }
}

/** A row of the `bookmarks` table. */
export class BookmarkEntry {
  id: number = 0;
  url: string = '';
  title: string = '';
  created: number = 0;
  folderId: number = ROOT_FOLDER;

  constructor(id: number, url: string, title: string, created: number, folderId: number) {
    this.id = id;
    this.url = url;
    this.title = title;
    this.created = created;
    this.folderId = folderId;
  }
}

/** The id of the top level, which has no row of its own. */
export const ROOT_FOLDER: number = 0;

/** A row of the `bookmark_folders` table. */
export class BookmarkFolder {
  id: number = 0;
  parentId: number = ROOT_FOLDER;
  title: string = '';

  constructor(id: number, parentId: number, title: string) {
    this.id = id;
    this.parentId = parentId;
    this.title = title;
  }
}

/** One entry of the omnibox drop-down. */
export enum SuggestionKind {
  SEARCH = 0,
  HISTORY = 1,
  BOOKMARK = 2,
  DIRECT = 3
}

export class Suggestion {
  kind: SuggestionKind = SuggestionKind.SEARCH;
  title: string = '';
  subtitle: string = '';
  target: string = '';

  constructor(kind: SuggestionKind, title: string, subtitle: string, target: string) {
    this.kind = kind;
    this.title = title;
    this.subtitle = subtitle;
    this.target = target;
  }
}

/** A search provider the omnibox can hand a free-text query to. */
export class SearchEngine {
  name: string = '';
  /** Address with %s for the query; without one the query goes at the end. */
  queryUrl: string = '';
  host: string = '';
  /** Where to ask for completions, or '' when the engine offers none. */
  suggestUrl: string = '';

  constructor(name: string, queryUrl: string, host: string, suggestUrl: string = '') {
    this.name = name;
    this.queryUrl = queryUrl;
    this.host = host;
    this.suggestUrl = suggestUrl;
  }

  searchUrl(text: string): string {
    const query: string = encodeURIComponent(text);
    // split and join: a "$" in the query has no special meaning there.
    return this.queryUrl.includes('%s') ? this.queryUrl.split('%s').join(query) : this.queryUrl + query;
  }
}

export const SEARCH_ENGINES: SearchEngine[] = [
  new SearchEngine('DuckDuckGo', 'https://duckduckgo.com/?q=', 'duckduckgo.com',
    'https://duckduckgo.com/ac/?type=list&q='),
  new SearchEngine('Google', 'https://www.google.com/search?q=', 'google.com',
    'https://www.google.com/complete/search?client=firefox&q='),
  new SearchEngine('Bing', 'https://www.bing.com/search?q=', 'bing.com',
    'https://www.bing.com/osjson.aspx?query='),
  new SearchEngine('Startpage', 'https://www.startpage.com/sp/search?query=', 'startpage.com'),
  new SearchEngine('Wikipedia', 'https://en.wikipedia.org/w/index.php?search=', 'wikipedia.org',
    'https://en.wikipedia.org/w/api.php?action=opensearch&search=')
];

/** Engine index that stands for the user's own engine. */
export const CUSTOM_ENGINE: number = 100;

/** Persisted shape of one tab in the restored session. */
export interface SessionTabRecord {
  url: string;
  title: string;
}

/** Persisted shape of the whole session. */
export interface SessionRecord {
  tabs: SessionTabRecord[];
  activeIndex: number;
}

/** Which full-screen surface is stacked over the web content. */
export enum OverlayKind {
  NONE = 0,
  TABS = 1,
  BOOKMARKS = 2,
  HISTORY = 3,
  SETTINGS = 4,
  MENU = 5,
  DOWNLOADS = 6
}

/** A shortcut tile on the new-tab page. */
export class SpeedDialItem {
  label: string = '';
  url: string = '';
  glyph: string = '';
  tint: string = '';

  constructor(label: string, url: string, glyph: string, tint: string) {
    this.label = label;
    this.url = url;
    this.glyph = glyph;
    this.tint = tint;
  }
}

export const DEFAULT_SPEED_DIAL: SpeedDialItem[] = [
  new SpeedDialItem('Oniro', 'https://oniroproject.org', 'O', '#2F6FED'),
  new SpeedDialItem('OpenHarmony', 'https://www.openharmony.cn', 'H', '#0A59F7'),
  new SpeedDialItem('Wikipedia', 'https://en.wikipedia.org', 'W', '#4B5563'),
  new SpeedDialItem('DuckDuckGo', 'https://duckduckgo.com', 'D', '#DE5833'),
  new SpeedDialItem('GitHub', 'https://github.com', 'G', '#24292F'),
  new SpeedDialItem('Hacker News', 'https://news.ycombinator.com', 'Y', '#FF6600'),
  new SpeedDialItem('OpenStreetMap', 'https://www.openstreetmap.org', 'M', '#7EBC6F'),
  new SpeedDialItem('Wikinews', 'https://en.wikinews.org', 'N', '#0B7285')
];
