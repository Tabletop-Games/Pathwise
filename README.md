# Pathwise privacy policy

This branch serves the GitHub Pages project site at /Pathwise/. Use Node 24 and
`npm ci`, then `npm run dev` for development at /Pathwise/.

Edit the policy in app/content.jsx and keep its order aligned with app/sections.js.
The font, license and launcher icon in public/ come from main. Colors follow
Field and Blackwater in lib/model/app_themes.dart.

Run `npm run build` and commit the generated root files and _next/ alongside
the source. Both index.html and privacy-policy.html serve the same static policy.
Keep .nojekyll so GitHub Pages publishes the _next directory.
