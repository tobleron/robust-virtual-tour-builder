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

/* A draft the person asked to get back. The badge says "last session's changes
   were not restored" over work that is on this device; without a way to apply it
   that sentence is an apology, not a repair. The apply path is this slot: the
   builder writes the draft here and reloads, and boot hands it to the builder
   through the same normalization the server copy gets. Applying a draft any other
   way meant decoding it a second time, which is what once replaced a live tour
   with an empty one. */
const PENDING_DRAFT_KEY = 'vtb_pending_draft_restore';

function takePendingDraft(projectId) {
  try {
    const store = window.localStorage;
    if (!store) return null;
    const raw = store.getItem(PENDING_DRAFT_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || !parsed.projectData) return null;
    // One use only: a draft that keeps re-applying would undo the person's next
    // edit the moment they reload.
    store.removeItem(PENDING_DRAFT_KEY);
    if (projectId && parsed.sessionId && parsed.sessionId !== projectId) return null;
    return parsed;
  } catch (_error) {
    return null;
  }
}

/* Set when a restore was asked for but the server copy is newer, so the badge can
   say which copy is which instead of quietly picking one. */
const STALE_DRAFT_KEY = 'vtb_draft_stale';

function setStaleDraft(value) {
  try {
    const store = window.localStorage;
    if (!store) return;
    if (value) store.setItem(STALE_DRAFT_KEY, '1');
    else store.removeItem(STALE_DRAFT_KEY);
  } catch (_error) {
    // Storage being blocked must not stop the builder from opening.
  }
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
    const staged = takePendingDraft(projectId);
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
    if (staged && payload && payload.projectData) {
      const stagedSession = staged.sessionId || projectId;
      /* The device copy is only the person's work if the server has not moved
         since it was written. If it has - another tab, another machine - then
         applying it would replace a newer tour with an older one, which is the
         failure this whole path exists to prevent. Say so, keep both copies, and
         let them decide; do not pick for them. */
      const serverMs = Date.parse(payload.updatedAt || '') || 0;
      const baseMs = Number(window.localStorage && window.localStorage.getItem(`vtb_last_server_sync_at:${stagedSession}`)) || 0;
      if (serverMs > 0 && baseMs > 0 && serverMs > baseMs) {
        setStaleDraft(true);
      } else {
        window.__VTB_BOOT_PROJECT_DATA__ = normalizeProjectDataForBuilder(
          stagedSession,
          staged.projectData
        );
        window.__VTB_BOOT_PROJECT_SESSION_ID__ = stagedSession;
        window.__VTB_BOOT_PROJECT_UPDATED_AT__ = undefined;
        const stagedLabel =
          (staged.projectData && typeof staged.projectData.tourName === 'string' && staged.projectData.tourName.trim()) ||
          'your changes from this device';
        window.__VTB_BOOT_PROJECT_LABEL__ = stagedLabel;
        /* The builder clears the notice and the draft once it is up: the work is
           in the tour now, so warning about it would be a lie in the other
           direction. */
        window.__VTB_RESTORED_DRAFT__ = true;
        remember(stagedSession, stagedLabel);
        syncUrl(stagedSession);
        setBuilderBootState(true, 'Restoring the changes on this device...');
        return;
      }
    }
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
