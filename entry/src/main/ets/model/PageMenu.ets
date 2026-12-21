/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
/** What the user held a finger on: a link, a picture, or a picture that is a link. */
export class PageMenu {
  link: string;
  picture: string;
  /** Puts the picture on the clipboard and ends the engine's menu. */
  copyPicture: () => void;
  /** The engine waits for this when nothing was copied. */
  close: () => void;

  constructor(link: string, picture: string, copyPicture: () => void, close: () => void) {
    this.link = link;
    this.picture = picture;
    this.copyPicture = copyPicture;
    this.close = close;
  }
}
