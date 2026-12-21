/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * The omnibox: its text, edit mode and suggestions, and where a typed address
 * leads. Also tracks whether the page in front is bookmarked.
 */
import { BookmarkStore } from '../model/BookmarkStore';
import { BrowserStore } from '../model/BrowserStore';
import { BrowserTab } from '../model/BrowserTab';
import { Settings, SettingsKeys } from '../model/Settings';
import { HistoryEntry, Suggestion, SuggestionKind } from '../common/Types';
import { SearchSuggest } from '../common/SearchSuggest';
import { UrlUtils } from '../common/UrlUtils';
import { TabManager } from './TabManager';

const RECENT_LIMIT: number = 8;
const MATCH_LIMIT: number = 6;
/** Wait for a pause in typing before asking the search engine. */
const SUGGEST_DELAY_MS: number = 250;

@Observed
export class NavigationController {
  @Track text: string = '';
  @Track editing: boolean = false;
  @Track suggestions: Suggestion[] = [];
  @Track bookmarked: boolean = false;
  private tabs: TabManager;
  /** Numbers the lookups, so a slow old answer cannot replace a newer one. */
  private lookup: number = 0;
  private suggestTimer: number = -1;

  constructor(tabs: TabManager) {
    this.tabs = tabs;
  }

  /** Show the address of the front tab. */
  sync(): void {
    const tab: BrowserTab = this.tabs.active;
    this.text = tab.isHome ? '' : UrlUtils.pretty(tab.url);
  }

  /** The front tab changed: leave edit mode and show the new address. */
  onActiveChanged(): void {
    this.cancelEditing();
    this.refreshBookmark();
  }

  /** The user focused the field. Editing works on the real URL, not the shortened form. */
  beginEditing(): void {
    this.editing = true;
    const tab: BrowserTab = this.tabs.active;
    if (!tab.isHome && tab.url.length > 0) {
      this.text = tab.url;
    }
    this.suggest(this.text);
  }

  cancelEditing(): void {
    this.editing = false;
    this.clearSuggestions();
    this.sync();
  }

  /** Go to an address or search for the text. False when there is nothing to do. */
  go(text: string): boolean {
    const target: string = UrlUtils.toNavigationUrl(text, Settings.engine());
    if (target.length === 0) {
      return false;
    }
    const tab: BrowserTab = this.tabs.active;
    tab.lastUsed = new Date().getTime();
    tab.navigate(target);
    this.editing = false;
    this.clearSuggestions();
    this.text = UrlUtils.pretty(target);
    this.tabs.enforceBudget();
    this.refreshBookmark();
    return true;
  }

  goHome(): void {
    this.tabs.active.goHome();
    this.sync();
    this.refreshBookmark();
  }

  suggest(query: string): void {
    const ticket: number = ++this.lookup;
    const trimmed: string = query.trim();
    const head: Suggestion[] = NavigationController.directSuggestions(trimmed);
    if (head.length > 0) {
      this.suggestions = head;
    }
    const found: Promise<HistoryEntry[]> = trimmed.length === 0 ?
      BrowserStore.recentHistory(RECENT_LIMIT) : BrowserStore.searchHistory(trimmed, MATCH_LIMIT);
    found.then((rows: HistoryEntry[]) => {
      if (this.editing && ticket === this.lookup) {
        this.suggestions = head.concat(rows.map((entry: HistoryEntry) => new Suggestion(SuggestionKind.HISTORY,
          entry.title.length > 0 ? entry.title : UrlUtils.shortHost(entry.url),
          UrlUtils.pretty(entry.url), entry.url)));
        this.askEngine(trimmed, ticket);
      }
    });
  }

  /** Add completions of the search engine at the end, if the user wants them. Never from an incognito tab. */
  private askEngine(text: string, ticket: number): void {
    clearTimeout(this.suggestTimer);
    if (!NavigationController.mayAskEngine(text, this.tabs.active.incognito)) {
      return;
    }
    this.suggestTimer = setTimeout(() => {
      SearchSuggest.fetch(Settings.engine(), text).then((words: string[]) => {
        if (this.editing && ticket === this.lookup) {
          this.suggestions = this.suggestions.concat(words.map((word: string) =>
            new Suggestion(SuggestionKind.SEARCH, word, '', Settings.engine().searchUrl(word))));
        }
      });
    }, SUGGEST_DELAY_MS);
  }

  /** Addresses are nobody's business either, so only words are sent. */
  static mayAskEngine(text: string, incognito: boolean): boolean {
    return !incognito && text.length > 1 && Settings.bool(SettingsKeys.SEARCH_SUGGESTIONS, false) &&
      !UrlUtils.looksLikeUrl(text) && UrlUtils.scheme(text).length === 0;
  }

  /** What the typed text itself offers, before history is searched. */
  static directSuggestions(trimmed: string): Suggestion[] {
    const out: Suggestion[] = [];
    if (trimmed.length === 0) {
      return out;
    }
    if (UrlUtils.looksLikeUrl(trimmed)) {
      out.push(new Suggestion(SuggestionKind.DIRECT, trimmed, 'Open this address',
        UrlUtils.toNavigationUrl(trimmed, Settings.engine())));
    }
    out.push(new Suggestion(SuggestionKind.SEARCH, trimmed, 'Search with ' + Settings.engine().name,
      Settings.engine().searchUrl(trimmed)));
    return out;
  }

  refreshBookmark(): void {
    const tab: BrowserTab = this.tabs.active;
    if (tab.isHome || tab.url.length === 0) {
      this.bookmarked = false;
      return;
    }
    const url: string = tab.url;
    BookmarkStore.contains(url).then((exists: boolean) => {
      if (this.tabs.active.url === url) {
        this.bookmarked = exists;
      }
    });
  }

  /** Add or remove the bookmark of the front page; resolves to what to tell the user. */
  async toggleBookmark(): Promise<string> {
    const tab: BrowserTab = this.tabs.active;
    if (tab.isHome || tab.url.length === 0) {
      return 'Nothing to bookmark';
    }
    const url: string = tab.url;
    const title: string = tab.label();
    const exists: boolean = await BookmarkStore.contains(url);
    if (exists) {
      await BookmarkStore.remove(url);
    } else {
      await BookmarkStore.add(url, title);
    }
    this.refreshBookmark();
    return exists ? 'Bookmark removed' : 'Bookmarked';
  }

  private clearSuggestions(): void {
    this.lookup++;
    clearTimeout(this.suggestTimer);
    this.suggestions = [];
  }
}
