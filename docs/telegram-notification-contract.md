# VoltCare — Telegram notification contract

Status: proposed, pending team approval.

## Architecture
Case creation → Flow calls the `TechnicianAssigner` Apex action (least busy technician of the sector, then of any sector) → asynchronous Apex callout → Telegram Bot API. Notify only after assignment to an eligible technician. A queue assignment alone does not identify a recipient.

## Data model
- Contact.Sector__c (picklist): technician-routing sector.
- The future portal migration needs Contact.Telegram_Chat_Id__c (Text, restricted access); a technician must first start the bot and consent to notifications.
- Station__c.Routing_Sector__c is matched against Contact.Sector__c.

## API
POST `https://api.telegram.org/bot{BOT_TOKEN}/sendMessage`
Content-Type: application/json

```json
{
  "chat_id": "123456789",
  "text": "VoltCare - Maintenance Alert\nCase: 00001025\nBorne: B001\nStation: Marrakech Centre\nType: Preventive\nRisk score: 85/100\nPriority: High"
}
```

All values are illustrative. Use Case number, charging point, station, maintenance type and priority; include risk score when available. Do not include customer personal data.

## Response and reliability
- Success: HTTP 200 and `ok: true`; record message_id returned by Telegram if available.
- Failure: log sanitized error in Integration_Log__c (Source__c = Telegram). Retry transient network errors, 429 (respect retry_after), and 5xx with bounded backoff. Do not blindly retry permanent 4xx errors.
- Deduplicate notification jobs by Case ID and assignment/notification type. A timeout can still cause duplicate delivery; Telegram sendMessage does not provide an idempotency key.
- Keep the Case even when notification fails. Missing chat ID or queue ownership requires a fallback/manual follow-up.
- Store the bot token securely, never in source code or logs. Telegram requires the token in the URL path; verify a secure Salesforce credential configuration or use a secure relay if necessary.

## Testing
Mock HTTP callouts in Apex tests. Test successful delivery, missing recipient, duplicate job, rate limiting, invalid token and service outage. Use synthetic data and a consenting test recipient.

## Pending decisions
Secure token injection, station-to-sector mapping, recipient onboarding, retry limits, durable notification tracking and reassignment policy. This contract is not yet implemented or tested.
