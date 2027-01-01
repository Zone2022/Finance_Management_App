## ADDED Requirements

### Requirement: Use available notification details
The listener SHALL inspect standard publicly delivered notification text fields, extract explicitly labelled merchant and item details when available, and retain the existing payment source checks.

#### Scenario: Expanded field includes merchant and item
- **WHEN** a recognized payment notification contains labelled merchant and item details
- **THEN** the merchant is saved as the transaction merchant and the item is saved as a note

#### Scenario: Fields are absent
- **WHEN** the recognized payment notification contains only a payment amount
- **THEN** the app retains the unknown merchant without fabricating a merchant or item

#### Scenario: Existing queued event
- **WHEN** a queued event created by an earlier app version has no item field
- **THEN** it remains importable
