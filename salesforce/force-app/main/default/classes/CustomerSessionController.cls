public without sharing class CustomerSessionController {
    // Queries and DML run in system mode because external org-wide defaults are Private.
    // Access is enforced here: custom permission first, then the signed-in user's Contact.

    @AuraEnabled
    public static Id startSession(Id borneId) {
        requireCustomerAccess();
        if (borneId == null) throw new AuraHandledException('Choose a charging point first.');

        Id contactId = currentContactId();
        Borne__c borne = [
            SELECT Id, Name, Status__c
            FROM Borne__c
            WHERE Id = :borneId
            WITH SYSTEM_MODE
            FOR UPDATE
        ];
        if (borne.Status__c != 'Disponible') {
            throw new AuraHandledException('This charging point is no longer available.');
        }
        if ([SELECT Count() FROM Session_Recharge__c WHERE Borne__c = :borne.Id AND Status__c = 'En cours' WITH SYSTEM_MODE] > 0) {
            throw new AuraHandledException('This charging point already has an active session.');
        }

        String externalId = 'PORTAL-' + UserInfo.getUserId() + '-' + String.valueOf(DateTime.now().getTime());
        Session_Recharge__c session = new Session_Recharge__c(
            External_Id__c = externalId,
            Borne__c = borne.Id,
            Client__c = contactId,
            Start_Time__c = DateTime.now(),
            Status__c = 'En cours'
        );
        insert as system session;
        borne.Status__c = 'En charge';
        borne.Last_Status_Timestamp__c = session.Start_Time__c;
        update as system borne;
        return session.Id;
    }

    public class SessionSummary {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String status { get; set; }
        @AuraEnabled public String borneName { get; set; }
        @AuraEnabled public String stationName { get; set; }
        @AuraEnabled public Datetime startTime { get; set; }
        @AuraEnabled public Datetime endTime { get; set; }
        @AuraEnabled public Decimal energy { get; set; }
    }

    @AuraEnabled(cacheable=false)
    public static SessionSummary getActiveSession() {
        requireCustomerAccess();
        Id contactId = currentContactId();
        List<Session_Recharge__c> sessions = [
            SELECT Id, Status__c, Start_Time__c, End_Time__c, Energy__c,
                   Borne__r.Name, Borne__r.Station__r.Name
            FROM Session_Recharge__c
            WHERE Client__c = :contactId AND Status__c = 'En cours'
            WITH SYSTEM_MODE
            ORDER BY Start_Time__c DESC
            LIMIT 1
        ];
        return sessions.isEmpty() ? null : toSummary(sessions[0]);
    }

    @AuraEnabled(cacheable=false)
    public static List<SessionSummary> getMySessions() {
        requireCustomerAccess();
        Id contactId = currentContactId();
        List<SessionSummary> result = new List<SessionSummary>();
        for (Session_Recharge__c session : [
            SELECT Id, Status__c, Start_Time__c, End_Time__c, Energy__c,
                   Borne__r.Name, Borne__r.Station__r.Name
            FROM Session_Recharge__c
            WHERE Client__c = :contactId
            WITH SYSTEM_MODE
            ORDER BY Start_Time__c DESC
            LIMIT 50
        ]) {
            result.add(toSummary(session));
        }
        return result;
    }

    @AuraEnabled
    public static Id stopSession(Id sessionId) {
        requireCustomerAccess();
        if (sessionId == null) throw new AuraHandledException('Choose an active charging session first.');
        Id contactId = currentContactId();
        List<Session_Recharge__c> sessions = [
            SELECT Id, Borne__c, Client__c, Status__c, Start_Time__c, End_Time__c
            FROM Session_Recharge__c
            WHERE Id = :sessionId AND Client__c = :contactId
            WITH SYSTEM_MODE
            FOR UPDATE
        ];
        if (sessions.isEmpty()) throw new AuraHandledException('That charging session was not found.');
        Session_Recharge__c session = sessions[0];
        if (session.Status__c != 'En cours') throw new AuraHandledException('That charging session is already closed.');
        session.Status__c = 'Terminée';
        session.End_Time__c = DateTime.now();
        update as system session;

        Borne__c borne = [SELECT Id, Status__c FROM Borne__c WHERE Id = :session.Borne__c WITH SYSTEM_MODE FOR UPDATE];
        // A point that went out of service stays so until it is repaired.
        if (borne.Status__c != 'Hors service' &&
            [SELECT Count() FROM Session_Recharge__c WHERE Borne__c = :borne.Id AND Status__c = 'En cours' WITH SYSTEM_MODE] == 0) {
            borne.Status__c = 'Disponible';
            borne.Last_Status_Timestamp__c = session.End_Time__c;
            update as system borne;
        }
        return session.Id;
    }

    private static void requireCustomerAccess() {
        if (!FeatureManagement.checkPermission('VoltCare_Customer_Portal')) {
            throw new AuraHandledException('Customer portal access is required.');
        }
    }

    private static Id currentContactId() {
        User currentUser = [SELECT ContactId FROM User WHERE Id = :UserInfo.getUserId() WITH SYSTEM_MODE];
        if (currentUser.ContactId == null) throw new AuraHandledException('Your user is not linked to a Contact.');
        return currentUser.ContactId;
    }

    private static SessionSummary toSummary(Session_Recharge__c session) {
        SessionSummary summary = new SessionSummary();
        summary.id = session.Id;
        summary.status = session.Status__c;
        summary.borneName = session.Borne__r == null ? null : session.Borne__r.Name;
        summary.stationName = session.Borne__r == null || session.Borne__r.Station__r == null ? null : session.Borne__r.Station__r.Name;
        summary.startTime = session.Start_Time__c;
        summary.endTime = session.End_Time__c;
        summary.energy = session.Energy__c;
        return summary;
    }
}
