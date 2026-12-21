/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */

let nextRequestId: number = 1;

export enum DialogKind {
  MESSAGE = 0,
  CONFIRM = 1,
  PROMPT = 2,
  SSL = 3,
  PERMISSION = 4,
  /** Two fields, such as a user name and a password. */
  FORM = 5
}

/**
 * A modal request raised by web content and rendered in-page by the shell,
 * so the browser never depends on system sub-window dialogs.
 */
export class DialogRequest {
  /** Tells two requests apart, even with the same text. */
  id: number = nextRequestId++;
  kind: DialogKind = DialogKind.MESSAGE;
  title: string = '';
  message: string = '';
  defaultValue: string = '';
  confirmLabel: string = 'OK';
  cancelLabel: string = 'Cancel';
  /** Labels and start value of the fields of a FORM. */
  firstLabel: string = '';
  secondLabel: string = '';
  secondValue: string = '';
  /** The second field is a password. */
  secret: boolean = false;
  confirm: (text: string, second: string) => void = () => {};
  cancel: () => void = () => {};
  /** Closed without an answer: Back, or its page is gone. Set it where that differs from saying no. */
  dismiss: (() => void) | undefined = undefined;

  constructor(kind: DialogKind, title: string, message: string, confirm: (text: string, second: string) => void,
              cancel: () => void, defaultValue: string = '', confirmLabel: string = 'OK',
              cancelLabel: string = 'Cancel') {
    this.kind = kind;
    this.title = title;
    this.message = message;
    this.confirm = confirm;
    this.cancel = cancel;
    this.defaultValue = defaultValue;
    this.confirmLabel = confirmLabel;
    this.cancelLabel = cancelLabel;
  }

  /** Ask for two texts at once. */
  static form(title: string, message: string, confirmLabel: string, first: string, firstValue: string, second: string,
    secondValue: string, confirm: (first: string, second: string) => void, cancel: () => void = () => {}): DialogRequest {
    const request: DialogRequest =
      new DialogRequest(DialogKind.FORM, title, message, confirm, cancel, firstValue, confirmLabel, 'Cancel');
    request.firstLabel = first;
    request.secondLabel = second;
    request.secondValue = secondValue;
    return request;
  }
}
