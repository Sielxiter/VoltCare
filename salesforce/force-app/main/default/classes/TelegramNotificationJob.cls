/**
 * Tells the assigned technician about a maintenance Case through Telegram.
 * The bot token lives only in the "Telegram" Named Credential URL. Never log
 * request URLs or exception messages here, because they could contain it.
 */
public without sharing class TelegramNotificationJob implements Queueable, Database.AllowsCallouts {
    private static final Integer MAX_ATTEMPTS = 3;
    // Stays under the limit of 100 callouts per transaction.
    private static final Integer BATCH_SIZE = 50;
    private final Set<Id> caseIds;

    public TelegramNotificationJob(Set<Id> caseIds) {
        this.caseIds = caseIds;
    }

    public void execute(QueueableContext context) {
        List<Case> cases = [
            SELECT Id, CaseNumber, Priority, Maintenance_Type__c, Risk_Score__c, IsClosed,
                   Borne__c, Borne__r.Name, Borne__r.Station__r.Name,
                   Assigned_Technician__c, Assigned_Technician__r.Telegram_Chat_Id__c
            FROM Case
            WHERE Id IN :caseIds AND Assigned_Technician__c != null AND IsClosed = false
            WITH SYSTEM_MODE
        ];
        Map<String, Notification_Log__c> previous = new Map<String, Notification_Log__c>();
        for (Notification_Log__c log : [
            SELECT Dedup_Key__c, Status__c, Attempt_Count__c
            FROM Notification_Log__c
            WHERE Case__c IN :caseIds
            WITH SYSTEM_MODE
        ]) {
            previous.put(log.Dedup_Key__c, log);
        }

        List<Notification_Log__c> logs = new List<Notification_Log__c>();
        List<Integration_Log__c> errors = new List<Integration_Log__c>();
        Set<Id> retry = new Set<Id>();
        Set<Id> later = new Set<Id>();
        Integer retryDelay = 1;
        Integer calls = 0;

        // All callouts happen first; DML follows once the loop is finished.
        for (Case item : cases) {
            String key = item.Id + ':' + item.Assigned_Technician__c + ':ASSIGNMENT';
            Notification_Log__c old = previous.get(key);
            Integer attempts = old == null || old.Attempt_Count__c == null ? 0 : old.Attempt_Count__c.intValue();
            if (old != null && (old.Status__c == 'Sent' || attempts >= MAX_ATTEMPTS)) {
                continue;
            }
            if (calls == BATCH_SIZE) {
                later.add(item.Id);
                continue;
            }

            Notification_Log__c log = new Notification_Log__c(
                Dedup_Key__c = key,
                Case__c = item.Id,
                Technician_Contact__c = item.Assigned_Technician__c,
                Attempt_Count__c = attempts,
                Last_Attempt__c = System.now(),
                Status__c = 'Failed'
            );
            logs.add(log);
            String chatId = item.Assigned_Technician__r.Telegram_Chat_Id__c;
            if (String.isBlank(chatId)) {
                errors.add(error(item, 'Technician has no Telegram chat ID. Contact them manually.'));
                continue;
            }

            calls++;
            log.Attempt_Count__c = attempts + 1;
            Boolean transientFailure = false;
            String failure;
            try {
                HttpRequest request = new HttpRequest();
                request.setEndpoint('callout:Telegram/sendMessage');
                request.setMethod('POST');
                request.setHeader('Content-Type', 'application/json');
                request.setTimeout(10000);
                request.setBody(JSON.serialize(new Map<String, Object>{ 'chat_id' => chatId, 'text' => message(item) }));
                HttpResponse response = new Http().send(request);
                Integer code = response.getStatusCode();
                Map<String, Object> body = parse(response.getBody());
                if (code == 200 && body.get('ok') == true) {
                    log.Status__c = 'Sent';
                    Map<String, Object> result = (Map<String, Object>) body.get('result');
                    if (result != null) log.Telegram_Message_Id__c = String.valueOf(result.get('message_id'));
                } else {
                    failure = 'Telegram returned HTTP ' + code;
                    transientFailure = code == 429 || code >= 500;
                    if (code == 429) retryDelay = Math.max(retryDelay, retryAfterMinutes(body));
                }
            } catch (CalloutException e) {
                failure = 'Telegram could not be reached. Check the Named Credential.';
                transientFailure = true;
            }
            if (failure != null) {
                errors.add(error(item, failure));
                if (transientFailure && attempts + 1 < MAX_ATTEMPTS) {
                    log.Status__c = 'Pending';
                    retry.add(item.Id);
                }
            }
        }

        upsert as system logs Dedup_Key__c;
        insert as system errors;

        // Apex tests cannot chain jobs.
        if (!Test.isRunningTest()) {
            if (!later.isEmpty()) {
                System.enqueueJob(new TelegramNotificationJob(later));
            } else if (!retry.isEmpty()) {
                System.enqueueJob(new TelegramNotificationJob(retry), retryDelay);
            }
        }
    }

    private static String message(Case item) {
        List<String> lines = new List<String>{
            'VoltCare - Maintenance Alert',
            'Case: ' + item.CaseNumber,
            'Borne: ' + (item.Borne__c == null ? 'Not linked' : item.Borne__r.Name),
            'Station: ' + (item.Borne__c == null ? 'Not linked' : item.Borne__r.Station__r?.Name),
            'Type: ' + (item.Maintenance_Type__c == null ? 'Not set' : item.Maintenance_Type__c),
            'Priority: ' + item.Priority
        };
        if (item.Risk_Score__c != null) lines.add('Risk score: ' + item.Risk_Score__c.intValue() + '/100');
        return String.join(lines, '\n');
    }

    private static Map<String, Object> parse(String body) {
        try {
            return (Map<String, Object>) JSON.deserializeUntyped(body);
        } catch (Exception e) {
            return new Map<String, Object>();
        }
    }

    private static Integer retryAfterMinutes(Map<String, Object> body) {
        Map<String, Object> parameters = (Map<String, Object>) body.get('parameters');
        if (parameters == null || parameters.get('retry_after') == null) return 1;
        Integer seconds = (Integer) parameters.get('retry_after');
        return Math.min(10, (seconds + 59) / 60);
    }

    private static Integration_Log__c error(Case item, String text) {
        return new Integration_Log__c(
            Source__c = 'Telegram',
            Status__c = 'Error',
            Message__c = 'Case ' + item.CaseNumber + ': ' + text,
            Borne__c = item.Borne__c,
            Timestamp__c = System.now()
        );
    }
}
