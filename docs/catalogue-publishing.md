# Publishing the catalogue

The campaign beyond the first 10,000 levels is downloaded. This page covers where packs are hosted, how the app finds and trusts them, and how to publish. The files are specified in [catalogue-format.md](catalogue-format.md) and produced as in [catalogue-production.md](catalogue-production.md#commands-on-macos).

No paid hosting, domain, backend, account system or database is involved. Everything is a public, versioned, immutable file on a free public host, checked by the app against a signed manifest.

## Mirrors

The app tries these in order and falls over to the next on any failure (network error, HTTP error, wrong size, wrong checksum):

| Order | Mirror | What it serves |
| --- | --- | --- |
| 1 | jsDelivr, npm path | `https://cdn.jsdelivr.net/npm/<package>@<version>/packs/<file>` |
| 2 | UNPKG | `https://unpkg.com/<package>@<version>/packs/<file>` |
| 3 | GitHub Releases | `https://github.com/<owner>/<repo>/releases/download/<tag>/<file>` |

The templates are data in `assets/catalogue/config.json`, written by `validate_catalogue bundle` (`config/catalogue.example.json` shows the shape; replace `OWNER/REPO`, the package name and the key). Nothing in the code names a production host or package: change the configuration and the app uses other mirrors. Every pack template must contain `{file}` and pin `{version}` or `{tag}`, must be `https`, and must not contain `latest`; the configuration refuses to load otherwise.

A partly downloaded pack carries over to the next mirror. Packs are immutable, so the bytes are the same everywhere, and the download resumes with an HTTP `Range` request where the mirror honours it and starts again where it does not. The SHA-256 in the signed manifest decides whether the result is accepted.

## What is published

For catalogue version *v* the tool prepares:

- **npm packages that hold packs.** Packs are grouped `--packs-per-package` to a package (25 by default), named `<prefix>-001`, `<prefix>-002` and so on. Each package version contains only the packs first published in it. Packs are never republished: an old pack's URL names the version that first carried it, and that version stays on npm.
- **One manifest package** `<prefix>-manifest`, version `1.<v>.0`, holding `manifest.json` and `manifest.sig`. The app asks for the major range `1`, which resolves to the newest manifest.
- **One GitHub release** per publication, tagged `catalogue-v<v>`, with the new packs and the manifest as assets. The newest release also serves `releases/latest/download/manifest.json`.

Publish the packs first and the manifest last. The manifest is what tells apps the packs exist.

### Size and limits

A pack is about 0.4 MB (about 41 bytes per level, measured; see [measured sizes](catalogue-production.md#measured-sizes)), so 25 packs are roughly eleven megabytes and a million levels roughly forty to forty-five.

| Host | Limit that matters | Source |
| --- | --- | --- |
| jsDelivr | Its maintainers describe a 50 MB limit on a whole package version and 20 MB on a single file. Larger packages return an error. | [jsdelivr/jsdelivr#18143](https://github.com/jsdelivr/jsdelivr/issues/18143), [#18268](https://github.com/jsdelivr/jsdelivr/issues/18268) |
| UNPKG | Serves any file of a published npm package. It documents no hard limit. | [unpkg.com](https://unpkg.com) |
| GitHub Releases | Each asset must be under 2 GiB. There is no limit on a release's total size or on bandwidth. | [Stack Overflow summary of the documentation](https://stackoverflow.com/questions/79317209/what-is-the-limit-on-github-releases) |
| npm | No published per-package limit; the registry rejects very large uploads. | [docs.npmjs.com](https://docs.npmjs.com) |

Content was rephrased for compliance with licensing restrictions. These limits are reported by the providers' maintainers and have changed before. Check the current documentation before the first publication and again when packages grow. Splitting is already built in: lower `--packs-per-package` so one package version stays well under the smallest limit. With the default of 25 and a few hundred kilobytes per pack, a package is about 10 MB.

### Caching

A pack URL names an exact version, so any cache may keep it forever. The manifest URL names a version range, which a CDN refreshes on its own schedule. jsDelivr's maintainers say a range or tag can take up to 24 hours to move to a new version and that a purge API forces it ([jsdelivr/jsdelivr#18063](https://github.com/jsdelivr/jsdelivr/issues/18063)). A new catalogue version is therefore visible to players within about a day, sooner after a purge. Nothing in the app depends on the manifest arriving at a particular time; the player keeps every level already installed.

## Publishing step by step

Everything here runs on your machine. The tool prints the commands and never runs them.

1. Produce and verify the packs ([catalogue-production.md](catalogue-production.md#commands-on-macos)).
2. Prepare the upload directory:

   ```sh
   build/validate_catalogue publish-prepare --packs catalogue/packs --out catalogue/publish-v1 \
     --repo OWNER/REPO --version 1.0.0 --tag catalogue-v1
   ```

   It refuses an unsigned export and a directory that is not empty. Read `publish.sh` and the package folders.
3. Log in once: `npm login` and `gh auth login`.
4. Publish the packs, then the manifest, then the release:

   ```sh
   cd catalogue/publish-v1
   sh publish.sh
   ```

   Run the lines by hand if you prefer; the order is the same.
5. Check from outside: download a pack from each mirror and compare its SHA-256 with the manifest:

   ```sh
   curl -sSL https://cdn.jsdelivr.net/npm/<package>@<version>/packs/pack-000002.pwc | shasum -a 256
   curl -sSL https://unpkg.com/<package>@<version>/packs/pack-000002.pwc | shasum -a 256
   curl -sSL https://github.com/OWNER/REPO/releases/download/<tag>/pack-000002.pwc | shasum -a 256
   ```
6. Optionally purge the manifest on jsDelivr so players see it sooner (see jsDelivr's purge documentation).

### Extending later

Produce more levels in the same production directory, export into the same packs directory with a higher `--catalogue-version`, `--version` and `--tag`, sign, verify and publish again. Existing packs are reused byte for byte; the export refuses to change one. Only the new packs are uploaded.

### Mistakes

A published npm version cannot be changed, and a pack must not be. If a pack is wrong, the fix is a new catalogue version and a level-for-level decision about the affected levels, not an overwrite; apps that already have the pack keep it and refuse a manifest that rewrites it. Nothing here can be recalled from a phone that has downloaded it. Run `verify-packs` with `--recertify-every` before publishing.

## Keys

Create the signing key once with `validate_catalogue keygen`. The public key goes into the app's `config.json` (it is also in `signing.pub`). The private key `signing.key` must stay off the repository and be backed up: without it nobody can extend the catalogue, and anyone who has it can publish a catalogue the app trusts. To rotate, add a second trusted key in a new release of the app first, then sign with it.

## Releases of the app

A store build carries pack 1, the manifest, its signature and the configuration in `assets/catalogue/`. Build it with `--dart-define=PATHWISE_REQUIRE_PRODUCTION_CATALOGUE=true`; the build then plays only a production catalogue and shows a locked campaign if the bundle is missing or is a fixture. `validate_catalogue check-release` checks the bundle before you build. A release-mode build without that flag also refuses a development catalogue unless `PATHWISE_ALLOW_DEVELOPMENT_CATALOGUE=true` is given, so a fixture cannot ship by accident. See [release.md](release.md).
