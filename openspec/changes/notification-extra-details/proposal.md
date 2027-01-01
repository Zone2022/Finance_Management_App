## Why
Payment notifications may include explicit merchant or item fields in expanded Android notification text. When those fields are absent, the app cannot derive them from the payment amount.

## What Changes
- Examine standard notification text, expanded text, subtext, summary and text lines.
- Store explicitly labelled merchant and item details when present; do not guess missing details.
- Preserve the existing event queue and all prior records.

## Capabilities
### New Capabilities
- `notification-extra-details`: Extract explicitly supplied merchant and item fields.
### Modified Capabilities
- None; no baseline specifications were archived for this capability.

## Impact
Android notification parser, pending events and transaction display. No private app database access or unverified consumer API integration.
