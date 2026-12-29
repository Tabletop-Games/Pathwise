// GitHub Pages serves the root of gh-pages. Keep both public URLs identical.
import { cpSync, copyFileSync, rmSync } from 'node:fs';
rmSync('_next', { recursive: true, force: true });
cpSync('out/_next', '_next', { recursive: true });
for (const name of ['index.html', 'privacy-policy.html']) copyFileSync('out/index.html', name);
for (const name of ['icon.png', 'level-one-field.webp', 'level-one-blackwater.webp', 'BricolageGrotesque.ttf', 'OFL.txt']) copyFileSync('out/'+name, name);
