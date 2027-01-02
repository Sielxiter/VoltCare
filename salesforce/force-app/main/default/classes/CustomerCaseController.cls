public with sharing class CustomerCaseController {
    @AuraEnabled
    public static List<Case> getMyCases() {
        if (!FeatureManagement.checkPermission('VoltCare_Customer_Portal')) {
            throw new AuraHandledException('Customer portal access is required.');
        }
        Id contactId = [SELECT ContactId FROM User WHERE Id = :UserInfo.getUserId()].ContactId;
        if (contactId == null) return new List<Case>();
        return [SELECT Id, CaseNumber, Subject, Status, Priority, CreatedDate
                FROM Case WHERE ContactId = :contactId
                WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 200];
    }

    @TestVisible private static Boolean permissionBypassForTest = false;
    @TestVisible private static Id contactOverrideForTest;

    /** Lets a customer report a problem. Returns the new Case number. */
    @AuraEnabled
    public static String createCase(String subject, String description, Id borneId) {
        if (!permissionBypassForTest && !FeatureManagement.checkPermission('VoltCare_Customer_Portal')) {
            throw new AuraHandledException('Customer portal access is required.');
        }
        if (String.isBlank(subject) || String.isBlank(description)) {
            throw new AuraHandledException('Enter a subject and a description.');
        }
        Id contactId = contactOverrideForTest == null
            ? [SELECT ContactId FROM User WHERE Id = :UserInfo.getUserId()].ContactId
            : contactOverrideForTest;
        if (contactId == null) throw new AuraHandledException('Your user is not linked to a Contact.');
        return new CaseWriter().create(contactId, subject.trim().abbreviate(255), description.trim().abbreviate(32000), borneId);
    }

    // Portal users have no create access on Case, so the insert runs without sharing.
    // Every value that decides ownership is set here, never taken from the browser.
    private without sharing class CaseWriter {
        String create(Id contactId, String subject, String description, Id borneId) {
            Case problem = new Case(
                ContactId = contactId,
                AccountId = [SELECT AccountId FROM Contact WHERE Id = :contactId WITH SYSTEM_MODE].AccountId,
                Subject = subject,
                Description = description,
                Borne__c = borneId,
                Origin = 'Web',
                Status = 'New',
                Priority = 'Medium'
            );
            problem.Assigned_Technician__c = chooseTechnician(borneId, problem.Priority);
            List<Group> queues = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = 'Maintenance_Queue' WITH SYSTEM_MODE LIMIT 1];
            if (!queues.isEmpty()) problem.OwnerId = queues[0].Id;
            insert as system problem;
            return [SELECT CaseNumber FROM Case WHERE Id = :problem.Id WITH SYSTEM_MODE].CaseNumber;
        }

        // Same rule as the fault and risk flows: the least busy technician of the station's
        // sector, or of any sector when the report names no charging point.
        Id chooseTechnician(Id borneId, String priority) {
            TechnicianAssigner.Request request = new TechnicianAssigner.Request();
            request.priority = priority;
            if (borneId != null) {
                List<Borne__c> bornes = [SELECT Station__r.Routing_Sector__c FROM Borne__c WHERE Id = :borneId WITH SYSTEM_MODE];
                if (!bornes.isEmpty()) request.sector = bornes[0].Station__r?.Routing_Sector__c;
            }
            return TechnicianAssigner.choose(new List<TechnicianAssigner.Request>{ request })[0].technicianId;
        }
    }
}
