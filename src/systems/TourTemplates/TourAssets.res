/* The resolution cards draw their three icons inline. They used to come
   from a lucide script loaded off a public script host, which meant a package
   a person hands to a client fetched a script from a third party on open: not
   offline, and a request from the viewer's machine that nobody asked for.
   The three icons below are lucide's (lucide.dev), ISC licensed, drawn with
   the same geometry and no runtime. */
let indexTemplate = `<!DOCTYPE html>
<html lang="en"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0"><title>__TOUR_NAME__ - Virtual Tour Hub</title><style>__FONT_FACE_CSS__</style><style>
:root { --primary: #003da5; --primary-dark: #002a70; --slate-900: #020617; --slate-800: #0f172a; --slate-700: #1e293b; --glass: rgba(255, 255, 255, 0.03); --glass-border: rgba(255, 255, 255, 0.08); --warning: #f59e0b; --info: #3b82f6; --success: #10b981; --slate-600: #475569; --slate-400: #94a3b8; --slate-200: #e2e8f0; --texture-noise: url("data:image/svg+xml,%3Csvg viewBox='0 0 200 200' xmlns='http://www.w3.org/2000/svg'%3E%3Cfilter id='noiseFilter'%3E%3CfeTurbulence type='fractalNoise' baseFrequency='0.65' numOctaves='3' stitchTiles='stitch'/%3E%3C/filter%3E%3Crect width='100%25' height='100%25' filter='url(%23noiseFilter)'/%3E%3C/svg%3E"); }
* { box-sizing: border-box; }
body { margin: 0; padding: 0; font-family: 'Outfit', sans-serif; background: var(--slate-900); color: white; min-height: 100vh; display: flex; flex-direction: column; align-items: center; justify-content: center; overflow-x: hidden; }
body::after { content: ""; position: fixed; inset: 0; background-image: var(--texture-noise); opacity: 0.04; pointer-events: none; z-index: 1; filter: contrast(120%) brightness(100%); }
.background-blob { position: fixed; width: 800px; height: 800px; background: radial-gradient(circle, rgba(0, 61, 165, 0.1) 0%, rgba(0, 0, 0, 0) 70%); z-index: -1; filter: blur(80px); pointer-events: none; }
.blob-1 { top: -200px; left: -200px; }
.blob-2 { bottom: -200px; right: -200px; background: radial-gradient(circle, rgba(15, 23, 42, 0.3) 0%, rgba(0, 0, 0, 0) 70%); }
.container { position: relative; width: 90%; max-width: 1000px; text-align: center; padding: 60px 0; animation: fadeIn 1s cubic-bezier(0.22, 1, 0.36, 1); z-index: 2; }
@keyframes fadeIn { from { opacity: 0; transform: translateY(30px); } to { opacity: 1; transform: translateY(0); } }
.logo-container { position: fixed; right: 24px; bottom: 24px; z-index: 10; display: inline-flex; align-items: center; justify-content: center; background: rgba(255,255,255,0.1); padding: 4px; border-radius: 10px; box-shadow: 0 6px 18px rgba(0,0,0,0.18); backdrop-filter: blur(5px); -webkit-backdrop-filter: blur(5px); width: 158px; height: 82px; overflow: hidden; }
.logo-container img { width: 100%; height: 100%; display: block; object-fit: contain; border-radius: 5px; }
h1 { font-size: 42px; font-weight: 600; margin: 0 0 16px 0; }
.version-badge { display: inline-flex; align-items: center; gap: 8px; background: var(--glass); padding: 6px 16px; border-radius: 100px; font-size: 13px; font-weight: 600; color: var(--slate-400); }
.grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); gap: 32px; margin-top: 20px; }
.card { background: var(--slate-800); border: 1px solid var(--glass-border); border-radius: 24px; padding: 40px 30px; text-decoration: none; color: white; display: flex; flex-direction: column; align-items: center; gap: 20px; position: relative; overflow: hidden; transition: all 0.4s; }
.card:hover { transform: translateY(-12px); background: var(--slate-700); }
.icon { width: 48px; height: 48px; }
.card-4k .icon { color: var(--warning); } .card-2k .icon { color: var(--info); } .card-hd .icon { color: var(--success); }
.res-label { font-size: 26px; font-weight: 600; }
.description { font-size: 15px; color: var(--slate-400); line-height: 1.6; }
.btn { margin-top: 10px; background: rgba(255, 255, 255, 0.05); color: var(--slate-200); padding: 12px 32px; border-radius: 100px; font-size: 14px; font-weight: 600; }
.card:hover .btn { background: white; color: #0f172a; }
.footer { margin-top: 80px; font-size: 13px; color: var(--slate-600); }
@media (max-width: 768px) { .logo-container { right: 10px; bottom: 10px; width: 118px; height: 62px; padding: 3px; border-radius: 8px; } }
</style></head><body><div class="background-blob blob-1"></div><div class="background-blob blob-2"></div><div class="container"><div class="header">
__LOGO_BLOCK__
<h1>__TOUR_NAME_PRETTY__</h1><div class="version-badge">Virtual Tour v__VERSION__</div></div><div class="grid">
<a href="tour_4k/index.html" class="card card-4k"><svg class="icon" xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M11.017 2.814a1 1 0 0 1 1.966 0l1.051 5.558a2 2 0 0 0 1.594 1.594l5.558 1.051a1 1 0 0 1 0 1.966l-5.558 1.051a2 2 0 0 0-1.594 1.594l-1.051 5.558a1 1 0 0 1-1.966 0l-1.051-5.558a2 2 0 0 0-1.594-1.594l-5.558-1.051a1 1 0 0 1 0-1.966l5.558-1.051a2 2 0 0 0 1.594-1.594z"/><path d="M20 2v4"/><path d="M22 4h-4"/><circle cx="4" cy="20" r="2"/></svg><span class="res-label">4K Ultra HD</span><span class="description">Best for high-end displays.</span><span class="btn">Launch Tour</span></a>
<a href="tour_2k/index.html" class="card card-2k"><svg class="icon" xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="20" height="14" x="2" y="3" rx="2"/><line x1="8" x2="16" y1="21" y2="21"/><line x1="12" x2="12" y1="17" y2="21"/></svg><span class="res-label">2K Desktop</span><span class="description">Optimized for laptops.</span><span class="btn">Launch Tour</span></a>
<a href="tour_hd/index.html" class="card card-hd"><svg class="icon" xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="2" width="12" height="20" rx="2" ry="2"/><path d="M12 18h.01"/></svg><span class="res-label">HD Mobile</span><span class="description">Portrait layout for phones.</span><span class="btn">Launch Tour</span></a>
</div><div class="footer">&copy; __YEAR__ Virtual Tour Platform.</div></div></body></html>`

let generateExportIndex = (tourName, version, logoFilename: option<string>) => {
  let prettyName = String.replaceRegExp(tourName, /_/g, " ")
  let year = Date.make()->Date.getFullYear->Belt.Int.toString
  let logoBlock = switch logoFilename {
  | Some(filename) =>
    `<div class="logo-container"><img src="../assets/logo/${filename}" onerror="this.parentElement.style.display='none'"></div>`
  | None => ""
  }
  indexTemplate
  ->String.replaceRegExp(/__TOUR_NAME__/g, tourName)
  ->String.replaceRegExp(/__TOUR_NAME_PRETTY__/g, prettyName)
  ->String.replaceRegExp(/__VERSION__/g, version)
  ->String.replaceRegExp(/__YEAR__/g, year)
  ->String.replaceRegExp(/__LOGO_BLOCK__/g, logoBlock)
  ->String.replaceRegExp(/__FONT_FACE_CSS__/g, EmbeddedTourFonts.faceCss)
}

let generateEmbedCodes = (tourName, version) => {
  `VIRTUAL TOUR - EMBED CODES\nVersion: ${version}\nProperty: ${tourName}\n\n1. 4K (Desktop):\n   <iframe src="tour_4k/index.html" width="100%" height="640" style="border:none;" title="360° Virtual Tour - ${tourName}"></iframe>\n\n2. 2K (Deskop/Laptop):\n   <iframe src="tour_2k/index.html" width="100%" height="400" style="border:none;" title="360° Virtual Tour - ${tourName}"></iframe>\n\n3. HD (Mobile):\n   <iframe src="tour_hd/index.html" width="375" height="667" style="border:none;" title="360° Virtual Tour - ${tourName}"></iframe>\n`
}
