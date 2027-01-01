## Design
Examine standard Notification extras provided by the sender, not private app data. Recognize payment and source using existing rules, then extract explicitly labelled merchant and item fields from the same notification's public text fields. Carry item as optional queue data and store it as a transaction note. Legacy queued events do not have this field and remain readable.

Unknown merchants remain unknown. An unknown merchant is not a unique identifier; neither a local rule nor an AI guess can turn an amount into a verified merchant. Transaction detail APIs for unrelated merchants and personal payer records cannot be assumed available. No credentials are collected for inaccessible APIs.

## Risks
Notification sender controls the contents and available fields. The screenshot sample contains no merchant or item; this change does not solve that absence. Do not log raw notification contents or financial identifiers. Device testing is required.
