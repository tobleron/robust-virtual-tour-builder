// @efficiency-role: orchestrator
/**
 * Application Entry Point
 * 
 * This file serves as the entry point for Rsbuild. It imports the CSS
 * (which includes Tailwind directives) and then imports the ReScript-compiled
 * Main.bs.js module.
 */

// Import Main Stylesheet (includes Tailwind and all modules)
import '../css/style.css';

import {
  normalizeProjectDataForBuilder,
  renderBuilderFramework,
  renderPageFramework,
  resolveAppSurface,
  setBuilderBootState,
} from './site/PageFramework.js';
import { getAuthSession, getLocalSetupStatus } from './site/PageFrameworkAuth.js';
import {
  blockSaving,
  readSessionId,
  remember,
  syncUrl,
} from './site/LastProjectStore.js';

const appRoot = document.getElementById('app');
const routeTarget = resolveAppSurface(window.location.pathname, window.location.hostname);
const DEV_HOSTS = new Set(['localhost', '127.0.0.1', '0.0.0.0']);

function authHeaderValue() {
  const token = window.localStorage ? window.localStorage.getItem('auth_token') : null;
  if (token && token.trim() !== '') return `Bearer ${token}`;
  return null;
}

async function preloadDashboardProjectIfRequested() {
  const params = new URLSearchParams(window.location.search || '');
  const snapshotId = params.get('snapshotId');
  const requestedInUrl = params.get('projectId');
  // A plain /builder carries no project, and that used to mean the reloaded
  // builder had nothing to open. The project the browser had open is kept in
  // local storage, so a reload reopens it instead of starting an empty tour.
  const storedId = requestedInUrl ? null : readSessionId();
  const projectId = requestedInUrl || storedId;
  if (!projectId) {
    setBuilderBootState(false, '');
    return;
  }
  const restoringStoredProject = !requestedInUrl;

  const auth = authHeaderValue();
  setBuilderBootState(
    true,
    snapshotId
      ? 'Loading saved snapshot...'
      : restoringStoredProject
        ? 'Reopening your last tour...'
        : 'Loading saved tour...'
  );

  try {
    const headers = {};
    if (auth) headers.Authorization = auth;
    setBuilderBootState(true, 'Fetching saved project...');
    const endpoint = snapshotId
      ? `/api/project/dashboard/projects/${encodeURIComponent(projectId)}/snapshots/${encodeURIComponent(snapshotId)}`
      : `/api/project/dashboard/projects/${encodeURIComponent(projectId)}`;
    const response = await fetch(endpoint, {
      method: 'GET',
      headers,
      credentials: 'include',
    });
    if (!response.ok) {
      setBuilderBootState(false, '');
      // A project was expected and did not arrive. Letting the builder save
      // here is how a broker ends up with an empty tour beside the real one.
      blockSaving(
        'Your last tour could not be opened, so saving is off until it loads.'
      );
      return;
    }

    const payload = await response.json();
    if (payload && payload.projectData) {
      const sessionId = payload.sessionId || projectId;
      window.__VTB_BOOT_PROJECT_DATA__ = normalizeProjectDataForBuilder(sessionId, payload.projectData);
      window.__VTB_BOOT_PROJECT_SESSION_ID__ = sessionId;
      // The version of the copy being handed to the builder. Taken from this
      // response, not a follow-up request: a version fetched separately can be
      // one this tab never rendered.
      window.__VTB_BOOT_PROJECT_UPDATED_AT__ =
        typeof payload.updatedAt === 'string' ? payload.updatedAt : undefined;
      const label =
        (payload.projectData && typeof payload.projectData.tourName === 'string' && payload.projectData.tourName.trim()) ||
        'saved tour';
      window.__VTB_BOOT_PROJECT_LABEL__ = label;
      remember(sessionId, label);
      syncUrl(sessionId);
      setBuilderBootState(true, 'Starting builder...');
      return;
    }
    setBuilderBootState(false, '');
    blockSaving('Your last tour came back empty, so saving is off until it loads.');
  } catch (_error) {
    // Keep boot resilient; the builder still opens, but it cannot write over a
    // tour it never managed to read.
    setBuilderBootState(false, '');
    blockSaving('Your last tour could not be opened, so saving is off until it loads.');
  }
}

if (routeTarget === 'builder') {
  const params = new URLSearchParams(window.location.search || '');
  const requestedProjectId = params.get('projectId');
  if (requestedProjectId) {
    setBuilderBootState(true, 'Preparing saved project...');
  } else {
    setBuilderBootState(false, '');
  }

  Promise.all([getAuthSession(), getLocalSetupStatus()]).then(([session, setupStatus]) => {
    if (setupStatus?.setupRequired) {
      window.location.assign('/setup');
      return;
    }
    if (!session?.authenticated) {
      window.location.assign('/signin');
      return;
    }

    renderBuilderFramework(appRoot);
    preloadDashboardProjectIfRequested().finally(() => {
      import('./Main.bs.js');
    });
  });
} else {
  renderPageFramework(appRoot, routeTarget);
}
