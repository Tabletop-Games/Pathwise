// GitHub Pages serves the root of gh-pages. Copy each route separately.
import { cpSync, copyFileSync, rmSync } from 'node:fs';
rmSync('_next', { recursive: true, force: true });
cpSync('out/_next', '_next', { recursive: true });
for (const name of ['index.html', 'privacy-policy.html', 'terms-of-service.html']) copyFileSync('out/'+name, name);
for (const name of ['icon.png', 'level-one-field.webp', 'level-one-blackwater.webp', 'BricolageGrotesque.ttf', 'OFL.txt']) copyFileSync('out/'+name, name);
