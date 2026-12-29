# Pathwise on GitHub Pages

Use Node 24 and `npm ci`. Run `npm run build` then serve the parent of
the Pathwise checkout with `python -m http.server 3000 --bind 127.0.0.1`.
Check these paths on the static server:

- /Pathwise/ — app/page.jsx
- /Pathwise/privacy-policy.html — app/privacy-policy/page.jsx, app/sections.js and app/content.jsx
- /Pathwise/terms-of-service.html — app/terms-of-service/page.jsx

All pages use SitePage and the Flux panel. Keep the privacy sections in the
same order as the content. Public assets use main's Bricolage Grotesque,
launcher icon and half-solved Level 1 in Field and Blackwater.

Commit the three root HTML files, _next/ and exported assets with the source.
Keep .nojekyll so Pages publishes the _next directory.
