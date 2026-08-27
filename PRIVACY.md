# Privacy

GrorPo is designed to work locally and without an account.

## Data that stays on the Mac

- Pocket metadata and file references
- preferences and workflow history
- screenshot OCR text
- Privacy Shield detection and redaction
- thumbnails and temporary clipboard material

GrorPo does not include analytics, advertising SDKs, crash-reporting services, or background telemetry.

## Network access

The only built-in network operation is the internet speed test. It runs only after the user clicks the test button and connects to Cloudflare's public speed-test service. The remote service can observe normal request metadata, including the client IP address.

OCR Actions may open a link in Safari, prepare an email in Mail, open an address in Maps, or create a Calendar event only after the user selects that action. GrorPo itself does not silently transmit the recognized text.

## File access

Dropped files are referenced in place. GrorPo does not move or duplicate originals merely by adding them to a Pocket. Transforms, ZIP archives, and exports create new files. A move action or trusted custom script can modify source files only after the user explicitly runs it.

## Permissions

- **Accessibility:** used only to trigger macOS's standard lock shortcut for Secure Work Mode.
- **Files and folders:** requested when a selected folder or destination requires access.
- **Launch at Login:** registered only when enabled.
