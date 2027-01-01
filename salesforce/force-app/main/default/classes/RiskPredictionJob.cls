/**
 * Asks the VoltCare AI service for a failure risk score (docs/ai-api-contract.md)
 * and stores it on the charging point. Case creation for scores above 70 is done
 * by the "Create Preventive Case on High Risk" Flow when Risk_Score__c changes.
 *
 * The endpoint and API key live in the "VoltCare_AI" Named Credential.
 */
public without sharing class RiskPredictionJob implements Queueable, Database.AllowsCallouts {
    @TestVisible private static final Integer MAX_CALLOUTS = 50;
    private static final Integer MAX_ATTEMPTS = 3;
    // One score per point per minute: enough to draw a trend, few callouts.
    private static final Integer THROTTLE_MINUTES = 1;
    // Scores kept in Risk_Score_History__c (one hour at one score a minute).
    @TestVisible private static final Integer HISTORY_LENGTH = 60;

    public class Measurement {
        public String borneId;
        public Decimal temperature;
        public Decimal voltage;
        public Decimal current;
        public Decimal energy;
        public Datetime timestamp;
        public Integer attempt = 1;
    }

    private final List<Measurement> measurements;

    public RiskPredictionJob(List<Measurement> measurements) {
        this.measurements = measurements;
    }

    /**
     * Keeps the latest complete charging measurement per charging point, skips
     * points scored less than THROTTLE_MINUTES ago, and enqueues one job.
     *
     * A point with an open Case (a preventive Case opened by a high score, or a
     * breakdown) or out of service is not scored: the technician already has the
     * alert. Predictions resume once its Cases are closed.
     */
    public static void enqueueFor(List<Borne_Telemetry__e> events, Map<String, Borne__c> borneByExternalId) {
        Map<String, Measurement> latest = new Map<String, Measurement>();
        for (Borne_Telemetry__e event : events) {
            Borne__c borne = borneByExternalId.get(event.Borne_Id__c);
            if (borne == null || borne.Status__c == 'Hors service' ||
                event.Event_Type__c != 'TELEMETRY' || event.Timestamp__c == null ||
                event.Temperature__c == null || event.Voltage__c == null ||
                event.Current__c == null || event.Energy__c == null) {
                continue;
            }
            if (borne.Risk_Score_Timestamp__c != null &&
                event.Timestamp__c < borne.Risk_Score_Timestamp__c.addMinutes(THROTTLE_MINUTES)) {
                continue;
            }
            Measurement previous = latest.get(event.Borne_Id__c);
            if (previous == null || event.Timestamp__c > previous.timestamp) {
                Measurement item = new Measurement();
                item.borneId = event.Borne_Id__c;
                item.temperature = event.Temperature__c;
                item.voltage = event.Voltage__c;
                item.current = event.Current__c;
                item.energy = event.Energy__c;
                item.timestamp = event.Timestamp__c;
                latest.put(event.Borne_Id__c, item);
            }
        }
        removePointsUnderMaintenance(latest, borneByExternalId);
        if (!latest.isEmpty() && Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
            System.enqueueJob(new RiskPredictionJob(latest.values()));
        }
    }

    private static void removePointsUnderMaintenance(
        Map<String, Measurement> latest,
        Map<String, Borne__c> borneByExternalId
    ) {
        if (latest.isEmpty()) {
            return;
        }
        Map<Id, String> externalIdById = new Map<Id, String>();
        for (String externalId : latest.keySet()) {
            externalIdById.put(borneByExternalId.get(externalId).Id, externalId);
        }
        Set<Id> borneIds = externalIdById.keySet();
        for (Case open : [
            SELECT Borne__c
            FROM Case
            WHERE IsClosed = false AND Borne__c IN :borneIds
            WITH SYSTEM_MODE
        ]) {
            latest.remove(externalIdById.get(open.Borne__c));
        }
    }

    public void execute(QueueableContext context) {
        Map<String, Decimal> scoreByBorne = new Map<String, Decimal>();
        Map<String, Datetime> timestampByBorne = new Map<String, Datetime>();
        List<Measurement> retry = new List<Measurement>();
        List<Measurement> later = new List<Measurement>();
        List<Integration_Log__c> errors = new List<Integration_Log__c>();

        // Callouts first; all DML happens after the loop.
        for (Measurement item : measurements) {
            if (Limits.getCallouts() >= MAX_CALLOUTS) {
                later.add(item);
                continue;
            }
            String requestId = 'REQ-' + item.borneId + '-' + item.timestamp.getTime();
            String failure;
            Boolean transientFailure = false;
            try {
                HttpRequest request = new HttpRequest();
                request.setEndpoint('callout:VoltCare_AI/api/v1/predict');
                request.setMethod('POST');
                request.setHeader('Content-Type', 'application/json');
                request.setHeader('X-API-Key', '{!$Credential.Password}');
                request.setTimeout(10000);
                request.setBody(JSON.serialize(new Map<String, Object>{
                    'request_id' => requestId,
                    'borne_id' => item.borneId,
                    'temperature' => item.temperature,
                    'voltage' => item.voltage,
                    'current' => item.current,
                    'energy' => item.energy,
                    'timestamp' => item.timestamp.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'')
                }));
                HttpResponse response = new Http().send(request);
                Integer code = response.getStatusCode();
                if (code == 200) {
                    Decimal score = validScore(response.getBody(), requestId, item.borneId);
                    if (score == null) {
                        failure = 'AI service returned an invalid prediction';
                    } else {
                        scoreByBorne.put(item.borneId, score);
                        timestampByBorne.put(item.borneId, item.timestamp);
                    }
                } else {
                    failure = 'AI service returned HTTP ' + code;
                    transientFailure = code == 429 || code >= 500;
                }
            } catch (Exception e) {
                failure = 'AI service could not be reached. Check the VoltCare_AI Named Credential.';
                transientFailure = true;
            }
            if (failure != null) {
                errors.add(new Integration_Log__c(
                    Source__c = 'AI Service',
                    Status__c = 'Error',
                    Message__c = item.borneId + ' (attempt ' + item.attempt + '): ' + failure,
                    Timestamp__c = System.now()
                ));
                if (transientFailure && item.attempt < MAX_ATTEMPTS) {
                    item.attempt++;
                    retry.add(item);
                }
            }
        }

        List<Borne__c> updates = new List<Borne__c>();
        for (Borne__c borne : [
            SELECT Id, External_Id__c, Risk_Score_Timestamp__c, Risk_Score_History__c
            FROM Borne__c
            WHERE External_Id__c IN :scoreByBorne.keySet()
            WITH SYSTEM_MODE
            FOR UPDATE
        ]) {
            Datetime measuredAt = timestampByBorne.get(borne.External_Id__c);
            // Never let an older measurement overwrite a newer score.
            if (borne.Risk_Score_Timestamp__c == null || measuredAt > borne.Risk_Score_Timestamp__c) {
                Decimal score = scoreByBorne.get(borne.External_Id__c);
                updates.add(new Borne__c(
                    Id = borne.Id,
                    Risk_Score__c = score,
                    Risk_Score_Timestamp__c = measuredAt,
                    Risk_Score_History__c = appendHistory(borne.Risk_Score_History__c, measuredAt, score)
                ));
            }
        }
        // Updating the score runs the preventive Case Flow in this transaction.
        update as system updates;
        insert as system errors;

        // A running job may enqueue only one job, and the Case notification
        // trigger may already have used it. Apex tests cannot chain jobs.
        List<Measurement> next = later.isEmpty() ? retry : later;
        if (!next.isEmpty() && !Test.isRunningTest() && Limits.getQueueableJobs() == 0) {
            System.enqueueJob(new RiskPredictionJob(next), later.isEmpty() ? 1 : 0);
        }
    }

    /** Adds a "timestamp;score" line and keeps the last HISTORY_LENGTH lines. */
    @TestVisible
    private static String appendHistory(String history, Datetime measuredAt, Decimal score) {
        List<String> lines = String.isBlank(history) ? new List<String>() : history.split('\n');
        lines.add(measuredAt.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'') + ';' + score.setScale(1));
        while (lines.size() > HISTORY_LENGTH) {
            lines.remove(0);
        }
        return String.join(lines, '\n');
    }

    @TestVisible
    private static Decimal validScore(String body, String requestId, String borneId) {
        try {
            Map<String, Object> data = (Map<String, Object>) JSON.deserializeUntyped(body);
            Object score = data.get('risk_score');
            if (data.get('request_id') != requestId || data.get('borne_id') != borneId ||
                !(score instanceof Decimal || score instanceof Integer || score instanceof Long || score instanceof Double)) {
                return null;
            }
            Decimal value = Decimal.valueOf(String.valueOf(score));
            return value >= 0 && value <= 100 ? value.setScale(2) : null;
        } catch (Exception e) {
            return null;
        }
    }
}
