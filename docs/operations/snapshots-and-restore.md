# Project snapshots and restoring a shorter project

Every saved project keeps a history of full snapshots. This page explains what
those are, how a project can end up shorter than its history, and how to put the
longer version back.

## What a snapshot is

A project lives in `data/storage/<user id>/<project id>/` on the machine running
the backend:

```
project_snapshot.json      the current state of the project
snapshots/                 the history: up to 9 full snapshots
```

Each snapshot in `snapshots/` is a complete copy of the project, not a diff. It
records the tour name, the scene count, the hotspot count, a content hash, and
whether it came from an automatic save or a manual one. The newest nine are
kept; older ones are deleted as new ones arrive.

A snapshot is written on every save: the builder's autosave, and "Save to
Server". A save whose content is identical to the newest snapshot does not
create another entry, it only upgrades that entry to a manual save if needed. So
a project nobody has edited does not use up its history.

## How the current state can drift shorter than the history

Older versions of the builder validated a project when they loaded it, and that
validation deleted every scene that no hotspot pointed at. A project whose rooms
were not all linked yet therefore loaded shorter than it was stored, and the
next autosave wrote the shorter set back as the current state.

The longer version is still in `snapshots/` in most cases, because a truncated
project usually stops changing and stops adding history entries. It stops being
recoverable once nine newer snapshots have pushed it out.

## Checking a project

List the snapshots of one project, newest first. Replace the host, the session
id, and the credentials with your own:

```bash
curl -s -b cookies.txt \
  "http://localhost:8081/api/project/dashboard/projects/<session_id>/snapshots"
```

Compare `sceneCount` between the newest entry and the older ones. A drop is the
signature of this problem. Nothing is changed by listing.

If you would rather look at the files directly, each file in `snapshots/` is
plain JSON with the same fields, and `project_snapshot.json` holds the current
state.

## Restoring a snapshot

Restoring rewrites the current state from a snapshot and appends a history entry
for what the current state was just before the restore. That is what makes it
safe to try: a restore is itself reversible by restoring the entry it created.

```bash
curl -s -b cookies.txt -X POST \
  "http://localhost:8081/api/project/dashboard/projects/<session_id>/snapshots/<snapshot_id>/restore"
```

Load the project in the builder afterwards and check the scene count. There is
no restore button in the dashboard yet; the endpoints above are the route today.

## After the fix

The validation no longer deletes scenes. A project that arrives with unlinked
scenes keeps them, and the report names them instead, so a load or an import can
no longer shorten a stored project. If you are on an older build, snapshot the
project before editing it further, and keep the snapshot until you are sure the
scene count is right.
