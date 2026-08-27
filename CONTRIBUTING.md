# Contributing to GrorPo

Thanks for helping improve GrorPo.

## Development setup

1. Use macOS 15 or newer on Apple Silicon.
2. Install Xcode 26 or newer.
3. Fork and clone the repository.
4. Open `GrorPo.xcodeproj`, select the **GrorPo** scheme, and run on **My Mac**.

You can also use Terminal:

```sh
make test
```

## Pull requests

- Keep each pull request focused on one change.
- Add or update tests for behavior changes.
- Run `make test` before opening the pull request.
- Preserve local-first behavior: do not add analytics, tracking, or background network access.
- Explain new permissions and destructive file operations in the pull request description.
- Do not commit build products, credentials, personal screenshots, or local Xcode settings.

## Code style

- Follow the existing Swift and SwiftUI style.
- Keep UI and lifecycle coordination on `MainActor`.
- Move file enumeration, image processing, and other expensive work off the main thread.
- Prefer native AppKit and SwiftUI APIs over private frameworks.
- Keep file operations explicit, reversible where possible, and safe for original files.

## Reporting security issues

Do not open a public issue for a vulnerability. Follow [SECURITY.md](SECURITY.md).
