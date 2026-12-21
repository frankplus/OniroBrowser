/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * What the user decided about each site. Held in memory because the engine
 * wants some answers at once.
 */

/** Stored in the database, so the names must not change. */
export enum SiteKind {
  CAMERA = 'camera',
  MICROPHONE = 'microphone',
  LOCATION = 'location',
  SENSORS = 'sensors',
  MIDI = 'midi',
  POPUPS = 'popups'
}

export enum SiteDecision {
  /** Nothing remembered: ask, or for pop-ups, block and say so. */
  ASK = 0,
  ALLOW = 1,
  BLOCK = 2
}

export class SiteRule {
  origin: string;
  kind: SiteKind;
  decision: SiteDecision;

  constructor(origin: string, kind: SiteKind, decision: SiteDecision) {
    this.origin = origin;
    this.kind = kind;
    this.decision = decision;
  }
}

export class SitePermissions {
  private static rules: Map<string, SiteRule> = new Map();
  private static persist: (rule: SiteRule) => void = () => {};

  static load(rules: SiteRule[], persist: (rule: SiteRule) => void): void {
    SitePermissions.rules = new Map();
    for (const rule of rules) {
      SitePermissions.rules.set(SitePermissions.key(rule.origin, rule.kind), rule);
    }
    SitePermissions.persist = persist;
  }

  static get(origin: string, kind: SiteKind): SiteDecision {
    return SitePermissions.rules.get(SitePermissions.key(origin, kind))?.decision ?? SiteDecision.ASK;
  }

  /** An address without an origin, such as data:, cannot be told from another one and is never remembered. */
  static set(origin: string, kind: SiteKind, decision: SiteDecision): void {
    if (origin.length === 0) {
      return;
    }
    const rule: SiteRule = new SiteRule(origin, kind, decision);
    if (decision === SiteDecision.ASK) {
      SitePermissions.rules.delete(SitePermissions.key(origin, kind));
    } else {
      SitePermissions.rules.set(SitePermissions.key(origin, kind), rule);
    }
    SitePermissions.persist(rule);
  }

  /**
   * The answer to a request for several things at once: blocked if one is, and
   * allowed only if all are. An incognito tab honours a block but asks again
   * for what a normal tab was allowed.
   */
  static decide(origin: string, kinds: SiteKind[], incognito: boolean): SiteDecision {
    let answer: SiteDecision = kinds.length > 0 && !incognito ? SiteDecision.ALLOW : SiteDecision.ASK;
    for (const kind of kinds) {
      const decision: SiteDecision = SitePermissions.get(origin, kind);
      if (decision === SiteDecision.BLOCK) {
        return SiteDecision.BLOCK;
      }
      if (decision === SiteDecision.ASK) {
        answer = SiteDecision.ASK;
      }
    }
    return answer;
  }

  static forOrigin(origin: string): SiteRule[] {
    return Array.from(SitePermissions.rules.values()).filter((rule: SiteRule) => rule.origin === origin);
  }

  static count(): number {
    return SitePermissions.rules.size;
  }

  static clearAll(): void {
    for (const rule of Array.from(SitePermissions.rules.values())) {
      SitePermissions.set(rule.origin, rule.kind, SiteDecision.ASK);
    }
  }

  static label(kind: SiteKind): string {
    switch (kind) {
      case SiteKind.CAMERA:
        return 'Camera';
      case SiteKind.MICROPHONE:
        return 'Microphone';
      case SiteKind.LOCATION:
        return 'Location';
      case SiteKind.SENSORS:
        return 'Motion sensors';
      case SiteKind.MIDI:
        return 'MIDI devices';
      default:
        return 'Pop-ups';
    }
  }

  /** The engine's name for a resource a page asks for. */
  static kindOf(resource: string): SiteKind | undefined {
    switch (resource) {
      case 'TYPE_VIDEO_CAPTURE':
        return SiteKind.CAMERA;
      case 'TYPE_AUDIO_CAPTURE':
        return SiteKind.MICROPHONE;
      case 'TYPE_SENSOR':
        return SiteKind.SENSORS;
      case 'TYPE_MIDI_SYSEX':
        return SiteKind.MIDI;
      default:
        return undefined;
    }
  }

  private static key(origin: string, kind: SiteKind): string {
    return kind + ' ' + origin;
  }
}
