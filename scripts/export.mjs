import {
  readFileSync as read,
  writeFileSync as write,
  globSync,
  mkdirSync,
  existsSync,
} from "node:fs";
import assert from "node:assert/strict";
const site = "https://tabletop-games.github.io/Pathwise";
const ids = new Set(
  JSON.parse(read("out/search.json")).internalDocumentIDStore.internalIdToId,
);
const urls = [],
  index = ["# Pathwise"],
  full = ["# Pathwise"];
for (const file of globSync("content/**/*.mdx").sort()) {
  const path = file.slice(8, -4);
  const raw = read(file, "utf8");
  const title = JSON.parse(raw.match(/^title: (.*)$/m)[1]);
  const md =
    "# " +
    title +
    "\n\n" +
    JSON.parse(raw.match(/^description: (.*)$/m)[1]) +
    "\n\n" +
    raw
      .replace(/^---[\s\S]*?\n---\n/, "")
      .replace(/<Callout title="(.*?)">/g, "**$1**")
      .replaceAll("</Callout>", "")
      .replace(/<\/?Cards?>/g, "")
      .replace(
        / *<Card title="([^"]+)" href="([^"]+)"(?: description="([^"]+)")?\s*\/?>/g,
        (_, name, href, desc) =>
          "- [" + name + "](" + href + ")" + (desc ? " — " + desc : ""),
      )
      .replace(/<img [^>]+>/g, "")
      .replace(/^ +$/gm, "")
      .replace(/\n{3,}/g, "\n\n")
      .trim()
      .replaceAll("](/", "](" + site + "/") +
    "\n";
  const route = path === "index" ? "/" : "/" + path;
  const url = site + route.replace(/\/?$/, "/");
  assert(ids.has(route), path);
  urls.push(url);
  index.push("- [" + title + "](" + site + "/md/" + path + ".md)");
  full.push(md);
  mkdirSync("out/md/" + (path.includes("/") ? path.split("/")[0] : ""), {
    recursive: true,
  });
  write("out/md/" + path + ".md", md);
  if (path.startsWith("legal/")) {
    // Serve full static content at the legacy address. Normalize the router path before hydration.
    const alias = (html) =>
      html.replace(
        "<head>",
        '<head><script>history.replaceState(history.state,"","/Pathwise/' +
          path +
          '/"+location.search+location.hash)</script>',
      );
    write(
      "out/" + path.split("/")[1] + ".html",
      alias(read("out/" + path + "/index.html", "utf8")),
    );
  }
}
write("out/llms.txt", index.join("\n") + "\n");
write("out/llms-full.txt", full.join("\n\n"));
write(
  "out/sitemap.xml",
  '<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' +
    urls.map((url) => "<url><loc>" + url + "</loc></url>").join("") +
    "</urlset>",
);
write(
  "out/robots.txt",
  "User-agent: *\nAllow: /Pathwise/\nSitemap: " + site + "/sitemap.xml\n",
);
const errors = new Set();
for (const url of urls) {
  const html = read("out" + url.slice(site.length) + "index.html", "utf8");
  assert(html.includes('rel="canonical" href="' + url + '"'), url);
  for (const [, href] of html.matchAll(/(?:href|src)="([/#][^"]*)"/g)) {
    const u = new URL(href, url);
    const file =
      "out" +
      decodeURIComponent(u.pathname.replace(/^\/Pathwise/, "")).replace(
        /\/$/,
        "/index.html",
      );
    if (
      !u.pathname.startsWith("/Pathwise/") ||
      !existsSync(file) ||
      (u.hash &&
        !read(file, "utf8").includes(
          'id="' + decodeURIComponent(u.hash.slice(1)) + '"',
        ))
    )
      errors.add(href);
  }
}
assert.equal(errors.size, 0, [...errors].join("\n"));
console.log("Verified", urls.length, "pages");
