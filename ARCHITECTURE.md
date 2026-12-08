# noemt Write: architecture & contracts

Two products, one backend:

* **`write`** (this repo): web word processor (Google Docs / Microsoft Word class) + the notes sync API. Host `write.noemt.dev`, loopback port **3030**, unit `noemt-write.service`, state `/var/lib/noemt/write`.
* **`mobile-write`** (sibling repo `/opt/noemt/plugins/mobile-write`): Flutter Android/iOS phone+tablet app, Notability-class handwriting notes. Offline-first, syncs to `write`.

Product name in UI: **noemt Write**. All UI text German + English (see platform AGENTS.md section 6; `write` web uses `t("German source text")` + English map in `src/i18n-en.js` like `plugins/docs`). No third-party brand names or look-alike logos anywhere (no "Google", "Word", "Notability" in UI text/icons).

## Go-live rules (important)
* This is production hardware. Build and test in your own worktree. **Do not deploy, restart services, run `noemtctl`, touch nginx/NPM, create Forgejo repos, or push.** The parent does that.
* Ship the plugin manifest as `noemt-plugin.draft.yaml` (not `noemt-plugin.yaml`) so the platform registry does not pick it up before launch. Same fields as `plugins/docs/noemt-plugin.yaml` (systemd, port 3030, sso route `write.noemt.dev`, portal entry group "Alltag & Kommunikation", label "Write", icon `write`, search_url, monitor).
* Never commit secrets or runtime data. Match the style/stack of `plugins/docs` (Node ESM server `server/index.mjs`, React 19 + Vite, `@noemt/design` tokens, `server/security.mjs` Origin checks, SSO cookie `noemt_sso`, scoped API keys `Authorization: Bearer nk_...` with explicit allow-list of (method, path, scope), SQLite state, SSE where useful, node:test tests). Read `plugins/docs/server/security.mjs`, `store.mjs` and `plugins/mobile-music/lib/auth/sso_client.dart` before designing auth.

## Web stack (decided)
React 19 + Vite; editor = **TipTap (ProseMirror, MIT) + Yjs** (`y-prosemirror`) for real-time collaboration over a WebSocket endpoint on the Node server (check `Origin` on the upgrade); Y updates persisted in SQLite with periodic compaction; document snapshots for version history. .docx via MIT libs (`docx` for export, `mammoth` or a custom OOXML reader for import); PDF export via the existing `browser-sandbox` plugin (see `plugins/docs` for how it is called) or print CSS. No paid/proprietary SDKs, no CDN scripts at runtime (bundle everything).

## Canonical document JSON (ProseMirror/TipTap node + mark names; do not rename)
Nodes: `doc`, `paragraph`, `heading`(level 1-6), `text`, `hardBreak`, `bulletList`, `orderedList`(start), `listItem`, `taskList`, `taskItem`(checked), `blockquote`, `codeBlock`(language), `horizontalRule`, `pageBreak`, `table`, `tableRow`, `tableHeader`, `tableCell`(colspan, rowspan, colwidth, background), `image`(src, alt, width, height, align/wrap), `footnote`(id) , `mathInline`/`mathBlock`(latex), `tableOfContents`.
Marks: `bold`, `italic`, `underline`, `strike`, `code`, `subscript`, `superscript`, `link`(href), `textStyle`(color, fontFamily, fontSize), `highlight`(color), `comment`(commentId), `suggestionInsert`/`suggestionDelete`(suggestionId, author, time).
Paragraph/heading attrs: `textAlign`, `lineHeight`, `indent`, `spaceBefore`, `spaceAfter`.
Document-level settings (stored beside the doc, not in the node tree): page size (A4/Letter/...), orientation, margins, header/footer content, page-number format, default font, columns.
Both the editor and the docx module (`server/docx/`) must use exactly this shape.

## Notes sync API (served by `write`, consumed by `mobile-write`)
Auth: browser cookie (Origin-checked) or scoped API key / mobile bearer; the mobile app reuses the platform SSO flow like `mobile-music/lib/auth/sso_client.dart` (cookie stored in secure storage). All routes under `/api/notes`, scoped per user (`userKey`), optionally shared per household like `plugins/docs`.

* `GET /api/notes/changes?cursor=<opaque>` -> `{cursor, items:[{id, kind:'notebook'|'page'|'asset', rev, deleted, updatedAt, parentId?}]}` (delta feed, tombstones included; first call without cursor = full listing).
* `GET|PUT /api/notes/notebooks/:id` : notebook metadata JSON `{id,title,subject,cover,pageOrder:[pageId],createdAt,updatedAt,rev,tags[]}`. `PUT` requires `If-Match: <rev>` (or `rev` in body); mismatch -> 409 with the server copy (last-writer-wins per object, client merges `pageOrder` by union on conflict). `DELETE` = tombstone.
* `GET|PUT /api/notes/pages/:id` : one page `{id, notebookId, rev, paper:{template,size,color}, background:{type:'none'|'pdf'|'image', assetId, pageIndex}, strokes:[...], objects:[...], recognizedText, audioMarks?:[...], updatedAt}` using the Ink format below. Size cap 8 MiB (gzip accepted via `Content-Encoding: gzip`).
* `PUT|GET|HEAD /api/notes/assets/:id` : binary asset (PDF, image, audio m4a/opus/mp3); content-addressed id = sha256 hex; `PUT` idempotent; per-file cap 256 MiB; resumable by `Content-Range`.
* `GET /api/notes/search?q=` -> FTS5 over `recognizedText`, titles, subjects, tags, PDF text.
* `POST /api/notes/notebooks/:id/export?format=pdf|png|zip` -> rendered export (server renders pages from the Ink format to SVG/PDF; share with the web editor so a notebook can be inserted into a Write document as images or PDF pages).
* SSE `GET /api/notes/events` -> `{type:'changed', cursor}` so open clients pull deltas.
The web app also has a **Notes** area (list notebooks, view and lightly annotate pages, play audio with stroke sync, insert a page into a document). The server implements the API above exactly; the mobile client implements it exactly. If you must change the contract, edit this file in your branch and call it out in your final report.

## Ink format (version 1) used by `mobile-write` and the web renderer
Coordinates are page units (1 unit = 1/72 inch at scale 1), origin top-left. A page is `paper.size` e.g. `{w:595, h:842}` (A4 portrait) or infinite-vertical (`h:null`).
```
stroke: {id, t:'pen'|'pencil'|'marker'|'highlighter'|'brush', c:'#RRGGBB', a:0..1 (alpha), w:base width,
         p:[[x,y,pressure 0..1,tiltRad,dtMs]...] (dtMs relative to previous point; first = stroke start offset in ms from page audio t0 or 0),
         ts: epoch ms start, shape?:'line'|'rect'|'ellipse'|'arrow'|'poly' (if snapped), layer?:int}
object: {id, type:'text'|'image'|'sticker'|'tape'|'link', x,y,w,h,rot, ...type-specific (text: runs[], font, size, color; image: assetId; tape: hidden:bool)}
audioMarks: [{assetId, startedAt (epoch ms), offsetMs}]  # strokes carry ts so playback can replay/highlight in sync
```
