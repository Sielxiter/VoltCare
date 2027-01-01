public with sharing class BorneTelemetryHandler {
    private static final String TELEMETRY = 'TELEMETRY';
    private static final String SESSION_STARTED = 'SESSION_STARTED';
    private static final String SESSION_ENDED = 'SESSION_ENDED';
    private static final String FAULT = 'FAULT';
    private static final String STATUS_CHANGED = 'STATUS_CHANGED';

    public static void handle(List<Borne_Telemetry__e> events) {
        if (events.isEmpty()) {
            return;
        }

        Set<String> messageIds = new Set<String>();
        Set<String> borneExternalIds = new Set<String>();
        Set<String> sessionExternalIds = new Set<String>();
        Set<String> clientExternalIds = new Set<String>();
        for (Borne_Telemetry__e event : events) {
            messageIds.add(event.Message_Id__c);
            borneExternalIds.add(event.Borne_Id__c);
            if (event.Session_Id__c != null) {
                sessionExternalIds.add(event.Session_Id__c);
            }
            if (event.Event_Type__c == SESSION_STARTED && event.Client_Id__c != null) {
                clientExternalIds.add(event.Client_Id__c);
            }
        }

        Set<String> processedMessageIds = new Set<String>();
        for (Processed_Event__c processed : [
            SELECT Message_Id__c
            FROM Processed_Event__c
            WHERE Message_Id__c IN :messageIds
        ]) {
            processedMessageIds.add(processed.Message_Id__c);
        }

        Map<String, Borne__c> borneByExternalId = new Map<String, Borne__c>();
        for (Borne__c borne : [
            SELECT Id, External_Id__c, Status__c, Last_Communication__c, Last_Status_Timestamp__c, Risk_Score_Timestamp__c
            FROM Borne__c
            WHERE External_Id__c IN :borneExternalIds
            FOR UPDATE
        ]) {
            borneByExternalId.put(borne.External_Id__c, borne);
        }

        Map<String, Contact> contactByExternalId = new Map<String, Contact>();
        if (!clientExternalIds.isEmpty()) {
            for (Contact client : [
                SELECT Id, External_Id__c
                FROM Contact
                WHERE External_Id__c IN :clientExternalIds
            ]) {
                contactByExternalId.put(client.External_Id__c, client);
            }
        }

        Map<String, Session_Recharge__c> sessionByExternalId = new Map<String, Session_Recharge__c>();
        if (!sessionExternalIds.isEmpty()) {
            for (Session_Recharge__c session : [
                SELECT Id, External_Id__c, Borne__c, End_Time__c, Energy__c, Status__c
                FROM Session_Recharge__c
                WHERE External_Id__c IN :sessionExternalIds
            ]) {
                sessionByExternalId.put(session.External_Id__c, session);
            }
        }

        // A FAULT is allowed to omit Session_Id__c. Load active sessions for every
        // affected charging point so the fault can still interrupt one if present.
        Set<Id> borneIds = new Map<Id, Borne__c>(borneByExternalId.values()).keySet();
        if (!borneIds.isEmpty()) {
            for (Session_Recharge__c activeSession : [
                SELECT Id, External_Id__c, Borne__c, End_Time__c, Energy__c, Status__c
                FROM Session_Recharge__c
                WHERE Borne__c IN :borneIds AND Status__c = 'En cours'
            ]) {
                sessionByExternalId.put(activeSession.External_Id__c, activeSession);
            }
        }

        List<Mesure_Borne__c> measurementsToInsert = new List<Mesure_Borne__c>();
        List<Session_Recharge__c> sessionsToInsert = new List<Session_Recharge__c>();
        Map<Id, Session_Recharge__c> sessionsToUpdate = new Map<Id, Session_Recharge__c>();
        Map<Id, Borne__c> bornesToUpdate = new Map<Id, Borne__c>();
        List<Processed_Event__c> processedEventsToInsert = new List<Processed_Event__c>();
        Set<String> handledMessageIds = new Set<String>();

        for (Borne_Telemetry__e event : events) {
            if (processedMessageIds.contains(event.Message_Id__c) || handledMessageIds.contains(event.Message_Id__c)) {
                continue;
            }

            Borne__c borne = borneByExternalId.get(event.Borne_Id__c);
            if (borne == null || !isSupportedEventType(event.Event_Type__c)) {
                continue;
            }

            Boolean wasHandled = false;
            if (event.Event_Type__c == TELEMETRY) {
                wasHandled = processTelemetry(
                    event,
                    borne,
                    sessionByExternalId,
                    measurementsToInsert,
                    sessionsToUpdate
                );
            } else if (event.Event_Type__c == SESSION_STARTED) {
                wasHandled = processSessionStarted(
                    event,
                    borne,
                    contactByExternalId,
                    sessionByExternalId,
                    sessionsToInsert
                );
            } else if (event.Event_Type__c == SESSION_ENDED) {
                wasHandled = processSessionEnded(event, borne, sessionByExternalId, sessionsToUpdate);
            } else if (event.Event_Type__c == FAULT) {
                wasHandled = processFault(event, borne, sessionByExternalId, sessionsToUpdate);
            } else if (event.Event_Type__c == STATUS_CHANGED) {
                wasHandled = processStatusChanged(event, borne, sessionByExternalId);
            }

            if (wasHandled) {
                updateLastCommunication(borne, event.Timestamp__c);
                bornesToUpdate.put(borne.Id, borne);
                processedEventsToInsert.add(new Processed_Event__c(
                    Message_Id__c = event.Message_Id__c,
                    Borne__c = borne.Id,
                    Event_Type__c = event.Event_Type__c,
                    Processed_At__c = System.now()
                ));
                handledMessageIds.add(event.Message_Id__c);
            }
        }

        // All DML is bulkified. If any operation fails, the transaction rolls back,
        // including Processed_Event__c, so a retry can be handled later.
        if (!measurementsToInsert.isEmpty()) {
            insert measurementsToInsert;
        }
        if (!sessionsToInsert.isEmpty()) {
            insert sessionsToInsert;
        }
        if (!sessionsToUpdate.isEmpty()) {
            update sessionsToUpdate.values();
        }
        if (!bornesToUpdate.isEmpty()) {
            update bornesToUpdate.values();
        }
        if (!processedEventsToInsert.isEmpty()) {
            insert processedEventsToInsert;
        }

        List<Borne_Telemetry__e> handledEvents = new List<Borne_Telemetry__e>();
        for (Borne_Telemetry__e event : events) {
            if (handledMessageIds.contains(event.Message_Id__c)) {
                handledEvents.add(event);
            }
        }
        RiskPredictionJob.enqueueFor(handledEvents, borneByExternalId);
        TelemetryRetention.purge();
    }

    private static Boolean processTelemetry(
        Borne_Telemetry__e event,
        Borne__c borne,
        Map<String, Session_Recharge__c> sessionByExternalId,
        List<Mesure_Borne__c> measurementsToInsert,
        Map<Id, Session_Recharge__c> sessionsToUpdate
    ) {
        if (event.Temperature__c == null || event.Voltage__c == null || event.Current__c == null) {
            return false;
        }

        measurementsToInsert.add(new Mesure_Borne__c(
            External_Id__c = event.Message_Id__c,
            Borne__c = borne.Id,
            Temperature__c = event.Temperature__c,
            Voltage__c = event.Voltage__c,
            Current__c = event.Current__c,
            Energy__c = event.Energy__c,
            Error_Code__c = event.Error_Code__c,
            Timestamp__c = event.Timestamp__c
        ));

        // A reading sent just before the customer pressed Stop must not change a closed session.
        Session_Recharge__c session = sessionByExternalId.get(event.Session_Id__c);
        if (session != null && session.Status__c == 'En cours' && event.Energy__c != null &&
            (session.Energy__c == null || event.Energy__c > session.Energy__c)) {
            session.Energy__c = event.Energy__c;
            if (session.Id != null) {
                sessionsToUpdate.put(session.Id, session);
            }
        }
        return true;
    }

    private static Boolean processSessionStarted(
        Borne_Telemetry__e event,
        Borne__c borne,
        Map<String, Contact> contactByExternalId,
        Map<String, Session_Recharge__c> sessionByExternalId,
        List<Session_Recharge__c> sessionsToInsert
    ) {
        Contact client = contactByExternalId.get(event.Client_Id__c);
        if (event.Session_Id__c == null || client == null) {
            return false;
        }

        if (!sessionByExternalId.containsKey(event.Session_Id__c)) {
            // The point is already in use (e.g. started from the customer portal),
            // or out of service until a technician repairs it: consume the event
            // without opening a session.
            if (hasActiveSession(borne.Id, sessionByExternalId) || borne.Status__c == 'Hors service') {
                return true;
            }
            Session_Recharge__c session = new Session_Recharge__c(
                External_Id__c = event.Session_Id__c,
                Borne__c = borne.Id,
                Client__c = client.Id,
                Start_Time__c = event.Timestamp__c,
                Status__c = 'En cours'
            );
            sessionsToInsert.add(session);
            sessionByExternalId.put(event.Session_Id__c, session);
        }

        setStatusIfNewer(borne, 'En charge', event.Timestamp__c);
        return true;
    }

    private static Boolean processSessionEnded(
        Borne_Telemetry__e event,
        Borne__c borne,
        Map<String, Session_Recharge__c> sessionByExternalId,
        Map<Id, Session_Recharge__c> sessionsToUpdate
    ) {
        Session_Recharge__c session = sessionByExternalId.get(event.Session_Id__c);
        if (event.Session_Id__c == null || event.Energy__c == null || session == null) {
            return false;
        }

        session.End_Time__c = event.Timestamp__c;
        session.Energy__c = event.Energy__c;
        session.Status__c = 'Terminée';
        if (session.Id != null) {
            sessionsToUpdate.put(session.Id, session);
        }
        if (borne.Status__c != 'Hors service' && !hasActiveSession(borne.Id, sessionByExternalId)) {
            setStatusIfNewer(borne, 'Disponible', event.Timestamp__c);
        }
        return true;
    }

    private static Boolean processFault(
        Borne_Telemetry__e event,
        Borne__c borne,
        Map<String, Session_Recharge__c> sessionByExternalId,
        Map<Id, Session_Recharge__c> sessionsToUpdate
    ) {
        if (String.isBlank(event.Error_Code__c)) {
            return false;
        }

        for (Session_Recharge__c session : sessionByExternalId.values()) {
            if (session.Borne__c == borne.Id && session.Status__c == 'En cours') {
                session.End_Time__c = event.Timestamp__c;
                session.Status__c = 'Interrompue';
                if (session.Id != null) {
                    sessionsToUpdate.put(session.Id, session);
                }
            }
        }
        setStatusIfNewer(borne, 'Hors service', event.Timestamp__c);
        return true;
    }

    private static Boolean processStatusChanged(
        Borne_Telemetry__e event,
        Borne__c borne,
        Map<String, Session_Recharge__c> sessionByExternalId
    ) {
        if (event.Status__c != 'Disponible' && event.Status__c != 'En charge' && event.Status__c != 'Hors service') {
            return false;
        }
        // A point that went out of service stays so until a technician repairs it in
        // Salesforce (closing its Case): the charger itself cannot put it back in use.
        if (borne.Status__c == 'Hors service' && event.Status__c != 'Hors service') {
            return false;
        }
        if (event.Status__c == 'Disponible' && hasActiveSession(borne.Id, sessionByExternalId)) {
            return true;
        }
        setStatusIfNewer(borne, event.Status__c, event.Timestamp__c);
        return true;
    }

    private static Boolean hasActiveSession(Id borneId, Map<String, Session_Recharge__c> sessionByExternalId) {
        for (Session_Recharge__c session : sessionByExternalId.values()) {
            if (session.Borne__c == borneId && session.Status__c == 'En cours') {
                return true;
            }
        }
        return false;
    }

    private static void updateLastCommunication(Borne__c borne, Datetime timestamp) {
        if (timestamp != null && (borne.Last_Communication__c == null || timestamp > borne.Last_Communication__c)) {
            borne.Last_Communication__c = timestamp;
        }
    }

    private static void setStatusIfNewer(Borne__c borne, String status, Datetime timestamp) {
        if (timestamp != null && (borne.Last_Status_Timestamp__c == null || timestamp > borne.Last_Status_Timestamp__c)) {
            borne.Status__c = status;
            borne.Last_Status_Timestamp__c = timestamp;
        }
    }

    private static Boolean isSupportedEventType(String eventType) {
        return eventType == TELEMETRY || eventType == SESSION_STARTED || eventType == SESSION_ENDED ||
            eventType == FAULT || eventType == STATUS_CHANGED;
    }
}
