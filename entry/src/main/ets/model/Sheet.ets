/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
/** One row of a bottom sheet. */
export class SheetAction {
  icon: Resource;
  label: string;
  run: () => void;
  danger: boolean;

  constructor(icon: Resource, label: string, run: () => void, danger: boolean = false) {
    this.icon = icon;
    this.label = label;
    this.run = run;
    this.danger = danger;
  }
}

/** A list of things to do with a link, a picture, a file or an entry. */
@Observed
export class SheetModel {
  title: string;
  actions: SheetAction[];
  /** The user left without choosing. */
  onDismiss: () => void;

  constructor(title: string, actions: SheetAction[], onDismiss: () => void = () => {}) {
    this.title = title;
    this.actions = actions;
    this.onDismiss = onDismiss;
  }
}

let nextNoticeId: number = 1;

/** A short message with one thing the user can do about it. */
export class Notice {
  /** Two notices may say the same and still do different things. */
  readonly id: number = nextNoticeId++;
  message: string;
  actionLabel: string;
  run: () => void;

  constructor(message: string, actionLabel: string, run: () => void) {
    this.message = message;
    this.actionLabel = actionLabel;
    this.run = run;
  }
}
