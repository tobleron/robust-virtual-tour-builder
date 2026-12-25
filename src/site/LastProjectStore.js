// Remembers which project the builder had open, and whether a reloaded builder
// is still waiting for it. Both jobs live here because both are needed before
// the app mounts: index.js asks for them before Main.bs.js runs, and the app
// asks again while it saves.

const STORAGE_KEY = 'vtb_last_project';
const BLOCKED_KEY = '__VTB_BOOT_BLOCKED_REASON__';

function storage() {
  try {
    return window.localStorage;
  } catch (_error) {
    return null;
  }
}

export function remember(sessionId, label) {
  const store = storage();
  if (!store || typeof sessionId !== 'string' || sessionId.trim() === '') return;
  try {
    store.setItem(
      STORAGE_KEY,
      JSON.stringify({
        sessionId,
        label: typeof label === 'string' ? label : '',
        savedAt: Date.now(),
      })
    );
  } catch (_error) {
    // A full or blocked storage must not break the builder.
  }
}

function read() {
  const store = storage();
  if (!store) return null;
  try {
    const raw = store.getItem(STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed.sessionId !== 'string' || parsed.sessionId.trim() === '') {
      return null;
    }
    return parsed;
  } catch (_error) {
    return null;
  }
}

export function readSessionId() {
  const record = read();
  return record ? record.sessionId : null;
}

export function readLabel() {
  const record = read();
  return record ? record.label : '';
}

export function clear() {
  const store = storage();
  if (!store) return;
  try {
    store.removeItem(STORAGE_KEY);
  } catch (_error) {
    // Nothing to do; the caller is already handling a failed restore.
  }
}

// Keep the address bar on the project that is actually open. Without this a
// reload asks the server for a plain /builder and comes back with an empty
// tour, which is the reload break users reported.
export function syncUrl(sessionId) {
  if (typeof sessionId !== 'string' || sessionId === '') return;
  try {
    const url = new URL(window.location.href);
    if (url.searchParams.get('projectId') === sessionId) return;
    url.searchParams.set('projectId', sessionId);
    url.searchParams.delete('snapshotId');
    window.history.replaceState({}, '', url.pathname + url.search + url.hash);
  } catch (_error) {
    // A history API refusal is not worth losing the project over.
  }
}

// The builder expected a saved tour and did not get one. Saving stays off until
// the tour arrives or the user chooses to start a new one, so an empty builder
// cannot create a second project or land on top of the one already stored.
export function blockSaving(reason) {
  window[BLOCKED_KEY] =
    typeof reason === 'string' && reason !== '' ? reason : 'Your last tour did not open.';
}

export function unblockSaving() {
  window[BLOCKED_KEY] = undefined;
}

export function savingBlockedReason() {
  const reason = window[BLOCKED_KEY];
  return typeof reason === 'string' && reason !== '' ? reason : undefined;
}
