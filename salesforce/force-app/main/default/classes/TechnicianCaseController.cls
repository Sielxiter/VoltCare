/**
 * Supplies the technician portal with cases assigned to the signed-in
 * Experience Cloud user's Contact. The controller never accepts a Contact Id
 * from the browser.
 *
 * Access is enforced here rather than by a sharing set: Salesforce allows a
 * profile in only one sharing set, and the portal profile is already used by
 * the customer sharing set. So queries run in system mode, after the custom
 * permission check, and always filter on the technician's own Contact.
 */
public without sharing class TechnicianCaseController {
    public class CaseSummary {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String caseNumber { get; set; }
        @AuraEnabled public String subject { get; set; }
        @AuraEnabled public String chargingPoint { get; set; }
        @AuraEnabled public String priority { get; set; }
        @AuraEnabled public String status { get; set; }
        @AuraEnabled public Datetime openedAt { get; set; }
        @AuraEnabled public Boolean isClosed { get; set; }
    }

    @AuraEnabled(cacheable=true)
    public static List<CaseSummary> getMyCases() {
        requireTechnicianAccess();
        Id technicianContactId = getCurrentUserContactId();
        List<CaseSummary> summaries = new List<CaseSummary>();

        for (Case maintenanceCase : [
            SELECT Id, CaseNumber, Subject, Borne__r.Name, Priority, Status,
                   CreatedDate, IsClosed
            FROM Case
            WHERE Assigned_Technician__c = :technicianContactId
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC
        ]) {
            CaseSummary summary = new CaseSummary();
            summary.id = maintenanceCase.Id;
            summary.caseNumber = maintenanceCase.CaseNumber;
            summary.subject = maintenanceCase.Subject;
            summary.chargingPoint = maintenanceCase.Borne__r == null
                ? 'Not linked'
                : maintenanceCase.Borne__r.Name;
            summary.priority = maintenanceCase.Priority;
            summary.status = maintenanceCase.Status;
            summary.openedAt = maintenanceCase.CreatedDate;
            summary.isClosed = maintenanceCase.IsClosed;
            summaries.add(summary);
        }
        return summaries;
    }

    @AuraEnabled(cacheable=true)
    public static List<String> getCaseStatusOptions() {
        List<String> values = new List<String>();
        for (Schema.PicklistEntry option : Case.Status.getDescribe().getPicklistValues()) {
            if (option.isActive()) {
                values.add(option.getValue());
            }
        }
        return values;
    }

    @AuraEnabled
    public static void updateMyCaseStatus(Id caseId, String newStatus) {
        if (caseId == null || String.isBlank(newStatus)) {
            throw new AuraHandledException('Choose a valid Case and status.');
        }
        if (!isActiveCaseStatus(newStatus)) {
            throw new AuraHandledException('That Case status is not available.');
        }

        requireTechnicianAccess();
        Id technicianContactId = getCurrentUserContactId();
        List<Case> assignedCases = [
            SELECT Id, Status, IsClosed
            FROM Case
            WHERE Id = :caseId
            AND Assigned_Technician__c = :technicianContactId
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (assignedCases.isEmpty()) {
            throw new AuraHandledException('This Case is unavailable or is not assigned to you.');
        }

        if (assignedCases[0].IsClosed) {
            throw new AuraHandledException('A closed Case cannot be updated from this portal.');
        }

        // Only the status is changed, on a Case already checked to be assigned to this technician.
        Case statusChange = new Case(Id = caseId, Status = newStatus);
        Database.SaveResult result = Database.update(statusChange, false, AccessLevel.SYSTEM_MODE);
        if (!result.isSuccess()) {
            throw new AuraHandledException(result.getErrors()[0].getMessage());
        }
    }

    private static Id getCurrentUserContactId() {
        User currentUser = [
            SELECT ContactId
            FROM User
            WHERE Id = :UserInfo.getUserId()
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (currentUser.ContactId == null) {
            throw new AuraHandledException(
                'This portal account is not linked to a technician Contact. Ask a VoltCare administrator for help.'
            );
        }
        return currentUser.ContactId;
    }

    private static void requireTechnicianAccess() {
        if (!FeatureManagement.checkPermission('VoltCare_Technician_Portal')) {
            throw new AuraHandledException('Technician portal access is required.');
        }
    }

    private static Boolean isActiveCaseStatus(String requestedStatus) {
        for (Schema.PicklistEntry option : Case.Status.getDescribe().getPicklistValues()) {
            if (option.isActive() && option.getValue() == requestedStatus) {
                return true;
            }
        }
        return false;
    }
}
