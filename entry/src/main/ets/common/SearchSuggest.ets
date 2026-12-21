/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Asks the search engine to complete what the user types. Off by default,
 * because it sends every few keystrokes to the engine.
 */
import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { SearchEngine } from './Types';
import { Logger } from './Logger';

const TIMEOUT_MS: number = 4000;
const LIMIT: number = 5;

export class SearchSuggest {
  static async fetch(engine: SearchEngine, text: string): Promise<string[]> {
    if (engine.suggestUrl.length === 0) {
      return [];
    }
    const request: http.HttpRequest = http.createHttp();
    try {
      const answer: http.HttpResponse = await request.request(engine.suggestUrl + encodeURIComponent(text), {
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: TIMEOUT_MS,
        readTimeout: TIMEOUT_MS,
        usingCache: false
      });
      return answer.responseCode === 200 ? SearchSuggest.parse(answer.result as string, text) : [];
    } catch (err) {
      Logger.info('search suggestions: ' + (err as BusinessError).code);
      return [];
    } finally {
      request.destroy();
    }
  }

  /** OpenSearch suggestions: ["typed text", ["first", "second", ...], ...] */
  static parse(raw: string, text: string): string[] {
    let answer: Object[];
    try {
      answer = JSON.parse(raw) as Object[];
    } catch (err) {
      return [];
    }
    if (!Array.isArray(answer) || !Array.isArray(answer[1])) {
      return [];
    }
    const out: string[] = [];
    for (const item of answer[1] as Object[]) {
      if (typeof item === 'string' && item.length > 0 && item.toLowerCase() !== text.toLowerCase() &&
        out.length < LIMIT) {
        out.push(item);
      }
    }
    return out;
  }
}
