Bundled campaign catalogue.

A store release carries, in this folder:

  config.json     trusted signing keys and mirror templates
  manifest.json   the signed list of packs
  manifest.sig    the signature
  pack-000001.pwc levels 1 to 10,000

They are written by `validate_catalogue bundle` and checked by
`validate_catalogue check-release`. See docs/catalogue-production.md.

This development tree carries none of them: debug builds then generate the
campaign at run time, and release builds refuse to start the campaign.
