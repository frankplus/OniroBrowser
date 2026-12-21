/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */

/** What the address bar says about a page's connection. */
export enum PageSecurity {
  /** Start page, no connection to judge, or the engine has not judged it yet. */
  NONE = 0,
  /** HTTPS with a certificate the engine accepted. */
  SECURE = 1,
  /** Plain HTTP. */
  INSECURE = 2,
  /** HTTPS with a bad certificate, open only because the user chose to continue. */
  CERT_EXCEPTION = 3
}
