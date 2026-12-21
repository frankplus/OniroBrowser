/*
 * Copyright (c) 2026 Eclipse Oniro for OpenHarmony contributors.
 * SPDX-License-Identifier: Apache-2.0
 *
 * Logic suites. They touch no device service, so they run under Node
 * (tools/unit) as well as on a device, where ohosTest includes them.
 */
import urlTest from './Url.test';
import userAgentTest from './UserAgent.test';
import securityTest from './PageSecurity.test';
import sessionPlanTest from './SessionPlan.test';
import dialogQueueTest from './DialogQueue.test';
import tabManagerTest from './TabManager.test';
import bookmarkFileTest from './BookmarkFile.test';
import searchTest from './Search.test';
import sitePermissionsTest from './SitePermissions.test';

export default function testsuite() {
  urlTest();
  userAgentTest();
  securityTest();
  sessionPlanTest();
  dialogQueueTest();
  tabManagerTest();
  bookmarkFileTest();
  searchTest();
  sitePermissionsTest();
}
