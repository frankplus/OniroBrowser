/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 */
import logicSuites from '../../../test/List.test';
import storeTest from './Store.test';

export default function testsuite() {
  logicSuites();
  storeTest();
}
