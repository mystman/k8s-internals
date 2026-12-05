/* Copied unchanged from mystman.github.io at c7a3154 (2026-12-05), js/mode.js. Keep in step by hand. */
/* mode.js: light / dark switch for posts whose style has both palettes.
   Vanilla, no dependencies. The pre-paint snippet stays inline in the page's
   <head> (it applies a saved "light"); dark is the default. This file only
   handles the button and remembers the choice. */
(function () {
    var root = document.documentElement;
    var btn = document.querySelector('.mode-toggle');
    if (!btn) return;
    var label = btn.querySelector('.mode-label');

    function render() {
        var next = root.getAttribute('data-mode') === 'light' ? 'dark' : 'light';
        if (label) label.textContent = next;
        btn.setAttribute('aria-label', 'Switch to ' + next + ' mode');
        btn.setAttribute('title', 'Switch to ' + next + ' mode');
    }

    btn.addEventListener('click', function () {
        var mode = root.getAttribute('data-mode') === 'light' ? 'dark' : 'light';
        root.setAttribute('data-mode', mode);
        try { localStorage.setItem('mode', mode); } catch (e) {}
        render();
    });
    render();
})();
