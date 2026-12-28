/* src/utils/PendingDraftRestore.res

   Putting the device's copy back into the builder. The draft cannot be applied
   at the live builder - that path is disabled on purpose, because dispatching
   the recovery payload there once replaced a live tour with an empty one; the
   payload does not reconstruct into scenes that way. The one path that is known
   to work is the load path, so the draft is staged here and the page reloads,
   and boot hands it to the builder through the same normalization a saved
   project gets.

   Keyed by project id, like the draft record, so a staged copy can never be
   applied to a different project. One use only: a staged draft that survived
   its own reload would re-apply over the person's next edit. */

let keyPrefix = "vtb_pending_restore:"
let keyFor = (~projectId: string) => keyPrefix ++ projectId

let writeRaw: (string, string) => unit = %raw(`function(k, v){ try { window.localStorage.setItem(k, v); } catch (e) {} }`)

let stage = (~projectId: string, ~baseVersion: string, ~projectData: JSON.t) => {
  if projectId != "" {
    let _ = %raw(`(function(k, pid, base, data){ try { window.localStorage.setItem(k, JSON.stringify({ projectId: pid, baseVersion: base, projectData: data })); } catch (e) {} return 0; })`)(
      keyFor(~projectId),
      projectId,
      baseVersion,
      projectData,
    )
    ignore()
  }
}

let reload = () => {
  let _ = %raw(`(function(){ try { window.location.reload(); } catch (e) {} return 0; })`)()
  ignore()
}

/* Resolve every scene's image the way the loader will, and require an image
   back. A 200 carrying an HTML error page is how a broken image passes a fetch
   check, so the content type is the test, not the status.

   This is the guard that decides whether a draft may be applied automatically.
   The asset store identifies an image by the scene's display name at upload
   time, and a renamed room asks for a name that was never stored, so this will
   refuse rather than restore a tour whose panoramas are 404s. */
let assetsResolve: (~sessionId: string, ~projectData: JSON.t) => Promise.t<bool> = %raw(`
  async function (sessionId, projectData) {
    try {
      const scenes = (projectData && projectData.scenes) || [];
      if (!Array.isArray(scenes) || scenes.length === 0) return false;
      const token = window.localStorage ? window.localStorage.getItem('auth_token') : null;
      const headers = token ? { Authorization: 'Bearer ' + token } : {};
      for (const scene of scenes) {
        const file = typeof scene.file === 'string' ? scene.file : '';
        let key = '';
        if (file === '' || file.startsWith('blob:')) {
          key = scene.name || '';
        } else {
          const marker = file.indexOf('/file/');
          key = marker >= 0 ? file.slice(marker + 6).split('?')[0] : file.split('/').pop();
        }
        if (!key) return false;
        const url = '/api/project/' + encodeURIComponent(sessionId) + '/file/' + encodeURIComponent(key);
        const response = await fetch(url, { headers, credentials: 'include' });
        if (!response.ok) return false;
        const type = response.headers.get('content-type') || '';
        if (!type.startsWith('image/')) return false;
      }
      return true;
    } catch (error) {
      return false;
    }
  }
`)

let restoredWorkFlag: unit => bool = %raw(`function(){ try { return window.__VTB_RESTORED_WORK__ === true; } catch (e) { return false; } }`)
