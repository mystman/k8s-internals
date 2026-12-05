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
- Raw command output belongs in `demos/output/` with a `.cmd` file beside it. Pages quote
  those files, never a session transcript.
