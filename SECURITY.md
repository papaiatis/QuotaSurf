# Security Policy

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, use GitHub’s [Private Vulnerability Reporting](https://github.com/papaiatis/QuotaSurf/security/advisories/new) to report the issue directly and privately to the maintainer.

Please include:
- A clear description of the issue and potential impact
- Steps to reproduce or a proof of concept
- Affected version(s)

## Verifying Releases

Official macOS releases (`QuotaSurf.dmg`) published on [GitHub Releases](https://github.com/papaiatis/QuotaSurf/releases) are:
- Signed with `Developer ID Application: Attila Papai (MHXAC28X2L)`
- Notarized and stapled by Apple
- Published with a SHA-256 checksum in the release notes

You can verify a downloaded DMG locally with:

```sh
shasum -a 256 QuotaSurf.dmg
spctl --assess --type open --context context:primary-signature -vv QuotaSurf.dmg
```
