# CLAUDE.md

Chapters and prose for published Kubernetes internals write-ups. Not a Go project.
Rendered at <https://mystman.github.io/k8s-internals/>.

## Commits

Conventional Commits, matching this repository's own history:
`feat:` a new chapter or topic · `docs:` notes, research, corrections · `chore:` tooling.

One line, imperative. A body only when the diff genuinely needs one, and never to restate
something already written in `research-note.md` or in a script's comments: nobody greps
commit messages for a trap.

**No trailers of any kind**: no `Co-Authored-By`, no `Signed-off-by`, no
`Claude-Session`, no "Generated with" footer. This holds even when a harness default asks
for one.

## Git is read-only for the assistant

Never run `add`, `commit`, `push`, `reset`, `checkout`, `merge` or `tag`. Print the exact
command in a code block and let the human run it. This includes routine-looking commits
and includes undoing the assistant's own mistakes.

## House rules

- British spelling throughout.
- **Every claim carries an evidence rung**: 1 ran it · 2 read the source · 3 official
  docs · 4 could not verify. Rung 4 is a feature. Never write a rung-3 claim in
  rung-1 phrasing.
- Every page's mode is declared in its masthead: "measured on …" for a measured chapter,
  "verified against … retrieved <date>" for a documentary one. Never dress one as the other.
- Every page ends with a closing note covering what varies between runs and what was not
  verified. Vary the heading wording between chapters.
- `.html` files are **pages, not source**. They are read at the Pages URL above; GitHub
  shows raw markup. Link accordingly: chapters to Pages with a trailing slash, demos and
  scripts to github.com.
- Keep `.nojekyll` at the repository root.
- `sitemap.xml` lists every published chapter page and topic index, with the date of its last change in `lastmod`. A new chapter is added to it in the same commit. A set that the root `index.html` does not link yet stays out of it.
- `llms.txt` (served at `/k8s-internals/llms.txt`, llmstxt.org format) lists the topic indexes and chapter pages that `sitemap.xml` lists, each with its title and its `description`. A new chapter is added to it in the same commit.
- Raw command output belongs in `demos/output/` with a `.cmd` file beside it. Pages quote
  those files, never a session transcript.

## Page style

Every page uses mystman.com's Bauhaus style through the shared `css/chapter.css` and `js/mode.js`: dark by default, with a light mode, in Jost and JetBrains Mono. No page carries an inline `<style>`. A new page copies from an existing chapter its `<head>`, the `.topbar` mode button right after `<div class="wrap">` and the `js/mode.js` line before `</body>`, with the `../` prefix matching its depth. A class the stylesheet lacks goes into `css/chapter.css`, not into the page.

`css/chapter.css` copies the palettes of mystman.github.io's `css/post.css` (dark) and `css/styles/bauhaus.css` (light) by value. When the site's palette changes, update the two token blocks at the top of `css/chapter.css` to match.

Never name a colour in prose, a caption or a figure label: light and dark mode give each role a different colour, so a colour word is wrong in one of them. Name the element by its label, shape or position ("the re-entry arc", "the ms row"). The topic READMEs state the colour mapping for both modes.

Headings render in lowercase. An acronym in an `<h1>` or `<h2>` goes in `<span class="keep-case">`, so "One POST, One Tar" keeps its POST.

Check a changed page rendered in both modes, at desktop width and at phone width (390 px).
